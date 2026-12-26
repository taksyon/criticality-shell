#!/usr/bin/env python3
# services/assistant-host.py
"""Keeps a `claude` of the assistant panel running while the shell is away.

services/Assistant.qml runs one `claude -p` a conversation turn. As a child
of the shell it died with it: a restart, a crash or a rebuild of the shell
lost the turn and whatever worked in its background. With
assistant.detached on, the shell runs this script instead, in two parts:

  the host    owns claude. It is started apart from the shell (a systemd
              scope of its own where the user manager can be reached, a
              double fork with setsid where not), so it outlives it. It
              writes every line claude prints to a journal file as it
              comes, holds claude's stdin, and listens on a Unix socket.
  the relay   is what the shell runs in claude's place (`run`, `attach`).
              It prints the journal on its stdout from a given record on
              and follows it, hands what the shell writes on its stdin to
              the host, and leaves with claude's exit status. If it dies
              (the shell died), the host and claude carry on.

One job is one claude: `<key>-<id>` (key: the conversation, "chat" or
"code"; id: the shell's). Its files, in $XDG_RUNTIME_DIR/criticality/
assistant (0700; the files 0600):

  <key>-<id>.log    the journal
  <key>-<id>.sock   the host's socket, there while claude runs
  <key>-<id>.in     the first lines for claude's stdin, from `run` to the
                    host it starts (gone once the host has them)
  <key>-<id>.json   what the job is: {proto, key, id, pid, start, claude,
                    claudeStart, unit, since, exit}; `error` when the host
                    had to give the job up, with why
  <key>-<id>.stop   a `stop` that came before the job was on record: the
                    host looks for it as it starts, and ends the job (and
                    clears its files, if the word in it is `forget`)
  jobs              every job there, as `list` last wrote it (the shell
                    reads this one for `ipc call assistant jobs`)

The journal is one record a line, `<kind> <epoch ms> <text>`:

  O  a line claude printed on stdout
  E  a line claude printed on stderr
  I  a line written to claude's stdin
  C  claude's stdin was shut, because the shell asked
  N  a word from the host itself
  X  claude is gone; the text is its exit status (negative: the signal)

The relay prints these records as they are, and two of its own:

  H <ms> hello {"proto": 1, "key": ..., "id": ..., "from": n}
               first: the job is found; records follow from number n
  H <ms> caught-up   everything written before now has been printed
  H <ms> gone [why]  the host went without an X record (it was killed,
                     or could not write the journal any more: then why)

With --lean the relay leaves out what the shell makes nothing of, which is
most of what claude prints (`lean` below says what); the journal has
all of it, and --from counts its records, left out or not.

What the shell writes to the relay, a line each: `I <text>` (a line for
claude's stdin) and `C` (shut claude's stdin). The relay's own stdin
closing, or a SIGTERM to it, asks for nothing: that is what a dying shell
looks like. A job is stopped by `stop` alone.

The socket (relay to host), a line each: `I <text>`, `C`, `S` (stop the
job). The host says `criticality-assistant-host <proto>` once, then a
newline whenever the journal has grown, and `E <why>` when it has to give
the job up with a journal it cannot write. It never sends the journal
itself: clients read the file, so a slow or dead one cannot hold claude up.

PROTO is raised only by a change an older relay or host could not live
with. A shell rebuilt while a job runs talks to the old package's host:
records and socket lines of a kind it does not know are skipped, never an
error, so more can be added without raising it.

  assistant-host.py run --key K --id J [--first N] [--lean] -- command...
                                                       start a job, relay it
  assistant-host.py attach --key K --id J [--from N] [--lean]
                                                       relay one that is there
  assistant-host.py stop [--key K] [--id J] [--all] [--forget]
                                                       end jobs: claude, what
                                                       it started, the host;
                                                       and clear their files
  assistant-host.py forget --key K --id J              a finished job's files
  assistant-host.py list                               the jobs, as JSON

With --first N, `run` reads N `I` lines from its stdin before anything
else and hands them to the host as it starts it: the message a job is
started on is then with the host from its first moment, whatever happens
to the relay.

`run` leaves with 125 when no host could be started and `attach` with 124
when the job is not there, both before the hello. After it, the exit status
is claude's (128 + the signal when a signal ended it), or 1 after `gone`.

claude is started as the shell would start it: the directory, the
environment and the umask of whoever ran `run`. A `stop` ends claude, every
process that is still its descendant (a tool's shell in a session of its
own too) and what is left of its session; a program that made itself a
daemon is no descendant any more, and stays.

Python's standard library only.
"""

import argparse
import fcntl
import json
import os
import re
import select
import selectors
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
import traceback

PROTO = 1
# between asking claude to go (SIGTERM) and making it (SIGKILL), seconds
GRACE = 2.0
# a finished job nobody came back for is removed after this long, seconds
STALE = 7 * 24 * 3600
# how long a new host has to come up, seconds
START = 10.0
# how long a journal that cannot be written (a full disk) is tried again
# before the job is given up, seconds; claude waits on its pipe meanwhile
JOURNAL = 10.0
# a `stop` left for a job that never came is cleared after this long, seconds
MARK = 60.0
NO_HOST = 125
NO_JOB = 124
# the host's own, to the relay that started it: the job is there already,
# and it was stopped before it began
EXISTS = 3
STOPPED = 4

KEY = re.compile(r"[a-z]{1,16}")
ID = re.compile(r"[a-z0-9]{1,32}")


def now_ms():
    return int(time.time() * 1000)


# ---- the directory and its files ---------------------------------------


