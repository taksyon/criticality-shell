# tools/rig/checks/check_assistant_host.py
"""The assistant's jobs outliving the shell (services/assistant-host.py).

First the script alone, with the fake claude and no shell (static checks:
a scratch directory each, the fallback start, never systemd). Then the
shell in a rig: killed in the middle of a turn and started again, it finds
its job and puts the conversation back as if it had never gone.
"""

import contextlib
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time

import rig as rigmod
from check_diff import _stalls
from rig import REPO, on_rig, static

SCRIPT = os.path.join(REPO, "services", "assistant-host.py")
FAKE = os.path.join(REPO, "tools", "rig", "fake_claude.py")


# ---- the script alone ---------------------------------------------------


def wait_for(predicate, timeout=10, what="it"):
    end = time.monotonic() + timeout
    while True:
        value = predicate()
        if value:
            return value
        assert time.monotonic() < end, "timed out after %ss waiting for %s" % (timeout, what)
        time.sleep(0.05)


def message(text, uuid="u-1"):
    return json.dumps({"type": "user", "uuid": uuid, "message": {"role": "user", "content": [{"type": "text", "text": text}]}})


class Records(list):
    """What a relay printed: [(kind, ms, text)]."""

    def of(self, kind):
        return [r[2] for r in self if r[0] == kind]

    def said(self):
        """The words of the reply, from claude's finished text blocks."""
        out = []
        for line in self.of("O"):
            m = json.loads(line)
            if m.get("type") == "assistant":
                out += [b["text"] for b in m["message"]["content"] if b.get("type") == "text"]
        return out


def parse(data):
    out = Records()
    # (whole lines only: a journal may be read while one is being written)
    for line in data[:data.rfind(b"\n") + 1].decode().splitlines():
        kind, ms, text = (line.split(" ", 2) + [""])[:3]
        out.append((kind, int(ms), text))
    return out


class Bench:
    """A scratch place for jobs: the script, a copy of the fake claude, and
    an environment with no user manager in reach (a scratch
    XDG_RUNTIME_DIR), so a host is always started by the double fork.

    It is kept as a rig is (rig.py): a scratch dir named crit-rig-*, with
    its runtime dir in `run`, the runner in owner.json and a watchdog on a
    pipe. A runner killed outright then leaves no host and no claude: the
    watchdog stops them, or the next run does, or `rig.py reap`."""

    def __init__(self):
        self.dir = tempfile.mkdtemp(prefix="crit-rig-host-", dir=rigmod.tmp_base())
        with open(os.path.join(self.dir, "owner.json"), "w") as f:
            json.dump({"pid": os.getpid(), "start": rigmod.start_time(os.getpid())}, f)
        self.watchdog = subprocess.Popen(
            [sys.executable, "-I", os.path.join(rigmod.HERE, "rig.py"), "_watch", self.dir], stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True, cwd="/",
            env={"PATH": os.environ.get("PATH", ""), "PYTHONDONTWRITEBYTECODE": "1"})
        self.run_dir = os.path.join(self.dir, "run")
        self.jobs_dir = os.path.join(self.run_dir, "criticality", "assistant")
        os.makedirs(self.run_dir, mode=0o700)
        self.fake = os.path.join(self.dir, "fake_claude.py")
        shutil.copy2(FAKE, self.fake)
        # (a `claude` that only fails comes first on PATH: nothing here can
        # reach the real one by its name)
        os.makedirs(os.path.join(self.dir, "bin"))
        with open(os.path.join(self.dir, "bin", "claude"), "w") as f:
            f.write("#!/bin/sh\necho 'the bench has no claude by name' >&2\nexit 97\n")
        os.chmod(os.path.join(self.dir, "bin", "claude"), 0o755)
        self.env = {"PATH": os.path.join(self.dir, "bin") + os.pathsep + os.environ.get("PATH", ""), "HOME": self.dir,
                    "XDG_RUNTIME_DIR": self.run_dir, "PYTHONDONTWRITEBYTECODE": "1"}
        self.procs = []

    def script(self, *args, **kw):
        kw.setdefault("stdin", subprocess.PIPE)
        kw.setdefault("stdout", subprocess.PIPE)
        kw.setdefault("stderr", subprocess.PIPE)
        p = subprocess.Popen([sys.executable, "-I", SCRIPT] + list(args), env=self.env, cwd=self.dir, **kw)
        self.procs.append(p)
        return p

    def run(self, jid, text, key="chat", start=0, first=1, **kw):
        """A new job with that prompt, and the relay on it."""
        p = self.script("run", "--key", key, "--id", jid, "--from", str(start), "--first", str(first), "--", sys.executable, "-I", self.fake, **kw)
        try:
            p.stdin.write(("I " + message(text) + "\n").encode())
            p.stdin.flush()
        except OSError:
            # (a relay that has left already: the check looks at why)
            pass
        return p

    def files(self):
        """The files of jobs there are (not the list of them, nor word
        left by a `stop` for a job that never came)."""
        try:
            return sorted(n for n in os.listdir(self.jobs_dir) if n != "jobs" and not n.endswith((".tmp", ".stop")))
        except OSError:
            return []

    def asked(self):
        """The prompts the fake claude was started on."""
        try:
            with open(os.path.join(self.dir, "claude.log")) as f:
                return [json.loads(line)["text"] for line in f if line.strip()]
        except OSError:
            return []

    def attach(self, jid, key="chat", start=0, **kw):
        return self.script("attach", "--key", key, "--id", jid, "--from", str(start), **kw)

    def call(self, *args):
        p = self.script(*args, stdin=subprocess.DEVNULL)
        out, err = p.communicate(timeout=30)
        assert p.returncode == 0, (args, p.returncode, err)
        return out.decode()

    def jobs(self):
        return json.loads(self.call("list"))

    def meta(self, jid, key="chat"):
        with open(os.path.join(self.jobs_dir, "%s-%s.json" % (key, jid))) as f:
            return json.load(f)

    def journal(self, jid, key="chat"):
        try:
            with open(os.path.join(self.jobs_dir, "%s-%s.log" % (key, jid)), "rb") as f:
                return parse(f.read())
        except OSError:
            return Records()

    def left(self):
        """The processes still carrying this bench's environment."""
        return rigmod.pids_of(self.run_dir)

    def close(self):
        for p in self.procs:
            if p.poll() is None:
                p.kill()
            p.wait(10)
            for pipe in (p.stdin, p.stdout, p.stderr):
                # (a pipe with something unwritten to a relay that is gone
                # must not keep the rest of this from running)
                try:
                    if pipe:
                        pipe.close()
                except OSError:
                    pass
        # (only what carries this scratch XDG_RUNTIME_DIR)
        for sig in (signal.SIGTERM, signal.SIGKILL):
            for pid in self.left():
                try:
                    os.kill(pid, sig)
                except OSError:
                    pass
            end = time.monotonic() + 3
            while time.monotonic() < end and self.left():
                time.sleep(0.05)
        shutil.rmtree(self.dir, ignore_errors=True)
        # the watchdog last: until here it would still clear up after a kill
        try:
            self.watchdog.stdin.write(b"k")
            self.watchdog.stdin.close()
            self.watchdog.wait(10)
        except (OSError, ValueError, subprocess.TimeoutExpired):
            pass


@contextlib.contextmanager
def bench():
    b = Bench()
    try:
        yield b
        # a check that passed left nothing running
        wait_for(lambda: not b.left(), 8, "every process of the bench to be gone: %s" % b.left())
    finally:
        b.close()


def finish(p, timeout=30):
    """Shut the relay's own stdin and read it out: (records, exit status)."""
    out, _ = p.communicate(timeout=timeout)
    return parse(out), p.returncode


def shut(p):
    """Tell the relay to shut claude's stdin (the fake then leaves)."""
    p.stdin.write(b"C\n")
    p.stdin.flush()


@static
def check_host_streams_a_turn():
    """A job is started, its lines come out as records, and the relay
    leaves with claude's status once claude's stdin is shut by a `C`."""
    with bench() as b:
        p = b.run("a1", "hello")
        shut(p)
        records, code = finish(p)
        assert code == 0, (code, records)
        assert records[0][0] == "H" and records[0][2].startswith("hello "), records[0]
        assert json.loads(records[0][2][6:]) == {"proto": 1, "key": "chat", "id": "a1", "from": 0}
        assert records.said() and records.said()[0].startswith("Reply to **hello**"), records.said()
        assert json.loads(records.of("O")[-1])["type"] == "result"
        # what was written to claude is in the journal too, marked apart
        assert [json.loads(i)["uuid"] for i in records.of("I")] == ["u-1"], records.of("I")
        assert records.of("C") == [""] and records.of("X") == ["0"], records
        # the files: private, and left for whoever comes back for them
        assert os.stat(b.jobs_dir).st_mode & 0o777 == 0o700
        for name in os.listdir(b.jobs_dir):
            assert os.stat(os.path.join(b.jobs_dir, name)).st_mode & 0o077 == 0, name
        assert b.meta("a1")["exit"] == 0 and b.meta("a1")["unit"] == ""
        assert [(j["id"], j["state"]) for j in b.jobs()] == [("a1", "finished")]
        assert not os.path.exists(os.path.join(b.jobs_dir, "chat-a1.sock"))
        b.call("forget", "--key", "chat", "--id", "a1")
        assert b.jobs() == [] and os.listdir(b.jobs_dir) == ["jobs"], os.listdir(b.jobs_dir)


@static
def check_host_has_the_first_message_from_its_start():
    """With --first the message is the host's before the relay does
    anything else: the relay killed the moment the job is there, claude
    still has its prompt. A relay whose stdin ends before the message
    starts no job."""
    with bench() as b:
        p = b.run("f1", "steps 2 go")
        wait_for(lambda: os.path.exists(os.path.join(b.jobs_dir, "chat-f1.json")), 10, "the job")
        p.kill()
        assert [json.loads(i)["uuid"] for i in b.journal("f1").of("I")] == ["u-1"], b.journal("f1")
        assert not os.path.exists(os.path.join(b.jobs_dir, "chat-f1.in"))
        wait_for(lambda: b.journal("f1").said()[-1:] == ["All steps done: steps 2 go"], 10, "the reply")
        b.call("stop", "--all", "--forget")
        none = b.script("run", "--key", "chat", "--id", "f2", "--first", "1", "--", sys.executable, "-I", b.fake, stdin=subprocess.DEVNULL)
        out, _ = none.communicate(timeout=10)
        assert none.returncode == 125 and out == b"" and b.jobs() == [], (none.returncode, out, b.jobs())
        # (as the shell does it without --first: the message after the start)
        late = b.run("f3", "hello", first=0)
        shut(late)
        records, code = finish(late)
        assert code == 0 and records.said()[0].startswith("Reply to **hello**")


