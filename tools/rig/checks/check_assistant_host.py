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
from rig import REPO, static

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
    XDG_RUNTIME_DIR), so a host is always started by the double fork."""

    def __init__(self):
        self.dir = tempfile.mkdtemp(prefix="crit-host-", dir=rigmod.tmp_base())
        self.run_dir = os.path.join(self.dir, "run")
        self.jobs_dir = os.path.join(self.run_dir, "criticality", "assistant")
        os.makedirs(self.run_dir, mode=0o700)
        self.fake = os.path.join(self.dir, "fake_claude.py")
        shutil.copy2(FAKE, self.fake)
        self.env = {"PATH": os.environ.get("PATH", ""), "HOME": self.dir, "XDG_RUNTIME_DIR": self.run_dir, "PYTHONDONTWRITEBYTECODE": "1"}
        self.procs = []

    def script(self, *args, **kw):
        kw.setdefault("stdin", subprocess.PIPE)
        kw.setdefault("stdout", subprocess.PIPE)
        kw.setdefault("stderr", subprocess.PIPE)
        p = subprocess.Popen([sys.executable, "-I", SCRIPT] + list(args), env=self.env, cwd=self.dir, **kw)
        self.procs.append(p)
        return p

    def run(self, jid, text, key="chat", start=0):
        """A new job with that prompt, and the relay on it."""
        p = self.script("run", "--key", key, "--id", jid, "--from", str(start), "--", sys.executable, "-I", self.fake)
        p.stdin.write(("I " + message(text) + "\n").encode())
        p.stdin.flush()
        return p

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
                if pipe:
                    pipe.close()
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


@static
def check_host_stop_ends_claude_and_what_it_started():
    """`stop` ends claude, a child claude put in another process group, and
    the host; the relay leaves with 128 + the signal."""
    with bench() as b:
        p = b.run("s1", "spawn a child")
        child = int(wait_for(lambda: os.path.exists(os.path.join(b.dir, "claude-child.pid")) and open(os.path.join(b.dir, "claude-child.pid")).read(), 10, "the child"))
        meta = b.meta("s1")
        assert rigmod.start_time(child) is not None
        assert "stopped chat-s1" in b.call("stop", "--key", "chat")
        records, code = finish(p)
        assert code == 143 and records.of("X") == ["-15"], (code, records)
        assert records.of("N") == ["stop asked"]
        wait_for(lambda: rigmod.start_time(child) is None, 5, "the child to be gone")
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
    and past one that never does: claude is not held up by it."""
    with bench() as b:
        deaf = b.run("m1", "big one")
        # (its stdout is a pipe nobody reads: it fills, and the relay stops)
        wait_for(lambda: b.journal("m1").of("O") and json.loads(b.journal("m1").of("O")[-1]).get("type") == "result", 20, "the turn's end")
        reader = b.attach("m1")
        shut(reader)
        records, code = finish(reader)
        assert code == 0
        assert [len(s) for s in records.said()] == [4 + 2 * 1024 * 1024], [len(s) for s in records.said()]
        assert deaf.poll() is None
        deaf.kill()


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