def job_dir(make=False):
    """Where the jobs are, or None when there is no place for them."""
    d = os.environ.get("CRITICALITY_ASSISTANT_DIR")
    if not d:
        run = os.environ.get("XDG_RUNTIME_DIR")
        if not run:
            return None
        d = os.path.join(run, "criticality", "assistant")
    try:
        if make:
            os.makedirs(d, mode=0o700, exist_ok=True)
        st = os.lstat(d)
    except OSError:
        return None
    # ours, and a real directory: nobody else may put a socket in our way
    if not os.path.isdir(d) or os.path.islink(d) or st.st_uid != os.getuid():
        return None
    if make and st.st_mode & 0o077:
        os.chmod(d, 0o700)
    return d


def stem(d, key, jid):
    return os.path.join(d, "%s-%s" % (key, jid))


def start_time(pid):
    """When a process started (clock ticks since boot), or None when it is
    gone. With the pid it names one process for good."""
    try:
        with open("/proc/%d/stat" % pid, "rb") as f:
            return int(f.read().rsplit(b")", 1)[1].split()[19])
    except (OSError, ValueError, IndexError):
        return None


def alive(pid, start):
    return bool(pid) and start is not None and start_time(pid) == start


def session_pids(sid):
    """Every process of that session: claude and what it started that did
    not make a session of its own."""
    out = []
    for name in os.listdir("/proc"):
        if not name.isdigit():
            continue
        try:
            with open("/proc/%s/stat" % name, "rb") as f:
                fields = f.read().rsplit(b")", 1)[1].split()
            if int(fields[3]) == sid and fields[0] != b"Z":
                out.append(int(name))
        except (OSError, ValueError, IndexError):
            pass
    return out


def family(roots):
    """Those processes, every descendant of theirs, and every process of a
    session one of them leads: {pid: start time}. The real CLI gives each
    tool's shell a session of its own, so a session alone is not all of
    it. A process that made itself a daemon (a shell restarted from the
    code tab) has another parent by then, and is not in it."""
    procs = {}
    for name in os.listdir("/proc"):
        if not name.isdigit():
            continue
        try:
            with open("/proc/%s/stat" % name, "rb") as f:
                fields = f.read().rsplit(b")", 1)[1].split()
            if fields[0] != b"Z":
                procs[int(name)] = (int(fields[1]), int(fields[3]), int(fields[19]))
        except (OSError, ValueError, IndexError):
            pass
    found = set(pid for pid in roots if pid in procs)
    grew = True
    while grew:
        grew = False
        for pid, (parent, sid, _start) in procs.items():
            if pid not in found and (parent in found or (sid in found and sid in procs and procs[sid][1] == sid)):
                found.add(pid)
                grew = True
    return {pid: procs[pid][2] for pid in found}


def signal_all(procs, sig):
    """To each of {pid: start time} that is still that process."""
    for pid, start in procs.items():
        if start_time(pid) == start:
            try:
                os.kill(pid, sig)
            except OSError:
                pass


def still(procs):
    return {pid: start for pid, start in procs.items() if start_time(pid) == start}


def end_family(procs):
    """Asked to go, given GRACE, then made to: what is left of them, and
    what they have started since."""
    signal_all(procs, signal.SIGTERM)
    end = time.monotonic() + GRACE
    while time.monotonic() < end and still(procs):
        time.sleep(0.05)
    signal_all(family(list(still(procs))), signal.SIGKILL)


def read_meta(path):
    try:
        with open(path) as f:
            m = json.load(f)
        return m if isinstance(m, dict) else None
    except (OSError, ValueError):
        return None


def write_file(path, data):
    tmp = "%s.%d.tmp" % (path, os.getpid())
    try:
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "wb") as f:
            f.write(data if isinstance(data, bytes) else data.encode())
        os.replace(tmp, path)
    except OSError:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def remove(d, key, jid):
    for ext in (".sock", ".json", ".log", ".in", ".stop"):
        try:
            os.unlink(stem(d, key, jid) + ext)
        except OSError:
            pass


def jobs(d):
    """The jobs in the directory: [{key, id, state, exit, pid, claude, unit,
    since}], the oldest first. state: running (the host is up), finished
    (claude left, the journal is there to read) or dead (the host went
    without a word)."""
    out = []
    try:
        names = sorted(os.listdir(d))
    except OSError:
        return out
    for name in names:
        if not name.endswith(".json"):
            continue
        m = read_meta(os.path.join(d, name))
        if not m or not KEY.fullmatch(str(m.get("key", ""))) or not ID.fullmatch(str(m.get("id", ""))):
            continue
        if m.get("exit") is not None:
            state = "finished"
        elif alive(m.get("pid"), m.get("start")):
            state = "running"
        else:
            state = "dead"
        out.append({"key": m["key"], "id": m["id"], "state": state, "exit": m.get("exit"), "pid": m.get("pid"),
                    "claude": m.get("claude"), "claudeStart": m.get("claudeStart"), "unit": m.get("unit", ""),
                    "since": m.get("since", 0)})
    out.sort(key=lambda j: j["since"])
    return out


def index(d):
    """Write the list of jobs where the shell can read it at once. One
    writer at a time (a lock on the directory), so that the list written
    last is also the one looked up last."""
    try:
        lock = os.open(d, os.O_RDONLY)
    except OSError:
        return jobs(d)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX)
        found = jobs(d)
        write_file(os.path.join(d, "jobs"), json.dumps(found) + "\n")
        # (a `stop` left for a job that never came)
        for name in os.listdir(d):
            if name.endswith(".stop") and time.time() - os.stat(os.path.join(d, name)).st_mtime > MARK:
                os.unlink(os.path.join(d, name))
    except OSError:
        found = jobs(d)
    finally:
        os.close(lock)
    return found