@static
def check_host_outlives_a_killed_relay():
    """The relay killed outright (as with the shell): claude carries on,
    and a second relay gets the whole job, from the first record or from
    any other."""
    with bench() as b:
        p = b.run("k1", "steps 6 go")
        wait_for(lambda: len(b.journal("k1").said()) >= 2, 10, "two steps")
        claude = b.meta("k1")["claude"]
        p.kill()
        p.wait(10)
        # it is not the relay's child, and nothing told it to stop
        time.sleep(0.6)
        assert rigmod.start_time(claude) is not None, "claude died with the relay"
        assert b.jobs()[0]["state"] == "running"
        again = b.attach("k1")
        wait_for(lambda: len(b.journal("k1").said()) == 7, 10, "the turn's end")
        shut(again)
        records, code = finish(again)
        assert code == 0
        assert records.said() == ["Step %d done." % i for i in range(1, 7)] + ["All steps done: steps 6 go"], records.said()
        assert records.of("H")[1:] == ["caught-up"], records.of("H")
        # from a record on: the same lines, less the ones before it
        whole = b.journal("k1")
        part, code = finish(b.attach("k1", start=5))
        assert code == 0
        assert [r for r in part if r[0] != "H"] == list(whole[5:]), "attach --from 5 is not the journal from its sixth record"
        assert json.loads(part[0][2][6:])["from"] == 5


@static
def check_host_two_relays_at_once():
    """Two relays on one job both get every line, and either can write."""
    with bench() as b:
        first = b.run("t1", "ask something")
        wait_for(lambda: any('"control_request"' in o for o in b.journal("t1").of("O")), 10, "leave asked")
        second = b.attach("t1")
        # the second one answers
        second.stdin.write(b'I {"type": "control_response", "response": {"request_id": "r1"}}\n')
        second.stdin.flush()
        wait_for(lambda: b.journal("t1").said() == ["Ran it: hi"], 10, "the reply")
        shut(first)
        one, code1 = finish(first)
        two, code2 = finish(second)
        assert code1 == 0 and code2 == 0
        strip = lambda rs: [r for r in rs if r[0] != "H"]
        assert strip(one) == strip(two) == list(b.journal("t1"))
        assert len(one.of("I")) == 2 and "control_response" in one.of("I")[1]


@static
def check_host_takes_no_hint_from_a_closed_pipe():
    """The relay's stdin closing, or a SIGTERM to it, shuts nothing and
    stops nothing: the fake claude waits for leave all the while."""
    with bench() as b:
        p = b.run("h1", "ask something")
        wait_for(lambda: any('"control_request"' in o for o in b.journal("h1").of("O")), 10, "leave asked")
        p.stdin.close()
        time.sleep(0.5)
        assert p.poll() is None, "the relay left when its stdin closed"
        p.terminate()
        assert p.wait(10) == 143
        time.sleep(0.5)
        assert b.jobs()[0]["state"] == "running" and b.journal("h1").of("C") == [] and b.journal("h1").of("X") == []
        # (had claude's stdin been shut, the fake would have gone on to its reply)
        assert b.journal("h1").said() == []
        b.call("stop", "--key", "chat", "--id", "h1")
        assert b.journal("h1").of("X") == ["-15"], b.journal("h1")


def children(b):
    """The two the fake claude starts at `spawn`: one in another process
    group of its session, one in a session of its own (as the real CLI
    starts a tool's shell). Their pids."""
    def pid(name):
        path = os.path.join(b.dir, name)
        return os.path.exists(path) and open(path).read()

    wait_for(lambda: pid("claude-child.pid") and pid("claude-child-own.pid"), 10, "claude's children")
    return int(pid("claude-child.pid")), int(pid("claude-child-own.pid"))


@static
def check_host_stop_ends_claude_and_what_it_started():
    """`stop` ends claude, a child claude put in another process group
    and one it gave a session of its own, neither of which goes when
    asked, and the host; the relay leaves with 128 + the signal."""
    with bench() as b:
        p = b.run("s1", "spawn a child")
        child, own = children(b)
        meta = b.meta("s1")
        assert rigmod.start_time(child) is not None and rigmod.start_time(own) is not None
        with open("/proc/%d/stat" % own) as f:
            assert int(f.read().rsplit(")", 1)[1].split()[3]) == own, "the child has no session of its own"
        assert "stopped chat-s1" in b.call("stop", "--key", "chat")
        records, code = finish(p)
        assert code == 143 and records.of("X") == ["-15"], (code, records)
        assert records.of("N") == ["stop asked"]
        wait_for(lambda: rigmod.start_time(child) is None, 5, "the child to be gone")
        assert rigmod.start_time(own) is None, "the child in a session of its own outlived the stop"
        assert rigmod.start_time(meta["claude"]) is None and rigmod.start_time(meta["pid"]) is None
        assert b.jobs()[0]["state"] == "finished" and b.jobs()[0]["exit"] == -15


@static
def check_host_sigterm_ends_claude():
    """A SIGTERM to the host itself (a logout, the unit stopped) ends
    claude and is written down."""
    with bench() as b:
        p = b.run("g1", "slow one")
        wait_for(lambda: b.journal("g1").of("O"), 10, "the first line")
        meta = b.meta("g1")
        os.kill(meta["pid"], signal.SIGTERM)
        records, code = finish(p)
        assert code == 143 and records.of("X") == ["-15"] and records.of("N") == ["the host was told to stop"], (code, records)
        assert rigmod.start_time(meta["claude"]) is None


@static
def check_host_killed_is_told():
    """The host killed outright leaves no X: the relay says `gone` and
    leaves with 1, and `stop` ends what is left of claude."""
    with bench() as b:
        p = b.run("d1", "ask something")
        wait_for(lambda: any('"control_request"' in o for o in b.journal("d1").of("O")), 10, "leave asked")
        meta = b.meta("d1")
        os.kill(meta["pid"], signal.SIGKILL)
        records, code = finish(p)
        assert code == 1 and records.of("H")[-1] == "gone" and records.of("X") == [], (code, records)
        assert b.jobs()[0]["state"] == "dead"
        # a relay that comes for it later is told the same
        records, code = finish(b.attach("d1", stdin=subprocess.DEVNULL))
        assert code == 1 and records.of("H")[-1] == "gone"
        b.call("stop", "--all")
        wait_for(lambda: rigmod.start_time(meta["claude"]) is None, 5, "claude to be gone")
        b.call("forget", "--key", "chat", "--id", "d1")
        assert b.jobs() == []


@static
def check_host_killed_takes_claude_along():
    """The host killed outright: a claude that does not look at its pipes
    is asked to go all the same, with nobody there to stop the job. What
    it left in its session is ended by the next `stop`."""
    with bench() as b:
        p = b.run("p1", "idle and wait")
        wait_for(lambda: b.journal("p1").of("O"), 10, "the first line")
        meta = b.meta("p1")
        os.kill(meta["pid"], signal.SIGKILL)
        wait_for(lambda: rigmod.start_time(meta["claude"]) is None, 5, "claude to go after its host")
        assert finish(p)[1] == 1
        b.call("stop", "--all", "--forget")

        p = b.run("p2", "spawn a child")
        child, own = children(b)
        meta = b.meta("p2")
        os.kill(meta["pid"], signal.SIGKILL)
        wait_for(lambda: rigmod.start_time(meta["claude"]) is None, 5, "claude to go after its host")
        assert finish(p)[1] == 1
        assert rigmod.start_time(child) is not None
        b.call("stop", "--all", "--forget")
        assert rigmod.start_time(child) is None, "what was left of claude's session outlived the stop"
        assert b.files() == [], b.files()
        # (the one in a session of its own is nobody's by now: the known
        # limit. It is this check's to end.)
        os.kill(own, signal.SIGKILL)


@static
def check_host_exit_status_and_stderr():
    """claude's own exit status is the relay's, and its stderr is in the
    journal; a job that is not there is 124."""
    with bench() as b:
        records, code = finish(b.run("x1", "exit 7"))
        assert code == 7 and records.of("X") == ["7"] and records.of("E") == ["leaving as told"], (code, records)
        # finished while nobody was there: the journal is still read
        records, code = finish(b.attach("x1", stdin=subprocess.DEVNULL))
        assert code == 7 and records.of("E") == ["leaving as told"]
        p = b.attach("nope", stdin=subprocess.DEVNULL)
        out, _ = p.communicate(timeout=10)
        assert p.returncode == 124 and out == b""


@static
def check_host_megabyte_line_and_a_client_that_reads_nothing():
    """A line of two megabytes comes through whole, to a relay that reads
    and past clients that never do: claude is not held up by them."""
    import socket
    with bench() as b:
        deaf = b.run("m1", "big one")
        # (its stdout is a pipe nobody reads: it fills, and the relay stops;
        # and a client that reads nothing at all, whose socket fills with
        # the host's nudges, one for each of the 600 small lines)
        wait_for(lambda: os.path.exists(os.path.join(b.jobs_dir, "chat-m1.sock")), 10, "the socket")
        mute = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        mute.connect(os.path.join(b.jobs_dir, "chat-m1.sock"))
        wait_for(lambda: b.journal("m1").of("O") and json.loads(b.journal("m1").of("O")[-1]).get("type") == "result", 20, "the turn's end")
        reader = b.attach("m1")
        shut(reader)
        records, code = finish(reader)
        assert code == 0
        assert [len(s) for s in records.said()] == [4 + 2 * 1024 * 1024], [len(s) for s in records.said()]
        assert len([o for o in records.of("O") if '"noise"' in o]) == 600
        assert deaf.poll() is None
        deaf.kill()
        mute.close()


@static
def check_host_protocol_is_versioned():
    """The host says which protocol it speaks and skips a line of a kind it
    does not know; a relay leaves a job of a newer protocol alone."""
    import socket
    with bench() as b:
        p = b.run("v1", "ask something")
        wait_for(lambda: any('"control_request"' in o for o in b.journal("v1").of("O")), 10, "leave asked")
        assert b.meta("v1")["proto"] == 1
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.connect(os.path.join(b.jobs_dir, "chat-v1.sock"))
        s.settimeout(5)
        assert s.recv(4096).startswith(b"criticality-assistant-host 1\n")
        s.sendall(b"Z a line from the future\nI {}\n")
        wait_for(lambda: "{}" in b.journal("v1").of("I"), 5, "the line after the unknown one")
        assert not [r for r in b.journal("v1") if "future" in r[2]] and b.jobs()[0]["state"] == "running"
        s.close()
        # a job kept by a newer host than this relay
        m = b.meta("v1")
        m["proto"] = 2
        with open(os.path.join(b.jobs_dir, "chat-v1.json"), "w") as f:
            json.dump(m, f)
        newer = b.attach("v1", stdin=subprocess.DEVNULL)
        out, err = newer.communicate(timeout=10)
        assert newer.returncode == 124 and out == b"" and b"newer" in err, (newer.returncode, out, err)
        assert b.jobs()[0]["state"] == "running"
        b.call("stop", "--all")
        assert finish(p)[1] == 143


