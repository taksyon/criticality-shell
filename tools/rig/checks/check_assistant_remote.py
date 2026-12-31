# tools/rig/checks/check_assistant_remote.py
"""`crit-remote` (services/assistant-remote.py): the assistant of a shell
"on another machine", which is the rig's, reached through a stand-in for
ssh that runs the far end here. With the fake claude.

Checked at the far end's own lines: what was said before, a message sent
with everything in it that a command line would spoil, leave given and
refused, an answer to something no longer asked turned away, another
conversation told from the one before, a long one whole, and the screen
left alone. Then the terminal's half on a real pty.
"""

import contextlib
import json
import os
import pty
import re
import select
import subprocess
import sys
import termios
import time

import rig as rigmod
from rig import REPO, static

TEE = os.path.join(REPO, "tools", "rig", "checks", "assistant", "claude-tee")
SCRIPT = os.path.join(REPO, "services", "assistant-remote.py")
RIG = {"group": "assistant-remote", "config": {"assistant": {"command": TEE, "remoteHost": "faraway"}}, "timeout": 120}

CLEAR = "(function() { Assistant.chat.clear(); Assistant.code.clear(); Assistant.save(); })()"


def _env(rig):
    """The rig's environment, with an `ssh` that goes nowhere: it writes
    down what it was given and runs the far end here, on no display."""
    d = os.path.join(rig.dir, "remote-bin")
    os.makedirs(d, exist_ok=True)
    fake = os.path.join(d, "ssh")
    with open(fake, "w") as f:
        f.write("#!/bin/sh\nprintf '%%s\\n' \"$@\" > '%s'\necho 'a word from the login shell'\nunset WAYLAND_DISPLAY DISPLAY\nexec '%s' '%s' --serve\n" % (
            os.path.join(rig.dir, "ssh-args"), sys.executable, SCRIPT))
    os.chmod(fake, 0o755)
    env = dict(rig.env(), CRITICALITY_COMMAND=rig.wrapper, PYTHONDONTWRITEBYTECODE="1")
    env["PATH"] = d + ":" + env["PATH"]
    return env