def take_mark(d, key, jid):
    """The word a `stop` left for this job ("forget" or ""), taken away;
    None when there is none."""
    path = stem(d, key, jid) + ".stop"
    try:
        with open(path) as f:
            word = f.read().strip()
        os.unlink(path)
        return word
    except OSError:
        return None


def socket_at(d, key, jid, do):
    """do(the socket's path), by a short name: a Unix socket's path may be
    107 bytes long, and a runtime directory can be deeper than that."""
    fd = os.open(d, os.O_RDONLY | os.O_DIRECTORY)
    try:
        return do("/proc/self/fd/%d/%s-%s.sock" % (fd, key, jid))
    finally:
        os.close(fd)


def connect(d, key, jid):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        socket_at(d, key, jid, s.connect)
        return s
    except OSError:
        s.close()
        return None


def over(d, job):
    """That job has ended, or is not there any more."""
    m = read_meta(stem(d, job["key"], job["id"]) + ".json")
    return m is None or m.get("exit") is not None or not alive(m.get("pid"), m.get("start"))


def end_job(d, job):
    """Ask a job's host to stop it. A host that is gone can't: what is left
    of its claude is stopped from here. True when there was something to
    stop."""
    s = connect(d, job["key"], job["id"]) if job["state"] == "running" else None
    if s is not None:
        try:
            s.sendall(b"S\n")
            # (until the host has read it and let go of us)
            s.shutdown(socket.SHUT_WR)
            s.settimeout(3.0)
            while s.recv(4096):
                pass
            return True
        except OSError:
            pass
        finally:
            s.close()
    pid = job.get("claude")
    if job["state"] == "finished" or not pid:
        return False
    if alive(pid, job.get("claudeStart")):
        left = family([pid])
    elif start_time(pid) is None:
        # claude is gone: while one of its session is left, the number is
        # nobody else's
        left = {p: start_time(p) for p in session_pids(pid)}
    else:
        left = {}
    if not left:
        return False
    end_family(left)
    return True


def sweep(d, key, jid):
    """Before a new job: one job a conversation, so another of this key is
    stopped, and its files go if it is over; so do those of any job over
    for longer than STALE."""
    for job in jobs(d):
        mine = job["key"] == key and job["id"] != jid
        if job["state"] == "running":
            if mine:
                # (until it is gone: two claudes of one conversation would
                # both write its session)
                end_job(d, job)
                end = time.monotonic() + GRACE + 3.0
                while time.monotonic() < end and not over(d, job):
                    time.sleep(0.05)
            continue
        try:
            old = time.time() - os.stat(stem(d, job["key"], job["id"]) + ".log").st_mtime > STALE
        except OSError:
            old = True
        if mine or old:
            if job["state"] == "dead":
                end_job(d, job)
            remove(d, job["key"], job["id"])
    # (and what a host left that went before it had put its job on record)
    try:
        for name in os.listdir(d):
            path = os.path.join(d, name)
            if name.endswith((".log", ".sock", ".in")) and not os.path.exists(os.path.splitext(path)[0] + ".json") \
                    and time.time() - os.lstat(path).st_mtime > STALE:
                os.unlink(path)
    except OSError:
        pass


# ---- the host -----------------------------------------------------------


class Lines:
    """Bytes in, whole lines out. A line can be megabytes long and come in
    many pieces: what was searched for its end is not searched again."""

    def __init__(self):
        self.buf = bytearray()
        self.seen = 0

    def feed(self, data):
        self.buf += data
        out = []
        start = 0
        while True:
            end = self.buf.find(b"\n", max(start, self.seen))
            if end < 0:
                break
            out.append(bytes(self.buf[start:end]))
            start = end + 1
            self.seen = start
        if start:
            del self.buf[:start]
        self.seen = len(self.buf)
        return out

    def rest(self):
        """What came after the last newline (a stream that ended mid-line)."""
        data = bytes(self.buf)
        self.buf = bytearray()
        self.seen = 0
        return data


class JournalError(Exception):
    pass


def with_parent():
    """For claude as it starts: asked to go (SIGTERM) should the host die
    without having stopped it. None where that cannot be had."""
    try:
        import ctypes
        prctl = ctypes.CDLL(None, use_errno=True).prctl
    except Exception:
        return None
    # (PR_SET_PDEATHSIG)
    return lambda: prctl(1, int(signal.SIGTERM), 0, 0, 0) and None