@static
def check_host_one_job_a_conversation():
    """A new job of a conversation stops the one before it and clears its
    files; another conversation's job is left alone."""
    with bench() as b:
        old = b.run("o1", "ask something")
        other = b.run("c1", "ask something", key="code")
        wait_for(lambda: len(b.jobs()) == 2 and all(j["state"] == "running" for j in b.jobs()), 10, "both jobs")
        new = b.run("o2", "hello")
        shut(new)
        records, code = finish(new)
        assert code == 0
        was = finish(old)
        assert was[1] == 143, was
        assert sorted((j["key"], j["id"], j["state"]) for j in b.jobs()) == [("chat", "o1", "finished"), ("chat", "o2", "finished"), ("code", "c1", "running")], b.jobs()
        # the next one of the conversation takes the finished ones away
        third = b.run("o3", "hello")
        shut(third)
        assert finish(third)[1] == 0
        assert sorted(j["id"] for j in b.jobs()) == ["c1", "o3"], b.jobs()
        b.call("stop", "--all")
        assert finish(other)[1] == 143


@static
def check_host_claude_has_the_callers_umask_and_directory():
    """claude is started with the umask and in the directory of whoever
    ran `run`, as when it was the shell's child; the job's own files are
    the user's alone whatever that umask is."""
    with bench() as b:
        p = b.run("u1", "where am I", umask=0o027)
        shut(p)
        records, code = finish(p)
        assert code == 0 and records.said() == ["umask 0027 in " + os.path.realpath(b.dir)], records.said()
        p = b.run("u2", "ask something", key="code", umask=0)
        wait_for(lambda: any('"control_request"' in o for o in b.journal("u2", "code").of("O")), 10, "leave asked")
        assert os.stat(b.jobs_dir).st_mode & 0o777 == 0o700
        names = os.listdir(b.jobs_dir)
        assert sorted(n for n in names if n.startswith("code-")) == ["code-u2.json", "code-u2.log", "code-u2.sock"] and "jobs" in names, names
        for name in names:
            assert os.stat(os.path.join(b.jobs_dir, name)).st_mode & 0o077 == 0, (name, oct(os.stat(os.path.join(b.jobs_dir, name)).st_mode))
        b.call("stop", "--all")
        assert finish(p)[1] == 143


@static
def check_host_stop_before_the_job_is_on_record():
    """A `stop` that comes while the job is being started (the shell ends
    its relay and runs `stop --forget` in the same moment) still ends it:
    no claude runs on with nobody to own it."""
    with bench() as b:
        # stopped before `run` was even there: claude is never started
        early = b.script("stop", "--forget", "--key", "chat", "--id", "e0", stdin=subprocess.DEVNULL)
        wait_for(lambda: os.path.exists(os.path.join(b.jobs_dir, "chat-e0.stop")), 5, "the word left for the job")
        p = b.run("e0", "idle and wait")
        out, err = p.communicate(timeout=10)
        assert p.returncode == 125 and out == b"" and b"stopped before it began" in err, (p.returncode, out, err)
        assert early.wait(10) == 0 and b.asked() == [] and b.files() == [], (b.asked(), b.files())
        # at every moment of a start (a key each: a new job of the same
        # conversation would stop the one before it by itself)
        stops = []
        for i, delay in enumerate((0, 0.03, 0.06, 0.09, 0.11, 0.13, 0.15, 0.17, 0.2, 0.24, 0.3, 0.4)):
            key = "k" + "abcdefghijkl"[i]
            p = b.run("j1", "idle and wait", key=key)
            time.sleep(delay)
            p.terminate()
            stops.append(b.script("stop", "--forget", "--key", key, "--id", "j1", stdin=subprocess.DEVNULL))
        for s in stops:
            assert s.wait(20) == 0
        wait_for(lambda: not b.left(), 10, "no host and no claude left: %s" % b.left())
        assert b.files() == [], b.files()

        # The word left in the very moment between the host's journal
        # (made first) and the job on record: the host finds it there, and
        # clears the job's files itself if the stop was to forget them.
        def caught(key, word):
            for n in range(10):
                jid = "r%d" % n
                stem = os.path.join(b.jobs_dir, "%s-%s" % (key, jid))
                p = b.run(jid, "idle and wait", key=key)
                end = time.monotonic() + 10
                while not os.path.exists(stem + ".log") and time.monotonic() < end:
                    pass
                with open(stem + ".stop", "w") as f:
                    f.write(word)
                try:
                    records, code = finish(p, 4)
                except subprocess.TimeoutExpired:
                    # (too late: the job was on record already. Once more.)
                    b.call("stop", "--forget", "--key", key, "--id", jid)
                    finish(p)
                    continue
                if records.of("N") == ["stop asked before the job was on record"]:
                    assert code == 143 and records.of("X") == ["-15"], (code, records)
                    return jid
            raise AssertionError("word left for a job as it started was never found by its host")

        jid = caught("ma", "\n")
        assert b.meta(jid, "ma")["exit"] == -15 and not os.path.exists(os.path.join(b.jobs_dir, "ma-%s.stop" % jid))
        jid = caught("mb", "forget\n")
        wait_for(lambda: not [n for n in b.files() if n.startswith("mb-")], 5, "the job's files cleared by its host: %s" % b.files())
        b.call("stop", "--all", "--forget")


@static
def check_host_jobs_list_has_a_new_job():
    """The list of jobs the shell reads is right as soon as a job is
    there, with no call of the script in between."""
    def listed():
        try:
            with open(os.path.join(b.jobs_dir, "jobs")) as f:
                return [(j["key"], j["id"], j["state"]) for j in json.load(f)]
        except (OSError, ValueError):
            return []

    with bench() as b:
        relays = []
        for i in range(6):
            key = "l" + "abcdef"[i]
            p = b.run("n1", "idle and wait", key=key)
            assert p.stdout.readline().split(b" ", 2)[2].startswith(b"hello "), "no hello"
            wait_for(lambda: (key, "n1", "running") in listed(), 2, "the job on the list: %s" % listed())
            relays.append(p)
        assert len(listed()) == 6
        b.call("stop", "--all", "--forget")
        assert listed() == []
        for p in relays:
            assert finish(p)[1] == 143


@static
def check_host_new_job_waits_for_the_old_one_to_go():
    """A new job of a conversation is started only when the claude of the
    one before it is gone, also when that one does not go when asked."""
    with bench() as b:
        old = b.run("w1", "deaf and wait")
        wait_for(lambda: b.journal("w1").of("O"), 10, "the old claude")
        claude = b.meta("w1")["claude"]
        new = b.run("w2", "hello")
        wait_for(lambda: b.journal("w2").of("O"), 15, "the new claude")
        assert rigmod.start_time(claude) is None, "two claudes of one conversation at once"
        shut(new)
        assert finish(new)[1] == 0 and finish(old)[1] == 137, "the old relay did not leave with the kill"


@static
def check_host_started_twice_is_one_job():
    """The same job started twice at once is one host and one claude; the
    second `run` is a relay of the first one's job."""
    with bench() as b:
        one = b.run("same", "ask something")
        two = b.run("same", "ask something")
        wait_for(lambda: any('"control_request"' in o for o in b.journal("same").of("O")), 10, "leave asked")
        time.sleep(0.5)
        hosts = [pid for pid in b.left() if b" host " in open("/proc/%d/cmdline" % pid, "rb").read().replace(b"\0", b" ")]
        assert len(hosts) == 1 and b.asked() == ["ask something"], (hosts, b.asked())
        one.stdin.write(b'I {"type": "control_response", "response": {"request_id": "r1"}}\n')
        one.stdin.flush()
        wait_for(lambda: b.journal("same").said() == ["Ran it: hi"], 10, "the reply")
        shut(two)
        a, code1 = finish(one)
        z, code2 = finish(two)
        assert code1 == 0 and code2 == 0 and a.of("X") == ["0"] and z.of("X") == ["0"], (code1, code2)
        assert b.journal("same").of("X") == ["0"] and len([i for i in b.journal("same").of("I") if '"user"' in i]) == 1, b.journal("same")
        b.call("forget", "--key", "chat", "--id", "same")
        assert b.files() == [], b.files()


@static
def check_host_journal_that_cannot_be_written():
    """A journal that cannot be written any more (here: a file may be no
    longer than 200 kB) is tried again for a while with claude waiting,
    then the job is given up: claude is stopped, and the relay and the
    job's own file say why."""
    import resource

    def limit():
        resource.setrlimit(resource.RLIMIT_FSIZE, (200000, 200000))

    with bench() as b:
        p = b.run("q1", "big one", preexec_fn=limit)
        records, code = finish(p, 40)
        assert code == 1 and records.of("X") == [], (code, records.of("X"))
        assert records.of("H")[-1].startswith("gone the journal could not be written: "), records.of("H")
        meta = b.meta("q1")
        assert meta["error"].startswith("the journal could not be written: ") and meta["exit"] is not None, meta
        assert os.path.getsize(os.path.join(b.jobs_dir, "chat-q1.log")) == 200000
        assert rigmod.start_time(meta["claude"]) is None
        # a relay that comes for it later is told the same
        records, code = finish(b.attach("q1", stdin=subprocess.DEVNULL))
        assert code == 1 and records.of("H")[-1].startswith("gone the journal could not be written: "), records.of("H")
        b.call("forget", "--key", "chat", "--id", "q1")
        assert b.files() == [], b.files()

        # Nothing can be written at all, the job's own file neither (a
        # full disk): the relay that is there is still told, by the host
        def none():
            resource.setrlimit(resource.RLIMIT_FSIZE, (100, 100))

        p = b.run("q2", "hello", first=0, preexec_fn=none)
        records, code = finish(p, 40)
        assert code == 1 and records.of("H")[-1].startswith("gone the host failed: "), (code, records)
        assert not os.path.exists(os.path.join(b.jobs_dir, "chat-q2.json"))
        b.call("forget", "--key", "chat", "--id", "q2")
        assert b.files() == [] and not [n for n in os.listdir(b.jobs_dir) if n.endswith(".tmp")], os.listdir(b.jobs_dir)