class Far:
    """The far end by itself, and all it has said."""

    def __init__(self, rig):
        env = _env(rig)
        env.pop("WAYLAND_DISPLAY", None)
        self.p = subprocess.Popen([sys.executable, SCRIPT, "--serve"], env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.said = []
        self.buf = b""
        self.count = 0

    def send(self, **m):
        self.p.stdin.write(json.dumps(m).encode() + b"\n")
        self.p.stdin.flush()

    def until(self, want, what, timeout=20):
        """The first thing said (from now on, or not looked at yet) that
        `want` holds for."""
        late = time.monotonic() + timeout
        while True:
            while self.said and self.count < len(self.said):
                m = self.said[self.count]
                self.count += 1
                if want(m):
                    return m
            left = late - time.monotonic()
            assert left > 0, "no %s; the last said: %r" % (what, self.said[-6:])
            if select.select([self.p.stdout], [], [], left)[0]:
                part = os.read(self.p.stdout.fileno(), 65536)
                assert part, "the far end went before %s" % what
                self.buf += part
                *lines, self.buf = self.buf.split(b"\n")
                self.said += [json.loads(x) for x in lines]

    def row(self, role, words, **kw):
        return self.until(lambda m: m["is"] == "row" and m["role"] == role and words in m["body"], "%s row with %r" % (role, words[:60]), **kw)

    def state(self, want, what, **kw):
        return self.until(lambda m: m["is"] == "state" and want(m), what, **kw)

    def at_rest(self):
        self.state(lambda m: any(t["key"] == m["key"] and t["doing"] in ("new message", "idle") for t in m["tabs"]), "word that the turn is over")

    def do(self, **m):
        self.re = getattr(self, "re", 0) + 1
        self.send(re=self.re, **m)
        return self.until(lambda x: x["is"] == "done" and x["re"] == self.re, "answer to %r" % (m["do"]))


@contextlib.contextmanager
def _far(rig, tab="code"):
    rig.probe(CLEAR)
    f = Far(rig)
    try:
        assert f.until(lambda m: True, "hello")["is"] == "hello"
        f.send(do="tab", key=tab)
        f.until(lambda m: m["is"] == "fresh", "word on the tab")
        yield f
    finally:
        f.p.stdin.close()
        try:
            assert f.p.wait(10) == 0, "the far end did not leave with its connection"
        finally:
            f.p.kill()
            f.p.stdout.close()


def check_a_message_and_its_reply(rig):
    """What is sent arrives as it was, the reply comes back whole, and no
    plate comes out for it."""
    said = 'hello [a, b] --x "q" $HOME é ☢\n  second line'
    with _far(rig) as f:
        assert f.do(do="say", text=said)["said"] == "sent"
        got = f.row("you", "hello")
        assert got["body"] == said, got
        f.row("claude", "")
        f.at_rest()
    assert not rig.probe("Assistant.panes.some(p => p.shown)"), "a pane came out"
    # someone else, coming later, is shown what was said before
    f = Far(rig)
    try:
        f.send(do="tab", key="")
        f.row("you", "second line")
    finally:
        f.p.stdin.close()
        f.p.wait(10)
        f.p.stdout.close()


def check_leave_by_its_id(rig):
    """Leave is shown whole and answered; an answer to what is no longer
    asked gives nothing."""
    with _far(rig) as f:
        f.do(do="say", text="ask")
        ask = f.state(lambda m: m.get("ask"), "leave asked")["ask"]
        assert ask["tool"] == "Bash" and ask["input"] == {"command": "echo hi"}, ask
        assert f.do(do="answer", id="another", how="allow")["said"] == "something else is asked there now"
        assert f.do(do="answer", id=ask["id"], how="perhaps")["ok"] is False
        assert rig.probe("Assistant.code.ask !== null"), "a wrong answer was taken"
        assert f.do(do="answer", id=ask["id"], how="allow")["said"] == "allowed"
        f.row("claude", "Ran it: hi")
        f.at_rest()
        assert f.do(do="answer", id=ask["id"], how="allow")["said"] == "nothing is asked there now"
        f.do(do="say", text="ask")
        ask = f.state(lambda m: m.get("ask"), "leave asked again")["ask"]
        assert f.do(do="answer", id=ask["id"], how="refuse")["said"] == "refused"
    assert rig.probe("Assistant.code.always.length") == 0


def check_a_long_one_and_another_conversation(rig):
    """Many rows and long ones come once each and in order; a new
    conversation is told from the old; a tab that is not there is said."""
    with _far(rig) as f:
        rig.probe("(function() { for (let i = 0; i < 100; i++) Assistant.code.add('claude', 'row ' + i + ' ' + 'x'.repeat(i === 50 ? 30000 : 4000)); })()")
        got = []
        while len(got) < 100:
            got.append(f.until(lambda m: m["is"] == "row", "row %d" % len(got)))
        assert [int(m["body"].split()[1]) for m in got] == list(range(100))
        assert len(got[50]["body"]) == 20000 and got[50]["cut"] == 30007, got[50].get("cut")
        rig.probe("(function() { Assistant.code.clear(); Assistant.code.add('note', 'begun anew'); })()")
        f.until(lambda m: m["is"] == "fresh", "word on the new conversation")
        f.row("note", "begun anew")
        # a call that fails after it was shown
        rig.probe("Assistant.code.add('tool', 'make', 'Bash', 'run', 'r9')")
        f.row("tool", "make")
        rig.probe("Assistant.code.mark('r9', 'err')")
        assert f.until(lambda m: m["is"] == "outcome", "word that it failed")["outcome"] == "err"
        f.send(do="tab", key="codee")
        assert f.state(lambda m: m["key"] == "", "word that there is no such tab")["tabs"]


def _python(rig):
    """The Python the package runs crit-remote with (it has prompt_toolkit)."""
    with open(os.path.join(rig.pkg, "bin", "crit-remote")) as f:
        return re.search(r'exec "?(/nix/store/[^"\s]+/bin/python3)', f.read()).group(1)


def check_in_a_terminal(rig):
    """The whole of it on a pty, by the setting's host: a message typed, leave
    shown and given, nothing in a reply that steers the terminal, and
    Ctrl+C twice out (once clears the line, or says how to leave)."""
    rig.probe(CLEAR)
    rig.probe("Assistant.code.add('note', 'dressed \\u001b[2J up')")
    env = dict(_env(rig), TERM="xterm-256color")
    main, end = pty.openpty()
    termios.tcsetwinsize(end, (40, 90))
    p = subprocess.Popen([_python(rig), SCRIPT, "code"], env=env, stdin=end, stdout=end, stderr=end, start_new_session=True)
    os.close(end)
    seen = ""

    def until(words, timeout=20):
        nonlocal seen
        late = time.monotonic() + timeout
        while words not in seen:
            left = late - time.monotonic()
            assert left > 0, "no %r on the terminal: %r" % (words, seen[-1500:])
            if select.select([main], [], [], left)[0]:
                try:
                    part = os.read(main, 65536).decode("utf-8", "replace")
                except OSError:
                    raise AssertionError("it left before %r: %r" % (words, seen[-1500:]))
                # (asked where the cursor is, as a terminal is: without an
                # answer the line at the bottom is never drawn)
                if "\x1b[6n" in part:
                    os.write(main, b"\x1b[5;1R")
                seen += part
        seen = seen[seen.index(words) + len(words):]

    try:
        until("dressed ␛[2J up")
        until("faraway")
        with open(os.path.join(rig.dir, "ssh-args")) as f:
            assert f.read().split("\n")[-4:-1] == ["--", "faraway", "crit-remote --serve"]
        os.write(main, b"ask\r")
        until("LEAVE ASKED: Bash")
        until("echo hi")
        until("/always")
        os.write(main, b"/yes\r")
        until("Ran it: hi")
        os.write(main, b"/tabs\r")
        until("CLAUDE CODE")
        # Ctrl+C: what is typed goes and it stays; on a bare line it says
        # how to leave, and a second one leaves
        os.write(main, b"half a line\x03")
        time.sleep(0.5)
        assert p.poll() is None, "Ctrl+C on a typed line left"
        os.write(main, b"\x03")
        until("Ctrl+C again to leave")
        assert p.poll() is None, "one Ctrl+C left"
        os.write(main, b"\x03")
        assert p.wait(10) == 0, "leaving is not a lost connection"
    finally:
        p.kill()
        os.close(main)


@static
def check_the_host_it_goes_to():
    """The setting, this machine's entry of `hosts` over it, and none."""
    import importlib.util
    import socket
    import tempfile
    spec = importlib.util.spec_from_file_location("assistant_remote", SCRIPT)
    sys.dont_write_bytecode = True
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    before = os.environ.get("XDG_CONFIG_HOME")
    with tempfile.TemporaryDirectory(dir=rigmod.tmp_base()) as d:
        os.environ["XDG_CONFIG_HOME"] = d
        try:
            assert m.setting() == ""
            os.makedirs(os.path.join(d, "criticality"))
            for doc, want in (({"assistant": {"remoteHost": "one"}}, "one"),
                              ({"assistant": {"remoteHost": "one"}, "hosts": {socket.gethostname(): {"assistant": {"remoteHost": "two"}}}}, "two"),
                              ({"assistant": {"remoteHost": "one"}, "hosts": {socket.gethostname(): {"bar": {}}}}, "one"),
                              ({"assistant": 3}, "")):
                with open(os.path.join(d, "criticality", "shell.json"), "w") as f:
                    json.dump(doc, f)
                assert m.setting() == want, (doc, m.setting())
        finally:
            if before is None:
                del os.environ["XDG_CONFIG_HOME"]
            else:
                os.environ["XDG_CONFIG_HOME"] = before