class Host:
    def __init__(self, d, key, jid, unit, argv, journal, listener, cwd, note):
        self.d = d
        self.key = key
        self.jid = jid
        self.unit = unit
        self.argv = argv
        self.stem = stem(d, key, jid)
        self.sel = selectors.DefaultSelector()
        self.clients = {}
        self.journal = journal
        self.listener = listener
        # where claude is started: the directory of whoever ran `run`
        self.cwd = cwd
        self.note = note
        # what a stop asked to go: {pid: start time}
        self.family = {}
        # stopped by a `stop --forget` that could not wait for the job
        self.forget = False
        self.gave_up = False
        self.proc = None
        self.out = {}
        # what is yet to be written to claude's stdin, and whether to shut
        # it once that is written
        self.inbuf = bytearray()
        self.shut = False
        self.stdin = -1
        self.stopping = False
        self.kill_at = 0.0
        self.exited_at = 0.0
        self.since = now_ms()

    # The journal: all of a record. One that cannot be written (a full
    # disk) is tried again for JOURNAL seconds, with claude waiting on its
    # pipe; after that the job is given up (a journal that cannot be
    # written is a job nobody can read).
    def record(self, kind, text=b""):
        data = b"%s %d %s\n" % (kind, now_ms(), text)
        view = memoryview(data)
        end = 0.0
        while view:
            try:
                view = view[os.write(self.journal, view):]
                end = 0.0
            except OSError as e:
                end = end or time.monotonic() + (0 if self.gave_up else JOURNAL)
                if time.monotonic() >= end:
                    raise JournalError("the journal could not be written: %s" % e.strerror)
                time.sleep(0.5)

    def nudge(self):
        # one byte, and never a wait: a client that reads nothing has its
        # buffer full of nudges already
        # (nor is one that has gone dropped here: what it wrote before it
        # went is still to be read)
        for sock in list(self.clients):
            try:
                sock.send(b"\n")
            except OSError:
                pass

    def drop(self, sock):
        self.clients.pop(sock, None)
        try:
            self.sel.unregister(sock)
        except (KeyError, ValueError):
            pass
        sock.close()

    def meta(self, code=None, error=""):
        m = {"proto": PROTO, "key": self.key, "id": self.jid, "pid": os.getpid(), "start": start_time(os.getpid()),
             "claude": self.proc.pid if self.proc else 0, "claudeStart": start_time(self.proc.pid) if self.proc and code is None else None,
             "unit": self.unit, "since": self.since, "exit": code}
        if error:
            m["error"] = error
        write_file(self.stem + ".json", json.dumps(m) + "\n")

    def run(self):
        listener = self.listener
        listener.setblocking(False)

        # signals only wake the loop, which then looks at what happened
        wake_r, wake_w = os.pipe()
        os.set_blocking(wake_r, False)
        os.set_blocking(wake_w, False)
        signal.set_wakeup_fd(wake_w, warn_on_full_buffer=False)
        asked = []
        for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            signal.signal(sig, lambda n, _f: asked.append(n))
        signal.signal(signal.SIGCHLD, lambda _n, _f: None)

        if self.note:
            self.record(b"N", self.note.encode())
        try:
            # a session of its own: stopping the job reaches claude and
            # what it started, and nothing of the host's
            self.proc = subprocess.Popen(self.argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                         start_new_session=True, pass_fds=(), cwd=self.cwd, preexec_fn=with_parent())
        except OSError as e:
            self.record(b"E", str(e).encode())
            self.record(b"X", b"126")
            self.proc = None
            self.meta(126)
            try:
                os.unlink(self.stem + ".sock")
            except OSError:
                pass
            index(self.d)
            return 0
        self.stdin = self.proc.stdin.fileno()
        os.set_blocking(self.stdin, False)
        for kind, pipe in ((b"O", self.proc.stdout), (b"E", self.proc.stderr)):
            os.set_blocking(pipe.fileno(), False)
            self.out[pipe.fileno()] = (kind, Lines())
            self.sel.register(pipe.fileno(), selectors.EVENT_READ, "out")
        self.sel.register(listener, selectors.EVENT_READ, "listen")
        self.sel.register(wake_r, selectors.EVENT_READ, "wake")
        # what `run` was given to start claude on
        try:
            with open(self.stem + ".in", "rb") as f:
                first = f.read()
            os.unlink(self.stem + ".in")
            for line in first.split(b"\n"):
                if line:
                    self.to_claude(line)
        except OSError:
            pass
        self.meta()
        # on the list from here on, for `ipc call assistant jobs`
        index(self.d)
        # (a stop that came while the job was not on record yet; one that
        # comes from here on finds it)
        word = take_mark(self.d, self.key, self.jid)
        if word is not None:
            self.forget = word == "forget"
            self.stop(b"stop asked before the job was on record")

        code = None
        while code is None:
            if asked:
                del asked[:]
                self.stop(b"the host was told to stop")
            timeout = None
            if self.kill_at:
                timeout = max(0.0, self.kill_at - time.monotonic())
            if self.exited_at:
                timeout = 0.1
            for sel_key, events in self.sel.select(timeout):
                what = sel_key.data
                if what == "out":
                    self.read_claude(sel_key.fd)
                elif what == "in":
                    self.write_claude()
                elif what == "listen":
                    self.accept(listener)
                elif what == "wake":
                    try:
                        os.read(wake_r, 4096)
                    except OSError:
                        pass
                else:
                    self.read_client(sel_key.fileobj)
            if self.kill_at and time.monotonic() >= self.kill_at:
                # it had its time
                self.kill_at = 0.0
                self.kill()
            if self.proc.poll() is not None:
                if not self.exited_at:
                    self.exited_at = time.monotonic()
                # gone, and its pipes read out. Something it started may
                # hold them open for good: not waited for
                if not self.out or time.monotonic() - self.exited_at > 0.5:
                    code = self.proc.returncode

        for fd in list(self.out):
            self.read_claude(fd, last=True)
        if self.stopping:
            # stopped: nothing it started is left behind
            end = self.kill_at or time.monotonic()
            while time.monotonic() < end and (still(self.family) or self.orphans()):
                time.sleep(0.05)
            self.kill()
        self.record(b"X", str(code).encode())
        self.meta(code)
        # the socket goes first: a relay that sees it shut reads the
        # journal to its end, and finds the X
        try:
            os.unlink(self.stem + ".sock")
        except OSError:
            pass
        listener.close()
        for sock in list(self.clients):
            self.drop(sock)
        if self.forget:
            remove(self.d, self.key, self.jid)
        index(self.d)
        return 0

    def read_claude(self, fd, last=False):
        kind, lines = self.out[fd]
        try:
            data = os.read(fd, 1 << 18)
        except BlockingIOError:
            data = None
        except OSError:
            data = b""
        found = lines.feed(data) if data else []
        if data == b"" or last:
            rest = lines.rest()
            if rest:
                found.append(rest)
            del self.out[fd]
            self.sel.unregister(fd)
        if found:
            for line in found:
                self.record(kind, line)
            self.nudge()

    def write_claude(self):
        try:
            if self.inbuf:
                n = os.write(self.stdin, memoryview(self.inbuf)[:1 << 16])
                del self.inbuf[:n]
        except BlockingIOError:
            return
        except OSError:
            # claude shut its stdin, or is gone
            self.inbuf = bytearray()
            self.shut = True
        if not self.inbuf:
            self.sel.unregister(self.stdin)
            if self.shut:
                self.close_stdin()

    def close_stdin(self):
        if self.stdin >= 0:
            self.stdin = -1
            try:
                self.proc.stdin.close()
            except OSError:
                pass

    def to_claude(self, line):
        if self.stdin < 0 or self.shut:
            self.record(b"N", b"claude's stdin is shut: a line was dropped")
            return
        self.record(b"I", line)
        if not self.inbuf:
            self.sel.register(self.stdin, selectors.EVENT_WRITE, "in")
        self.inbuf += line + b"\n"

    def shut_stdin(self):
        if self.stdin < 0 or self.shut:
            return
        self.record(b"C")
        self.shut = True
        if not self.inbuf:
            self.close_stdin()

    def stop(self, why):
        if self.stopping:
            return
        self.stopping = True
        self.record(b"N", why)
        self.nudge()
        # asked first, claude and all it started, then made to. Who they
        # are is looked up now: once claude is gone its children are
        # nobody's
        self.family = family([self.proc.pid])
        signal_all(self.family, signal.SIGTERM)
        self.kill_at = time.monotonic() + GRACE

    def orphans(self):
        """What is left of claude's session once claude is gone. (While one
        of them is left its number is nobody else's, and a process of that
        number would be another's, come since the last one went.)"""
        return session_pids(self.proc.pid) if start_time(self.proc.pid) is None else []

    def kill(self):
        # those asked to go that are still there, what they started since,
        # and what is left of claude's session
        signal_all(family(list(still(self.family))), signal.SIGKILL)
        for pid in self.orphans():
            try:
                os.kill(pid, signal.SIGKILL)
            except OSError:
                pass

    def give_up(self, why):
        """The job cannot go on (the journal cannot be written, or the host
        itself failed): claude is stopped as by a stop, and why is said
        where it still can be, to the relays there are and in the job's
        own file."""
        self.gave_up = True
        # (the relays that have come and were not let in yet, too)
        try:
            self.listener.setblocking(False)
            while True:
                self.clients[self.listener.accept()[0]] = Lines()
        except OSError:
            pass
        for sock in list(self.clients):
            try:
                sock.send(b"E " + why.encode() + b"\n")
            except OSError:
                pass
        code = None
        if self.proc is not None:
            end_family(family([self.proc.pid]))
            for pid in self.orphans():
                try:
                    os.kill(pid, signal.SIGKILL)
                except OSError:
                    pass
            try:
                code = self.proc.wait(3)
            except subprocess.TimeoutExpired:
                pass
        try:
            self.meta(code if code is not None else -int(signal.SIGKILL), why)
        except OSError:
            pass

    def accept(self, listener):
        try:
            sock, _ = listener.accept()
        except OSError:
            return
        sock.setblocking(False)
        self.clients[sock] = Lines()
        self.sel.register(sock, selectors.EVENT_READ, "client")
        try:
            sock.send(b"criticality-assistant-host %d\n" % PROTO)
        except OSError:
            pass

    def read_client(self, sock):
        try:
            data = sock.recv(1 << 18)
        except BlockingIOError:
            return
        except OSError:
            data = b""
        if not data:
            # a client gone asks for nothing
            self.drop(sock)
            return
        said = False
        for line in self.clients[sock].feed(data):
            if line.startswith(b"I "):
                self.to_claude(line[2:])
            elif line == b"C":
                self.shut_stdin()
            elif line == b"S":
                self.stop(b"stop asked")
            else:
                # (a kind this host does not know: skipped)
                continue
            said = True
        if said:
            self.nudge()