@static
def check_host_deep_directory_and_a_socket_that_cannot_be():
    """A jobs directory with a path longer than a Unix socket's may be
    still works. And a host that cannot make its socket says why at once:
    the relay does not wait for it."""
    with bench() as b:
        deep = os.path.join(b.dir, *["a-long-name-of-a-directory"] * 6, "jobs")
        assert len(deep) > 150
        os.makedirs(deep, mode=0o700)
        b.env["CRITICALITY_ASSISTANT_DIR"] = deep
        p = b.run("deep1", "hello")
        shut(p)
        records, code = finish(p)
        assert code == 0 and records.said()[0].startswith("Reply to **hello**"), (code, records)
        again, code = finish(b.attach("deep1", stdin=subprocess.DEVNULL))
        assert code == 0 and again.of("X") == ["0"]
        b.call("forget", "--key", "chat", "--id", "deep1")
        # (a directory where the socket would be)
        os.mkdir(os.path.join(deep, "chat-deep2.sock"))
        began = time.monotonic()
        p = b.run("deep2", "hello")
        out, err = p.communicate(timeout=30)
        assert p.returncode == 125 and out == b"" and b"no socket: " in err, (p.returncode, out, err)
        assert time.monotonic() - began < 5, "the relay waited %.1fs for a host that had failed" % (time.monotonic() - began)
        assert b.asked() == ["hello"], b.asked()


@static
def check_host_scope_arguments_and_the_fallback_said():
    """With a user manager in reach the host is asked for in a scope, its
    command not to be rewritten by systemd-run ($VAR); a systemd-run that
    fails leaves the double fork, and the job's journal says it has no
    unit of its own."""
    with bench() as b:
        os.makedirs(os.path.join(b.run_dir, "systemd"))
        with open(os.path.join(b.run_dir, "systemd", "private"), "w"):
            pass
        calls = os.path.join(b.dir, "systemd-run.log")
        with open(os.path.join(b.dir, "bin", "systemd-run"), "w") as f:
            f.write("#!/bin/sh\nfor a in \"$@\"; do printf '%%s\\037' \"$a\"; done >> '%s'\necho >> '%s'\necho 'Failed to start transient scope unit: the bench has none' >&2\nexit 1\n" % (calls, calls))
        os.chmod(os.path.join(b.dir, "bin", "systemd-run"), 0o755)
        p = b.run("y1", "hello")
        shut(p)
        records, code = finish(p)
        assert code == 0 and records.said()[0].startswith("Reply to **hello**"), (code, records)
        assert records.of("N") == ["no unit of its own (Failed to start transient scope unit: the bench has none)"], records.of("N")
        assert b.meta("y1")["unit"] == ""
        with open(calls) as f:
            tries = [line.split("\037")[:-1] for line in f.read().splitlines()]
        assert len(tries) == 2, tries
        for args in tries:
            assert args[:6] == ["--user", "--scope", "--collect", "--quiet", "--unit", "criticality-assistant-chat-y1"], args
            cmd = args[args.index("--") + 1:]
            assert cmd[1:3] == [SCRIPT, "host"] and "criticality-assistant-chat-y1.scope" in cmd and cmd[-2:] == ["-I", b.fake], cmd
        assert "--expand-environment=no" in tries[0][:tries[0].index("--")] and "OOMPolicy=continue" in tries[0][:tries[0].index("--")], tries[0]
        assert "--expand-environment=no" not in tries[1], tries[1]
        b.call("forget", "--key", "chat", "--id", "y1")


@static
def check_rig_keeps_the_jobs_directory_its_own():
    """A check cannot point a rig's shell at another directory of jobs
    (the real session's): there its first turn would stop the job of the
    same conversation."""
    try:
        rigmod.Rig(env={"CRITICALITY_ASSISTANT_DIR": "/run/user/1000/criticality/assistant"})
    except rigmod.RigError as e:
        assert "CRITICALITY_ASSISTANT_DIR" in str(e), e
    else:
        raise AssertionError("Rig(env={'CRITICALITY_ASSISTANT_DIR': ...}) was taken")


# ---- the shell and its jobs ---------------------------------------------

TEE = os.path.join(REPO, "tools", "rig", "checks", "assistant", "claude-tee")
# (claude-tee keeps what is written to claude's stdin; a rig of its own, so
# a job left by a failed check here is no other file's trouble)
RIG = {"config": {"assistant": {"command": TEE}}, "group": "assistant-host", "timeout": 180}

ROWS = """(function(c) {
    const rows = [];
    for (let i = 0; i < c.log.count; i++)
        rows.push([c.log.get(i).role, c.log.get(i).body]);
    return rows;
})(Assistant.%s)"""
# a tab as a check reads it
STATE = """(function(c) {
    return {busy: c.busy, status: c.status, unseen: c.unseen, ask: c.ask ? c.ask.id : null, queue: c.queue.map(q => q.shown),
        later: c.later.length, held: c.held, lingering: c.lingering, input: c.input, replaying: c.replaying,
        job: c.job ? c.job.id : null, notice: c.noticeOf, running: c.proc.running, background: c.background.length,
        agents: c.agents.map(a => a.status), rows: c.log.count};
})(Assistant.%s)"""
CLEAR = "(function() { Assistant.chat.clear(); Assistant.code.clear(); Assistant.save(); })()"


def rows(rig, key):
    return rig.probe(ROWS % key)


def state(rig, key):
    return rig.probe(STATE % key)


def send(rig, key, text):
    """Say it on that tab, with no plate out: nobody is looking."""
    assert rig.probe("Assistant.%s.send(%s)" % (key, json.dumps(text))) is True


def jobs_dir(rig):
    return os.path.join(rig.run_dir, "criticality", "assistant")


def job_files(rig):
    """The files of jobs in the rig's runtime dir (not the list of them,
    nor word left by a `stop` for a job that never came)."""
    try:
        return sorted(n for n in os.listdir(jobs_dir(rig)) if n != "jobs" and not n.endswith((".tmp", ".stop")))
    except OSError:
        return []


def carried(rig, key):
    """What the shell keeps of that tab for one that comes back, beside
    the conversation (assistant-live.json): {job, unseen}."""
    return (rig.read_state("assistant-live.json") or {}).get(key) or {}


def meta(rig, key):
    """What the one job of that tab is, or None."""
    found = [n for n in job_files(rig) if n.startswith(key + "-") and n.endswith(".json")]
    assert len(found) <= 1, found
    if not found:
        return None
    try:
        with open(os.path.join(jobs_dir(rig), found[0])) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def journal(rig, key):
    found = [n for n in job_files(rig) if n.startswith(key + "-") and n.endswith(".log")]
    if not found:
        return Records()
    with open(os.path.join(jobs_dir(rig), found[0]), "rb") as f:
        return parse(f.read())


def strays(rig):
    """What is left of the assistant's processes in the rig: hosts, relays,
    the fake claude and what it started. [(pid, command line)]."""
    out = []
    for pid in rigmod.pids_of(rig.run_dir):
        try:
            with open("/proc/%d/cmdline" % pid, "rb") as f:
                cmd = f.read().replace(b"\0", b" ").decode(errors="replace").strip()
        except OSError:
            continue
        if any(w in cmd for w in ("assistant-host.py", "fake_claude.py", "claude-tee", "claude-child", "claude-stdin.log")):
            out.append((pid, cmd))
    return out


def stdin_lines(rig):
    out = []
    try:
        with open(os.path.join(rig.run_dir, "claude-stdin.log")) as f:
            for line in f:
                if line.strip():
                    out.append(json.loads(line))
    except OSError:
        pass
    return out


def replies(rig):
    """How many notifications of a reply the shell's own list has."""
    return rig.probe("Notifs.list.filter(e => /replied$/.test(e.summary)).length")


def asks(rig):
    """How many notifications of leave asked it has."""
    return rig.probe("Notifs.list.filter(e => /asks leave$/.test(e.summary)).length")


def posted(rig, count, want):
    """count(rig) once `want` notifications are in the shell's list, and a
    moment more, so that one too many would be seen as well. The notice
    is set as notify-send starts, and the notification reaches the list a
    little later (a process of its own, then D-Bus): read at once, the
    count could still be one short."""
    try:
        rig.wait_for(lambda: count(rig) >= want, 5, what="%d notifications in the shell's list" % want)
    except rigmod.RigError:
        pass
    time.sleep(0.5)
    return count(rig)


@contextlib.contextmanager
def scene(rig):
    """A check's frame: nothing said and no job before, and after it no
    process of the assistant's left, no file of a job, no error line."""
    def clean():
        rig.wait_probe("Assistant.loaded", True, 20)
        rig.probe(CLEAR)
        rig.wait_for(lambda: not strays(rig) and not job_files(rig), 15, what="no job left: %s %s" % (strays(rig), job_files(rig)))
        rig.probe("Notifs.clear()")

    clean()
    mark = rig.mark()
    try:
        yield
        rig.wait_for(lambda: not strays(rig) and not job_files(rig), 15, what="nothing left behind: %s %s" % (strays(rig), job_files(rig)))
        errors = rig.log_errors(since=mark)
        assert not errors, errors
    finally:
        if not rig.shell_pid():
            rig.start_shell(sync=False)
        clean()


def steps(n, text):
    out = [["you", text]]
    for i in range(1, n + 1):
        out += [["tool", "step %d" % i], ["claude", "Step %d done." % i]]
    return out + [["claude", "All steps done: " + text]]


def killed_mid_turn(rig, sig):
    with scene(rig):
        asked = len(rig.claude_calls())
        written = len(stdin_lines(rig))
        send(rig, "chat", "said before")
        rig.wait_for(lambda: len(rows(rig, "chat")) == 2 and not state(rig, "chat")["running"], 20, what="a turn before")
        before = rows(rig, "chat")
        text = "steps 20 go"
        send(rig, "chat", text)
        rig.wait_for(lambda: len(rows(rig, "chat")) >= 6, 10, what="the turn under way")
        job = meta(rig, "chat")
        assert job, "no job on record for the turn: %s" % rig.log()[-600:]
        assert job["unit"] == "", "the rig's shell started a systemd unit: %s" % job
        # the host and claude are the rig's to find, whoever their parent is
        assert job["pid"] in rigmod.pids_of(rig.run_dir) and job["claude"] in rigmod.pids_of(rig.run_dir)
        rig.restart_shell(sig, sync=False)
        rig.wait_probe("Assistant.loaded && !Assistant.chat.proc.attaching && !Assistant.chat.replaying", True, 20)
        s = state(rig, "chat")
        # still at it, and the same claude: it never noticed
        assert s["busy"] and s["job"] == job["id"] and s["running"] and not s["unseen"], s
        assert rigmod.start_time(job["claude"]) == job["claudeStart"]
        mid = rows(rig, "chat")
        assert mid == (before + steps(20, text))[:len(mid)] and len(mid) > len(before) + 6, mid
        rig.wait_for(lambda: not state(rig, "chat")["busy"], 30, what="the turn's end")
        assert rows(rig, "chat") == before + steps(20, text), rows(rig, "chat")
        assert rig.probe("(function(c) { const o = []; for (let i = 0; i < c.log.count; i++) if (c.log.get(i).role === 'tool') o.push(c.log.get(i).outcome); return o; })(Assistant.chat)") == ["ok"] * 20
        # one claude for it, sent the message once
        assert [c["text"] for c in rig.claude_calls()[asked:]] == ["said before", text]
        assert len([m for m in stdin_lines(rig)[written:] if m.get("type") == "user"]) == 2
        # the reply came with nobody looking: new, and said so once
        rig.wait_for(lambda: state(rig, "chat")["notice"] == "reply", 5, what="the notification")
        s = state(rig, "chat")
        n = posted(rig, replies, 1)
        assert s["unseen"] and s["job"] is None and n == 1, (s, n)
        # kept: a shell that starts now has it all, and no job to look for
        rig.wait_for(lambda: len(rig.read_state("assistant.json")["chat"]["log"]) == len(before) + 42, 5, what="the conversation kept")
        rig.wait_for(lambda: carried(rig, "chat") == {"job": None, "unseen": True}, 5, what="no job kept, and the reply unread: %s" % carried(rig, "chat"))


def check_turn_outlives_a_terminated_shell(rig):
    """The shell stopped with SIGTERM in the middle of a turn and started
    again: the reply so far is there, the rest arrives, no row twice."""
    killed_mid_turn(rig, "TERM")


def check_turn_outlives_a_killed_shell(rig):
    """The same with SIGKILL, which the shell cannot have prepared for."""
    killed_mid_turn(rig, "KILL")


def check_first_turn_ever_outlives_the_shell(rig):
    """The first message of all, with no conversation ever kept (no state
    file yet): the job is found again all the same."""
    with scene(rig):
        rig.stop_shell("TERM")
        for name in ("assistant.json", "assistant-live.json"):
            if os.path.exists(rig.state_path(name)):
                os.unlink(rig.state_path(name))
        rig.start_shell(sync=False)
        rig.wait_probe("Assistant.loaded", True, 20)
        text = "steps 16 at first"
        send(rig, "chat", text)
        rig.wait_for(lambda: len(rows(rig, "chat")) >= 4, 10, what="the turn under way")
        assert not os.path.exists(rig.state_path("assistant.json")), "the state file is there: the check is not of a first turn"
        job = meta(rig, "chat")
        rig.restart_shell("KILL", sync=False)
        rig.wait_probe("Assistant.loaded && Assistant.chat.busy && !Assistant.chat.replaying", True, 20)
        assert state(rig, "chat")["job"] == job["id"], state(rig, "chat")
        rig.wait_for(lambda: not state(rig, "chat")["busy"], 30, what="the turn's end")
        assert rows(rig, "chat") == steps(16, text), rows(rig, "chat")


def check_relay_killed_is_taken_up_again(rig):
    """The relay alone killed, the shell still up: the shell starts
    another on the same job, and the conversation has every row once."""
    with scene(rig):
        text = "steps 10 go"
        send(rig, "chat", text)
        rig.wait_for(lambda: len(rows(rig, "chat")) >= 5, 10, what="the turn under way")
        job = meta(rig, "chat")
        relay = [pid for pid, cmd in strays(rig) if "assistant-host.py run " in cmd and "setpriv" not in cmd]
        assert len(relay) == 1, strays(rig)
        os.kill(relay[0], signal.SIGKILL)
        rig.wait_for(lambda: [pid for pid, cmd in strays(rig) if "assistant-host.py attach " in cmd], 10, what="another relay")
        rig.wait_for(lambda: not state(rig, "chat")["busy"], 30, what="the turn's end")
        assert rows(rig, "chat") == steps(10, text), rows(rig, "chat")
        assert len(rig.claude_calls()) and rigmod.start_time(job["pid"]) is None


def check_leave_asked_outlives_the_shell(rig):
    """Leave asked before the shell was killed is asked on its return,
    with a notification of its own (the first went with the old shell),
    and can be given; leave already given is not asked again."""
    with scene(rig):
        given = len([m for m in stdin_lines(rig) if m.get("type") == "control_response"])
        answers = lambda: [m["response"]["response"]["behavior"] for m in stdin_lines(rig) if m.get("type") == "control_response"][given:]
        send(rig, "code", "ask slow for leave")
        rig.wait_probe("Assistant.code.ask?.id ?? ''", "r1", 15)
        rig.wait_for(lambda: state(rig, "code")["notice"] == "ask", 5, what="the notification of leave asked")
        rig.restart_shell("KILL", sync=False)
        rig.wait_probe("Assistant.loaded && !Assistant.code.proc.attaching && !Assistant.code.replaying && Assistant.code.busy", True, 20)
        s = state(rig, "code")
        assert s["ask"] == "r1" and s["status"] == "WAITING FOR LEAVE" and s["input"], s
        assert rig.probe("[Assistant.asking, Assistant.wanted, Assistant.code.ask.tool, Assistant.code.ask.summary]") == [True, "code", "Bash", "echo hi"]
        assert rows(rig, "code") == [["you", "ask slow for leave"]], rows(rig, "code")
        # the notification the shell before this one posted went with it:
        # one of this shell's own
        rig.wait_for(lambda: state(rig, "code")["notice"] == "ask", 5, what="the notification of leave still asked")
        n = posted(rig, asks, 1)
        assert n == 1 and answers() == [], (n, answers())
        rig.probe("Assistant.code.respond(true)")
        rig.wait_for(lambda: answers() == ["allow"], 10, what="the leave at claude")
        # given: a shell that comes back now does not ask
        rig.restart_shell("KILL", sync=False)
        rig.wait_probe("Assistant.loaded && !Assistant.code.proc.attaching && !Assistant.code.replaying && Assistant.code.busy", True, 20)
        s = state(rig, "code")
        assert s["ask"] is None and s["status"] == "WORKING" and rig.probe("Assistant.asking") is False, s
        rig.wait_for(lambda: not state(rig, "code")["busy"], 20, what="the turn's end")
        assert rows(rig, "code") == [["you", "ask slow for leave"], ["claude", "Ran it: hi"]], rows(rig, "code")
        assert answers() == ["allow"], answers()


def check_queued_message_outlives_the_shell(rig):
    """A message sent while claude was busy is on claude's stdin, so it
    comes back from the job: waiting when the shell returns, then taken up
    and answered, once."""
    with scene(rig):
        asked = len(rig.claude_calls())
        send(rig, "chat", "chain 9 first")
        rig.wait_for(lambda: len(rig.claude_calls()) == asked + 1, 10, what="the first prompt at claude")
        send(rig, "chat", "second in line")
        rig.wait_probe("Assistant.chat.queue.length", 1, 5)
        rig.restart_shell("KILL", sync=False)
        rig.wait_probe("Assistant.loaded && !Assistant.chat.proc.attaching && !Assistant.chat.replaying && Assistant.chat.busy", True, 20)
        s = state(rig, "chat")
        assert s["queue"] == ["second in line"] and s["later"] == 0, s
        assert rows(rig, "chat") == [["you", "chain 9 first"]], rows(rig, "chat")
        rig.wait_for(lambda: len(rows(rig, "chat")) == 4 and not state(rig, "chat")["busy"], 30, what="both replies")
        assert rows(rig, "chat") == [["you", "chain 9 first"], ["claude", "Chain reply to: chain 9 first"],
                                     ["you", "second in line"], ["claude", "Chain reply to: second in line"]], rows(rig, "chat")
        assert [c["text"] for c in rig.claude_calls()[asked:]] == ["chain 9 first", "second in line"]
        assert state(rig, "chat")["queue"] == []
        # (the fake claude waits for more: the shell shuts its stdin)
        rig.wait_for(lambda: not state(rig, "chat")["running"], 20, what="claude to leave")

        # A claude that never takes the message up (the fake's "slow"):
        # after its reply the shell starts the next one on it, with the
        # line itself, which only the job's journal still has
        send(rig, "chat", "slow third")
        rig.wait_for(lambda: len(rig.claude_calls()) == asked + 3, 10, what="the third prompt at claude")
        send(rig, "chat", "fourth in line")
        rig.wait_probe("Assistant.chat.queue.length", 1, 5)
        rig.restart_shell("TERM", sync=False)
        rig.wait_probe("Assistant.loaded && !Assistant.chat.proc.attaching && !Assistant.chat.replaying", True, 20)
        rig.wait_for(lambda: len(rows(rig, "chat")) == 8 and not state(rig, "chat")["busy"], 40, what="the third and fourth replies")
        said = rows(rig, "chat")[4:]
        assert said[:3] == [["you", "slow third"], ["claude", "Slow reply to: slow third"], ["you", "fourth in line"]] and said[3][1].startswith("Reply to **fourth in line**"), said
        assert [c["text"] for c in rig.claude_calls()[asked + 2:]] == ["slow third", "fourth in line"]


def check_reply_finished_while_the_shell_was_down(rig):
    """The reply is finished with no shell there: it is on the conversation
    when one starts, as a new message, and claude is then let go. The same
    when claude has left by then, and only the job's journal is there."""
    with scene(rig):
        send(rig, "chat", "steps 2 while away")
        rig.wait_for(lambda: meta(rig, "chat"), 10, what="the job")
        job = meta(rig, "chat")
        rig.stop_shell("KILL")
        # (killed the moment the job was there: the message was the host's already)
        assert len(journal(rig, "chat").of("I")) == 1, journal(rig, "chat")
        rig.wait_for(lambda: [o for o in journal(rig, "chat").of("O") if '"result"' in o], 20, what="the turn's end in the journal")
        # claude waits on, its stdin held open by the host
        time.sleep(0.5)
        assert rigmod.start_time(job["claude"]) == job["claudeStart"] and journal(rig, "chat").of("X") == []
        rig.start_shell(sync=False)
        rig.wait_probe("Assistant.loaded && !Assistant.chat.proc.attaching && !Assistant.chat.replaying && !Assistant.chat.proc.running", True, 20)
        assert rows(rig, "chat") == steps(2, "steps 2 while away"), rows(rig, "chat")
        s = state(rig, "chat")
        assert s["unseen"] and not s["busy"] and s["job"] is None, s
        assert rig.probe("[Assistant.unseen, Assistant.wanted]") == [True, "chat"]
        rig.wait_for(lambda: state(rig, "chat")["notice"] == "reply", 5, what="the notification")
        assert posted(rig, replies, 1) == 1
        rig.wait_for(lambda: rigmod.start_time(job["claude"]) is None, 10, what="claude let go")

        # (the rig's plain fake claude leaves by itself ten seconds after
        # its reply; behind claude-tee it would not)
        rig.probe(CLEAR)
        rig.write_config({"assistant": {"command": "claude"}})
        try:
            rig.wait_probe("Config.assistant.command", "claude")
            send(rig, "chat", "steps 3 and gone")
            rig.wait_for(lambda: meta(rig, "chat"), 10, what="the job")
            rig.stop_shell("KILL")
            rig.wait_for(lambda: (meta(rig, "chat") or {}).get("exit") == 0, 30, what="claude to finish and leave")
            assert not strays(rig), strays(rig)
            assert journal(rig, "chat").of("X") == ["0"]
            rig.start_shell(sync=False)
            rig.wait_probe("Assistant.loaded && !Assistant.chat.proc.attaching && !Assistant.chat.replaying && !Assistant.chat.proc.running", True, 20)
            assert rows(rig, "chat") == steps(3, "steps 3 and gone"), rows(rig, "chat")
            s = state(rig, "chat")
            assert s["unseen"] and not s["busy"] and s["job"] is None, s
        finally:
            rig.write_config({"assistant": {"command": TEE}})
            rig.wait_probe("Config.assistant.command", TEE)