def host(args):
    """Become the host. First, still in front of whoever started this, the
    job is made (its journal, its socket), so that what stands in the way
    is told to them at once, on stderr and by the exit status. Then apart
    from them (a session of its own, no terminal, nothing held open), and
    the job is run."""
    d = job_dir(make=True)
    if d is None:
        sys.stderr.write("no directory for the jobs ($XDG_RUNTIME_DIR)\n")
        return NO_HOST
    name = stem(d, args.key, args.id)
    if take_mark(d, args.key, args.id) is not None:
        sys.stderr.write("stopped before it began\n")
        return STOPPED
    try:
        # (the journal is this job's alone: a second host for it leaves)
        journal = os.open(name + ".log", os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_APPEND, 0o600)
    except FileExistsError:
        sys.stderr.write("the job is there already\n")
        return EXISTS
    except OSError as e:
        sys.stderr.write("no journal: %s\n" % e)
        return 1
    listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    # (the socket is the user's alone; the umask is put back at once, for
    # claude is to have the one the shell has)
    old = os.umask(0o077)
    try:
        socket_at(d, args.key, args.id, listener.bind)
        listener.listen(8)
    except OSError as e:
        sys.stderr.write("no socket: %s\n" % e)
        # (the journal made a moment ago; the rest is the relay's to clear)
        os.close(journal)
        os.unlink(name + ".log")
        return 1
    finally:
        os.umask(old)
    try:
        cwd = os.getcwd()
    except OSError:
        cwd = "/"
    if os.fork():
        os._exit(0)
    os.setsid()
    if os.fork():
        os._exit(0)
    null = os.open(os.devnull, os.O_RDWR)
    for fd in (0, 1, 2):
        os.dup2(null, fd)
    for fd in range(3, 1024):
        if fd not in (journal, listener.fileno()):
            try:
                os.close(fd)
            except OSError:
                pass
    os.chdir("/")
    # (the relay that started this had the shell as its parent, and may
    # have been told to die with it: not the host)
    h = Host(d, args.key, args.id, args.unit, args.command, journal, listener, cwd, args.note)
    try:
        h.run()
    except BaseException as e:
        why = str(e) if isinstance(e, JournalError) else "the host failed: " + traceback.format_exc().strip().replace("\n", " | ")
        try:
            h.give_up(why)
        except Exception:
            pass
        try:
            # (not to be had if it is the journal that failed)
            if not isinstance(e, JournalError):
                h.record(b"N", why.encode())
        except Exception:
            pass
        try:
            os.unlink(h.stem + ".sock")
        except OSError:
            pass
        index(d)
    os._exit(0)