def check_agents_in_the_background_outlive_the_shell(rig):
    """Agents at work after the reply: the shell comes back to a claude
    that is held for them, with the reply that was read before still read
    and not notified again; their report then arrives as a new one."""
    with scene(rig):
        send(rig, "code", "agents 12 go")
        rig.wait_for(lambda: state(rig, "code")["lingering"], 10, what="the reply, and the agent still at work")
        rig.wait_for(lambda: state(rig, "code")["notice"] == "reply", 5, what="the notification")
        assert posted(rig, replies, 1) == 1
        # looked at, as the plate does
        rig.probe("Assistant.code.unseen = false")
        rig.wait_for(lambda: state(rig, "code")["notice"] == "", 5, what="the notification taken back")
        rig.wait_for(lambda: (carried(rig, "code").get("job") or {}).get("seen") == 1, 5, what="that kept")
        rig.restart_shell("KILL", sync=False)
        rig.wait_probe("Assistant.loaded && !Assistant.code.proc.attaching && !Assistant.code.replaying && Assistant.code.lingering", True, 20)
        time.sleep(0.6)
        s = state(rig, "code")
        assert s["agents"] == ["run"] and s["held"] and s["input"] and s["background"] == 1 and not s["busy"], s
        assert not s["unseen"] and s["notice"] == "" and replies(rig) <= 1, (s, replies(rig))
        assert rig.probe("[Assistant.agentsRunning, Assistant.lingering, Assistant.unseen]") == [1, True, False]
        assert rows(rig, "code") == [["you", "agents 12 go"], ["tool", "look into it"], ["claude", "An agent is on it."]], rows(rig, "code")
        before = replies(rig)
        rig.wait_for(lambda: len(rows(rig, "code")) == 4 and not state(rig, "code")["busy"], 25, what="the agent's report")
        assert rows(rig, "code")[3] == ["claude", "The agent reports: all is well."], rows(rig, "code")
        s = state(rig, "code")
        assert s["agents"] == ["done"] and s["unseen"], s
        rig.wait_for(lambda: state(rig, "code")["notice"] == "reply", 5, what="the report's notification")
        n = posted(rig, replies, before + 1)
        assert n == before + 1, (before, n)


def check_stop_ends_the_job(rig):
    """STOP ends claude, the child it started and the host, on a shell that
    has come back to the job as on the one that began it; a new
    conversation does the same."""
    with scene(rig):
        child_file = os.path.join(rig.dir, "claude-child.pid")
        for restart in (False, True):
            if os.path.exists(child_file):
                os.unlink(child_file)
            send(rig, "chat", "spawn 40 a child")
            child = int(rig.wait_for(lambda: os.path.exists(child_file) and open(child_file).read(), 10, what="claude's child"))
            job = meta(rig, "chat")
            if restart:
                rig.restart_shell("KILL", sync=False)
                rig.wait_probe("Assistant.loaded && !Assistant.chat.proc.attaching && !Assistant.chat.replaying && Assistant.chat.busy", True, 20)
            assert rigmod.start_time(child) is not None and rigmod.start_time(job["claude"]) == job["claudeStart"]
            rig.probe("Assistant.chat.stop()")
            rig.wait_for(lambda: not state(rig, "chat")["busy"], 15, what="the turn stopped")
            rig.wait_for(lambda: not strays(rig) and not job_files(rig), 10, what="nothing left: %s %s" % (strays(rig), job_files(rig)))
            assert rigmod.start_time(child) is None and rigmod.start_time(job["pid"]) is None
            assert rows(rig, "chat")[-1] == ["note", "stopped"], rows(rig, "chat")
            assert state(rig, "chat")["job"] is None
        # NEW, with a turn under way
        send(rig, "chat", "ask and wait")
        rig.wait_for(lambda: meta(rig, "chat"), 10, what="the job")
        rig.probe("Assistant.chat.reset()")
        rig.wait_for(lambda: not strays(rig) and not job_files(rig), 10, what="nothing left: %s %s" % (strays(rig), job_files(rig)))
        assert rows(rig, "chat") == []


def check_jobs_listed_and_stopped_over_ipc(rig):
    """`assistant jobs` names this shell's job and a stray one; `assistant
    stopJob` ends the one named, or all."""
    with scene(rig):
        assert rig.ipc("assistant", "jobs").strip() == "no jobs", rig.ipc("assistant", "jobs")
        send(rig, "code", "ask and wait")
        rig.wait_probe("Assistant.code.ask?.id ?? ''", "r1", 15)
        own = meta(rig, "code")
        # on the list at once, with no second call
        assert rig.ipc("assistant", "jobs").strip().startswith("code-%s  running" % own["id"]), rig.ipc("assistant", "jobs")
        # a job no shell knows of: started by hand, its relay gone
        script = os.path.join(rig.shell_dir, "services", "assistant-host.py")
        p = subprocess.Popen([sys.executable, "-I", script, "run", "--key", "chat", "--id", "stray1", "--", "claude"], env=rig.env(),
                             cwd=rig.work_dir, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            p.stdin.write(("I " + message("ask and wait") + "\n").encode())
            p.stdin.flush()
            rig.wait_for(lambda: any('"control_request"' in o for o in journal(rig, "chat").of("O")), 10, what="the stray job asking")
        finally:
            p.kill()
            p.wait(10)
            try:
                p.stdin.close()
            except OSError:
                pass
        stray = meta(rig, "chat")
        listed = rig.wait_for(lambda: len(rig.ipc("assistant", "jobs").strip().splitlines()) == 2 and rig.ipc("assistant", "jobs").strip().splitlines(), 5, what="both jobs listed")
        mine = [l for l in listed if l.startswith("code-" + own["id"])]
        other = [l for l in listed if l.startswith("chat-stray1")]
        assert mine and "running" in mine[0] and "this shell's" in mine[0], listed
        assert other and "running" in other[0] and "stray" in other[0], listed
        assert rig.ipc("assistant", "stopJob", "chat-stray1").strip() == "stopping"
        rig.wait_for(lambda: rigmod.start_time(stray["claude"]) is None and not meta(rig, "chat"), 10, what="the stray job gone")
        # the shell's own was not touched
        assert rigmod.start_time(own["claude"]) == own["claudeStart"] and state(rig, "code")["ask"] == "r1"
        rig.wait_for(lambda: rig.ipc("assistant", "jobs").strip().splitlines() == mine, 5, what="one job listed")
        assert rig.ipc("assistant", "stopJob", "nonsense!").strip() == "no such job"
        rig.ipc("assistant", "stopJob", "all")
        rig.wait_for(lambda: not state(rig, "code")["busy"] and not strays(rig) and not job_files(rig), 10, what="every job gone")
        assert rows(rig, "code")[-1] == ["note", "stopped"] and state(rig, "code")["ask"] is None, rows(rig, "code")
        rig.wait_for(lambda: rig.ipc("assistant", "jobs").strip() == "no jobs", 5, what="no job listed")


def check_claude_has_the_shells_umask_and_directory(rig):
    """claude under the host is started as the shell's own child was: the
    shell's umask (what it writes is not the user's alone by that), and
    the conversation's directory."""
    with scene(rig):
        mask = os.umask(0)
        os.umask(mask)
        send(rig, "chat", "where am I")
        rig.wait_for(lambda: len(rows(rig, "chat")) == 2 and not state(rig, "chat")["busy"], 20, what="the reply")
        assert rows(rig, "chat")[1][1] == "umask %04o in %s" % (mask, os.path.realpath(rig.state_path("assistant"))), rows(rig, "chat")
        assert rig.probe("Assistant.chat.proc.framed") is True


def check_always_outlives_the_shell(rig):
    """ALWAYS given for a tool holds for a shell that comes back to the
    job: the next request for that tool is answered without a prompt."""
    with scene(rig):
        given = len([m for m in stdin_lines(rig) if m.get("type") == "control_response"])
        answers = lambda: [m["response"]["response"]["behavior"] for m in stdin_lines(rig) if m.get("type") == "control_response"][given:]
        send(rig, "code", "asks 5 for leave twice")
        rig.wait_probe("Assistant.code.ask?.id ?? ''", "r1", 15)
        rig.probe("Assistant.code.respond(true, true)")
        rig.wait_for(lambda: ["claude", "Ran 1"] in rows(rig, "code"), 10, what="the first tool run")
        rig.wait_for(lambda: (carried(rig, "code").get("job") or {}).get("always") == ["Bash"], 5, what="ALWAYS kept with the job: %s" % carried(rig, "code"))
        rig.restart_shell("KILL", sync=False)
        rig.wait_probe("Assistant.loaded && !Assistant.code.proc.attaching && !Assistant.code.replaying", True, 20)
        assert rig.probe("Assistant.code.always") == ["Bash"]
        rig.wait_for(lambda: not state(rig, "code")["busy"], 20, what="the turn's end, the second request answered by itself: %s" % state(rig, "code"))
        assert rows(rig, "code") == [["you", "asks 5 for leave twice"], ["tool", "echo 1"], ["claude", "Ran 1"], ["tool", "echo 2"], ["claude", "Ran 2"]], rows(rig, "code")
        assert answers() == ["allow", "allow"] and asks(rig) == 0, (answers(), asks(rig))


def check_what_is_pending_is_notified_again(rig):
    """A shell that comes back says again what is still to be read or
    answered: its notifications went with the shell before it. The same
    when only the relay was lost, and this shell took its own back."""
    with scene(rig):
        send(rig, "code", "agents 12 go")
        rig.wait_for(lambda: state(rig, "code")["lingering"], 10, what="the reply, and the agent still at work")
        rig.wait_for(lambda: state(rig, "code")["notice"] == "reply", 5, what="the notification")
        rig.restart_shell("KILL", sync=False)
        rig.wait_probe("Assistant.loaded && !Assistant.code.proc.attaching && !Assistant.code.replaying && Assistant.code.lingering", True, 20)
        assert state(rig, "code")["unseen"], state(rig, "code")
        rig.wait_for(lambda: state(rig, "code")["notice"] == "reply", 5, what="the unread reply notified by the new shell")
        n = posted(rig, replies, 1)
        assert n == 1, n
        rig.probe("Assistant.code.stop()")
        rig.wait_for(lambda: not strays(rig) and not job_files(rig), 10, what="the job stopped")

        send(rig, "code", "ask slow for leave")
        rig.wait_probe("Assistant.code.ask?.id ?? ''", "r1", 15)
        rig.wait_for(lambda: state(rig, "code")["notice"] == "ask", 5, what="the notification of leave asked")
        relay = [pid for pid, cmd in strays(rig) if "assistant-host.py run " in cmd and "setpriv" not in cmd]
        assert len(relay) == 1, strays(rig)
        os.kill(relay[0], signal.SIGKILL)
        rig.wait_for(lambda: [pid for pid, cmd in strays(rig) if "assistant-host.py attach " in cmd], 10, what="another relay")
        rig.wait_probe("!Assistant.code.replaying && Assistant.code.ask?.id === 'r1'", True, 10)
        rig.wait_for(lambda: state(rig, "code")["notice"] == "ask", 5, what="leave still asked notified again")
        n = posted(rig, asks, 1)
        assert n == 1, n
        rig.probe("Assistant.code.respond(true)")
        rig.wait_for(lambda: not state(rig, "code")["busy"], 20, what="the turn's end")
        assert rows(rig, "code")[-2:] == [["you", "ask slow for leave"], ["claude", "Ran it: hi"]], rows(rig, "code")


def check_unread_reply_is_unread_after_a_restart(rig):
    """A reply nobody had read when the shell went is still new to the one
    that comes back, job or no job, and is notified once; one that was
    read stays read."""
    with scene(rig):
        send(rig, "chat", "hello there")
        rig.wait_for(lambda: len(rows(rig, "chat")) == 2 and not state(rig, "chat")["running"], 20, what="the reply, and claude gone")
        rig.wait_for(lambda: state(rig, "chat")["notice"] == "reply", 5, what="the notification")
        rig.wait_for(lambda: carried(rig, "chat") == {"job": None, "unseen": True} and not job_files(rig), 10, what="that kept: %s" % carried(rig, "chat"))
        rig.restart_shell("KILL", sync=False)
        rig.wait_probe("Assistant.loaded", True, 20)
        assert state(rig, "chat")["unseen"] and rig.probe("[Assistant.unseen, Assistant.wanted]") == [True, "chat"], state(rig, "chat")
        rig.wait_for(lambda: state(rig, "chat")["notice"] == "reply", 5, what="the unread reply notified by the new shell")
        n = posted(rig, replies, 1)
        assert n == 1, n
        # looked at, as the plate does
        rig.probe("Assistant.chat.unseen = false")
        rig.wait_for(lambda: carried(rig, "chat").get("unseen") is False, 5, what="that kept")
        rig.restart_shell("TERM", sync=False)
        rig.wait_probe("Assistant.loaded", True, 20)
        time.sleep(0.8)
        s = state(rig, "chat")
        assert not s["unseen"] and s["notice"] == "" and replies(rig) == 0, (s, replies(rig))


def check_new_conversation_gets_no_row_of_the_old_job(rig):
    """NEW in the middle of a turn that prints fast: nothing the ended
    claude still had on its way lands on the new conversation."""
    with scene(rig):
        send(rig, "chat", "flood 900 rows")
        rig.wait_for(lambda: state(rig, "chat")["rows"] >= 70, 10, what="the flood under way")
        rig.probe("Assistant.chat.reset()")
        time.sleep(1.5)
        s = state(rig, "chat")
        assert rows(rig, "chat") == [] and not s["busy"] and s["status"] == "", (rows(rig, "chat")[:3], s)
        assert rig.read_state("assistant.json")["chat"]["log"] == []


def check_session_keeps_the_directory_of_its_job(rig):
    """The code tab's directory changed while the shell was away from a
    running job: the session stays known by the directory claude ran in,
    so the next turn starts a new session there instead of resuming the
    old one in the wrong place."""
    with scene(rig):
        was = rig.read_config()["assistant"]["directory"]
        one = os.path.join(rig.work_dir, "proj1")
        two = os.path.join(rig.work_dir, "proj2")
        rig.write_config({"assistant": {"directory": one}})
        try:
            rig.wait_probe("Config.assistant.directory", one)
            send(rig, "code", "steps 4 in one")
            rig.wait_for(lambda: len(rows(rig, "code")) >= 3, 10, what="the turn under way")
            rig.stop_shell("KILL")
            rig.write_config({"assistant": {"directory": two}})
            rig.start_shell(sync=False)
            rig.wait_probe("Assistant.loaded && !Assistant.code.proc.attaching && !Assistant.code.replaying", True, 20)
            rig.wait_for(lambda: not state(rig, "code")["running"], 20, what="the turn's end")
            assert rig.probe("[Config.assistant.directory, Assistant.code.session, Assistant.code.sessionDir]") == [two, "s-1", one]
            asked = len(rig.claude_calls())
            send(rig, "code", "hello in two")
            rig.wait_for(lambda: len(rig.claude_calls()) == asked + 1, 10, what="the next prompt at claude")
            assert "--resume" not in rig.claude_calls()[-1]["args"], rig.claude_calls()[-1]["args"]
            rig.wait_for(lambda: not state(rig, "code")["running"], 20, what="the reply")
            assert rig.probe("Assistant.code.sessionDir") == two
        finally:
            rig.write_config({"assistant": {"directory": was}})
            rig.wait_probe("Config.assistant.directory", was)


def write_job(rig, jid, records, at, key="chat"):
    """A job that is over, as its host would have left it: records is a
    list of (kind, what), one every 20 ms from `at` (epoch ms) on."""
    d = jobs_dir(rig)
    os.makedirs(d, mode=0o700, exist_ok=True)
    with open(os.path.join(d, "%s-%s.log" % (key, jid)), "w") as f:
        for n, (kind, what) in enumerate(records):
            f.write("%s %d %s\n" % (kind, at + 20 * n, what if isinstance(what, str) else json.dumps(what)))
    with open(os.path.join(d, "%s-%s.json" % (key, jid)), "w") as f:
        json.dump({"proto": 1, "key": key, "id": jid, "pid": 0, "start": None, "claude": 0, "claudeStart": None, "unit": "", "since": at, "exit": 0}, f)


def write_long_job(rig):
    """With the shell stopped: a job of the chat tab with 3000 rows that
    finished meanwhile, begun after two rows said before."""
    at = int(time.time() * 1000) - 3600000
    records = [("I", json.loads(message("a long job", "u-0"))), ("O", {"type": "system", "subtype": "init", "session_id": "s-long"})]
    for i in range(1500):
        words = ["piece %d of step %d. " % (k, i) for k in range(20)]
        records.append(("O", {"type": "stream_event", "event": {"type": "content_block_start", "content_block": {"type": "text"}}}))
        for w in words:
            records.append(("O", {"type": "stream_event", "event": {"type": "content_block_delta", "delta": {"type": "text_delta", "text": w}}}))
        records.append(("O", {"type": "stream_event", "event": {"type": "content_block_stop"}}))
        records.append(("O", {"type": "assistant", "message": {"content": [{"type": "text", "text": "".join(words)}]}}))
        records.append(("O", {"type": "assistant", "message": {"content": [{"type": "tool_use", "id": "tu-%d" % i, "name": "Bash", "input": {"command": "make step-%d" % i}}]}}))
        records.append(("O", {"type": "user", "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": "tu-%d" % i, "content": "x" * 2000}]}}))
    records += [("O", {"type": "result", "subtype": "success", "is_error": False, "result": "ok"}), ("C", ""), ("X", "0")]
    write_job(rig, "long1", records, at)
    before = [{"role": "you", "body": "said before", "tag": "", "outcome": "", "at": at - 5000}, {"role": "claude", "body": "Answered before.", "tag": "", "outcome": "", "at": at - 4000}]
    state_was = rig.read_state("assistant.json")
    rig.write_state("assistant.json", dict(state_was, chat=dict(state_was["chat"], log=before, first=0)))
    rig.write_state("assistant-live.json", {"chat": {"job": {"id": "long1", "base": 2, "first": "a long job", "at": at, "sent": [], "results": 0, "seen": 0, "later": [], "always": []}, "unseen": False}})


CAUGHT_UP = "Assistant.loaded && !Assistant.chat.proc.attaching && !Assistant.chat.replaying && !Assistant.chat.proc.running && Assistant.chat.job === null"