# ---- the relay ----------------------------------------------------------


class NoHost(Exception):
    """No host for a new job. `keep`: the job's files are another's (a
    host that was there already), not to be cleared."""

    def __init__(self, why, keep=False):
        Exception.__init__(self, why)
        self.keep = keep


def start_host(d, key, jid, command):
    """Start a host for a new job and wait until it listens. In a systemd
    scope of its own where the user manager is there: a restart of the
    unit the shell is in stops everything in that unit, and a scope keeps
    the shell's environment and directory as they are. Where there is no
    user manager, or it refuses, the host's own double fork is all."""
    unit = "criticality-assistant-%s-%s" % (key, jid)
    me = [sys.executable, os.path.abspath(__file__), "host", "--key", key, "--id", jid]
    tries = []
    run = os.environ.get("XDG_RUNTIME_DIR", "")
    said = ""
    if run and os.path.exists(os.path.join(run, "systemd", "private")):
        if shutil.which("systemd-run"):
            scope = ["systemd-run", "--user", "--scope", "--collect", "--quiet", "--unit", unit,
                     "--description", "criticality-shell assistant: claude (%s)" % key]
            # The command as it is: systemd-run would put its own values in
            # for $VAR and ${VAR} in it. And one process of the job killed
            # for want of memory is not the whole job stopped. (Then
            # without the two, for a systemd-run that does not know them.)
            for more in (["--expand-environment=no", "--property", "OOMPolicy=continue"], []):
                tries.append((scope + more + ["--"] + me + ["--unit", unit + ".scope"], ""))
        else:
            said = "systemd-run is not to be found"
    # (said in the journal when the double fork is taken with a user
    # manager there: the job then goes with whatever stops the shell's unit)
    tries.append((me, "no unit of its own"))
    for argv, note in tries:
        if note and said:
            argv = argv + ["--note", "%s (%s)" % (note, said.splitlines()[-1][:200])]
        try:
            r = subprocess.run(argv + ["--"] + command, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, timeout=START)
        except (OSError, subprocess.TimeoutExpired) as e:
            said = str(e)
            continue
        if r.returncode == STOPPED:
            raise NoHost("stopped before it began")
        if r.returncode == EXISTS:
            # another host has this job (started twice): its relay, then
            end = time.monotonic() + 2.0
            while time.monotonic() < end:
                s = connect(d, key, jid)
                if s is not None:
                    return s
                time.sleep(0.02)
            raise NoHost("the job is there already, and its host does not answer", keep=True)
        if r.returncode != 0:
            said = r.stderr.decode(errors="replace").strip() or "exit status %d" % r.returncode
            continue
        # (it listened before it let go of us)
        end = time.monotonic() + START
        while time.monotonic() < end:
            s = connect(d, key, jid)
            if s is not None:
                return s
            # (claude gone before the socket was looked for: the journal says)
            m = read_meta(stem(d, key, jid) + ".json")
            if m and m.get("exit") is not None:
                return None
            time.sleep(0.02)
        said = "the host did not come up"
        break
    raise NoHost(said)


def emit(out, data):
    out.write(data)
    out.flush()


def pump(sock):
    """The shell's lines, to the host. The end of our stdin asks for
    nothing."""
    try:
        for line in sys.stdin.buffer:
            # (a last line with no end is one the shell died in the middle
            # of writing, a long one: claude would leave over half a line)
            if line.endswith(b"\n") and (line.startswith(b"I ") or line == b"C\n"):
                sock.sendall(line)
    except (OSError, ValueError):
        pass


# A piece of a block as it is written, as the CLI prints one: known by how
# the line begins, so that a line that is none of these (or begins another
# way, from a CLI to come) is passed on as it is, and never parsed here.
DELTA = re.compile(rb'O \d+ \{\s*"type":\s*"stream_event",\s*"event":\s*\{\s*"type":\s*"content_block_delta",\s*'
                   rb'(?:"index":\s*\d+,\s*)?"delta":\s*\{\s*"type":\s*"([a-z_]+)"')
# those the shell makes nothing of: a tool's input as it is written (the
# whole of it comes in the finished message), and thinking
UNUSED = (b"input_json_delta", b"thinking_delta", b"signature_delta")