def check_long_job_is_caught_up_with_quickly(rig):
    """A job of thousands of rows that finished while no shell was there
    is caught up with in seconds, and the conversation then holds its
    last 300 rows, as after any restart; the next turn goes on from it."""
    with scene(rig):
        rig.stop_shell("TERM")
        write_long_job(rig)
        began = time.monotonic()
        rig.start_shell(sync=False)
        rig.wait_probe(CAUGHT_UP, True, 60)
        took = time.monotonic() - began
        s = state(rig, "chat")
        assert s["rows"] == 300 and s["unseen"] and not s["busy"], s
        assert rows(rig, "chat")[-2:] == [["claude", "".join("piece %d of step 1499. " % k for k in range(20))], ["tool", "make step-1499"]], rows(rig, "chat")[-2:]
        assert rows(rig, "chat")[0] == ["claude", "".join("piece %d of step 1350. " % k for k in range(20))], rows(rig, "chat")[0]
        assert took < 25, "catching up with 3000 rows took %.1fs" % took
        # kept as it stands, the first row's number with it
        rig.wait_for(lambda: len(rig.read_state("assistant.json")["chat"]["log"]) == 300 and rig.read_state("assistant.json")["chat"]["first"] == 2703, 5,
                     what="the conversation kept: first %s" % rig.read_state("assistant.json")["chat"].get("first"))
        rig.wait_for(lambda: not job_files(rig), 10, what="the job's files cleared")
        send(rig, "chat", "and on")
        rig.wait_for(lambda: state(rig, "chat")["rows"] == 302 and not state(rig, "chat")["running"], 20, what="the next turn")
        assert rows(rig, "chat")[-2][1] == "and on" and rows(rig, "chat")[-1][1].startswith("Reply to **and on**")
        # A shell that comes back to the next job, twice, finds its place
        # in the rows kept each time (they are numbered on from the ones
        # let go): no row of the turn is there twice
        reply = rows(rig, "chat")[-1]
        # (long, and looked for among all its rows: a busy machine may be
        # some steps late)
        text = "steps 50 more"
        send(rig, "chat", text)
        for seen in (2, 13):
            rig.wait_for(lambda: ["claude", "Step %d done." % seen] in rows(rig, "chat")[-102:], 15, what="step %d" % seen)
            rig.restart_shell("KILL", sync=False)
            rig.wait_probe("Assistant.loaded && Assistant.chat.busy && !Assistant.chat.replaying", True, 20)
        rig.wait_for(lambda: not state(rig, "chat")["busy"], 60, what="the turn's end")
        tail = [["tool", "make step-1499"], ["you", "and on"], reply] + steps(50, text)
        assert rows(rig, "chat")[-len(tail):] == tail, rows(rig, "chat")[-len(tail) - 2:]
        assert state(rig, "chat")["rows"] <= 300 + len(tail)
        # How long the shell is held as it catches up, for the docs: with the
        # relay as it is, and with one that prints the whole journal
        said = []
        try:
            for thin in (True, False):
                rig.wait_for(lambda: not strays(rig), 15, what="claude to leave")
                rig.stop_shell("TERM")
                write_long_job(rig)
                rig.write_state("assistant-live.json", {})
                rig.start_shell(sync=False)
                rig.wait_probe("Assistant.loaded", True, 20)
                time.sleep(1)
                rig.probe("Assistant.lean = %s" % json.dumps(thin))
                began = time.monotonic()
                longest, _ = _stalls(rig, lambda: rig.probe("(function(c) { c.rejoin({job: {id: 'long1', base: 2, first: 'a long job', at: 1, sent: [], results: 0, seen: 0}, unseen: false}); c.reattach(); })(Assistant.chat)"),
                                     lambda: rig.probe(CAUGHT_UP))
                assert state(rig, "chat")["rows"] == 300, state(rig, "chat")
                said.append("%s %.1f s, held at most %.0f ms" % ("lean relay" if thin else "whole journal", time.monotonic() - began, longest * 1000))
        finally:
            rig.probe("Assistant.lean = true")
        return "; ".join(said)


def check_not_detached_is_as_before(rig):
    """assistant.detached off: claude is the shell's own child, no host and
    no job; it dies with the shell and the turn is lost."""
    with scene(rig):
        rig.write_config({"assistant": {"detached": False}})
        try:
            rig.wait_probe("Config.assistant.detached", False)
            asked = len(rig.claude_calls())
            send(rig, "chat", "hello")
            rig.wait_for(lambda: len(rows(rig, "chat")) == 2 and not state(rig, "chat")["busy"], 20, what="the reply")
            assert rows(rig, "chat")[1][1].startswith("Reply to **hello**")
            send(rig, "chat", "ask and wait")
            rig.wait_probe("Assistant.chat.ask?.id ?? ''", "r1", 15)
            s = state(rig, "chat")
            assert s["job"] is None and not job_files(rig) and rig.probe("Assistant.chat.proc.framed") is False, (s, job_files(rig))
            assert not [c for _, c in strays(rig) if "assistant-host.py" in c], strays(rig)
            # claude's parent is the shell (Quickshell's own process)
            claude = [pid for pid, c in strays(rig) if "fake_claude.py" in c]
            assert len(claude) == 1, strays(rig)
            rig.restart_shell("TERM", sync=False)
            rig.wait_probe("Assistant.loaded", True, 20)
            rig.wait_for(lambda: rigmod.start_time(claude[0]) is None, 15, what="the shell's own claude to go with it")
            s = state(rig, "chat")
            assert not s["busy"] and s["ask"] is None and not s["running"] and s["job"] is None, s
            assert rows(rig, "chat")[:3] == [["you", "hello"], rows(rig, "chat")[1], ["you", "ask and wait"]] and len(rows(rig, "chat")) == 3, rows(rig, "chat")
            assert len(rig.claude_calls()) == asked + 2
        finally:
            rig.write_config({"assistant": {"detached": True}})
            rig.wait_probe("Config.assistant.detached", True)


def check_no_host_falls_back_to_a_child(rig):
    """Where no host can be started (here: no directory to be had for the
    jobs) the turn runs as the shell's child, and the shell says why."""
    with scene(rig):
        d = jobs_dir(rig)
        shutil.rmtree(d, ignore_errors=True)
        os.makedirs(os.path.dirname(d), exist_ok=True)
        with open(d, "w") as f:
            f.write("in the way\n")
        try:
            mark = rig.mark()
            send(rig, "chat", "hello anyway")
            rig.wait_for(lambda: len(rows(rig, "chat")) == 2 and not state(rig, "chat")["busy"], 20, what="the reply")
            assert rows(rig, "chat")[1][1].startswith("Reply to **hello anyway**"), rows(rig, "chat")
            assert rig.probe("[Assistant.hostFailed, Assistant.chat.job, Assistant.chat.proc.framed]") == [True, None, False]
            assert "no host for claude" in rig.log(since=mark)
        finally:
            os.unlink(d)
            # (a shell that could start none keeps to children: a new one)
            rig.restart_shell("TERM", sync=False)
            rig.wait_probe("Assistant.loaded", True, 20)
        assert rig.probe("Assistant.hostFailed") is False


def check_double_fork_with_a_user_manager_there_is_said(rig):
    """A user manager in reach and no scope to be had from it (the rig's
    systemd-run only fails): the job runs on the host's double fork all
    the same, and the shell's log says that it has no unit of its own."""
    with scene(rig):
        private = os.path.join(rig.run_dir, "systemd", "private")
        os.makedirs(os.path.dirname(private), exist_ok=True)
        with open(private, "w"):
            pass
        try:
            mark = rig.mark()
            calls = len(rig.stub_calls("systemd-run"))
            send(rig, "chat", "hello with no unit")
            rig.wait_for(lambda: len(rows(rig, "chat")) == 2 and not state(rig, "chat")["busy"], 20, what="the reply")
            assert rig.probe("[Assistant.hostFailed, Assistant.chat.proc.framed]") == [False, True]
            said = [line for line in rig.log(since=mark).splitlines() if "no unit of its own" in line]
            assert len(said) == 1 and " W [assistant] chat: " in said[0], rig.log(since=mark)[-800:]
            tried = rig.stub_calls("systemd-run")[calls:]
            assert len(tried) == 2 and "--expand-environment=no" in tried[0]["args"] and "--scope" in tried[1]["args"], tried
        finally:
            os.unlink(private)
            os.rmdir(os.path.dirname(private))


def check_lost_job_is_said(rig):
    """The host killed while the shell was away: the shell says the turn
    did not outlive it, keeps the conversation as it was last kept, and is
    ready for the next message."""
    with scene(rig):
        send(rig, "chat", "ask and wait")
        rig.wait_probe("Assistant.chat.ask?.id ?? ''", "r1", 15)
        job = meta(rig, "chat")
        rig.stop_shell("KILL")
        # (only this rig's host and its claude, by the pids its own file names)
        assert job["pid"] in rigmod.pids_of(rig.run_dir)
        os.kill(job["pid"], signal.SIGKILL)
        rig.wait_for(lambda: rigmod.start_time(job["claude"]) is None, 15, what="claude to go after its host")
        shutil.rmtree(jobs_dir(rig))
        rig.start_shell(sync=False)
        rig.wait_probe("Assistant.loaded && !Assistant.chat.proc.running && Assistant.chat.job === null", True, 20)
        assert rows(rig, "chat") == [["you", "ask and wait"], ["note", "the turn under way when the shell went did not outlive it"]], rows(rig, "chat")
        s = state(rig, "chat")
        assert not s["busy"] and s["ask"] is None, s
        send(rig, "chat", "and again")
        rig.wait_for(lambda: len(rows(rig, "chat")) == 4 and not state(rig, "chat")["busy"], 20, what="the next reply")
        rig.wait_for(lambda: not state(rig, "chat")["running"], 20, what="claude to leave")

        # A message claude had taken up before the job was lost was sent:
        # only the one still waiting is said to be not sent
        rig.probe(CLEAR)
        send(rig, "chat", "chain 2 first")
        rig.wait_for(lambda: meta(rig, "chat"), 10, what="the job")
        send(rig, "chat", "second msg")
        rig.wait_for(lambda: rows(rig, "chat")[2:] == [["you", "second msg"]], 15, what="the second message taken up")
        send(rig, "chat", "third msg")
        rig.wait_for(lambda: [e.get("taken", False) for e in (carried(rig, "chat").get("job") or {}).get("sent", [])] == [True, False], 5,
                     what="what was taken up kept: %s" % carried(rig, "chat"))
        job = meta(rig, "chat")
        rig.stop_shell("KILL")
        assert job["pid"] in rigmod.pids_of(rig.run_dir)
        os.kill(job["pid"], signal.SIGKILL)
        rig.wait_for(lambda: not strays(rig), 15, what="claude to go after its host: %s" % strays(rig))
        shutil.rmtree(jobs_dir(rig))
        rig.start_shell(sync=False)
        rig.wait_probe("Assistant.loaded && !Assistant.chat.proc.running && Assistant.chat.job === null", True, 20)
        assert rows(rig, "chat") == [["you", "chain 2 first"], ["claude", "Chain reply to: chain 2 first"], ["you", "second msg"],
                                     ["note", "the turn under way when the shell went did not outlive it"], ["note", "not sent: third msg"]], rows(rig, "chat")


@on_rig(group="assistant-host-teardown")
def check_rig_teardown_finds_a_host(rig):
    """A rig torn down with a job running stops its host and its claude:
    they carry the rig's XDG_RUNTIME_DIR whoever their parent is. (The
    check stops its own rig; the runner starts another for what follows.)"""
    send(rig, "chat", "ask and wait")
    rig.wait_probe("Assistant.chat.ask?.id ?? ''", "r1", 15)
    job = meta(rig, "chat")
    run_dir = rig.run_dir
    # no parent in the rig: it is a daemon
    with open("/proc/%d/stat" % job["pid"]) as f:
        parent = int(f.read().rsplit(")", 1)[1].split()[1])
    assert parent not in rigmod.pids_of(run_dir), "the host is still somebody's child in the rig: %d" % parent
    assert job["pid"] in rigmod.pids_of(run_dir) and job["claude"] in rigmod.pids_of(run_dir)
    rig.stop()
    assert rigmod.start_time(job["pid"]) is None and rigmod.start_time(job["claude"]) is None
    assert not rigmod.pids_of(run_dir)