def lean(records, join):
    """Those journal records without the deltas nobody reads; with `join`
    (the past, that nobody watches being written) the pieces of one text
    that follow each other are one, at the time of the first. The texts
    themselves stay, though each comes again whole in the finished message:
    the shell tells by them two texts that say the same."""
    out = []
    # the pieces being joined: the first one's record, the block it is of,
    # what it says parsed, and the words so far
    first, block, said, words = b"", None, None, []

    def flush():
        if len(words) == 1:
            out.append(first)
        elif words:
            said["event"]["delta"]["text"] = "".join(words)
            out.append(b" ".join(first.split(b" ", 2)[:2]) + b" " + json.dumps(said).encode())
        del words[:]

    for record in records:
        m = DELTA.match(record)
        kind = m.group(1) if m else b""
        if kind in UNUSED:
            continue
        if join and kind == b"text_delta":
            try:
                o = json.loads(record.split(b" ", 2)[2])
                text = o["event"]["delta"]["text"]
                of = (o["event"].get("index"), o.get("parent_tool_use_id"))
            except (ValueError, KeyError, TypeError, AttributeError):
                text = None
            if isinstance(text, str):
                if words and of != block:
                    flush()
                if not words:
                    first, block, said = record, of, o
                words.append(text)
                continue
        flush()
        out.append(record)
    flush()
    return out


def follow(d, key, jid, start, sock, thin=False):
    """Print the journal from record `start` on (`thin`: as `lean` leaves
    it), and follow it until claude is gone. Returns the exit status."""
    try:
        journal = open(stem(d, key, jid) + ".log", "rb", buffering=0)
    except OSError:
        return NO_JOB
    out = sys.stdout.buffer
    emit(out, b"H %d hello %s\n" % (now_ms(), json.dumps({"proto": PROTO, "key": key, "id": jid, "from": start}).encode()))
    if sock is not None:
        threading.Thread(target=pump, args=(sock,), daemon=True).start()
    lines = Lines()
    said = Lines()
    why = b""
    skip = start
    caught = False
    gone = sock is None
    while True:
        data = journal.read(1 << 20)
        if data:
            found = lines.feed(data)
            code = None
            for i, line in enumerate(found):
                if line.startswith(b"X "):
                    try:
                        code = int(line.split(b" ", 2)[2])
                    except (ValueError, IndexError):
                        code = 1
                    found = found[:i + 1]
                    break
            if skip:
                n = min(skip, len(found))
                skip -= n
                found = found[n:]
            if thin:
                found = lean(found, not caught)
            if found:
                emit(out, b"\n".join(found) + b"\n")
            if code is not None:
                return code if code >= 0 else 128 - code
            continue
        if not caught:
            caught = True
            emit(out, b"H %d caught-up\n" % now_ms())
        if gone:
            # the host is not there, and the journal has no more to say;
            # why, if it could still tell (to us, or in the job's file)
            if not why:
                why = str((read_meta(stem(d, key, jid) + ".json") or {}).get("error", "")).encode()
            emit(out, b"H %d gone%s\n" % (now_ms(), b" " + why.replace(b"\n", b" ") if why else b""))
            return 1
        # a nudge from the host, or a look at the journal every second anyway
        try:
            if select.select([sock], [], [], 1.0)[0]:
                while True:
                    data = sock.recv(4096, socket.MSG_DONTWAIT)
                    if data == b"":
                        gone = True
                        break
                    for line in said.feed(data):
                        if line.startswith(b"E "):
                            why = line[2:]
        except (BlockingIOError, InterruptedError):
            pass
        except OSError:
            gone = True
        if gone:
            # what it wrote last, the X among it, is read before giving up
            time.sleep(0.05)


def relay(args):
    d = job_dir(make=args.cmd == "run")
    if d is None:
        sys.stderr.write("assistant-host: no directory for the jobs ($XDG_RUNTIME_DIR)\n")
        return NO_HOST if args.cmd == "run" else NO_JOB
    # (a dying shell's SIGTERM, or its pipe shut: leave, and ask for nothing)
    signal.signal(signal.SIGTERM, lambda _n, _f: os._exit(143))
    if args.cmd == "run":
        try:
            first = []
            while len(first) < args.first:
                line = sys.stdin.buffer.readline()
                if not line.endswith(b"\n"):
                    # (the shell went before it had said what to start on,
                    # or in the middle of saying it)
                    return NO_HOST
                if line.startswith(b"I "):
                    first.append(line[2:].rstrip(b"\n") + b"\n")
            sweep(d, args.key, args.id)
            if os.path.exists(stem(d, args.key, args.id) + ".log"):
                # (started twice: the job is there, and this is its relay)
                sock = connect(d, args.key, args.id)
                if sock is None and read_meta(stem(d, args.key, args.id) + ".json") is None:
                    raise NoHost("the job is there already, and its host does not answer", keep=True)
            else:
                if first:
                    write_file(stem(d, args.key, args.id) + ".in", b"".join(first))
                sock = start_host(d, args.key, args.id, args.command)
        except Exception as e:
            sys.stderr.write("assistant-host: no host: %s\n" % e)
            if not getattr(e, "keep", False):
                remove(d, args.key, args.id)
            return NO_HOST
    else:
        # (its host may be a moment from having the job on record, where the
        # relay that started it went in the middle of that: the first lines
        # or the journal are there then)
        end = time.monotonic() + 2.0
        begun = lambda: any(os.path.exists(stem(d, args.key, args.id) + ext) for ext in (".in", ".log"))
        m = read_meta(stem(d, args.key, args.id) + ".json")
        while m is None and time.monotonic() < end and begun():
            time.sleep(0.05)
            m = read_meta(stem(d, args.key, args.id) + ".json")
        if m is None and begun():
            # (a host that comes after all, on a busy machine, is not to
            # begin what the shell is told is not there; as `stop` leaves it)
            try:
                write_file(stem(d, args.key, args.id) + ".stop", "forget\n")
            except OSError:
                pass
            m = read_meta(stem(d, args.key, args.id) + ".json")
            if m is not None:
                take_mark(d, args.key, args.id)
        if m is None:
            return NO_JOB
        if int(m.get("proto", 0)) > PROTO:
            sys.stderr.write("assistant-host: the job is a newer shell's (protocol %s)\n" % m.get("proto"))
            return NO_JOB
        sock = None
        end = time.monotonic() + 2.0
        # (up, but not listening this instant: tried again)
        while sock is None and m.get("exit") is None and alive(m.get("pid"), m.get("start")) and time.monotonic() < end:
            sock = connect(d, args.key, args.id)
            if sock is None:
                time.sleep(0.05)
                m = read_meta(stem(d, args.key, args.id) + ".json") or m
    try:
        return follow(d, args.key, args.id, max(0, args.start), sock, args.lean)
    except (BrokenPipeError, KeyboardInterrupt):
        # nobody reads us any more
        try:
            os.dup2(os.open(os.devnull, os.O_WRONLY), 1)
        except OSError:
            pass
        return 141


# ---- stop, forget, list -------------------------------------------------


def stop(args):
    # One job, by name: it may not be on record yet (its host is a moment
    # from there, and the directory may be yet to be made). Word is left
    # for it first, then it is looked for: the host looks for the word
    # once it is on record, so one of the two finds the other.
    named = bool(args.key and args.id and not args.all)
    d = job_dir(make=named)
    if d is None:
        return 0
    def match(job):
        return args.all or (args.key and job["key"] == args.key and (not args.id or job["id"] == args.id))

    mark = stem(d, args.key, args.id) + ".stop"
    if named:
        try:
            write_file(mark, "forget\n" if args.forget else "\n")
        except OSError:
            named = False
    found = [job for job in jobs(d) if match(job)]
    # (on record: stopped from here. If not, the word stays for its host,
    # and is cleared a minute on should none ever come)
    if named and found:
        take_mark(d, args.key, args.id)
    hit = [job for job in found if end_job(d, job)]
    # until they are gone (the host waits GRACE for claude, then kills)
    end = time.monotonic() + GRACE + 3.0
    while time.monotonic() < end and not all(over(d, j) for j in hit):
        time.sleep(0.05)
    for job in hit:
        print("stopped %s-%s" % (job["key"], job["id"]))
    if args.forget:
        for job in jobs(d):
            if match(job) and job["state"] != "running":
                remove(d, job["key"], job["id"])
        # (the first lines a relay left for a host it never started: it
        # was ended between the two, and no host will come for them)
        if named and not found:
            try:
                os.unlink(stem(d, args.key, args.id) + ".in")
            except OSError:
                pass
    index(d)
    return 0


def forget(args):
    d = job_dir()
    if d is None:
        return 0
    # (asked for as the relay saw the X: the host may be a moment from
    # having written the exit status down)
    end = time.monotonic() + 3.0
    while True:
        job = [j for j in jobs(d) if j["key"] == args.key and j["id"] == args.id]
        if not job or job[0]["state"] != "running" or time.monotonic() > end:
            break
        time.sleep(0.05)
    if job and job[0]["state"] != "running":
        if job[0]["state"] == "dead":
            end_job(d, job[0])
        remove(d, args.key, args.id)
    elif not job:
        # (a journal whose host went before it had put the job on record)
        s = connect(d, args.key, args.id)
        if s is None:
            remove(d, args.key, args.id)
        else:
            s.close()
    index(d)
    return 0


def main():
    p = argparse.ArgumentParser(description="The assistant panel's claude, kept running apart from the shell.")
    sub = p.add_subparsers(dest="cmd", required=True)
    for name in ("run", "attach", "host", "stop", "forget", "list"):
        s = sub.add_parser(name)
        if name in ("run", "attach", "host", "forget"):
            s.add_argument("--key", required=True)
            s.add_argument("--id", required=True)
        if name in ("run", "attach"):
            s.add_argument("--from", dest="start", type=int, default=0)
            s.add_argument("--lean", action="store_true")
        if name == "run":
            s.add_argument("--first", type=int, default=0)
        if name == "host":
            s.add_argument("--unit", default="")
            s.add_argument("--note", default="")
        if name in ("run", "host"):
            s.add_argument("command", nargs="+")
        if name == "stop":
            s.add_argument("--key", default="")
            s.add_argument("--id", default="")
            s.add_argument("--all", action="store_true")
            s.add_argument("--forget", action="store_true")
    args = p.parse_args()
    if getattr(args, "key", "") and not KEY.fullmatch(args.key):
        p.error("--key: lower-case letters")
    if getattr(args, "id", "") and not ID.fullmatch(args.id):
        p.error("--id: lower-case letters and digits")
    if args.cmd in ("run", "attach"):
        code = relay(args)
        # (not the interpreter's own way out: it would wait for the thread
        # that reads our stdin)
        try:
            sys.stdout.flush()
        except OSError:
            pass
        os._exit(code)
    if args.cmd == "host":
        return host(args)
    if args.cmd == "stop":
        return stop(args)
    if args.cmd == "forget":
        return forget(args)
    d = job_dir()
    print(json.dumps(index(d) if d else []))
    return 0


if __name__ == "__main__":
    sys.exit(main())
