# tools/rig/checks/check_assistant_delivery.py
"""A message sent to the assistant is never lost without a word, and never
sent twice: the shell, or the relay between it and the host, goes at the
worst moment, and what counts is what the fake claude was given.

What is lost in such a moment is a line the shell has written and the host
has not read. The checks bring that about by stopping the relay (SIGSTOP)
before the message is sent, and killing it with the line still unread.

And what the relay leaves out on the way back (--lean) is nothing the
shell would have made anything of: the conversation is the same.
"""

import contextlib
import json
import os
import signal
import subprocess
import sys
import time

import check_assistant_host as host
import rig as rigmod
from check_assistant_host import carried, job_files, journal, rows, scene, send, state, stdin_lines, strays
from rig import on_rig, static

RIG = {"config": {"assistant": {"command": host.TEE}}, "group": "assistant-delivery", "timeout": 180}
GONE = os.path.join(rigmod.REPO, "tools", "rig", "checks", "assistant", "python-gone")

BACK = "Assistant.loaded && !Assistant.%s.proc.attaching && !Assistant.%s.replaying"
# the live file as it is on the disk now, read inside the shell
ON_DISK = """(function() {
    const f = root.make('import Quickshell.Io; FileView { blockAllReads: true; printErrors: false; path: "%s" }');
    try { return JSON.parse(f.text()); } catch (e) { return {}; } finally { f.destroy(); }
})()"""


def on_disk(rig):
    return ON_DISK % rig.state_path("assistant-live.json")


def given(rig, since=0):
    """The messages written to claude's stdin: [(uuid, words)]."""
    return [(m["uuid"], m["message"]["content"][-1]["text"]) for m in stdin_lines(rig)[since:] if m.get("type") == "user"]


def once(rig, since, texts):
    """Each of the texts was written to claude's stdin once, in this order,
    each under an id of its own."""
    got = given(rig, since)
    assert [t for _, t in got] == texts, got
    assert len({u for u, _ in got}) == len(texts), got


def relay(rig, key="chat"):
    """The pid of the relay of that tab's job."""
    found = [pid for pid, cmd in strays(rig) if ("assistant-host.py run " in cmd or "assistant-host.py attach " in cmd) and "--key %s " % key in cmd + " " and "setpriv" not in cmd]
    assert len(found) == 1, strays(rig)
    return found[0]


def back(rig, key="chat"):
    rig.wait_probe(BACK % (key, key), True, 20)


def turn(rig, text, key="chat"):
    """Send it, and wait until claude has it."""
    asked = len(rig.claude_calls())
    send(rig, key, text)
    rig.wait_for(lambda: len(rig.claude_calls()) == asked + 1, 15, what="the prompt at claude")
    rig.wait_probe("Assistant.%s.proc.hello" % key, True, 10)


def cut_off(rig, text, shell=True, key="chat"):
    """Send it with the relay stopped, then kill the shell (unless told
    not to) and the relay: the line never reaches the host."""
    pid = relay(rig, key)
    os.kill(pid, signal.SIGSTOP)
    if text is not None:
        send(rig, key, text)
    if shell:
        rig.stop_shell("KILL")
    os.kill(pid, signal.SIGKILL)
    rig.wait_for(lambda: rigmod.start_time(pid) is None, 5, what="the relay to go")
    users = [json.loads(i) for i in journal(rig, key).of("I")]
    assert text is None or text not in [m["message"]["content"][-1]["text"] for m in users if m["type"] == "user"], "the host had the line all the same"


def idle(rig, key="chat"):
    s = state(rig, key)
    return not s["busy"] and not s["running"] and s["later"] == 0 and s["queue"] == []


def slow_reply(text):
    return [["you", text], ["claude", "Idle reply to: " + text]]


def plain_reply(text):
    return [["you", text], ["claude", "Reply to **" + text + "**:\n\n- one\n- two\n\n```python\nprint('hello from the rig')\n```"]]


def check_sent_as_the_shell_dies(rig):
    """A second message sent in a turn, and the shell killed before the
    line got to the host: the next shell sends it, once, after the reply."""
    with scene(rig):
        since = len(stdin_lines(rig))
        turn(rig, "idle 8 first")
        cut_off(rig, "second, cut off")
        rig.start_shell(sync=False)
        back(rig)
        s = state(rig, "chat")
        assert s["busy"] and s["later"] == 1 and s["queue"] == [], s
        rig.wait_for(lambda: len(rows(rig, "chat")) == 4 and idle(rig), 40, what="both replies: %s" % rows(rig, "chat"))
        assert rows(rig, "chat") == slow_reply("idle 8 first") + plain_reply("second, cut off"), rows(rig, "chat")
        once(rig, since, ["idle 8 first", "second, cut off"])


def check_sent_as_the_relay_dies(rig):
    """The same with only the relay killed: the shell takes the job up
    again, and the message still goes, once. A picture too large to be
    kept on file is no different: this shell still has it."""
    with scene(rig):
        for n, (name, text) in enumerate((("", "second, cut off"), (_picture(rig), "look at this"))):
            since = len(stdin_lines(rig))
            before = rows(rig, "chat")
            turn(rig, "idle 7 first")
            if name:
                _attach(rig, name)
            cut_off(rig, text, shell=False)
            rig.wait_for(lambda: state(rig, "chat")["later"] == 1 and not state(rig, "chat")["replaying"], 10, what="the message kept for later: %s" % state(rig, "chat"))
            rig.wait_for(lambda: len(rows(rig, "chat")) == len(before) + 4 and idle(rig), 40, what="both replies")
            shown = text + ("\n⎘ big.png" if name else "")
            assert rows(rig, "chat")[len(before):] == slow_reply("idle 7 first") + [["you", shown]] + plain_reply(text)[1:], rows(rig, "chat")[len(before):]
            once(rig, since, ["idle 7 first", text])


def _picture(rig):
    """A picture over what is kept of a line on file."""
    path = os.path.join(rig.home, "big.png")
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + os.urandom(300 * 1024))
    return path


def _attach(rig, path):
    rig.probe("Assistant.chat.attach(%s)" % json.dumps(path))
    rig.wait_probe("Assistant.chat.attachments.length === 1 && Assistant.chat.reading.length === 0", True, 10)


def check_big_picture_cut_off_is_said(rig):
    """A message with a large picture is not kept whole on file. Lost with
    the shell, the next one says that it may not have been sent, and does
    not send it."""
    with scene(rig):
        since = len(stdin_lines(rig))
        path = _picture(rig)
        turn(rig, "idle 8 first")
        _attach(rig, path)
        cut_off(rig, "look at this")
        kept = carried(rig, "chat")["job"]["sent"]
        assert len(kept) == 1 and "line" not in kept[0], [list(e) for e in kept]
        rig.start_shell(sync=False)
        back(rig)
        rig.wait_for(lambda: idle(rig), 30, what="the turn's end")
        time.sleep(1)
        note = ["note", "may not have been sent: look at this\n⎘ big.png"]
        assert sorted(rows(rig, "chat")) == sorted(slow_reply("idle 8 first") + [note]), rows(rig, "chat")
        once(rig, since, ["idle 8 first"])


@contextlib.contextmanager
def second_relay(rig, key, jid):
    """A relay of the check's own on that job, as the one of a shell that
    is gone would be with a last line still to pass on."""
    p = subprocess.Popen([sys.executable, "-I", host.SCRIPT, "attach", "--key", key, "--id", jid], env=rig.env(),
                         stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        yield p
    finally:
        p.kill()
        p.wait(10)
        p.stdin.close()


def hand(rig, p, line):
    """That line to the host through it, and the journal has it."""
    had = len(journal(rig, "chat").of("I"))
    p.stdin.write(("I " + line + "\n").encode())
    p.stdin.flush()
    rig.wait_for(lambda: len(journal(rig, "chat").of("I")) == had + 1, 10, what="the line in the journal")


def check_late_line_is_not_sent_twice(rig):
    """The line was not lost after all: it reaches the host once the new
    shell has put the message by to send again. Claude gets it once."""
    with scene(rig):
        since = len(stdin_lines(rig))
        turn(rig, "chain 9 first")
        cut_off(rig, "second, late")
        rig.start_shell(sync=False)
        back(rig)
        assert state(rig, "chat")["later"] == 1, state(rig, "chat")
        job = carried(rig, "chat")["job"]
        with second_relay(rig, "chat", job["id"]) as p:
            hand(rig, p, job["later"][0]["line"])
            rig.wait_for(lambda: state(rig, "chat")["queue"] == ["second, late"] and state(rig, "chat")["later"] == 0, 5, what="it to be with claude: %s" % state(rig, "chat"))
        rig.wait_for(lambda: len(rows(rig, "chat")) == 4 and idle(rig), 40, what="both replies: %s" % rows(rig, "chat"))
        time.sleep(1)
        assert rows(rig, "chat") == [["you", "chain 9 first"], ["claude", "Chain reply to: chain 9 first"],
                                     ["you", "second, late"], ["claude", "Chain reply to: second, late"]], rows(rig, "chat")
        once(rig, since, ["chain 9 first", "second, late"])


def check_late_line_and_the_next_shell_gone_too(rig):
    """The same, and the new shell is killed before it saw the line come:
    on file the message still waits, and the journal has it. The shell
    after that one goes by the journal."""
    with scene(rig):
        since = len(stdin_lines(rig))
        turn(rig, "chain 14 first")
        cut_off(rig, "second, late")
        rig.start_shell(sync=False)
        back(rig)
        job = carried(rig, "chat")["job"]
        assert [e["shown"] for e in job["later"]] == ["second, late"] and job["sent"] == [], job
        pid = relay(rig)
        os.kill(pid, signal.SIGSTOP)
        with second_relay(rig, "chat", job["id"]) as p:
            hand(rig, p, job["later"][0]["line"])
        rig.stop_shell("KILL")
        os.kill(pid, signal.SIGKILL)
        assert len(carried(rig, "chat")["job"]["later"]) == 1, carried(rig, "chat")
        rig.start_shell(sync=False)
        back(rig)
        s = state(rig, "chat")
        assert s["queue"] == ["second, late"] and s["later"] == 0, s
        rig.wait_for(lambda: len(rows(rig, "chat")) == 4 and idle(rig), 40, what="both replies: %s" % rows(rig, "chat"))
        time.sleep(1)
        assert [r[1] for r in rows(rig, "chat")] == ["chain 14 first", "Chain reply to: chain 14 first", "second, late", "Chain reply to: second, late"], rows(rig, "chat")
        once(rig, since, ["chain 14 first", "second, late"])


def check_waiting_message_and_a_second_relay_gone(rig):
    """A message that waits for claude to leave, in a shell that came back
    to the job, and then the relay killed as well: it is there once, not
    once for every relay."""
    with scene(rig):
        since = len(stdin_lines(rig))
        turn(rig, "idle 12 first")
        cut_off(rig, "second, cut off")
        rig.start_shell(sync=False)
        back(rig)
        for _ in range(2):
            pid = relay(rig)
            os.kill(pid, signal.SIGKILL)
            rig.wait_for(lambda: relay(rig) != pid, 5, what="another relay")
            back(rig)
            assert state(rig, "chat")["later"] == 1, state(rig, "chat")
        rig.wait_for(lambda: len(rows(rig, "chat")) == 4 and idle(rig), 40, what="both replies: %s" % rows(rig, "chat"))
        time.sleep(1)
        assert rows(rig, "chat") == slow_reply("idle 12 first") + plain_reply("second, cut off"), rows(rig, "chat")
        once(rig, since, ["idle 12 first", "second, cut off"])


def check_job_is_on_file_before_claude_starts(rig):
    """The job is in the live file before its process is started, and a
    message in it before its line is written; so a shell killed in that
    very moment leaves no claude at work that the next knows nothing of,
    and the next says what became of the message."""
    with scene(rig):
        asked = len(rig.claude_calls())
        path = rig.state_path("assistant-live.json")
        got = rig.probe("""(function(c) {
            const seen = [];
            const look = () => seen.push([c.job.id, %s.chat?.job?.id ?? null]);
            c.proc.commandChanged.connect(look);
            c.send("idle 2 first");
            c.proc.commandChanged.disconnect(look);
            c.send("second");
            const w = %s.chat?.job?.sent?.[0];
            return {seen: seen, id: c.queue[0].id, sent: w?.id ?? null, line: (w?.line ?? "") === c.queue[0].line};
        })(Assistant.chat)""" % (on_disk(rig), on_disk(rig)))
        assert len(got["seen"]) == 1 and got["seen"][0][0] == got["seen"][0][1], (got, path)
        assert got["sent"] == got["id"] and got["line"] is True, got
        rig.wait_for(lambda: len(rig.claude_calls()) == asked + 2 and idle(rig), 40, what="both replies")
        # Killed in the same turn of the event loop: the process has been
        # started and has not been given the message
        rig.probe("(function() { Assistant.chat.clear(); Assistant.save(); })()")
        rig.wait_for(lambda: not strays(rig) and not job_files(rig), 15, what="no job left")
        try:
            rig.probe("""(function() {
                Assistant.chat.send("never begun");
                Quickshell.execDetached(["kill", "-9", String(Quickshell.processId)]);
                const t = Date.now();
                while (Date.now() - t < 5000);
            })()""")
        except rigmod.RigError:
            pass
        rig.wait_for(lambda: not rig.shell_pid(), 10, what="the shell to be gone")
        kept = carried(rig, "chat").get("job") or {}
        assert kept.get("first") == "never begun", kept
        time.sleep(1)
        for name in job_files(rig):
            assert name.startswith("chat-%s." % kept["id"]), (name, kept)
        rig.start_shell(sync=False)
        rig.wait_probe("Assistant.loaded && !Assistant.chat.proc.attaching && !Assistant.chat.busy", True, 20)
        assert rows(rig, "chat")[0] == ["you", "never begun"] and len(rows(rig, "chat")) == 2, rows(rig, "chat")
        assert len(rig.claude_calls()) == asked + 2, rig.claude_calls()[asked:]
        assert "stray" not in rig.ipc("assistant", "jobs")


@contextlib.contextmanager
def catching_up(rig):
    """The chat tab in the middle of a long job's journal, for as long as
    the check wants: its relay is stopped there."""
    rig.stop_shell("TERM")
    host.write_long_job(rig)
    rig.start_shell(sync=False)
    rig.wait_for(lambda: rig.probe("Assistant.loaded && Assistant.chat.replaying && Assistant.chat.log.count > 10"), 20, interval=0.01, what="the journal being read")
    pid = relay(rig)
    os.kill(pid, signal.SIGSTOP)
    time.sleep(0.5)
    assert state(rig, "chat")["replaying"], "the journal was read before the relay could be stopped"
    try:
        yield
    finally:
        with contextlib.suppress(OSError):
            os.kill(pid, signal.SIGKILL)


def caught_up(rig):
    back(rig)
    rig.wait_for(lambda: idle(rig), 60, what="the long job caught up with")
    s = state(rig, "chat")
    assert s["rows"] == 300 and s["unseen"], s
    assert rows(rig, "chat")[-1] == ["tool", "make step-1499"], rows(rig, "chat")[-1]


def check_send_while_another_tab_catches_up(rig):
    """A message sent on one tab while another is in the middle of its
    journal, and the shell killed as claude has it: the job is on file, the
    next shell takes it up, and the other tab's is caught up with as well."""
    with scene(rig):
        with catching_up(rig):
            since = len(stdin_lines(rig))
            # (killed any sooner, the relay had not started claude yet, and
            # the next shell only says that the turn is gone)
            turn(rig, "idle 14 on the other tab", key="code")
            rig.stop_shell("KILL")
        job = carried(rig, "code").get("job")
        assert job and job["first"] == "idle 14 on the other tab", carried(rig, "code")
        # (the tab in the middle of its journal as it was before it)
        was = carried(rig, "chat")
        assert was["job"]["id"] == "long1" and was["job"]["base"] == 2 and was["job"]["results"] == 0, was
        assert [r["body"] for r in rig.read_state("assistant.json")["chat"]["log"]] == ["said before", "Answered before."]
        rig.start_shell(sync=False)
        back(rig, "code")
        assert state(rig, "code")["job"] == job["id"], state(rig, "code")
        assert "stray" not in rig.ipc("assistant", "jobs"), rig.ipc("assistant", "jobs")
        rig.wait_for(lambda: idle(rig, "code"), 40, what="the turn's end")
        assert rows(rig, "code") == slow_reply("idle 14 on the other tab"), rows(rig, "code")
        once(rig, since, ["idle 14 on the other tab"])
        caught_up(rig)


def check_reply_while_another_tab_catches_up(rig):
    """A whole turn on one tab while another is in the middle of its
    journal, and the shell killed: the turn is on the conversation. Its
    job is over and its journal gone, so only the state file has it."""
    with scene(rig):
        with catching_up(rig):
            send(rig, "code", "hello meanwhile")
            rig.wait_for(lambda: len(rows(rig, "code")) == 2 and idle(rig, "code"), 20, what="the reply")
            rig.wait_for(lambda: not [n for n in job_files(rig) if n.startswith("code-")], 10, what="the job's files cleared")
            rig.stop_shell("KILL")
        rig.start_shell(sync=False)
        back(rig, "code")
        assert rows(rig, "code") == plain_reply("hello meanwhile"), rows(rig, "code")
        caught_up(rig)


@on_rig(env={"CRITICALITY_PYTHON": GONE}, group="assistant-delivery-gone")
def check_relay_gone_before_it_said_a_word(rig):
    """The relay of a new job killed before it could say that there is one:
    the host is up with the message. The shell looks for it, and does not
    start claude on the message a second time as its own child."""
    flag = os.path.join(rig.run_dir, "relay-gone")
    with scene(rig):
        asked = len(rig.claude_calls())
        since = len(stdin_lines(rig))
        with open(flag, "w"):
            pass
        try:
            send(rig, "chat", "idle 3 all the same")
            rig.wait_for(lambda: len(rig.claude_calls()) > asked, 15, what="the prompt at claude")
            back(rig)
        finally:
            os.unlink(flag)
        assert rig.probe("Assistant.hostFailed") is False and state(rig, "chat")["job"], state(rig, "chat")
        rig.wait_for(lambda: len(rows(rig, "chat")) == 2 and idle(rig), 30, what="the reply")
        assert rows(rig, "chat") == slow_reply("idle 3 all the same"), rows(rig, "chat")
        assert len(rig.claude_calls()) == asked + 1, rig.claude_calls()[asked:]
        once(rig, since, ["idle 3 all the same"])


@on_rig(env={"CRITICALITY_PYTHON": GONE}, group="assistant-delivery-gone")
def check_relay_that_never_catches_up(rig):
    """The relay goes away again and again before the end of the journal:
    what is with claude, or may be past where it was read to, is said, and
    not sent a second time. The next shell finds it all."""
    flag = os.path.join(rig.run_dir, "relay-short")
    with scene(rig):
        over = lambda: [n for n, r in enumerate(journal(rig, "chat")) if r[0] == "O" and '"type": "result"' in r[2]]
        # (the late line in the journal after the first reply, or before it)
        for after in (True, False):
            rig.probe(host.CLEAR)
            rig.wait_for(lambda: not strays(rig) and not job_files(rig), 15, what="no job left")
            since = len(stdin_lines(rig))
            first = "chain 2 first" if after else "chain 5 first"
            turn(rig, first)
            pid = relay(rig)
            os.kill(pid, signal.SIGSTOP)
            send(rig, "chat", "second, late")
            rig.stop_shell("KILL")
            os.kill(pid, signal.SIGKILL)
            job = carried(rig, "chat")["job"]
            if after:
                rig.wait_for(over, 10, what="the first reply")
            with second_relay(rig, "chat", job["id"]) as p:
                hand(rig, p, job["sent"][0]["line"])
            rig.wait_for(lambda: len(over()) == 2, 15, what="the second reply")
            # (as far as the first reply, with the hello)
            with open(flag, "w") as f:
                f.write(str(over()[0] + 2))
            try:
                rig.start_shell(sync=False)
                note = ["note", "may not have been sent: second, late"]
                rig.wait_for(lambda: note in rows(rig, "chat") and not state(rig, "chat")["running"], 20, what="it to be said: %s" % rows(rig, "chat"))
                time.sleep(1.5)
                assert rows(rig, "chat") == [["you", first], ["claude", "Chain reply to: " + first], note], rows(rig, "chat")
                once(rig, since, [first, "second, late"])
            finally:
                os.unlink(flag)
            rig.restart_shell("TERM", sync=False)
            back(rig)
            rig.wait_for(lambda: idle(rig), 20, what="the job's end")
            assert [r[1] for r in rows(rig, "chat")] == [first, "Chain reply to: " + first, "second, late", "Chain reply to: second, late"], rows(rig, "chat")
            once(rig, since, [first, "second, late"])


@static
def check_half_a_line_is_not_passed_on():
    """A shell killed as it writes a long line leaves half of it in the
    pipe: claude is not given that, nor started on it."""
    with host.bench() as b:
        p = b.run("h1", "chain 1 first", stdout=subprocess.DEVNULL)
        host.wait_for(lambda: b.journal("h1").of("I"), 10, "the first message")
        line = ("I " + host.message("x" * 200000, "u-2") + "\n").encode()
        p.stdin.write(line + line[:100000])
        p.stdin.close()
        host.wait_for(lambda: len(b.journal("h1").of("I")) == 2, 10, "the whole line")
        time.sleep(0.5)
        assert [json.loads(i)["uuid"] for i in b.journal("h1").of("I")] == ["u-1", "u-2"]
        p = b.script("run", "--key", "code", "--id", "h2", "--first", "1", "--", sys.executable, "-I", b.fake)
        p.stdin.write(line[:40])
        p.stdin.close()
        assert p.wait(10) == 125 and not b.journal("h2", "code"), p.returncode
        b.call("stop", "--all", "--forget")


@static
def check_host_too_late_begins_nothing():
    """A host that is still not there once a relay has looked for it long
    enough begins nothing after all: the shell has said that the turn is
    gone, and the message may be sent again."""
    with host.bench() as b:
        os.makedirs(b.jobs_dir, mode=0o700)
        with open(os.path.join(b.jobs_dir, "chat-l1.in"), "w") as f:
            f.write(host.message("hello") + "\n")
        p = b.attach("l1")
        p.communicate(timeout=10)
        assert p.returncode == 124, p.returncode
        p = b.script("host", "--key", "chat", "--id", "l1", "--", sys.executable, "-I", b.fake)
        p.communicate(timeout=10)
        time.sleep(1)
        asked = b.asked()
        b.call("stop", "--all", "--forget")
        assert asked == [], asked


def check_long_message_cut_in_the_middle(rig):
    """The shell killed with half of a long message in the relay's pipe:
    claude gets none of it, and the whole of it once, from the next shell."""
    with scene(rig):
        since = len(stdin_lines(rig))
        text = "long " + "y" * 200000
        turn(rig, "idle 7 first")
        pid = relay(rig)
        os.kill(pid, signal.SIGSTOP)
        # (too long for the probe's own argument)
        assert rig.probe("Assistant.chat.send('long ' + 'y'.repeat(200000))") is True
        time.sleep(0.3)
        rig.stop_shell("KILL")
        # (it reads what is in the pipe, and goes: its shell is gone)
        os.kill(pid, signal.SIGCONT)
        rig.wait_for(lambda: rigmod.start_time(pid) is None, 5, what="the relay to go")
        time.sleep(0.5)
        assert len(journal(rig, "chat").of("I")) == 1, [len(i) for i in journal(rig, "chat").of("I")]
        rig.start_shell(sync=False)
        back(rig)
        assert state(rig, "chat")["later"] == 1, state(rig, "chat")
        # (the rows themselves are too long for one answer of the probe)
        rig.wait_for(lambda: state(rig, "chat")["rows"] == 4 and idle(rig), 40, what="both replies: %s" % state(rig, "chat"))
        once(rig, since, ["idle 7 first", text])


def check_sent_in_the_instant_claude_leaves(rig):
    """One message waits for claude to leave, and another is sent after it
    has left and before the next is started: one claude, with both."""
    with scene(rig):
        since = len(stdin_lines(rig))
        asked = len(rig.claude_calls())
        turn(rig, "idle 1 first")
        rig.probe("""(function(c) {
            c.later = [c.make("chain 1 second", [])];
            const then = () => {
                c.proc.exited.disconnect(then);
                c.send("third");
            };
            c.proc.exited.connect(then);
        })(Assistant.chat)""")
        rig.wait_for(lambda: len(rows(rig, "chat")) == 6 and idle(rig), 30, what="three replies: %s" % rows(rig, "chat"))
        assert [r[1] for r in rows(rig, "chat")[2:]] == ["chain 1 second", "Chain reply to: chain 1 second", "third", "Chain reply to: third"], rows(rig, "chat")
        once(rig, since, ["idle 1 first", "chain 1 second", "third"])
        assert len(rig.claude_calls()) == asked + 3, rig.claude_calls()[asked:]


def check_not_sent_before_the_files_are_read(rig):
    """A message sent before the state files are read is refused, as while
    a file is being read, and not started on a job that the live file's
    would take the place of."""
    with scene(rig):
        try:
            rig.probe("Assistant.loaded = false")
            assert rig.probe("[Assistant.chat.send('too soon'), Assistant.chat.receive('too soon'), Assistant.chat.proc.running]") == [False, False, False]
        finally:
            rig.probe("Assistant.loaded = true")
        assert rows(rig, "chat") == []


def check_stopped_turn_in_the_journal(rig):
    """A turn that was stopped, in the journal a shell comes back to. What
    was typed after it, as claude left, is sent; one claude went on to is
    on the conversation as that, not as unsent; one it left behind is said."""
    with scene(rig):
        old = lambda words, uid: ("I", host.message(words, uid))
        head = [old("first", "u-0"), ("O", {"type": "system", "subtype": "init", "session_id": "s-old"})]
        halt = [("I", {"type": "control_request", "request_id": "stop-1", "request": {"subtype": "interrupt"}}),
                ("O", {"type": "result", "subtype": "error_during_execution", "is_error": True, "result": ""})]
        went_on = [("O", {"type": "user", "isReplay": True, "uuid": "u-1", "message": {"role": "user", "content": []}}),
                   ("O", {"type": "system", "subtype": "init", "session_id": "s-old"}),
                   ("O", {"type": "assistant", "message": {"content": [{"type": "text", "text": "Reply to second"}]}}),
                   ("O", {"type": "result", "subtype": "success", "is_error": False, "result": "ok"})]
        end = [("C", ""), ("X", "0")]
        second = {"id": "u-1", "shown": "second", "said": "second", "pics": ""}
        cases = [(head + halt + end, [], [dict(second, line=host.message("second", "u-1"))], ["first", "stopped", "second", "Reply to **second**:"], ["second"]),
                 (head + [old("second", "u-1")] + halt + went_on + end, [second], [], ["first", "stopped", "second", "Reply to second"], []),
                 (head + [old("second", "u-1")] + halt + end, [second], [], ["first", "stopped", "not sent: second"], [])]
        for n, (records, sent, later, want, asked) in enumerate(cases):
            since = len(stdin_lines(rig))
            rig.probe(host.CLEAR)
            rig.stop_shell("TERM")
            at = int(time.time() * 1000) - 60000
            host.write_job(rig, "halt%d" % n, records, at)
            rig.write_state("assistant-live.json", {"chat": {"job": {"id": "halt%d" % n, "base": 0, "first": "first", "at": at, "dir": "", "results": 0, "seen": 0,
                                                                     "always": [], "sent": sent, "later": later}, "unseen": False}})
            rig.start_shell(sync=False)
            rig.wait_probe("Assistant.loaded && !Assistant.chat.proc.attaching", True, 20)
            rig.wait_for(lambda: len(rows(rig, "chat")) == len(want) and idle(rig), 20, what="%s: %s" % (want, rows(rig, "chat")))
            time.sleep(0.5)
            assert [r[1].split("\n")[0] for r in rows(rig, "chat")] == want, (n, rows(rig, "chat"))
            once(rig, since, asked)


def check_stopped_while_catching_up(rig):
    """Stopped in the middle of a journal, which goes with its job: a
    message that has not come by there yet is said."""
    with scene(rig):
        with catching_up(rig):
            rig.probe("(function(c) { c.job.sent = [c.slip(c.make('cut off', []), true)]; c.stop(); })(Assistant.chat)")
            rig.wait_probe("Assistant.chat.job === null", True, 10)
        rig.wait_for(lambda: idle(rig), 15, what="the relay to go")
        said = [r for r in rows(rig, "chat") if r[1].endswith("cut off")]
        assert said == [["note", "may not have been sent: cut off"]], rows(rig, "chat")[-5:]


def check_files_of_an_older_build_are_read(rig):
    """The live file as an older build wrote it: what was sent has no line
    there. One in the journal is on the conversation, one that is not is
    said, and one that waited is sent, once. The same where the journal
    already has the one that waited."""
    with scene(rig):
        for n, late in enumerate((False, True)):
            since = len(stdin_lines(rig))
            rig.probe(host.CLEAR)
            rig.stop_shell("TERM")
            at = int(time.time() * 1000) - 60000
            line = host.message("the one that waited", "u-late")
            records = [("I", host.message("first", "u-0")), ("O", {"type": "system", "subtype": "init", "session_id": "s-old"}), ("I", host.message("second", "u-1"))]
            for words, uid in [("second", "u-1")] + ([("the one that waited", "u-late")] if late else []):
                if uid == "u-late":
                    records.append(("I", line))
                records += [("O", {"type": "user", "isReplay": True, "uuid": uid, "message": {"role": "user", "content": []}}),
                            ("O", {"type": "assistant", "message": {"content": [{"type": "text", "text": "Reply to " + words}]}})]
            records += [("O", {"type": "result", "subtype": "success", "is_error": False, "result": "ok"}), ("C", ""), ("X", "0")]
            host.write_job(rig, "old%d" % n, records, at)
            rig.write_state("assistant-live.json", {"chat": {"job": {
                "id": "old%d" % n, "base": 0, "first": "first", "at": at, "dir": "", "results": 0, "seen": 0, "always": [],
                "sent": [{"id": "u-1", "shown": "second", "said": "second", "pics": ""}, {"id": "u-2", "shown": "third", "said": "third", "pics": ""}],
                "later": [{"id": "u-late", "said": "the one that waited", "pics": "", "shown": "the one that waited", "line": line}]}, "unseen": False},
                "code": {"job": None, "unseen": False}})
            mark = rig.mark()
            rig.start_shell(sync=False)
            rig.wait_probe("Assistant.loaded && !Assistant.chat.proc.attaching", True, 20)
            rig.wait_for(lambda: len(rows(rig, "chat")) == 6 and idle(rig), 30, what="all of it: %s" % rows(rig, "chat"))
            time.sleep(1)
            said = [r[1].split("\n")[0] for r in rows(rig, "chat")]
            old = ["first", "second", "Reply to second"]
            lost = "may not have been sent: third"
            assert said == old + (["the one that waited", "Reply to the one that waited", lost] if late else [lost, "the one that waited", "Reply to **the one that waited**:"]), said
            once(rig, since, [] if late else ["the one that waited"])
            assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_live_file_that_cannot_be_read(rig):
    """A live file that is garbled is left as it is and said, and messages
    are sent all the same; once it reads again it is what the shell has."""
    with scene(rig):
        rig.stop_shell("TERM")
        with open(rig.state_path("assistant-live.json"), "w") as f:
            f.write('{"chat": ')
        rig.start_shell(sync=False)
        rig.wait_probe("Assistant.loaded", True, 20)
        rig.wait_probe("Toasts.toasts.some(t => t.title === \"assistant-live.json can't be read\")", True, 5)
        send(rig, "chat", "hello")
        rig.wait_for(lambda: len(rows(rig, "chat")) == 2 and idle(rig), 20, what="the reply")
        with open(rig.state_path("assistant-live.json")) as f:
            assert f.read() == '{"chat": '
        rig.write_state("assistant-live.json", {})
        rig.wait_for(lambda: carried(rig, "chat") == {"job": None, "unseen": True}, 5, what="the file written again: %s" % carried(rig, "chat"))
        rig.probe("Toasts.toasts = []")


# ---- the lean relay -----------------------------------------------------


def _delta(kind, field, words, index=0, **more):
    """A piece of a block, as the CLI prints one."""
    return {"type": "stream_event", "event": {"type": "content_block_delta", "index": index, "delta": {"type": kind, field: words}},
            "session_id": "s-1", "parent_tool_use_id": None, **more}


def _cli(o):
    """A line as the CLI writes it: no space after a comma or a colon."""
    return json.dumps(o, separators=(",", ":"))


def _start(kind, index=0):
    return {"type": "stream_event", "event": {"type": "content_block_start", "index": index, "content_block": {"type": kind}}, "session_id": "s-1", "parent_tool_use_id": None}


def _stop(index=0):
    return {"type": "stream_event", "event": {"type": "content_block_stop", "index": index}, "session_id": "s-1", "parent_tool_use_id": None}


def _whole(*blocks):
    return {"type": "assistant", "message": {"content": list(blocks)}, "parent_tool_use_id": None}


def _text(words, index=0):
    """A text written in pieces, then whole."""
    return [_start("text", index)] + [_delta("text_delta", "text", w, index) for w in words] + [_whole({"type": "text", "text": "".join(words)}), _stop(index)]


def _tool(ref, name, inp, index=1):
    written = json.dumps(inp)
    pieces = [written[i:i + 7] for i in range(0, len(written), 7)]
    return [_start("tool_use", index)] + [_delta("input_json_delta", "partial_json", p, index) for p in pieces] + [_whole({"type": "tool_use", "id": ref, "name": name, "input": inp}), _stop(index)]


def _result(ref):
    return {"type": "user", "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": ref, "content": "ok"}]}, "parent_tool_use_id": None}


def every_kind():
    """What a conversation can hold, as claude prints it: a text that says
    the same as one before it, tools, thinking, word on how it goes, an
    agent and its own words, a workflow, a second turn, records of a kind
    nobody knows, and a text cut off in the middle."""
    init = {"type": "system", "subtype": "init", "session_id": "s-1", "model": "claude-opus-5-5"}
    phases = [{"type": "workflow_phase", "index": 1, "title": "look"}, {"type": "workflow_phase", "index": 2, "title": "fix"}]
    done = {"type": "workflow_agent", "index": 1, "label": "a", "phaseIndex": 1, "phaseTitle": "look", "state": "done", "startedAt": 1, "durationMs": 5, "tokens": 9}
    over = {"type": "result", "subtype": "success", "is_error": False, "result": "ok"}
    said = [init]
    said += [_start("thinking"), _delta("thinking_delta", "thinking", "Hm."), _delta("signature_delta", "signature", "x" * 50), _whole({"type": "thinking", "thinking": "Hm."}), _stop()]
    said += _text(["The ", "same ", "words \u2622 \U0001f600."])
    said += _tool("t-1", "Bash", {"command": "make \"all\"", "description": "Build it"}) + [_result("t-1")]
    said += _text(["The ", "same ", "words \u2622 \U0001f600."])
    said += _tool("t-2", "Agent", {"subagent_type": "Explore", "description": "look round"})
    said += [{"type": "system", "subtype": "task_started", "task_id": "a1", "tool_use_id": "t-2", "task_type": "local_agent", "description": "look round"},
             # (the agent's own words, in the middle of Claude's)
             _start("text", 2), _delta("text_delta", "text", "Mine, ", 2), _delta("text_delta", "text", "the agent's, ", 2, parent_tool_use_id="t-2"),
             _delta("input_json_delta", "partial_json", "{", 3, parent_tool_use_id="t-2"), _delta("text_delta", "text", "and mine.", 2), _stop(2),
             {"type": "system", "subtype": "task_notification", "task_id": "a1", "tool_use_id": "t-2", "status": "completed", "summary": "looked"}, _result("t-2")]
    said += [_whole({"type": "thinking", "thinking": "Going well."})]
    said[-1]["narration_block_indexes"] = [0]
    said += _tool("t-3", "Workflow", {"script": "x" * 40})
    said += [{"type": "system", "subtype": "task_started", "task_id": "w1", "tool_use_id": "t-3", "task_type": "local_workflow", "description": "two phases", "workflow_name": "wf"},
             {"type": "system", "subtype": "task_progress", "task_id": "w1", "tool_use_id": "t-3", "description": "look: a", "workflow_progress": phases + [done]},
             {"type": "system", "subtype": "task_updated", "task_id": "w1", "patch": {"status": "completed"}},
             {"type": "system", "subtype": "task_notification", "task_id": "w1", "tool_use_id": "t-3", "status": "completed", "summary": "both", "workflow_progress": phases + [done]}, _result("t-3")]
    said += [{"type": "stream_event", "event": {"type": "content_block_delta", "index": 0, "delta": {"type": "one_to_come_delta", "x": 1}}},
             {"type": "one_to_come", "x": 1}, "not JSON at all", over]
    said += [init] + _text(["A second turn."]) + [over, init]
    # (cut off: claude was killed)
    said += [_start("text")] + [_delta("text_delta", "text", w) for w in ("Never ", "to be ", "finished")]
    return [("I", host.message("first", "u-0"))] + [("O", o if isinstance(o, str) else _cli(o)) for o in said] + [("E", "a word on stderr"), ("X", "0")]


@static
def check_lean_relay_leaves_out_what_nobody_reads():
    """--lean: no piece of a tool's input, of thinking or of a signature is
    printed; the rest is, in the journal's order. Caught up with, a text's
    pieces are one, at the time of the first; live they come as they are.
    --from counts the journal's records all the same."""
    unused = ("input_json_delta", "thinking_delta", "signature_delta")

    def kind(text):
        try:
            return json.loads(text)["event"]["delta"]["type"]
        except (ValueError, KeyError, TypeError):
            return ""

    with host.bench() as b:
        os.makedirs(b.jobs_dir, mode=0o700)
        records = every_kind()
        with open(os.path.join(b.jobs_dir, "chat-n1.log"), "w") as f:
            f.writelines("%s %d %s\n" % (k, 1000 + 20 * n, t) for n, (k, t) in enumerate(records))
        with open(os.path.join(b.jobs_dir, "chat-n1.json"), "w") as f:
            json.dump({"proto": 1, "key": "chat", "id": "n1", "pid": 0, "exit": 0, "since": 1}, f)

        def printed(*more):
            out, code = host.finish(b.script("attach", "--key", "chat", "--id", "n1", *more))
            assert code == 0, code
            return [r for r in out if r[0] != "H"]

        whole = printed()
        assert whole == list(b.journal("n1", "chat")) and len(whole) == len(records)
        for start in (0, 1, 20, len(records) - 3):
            thin = printed("--lean", "--from", str(start))
            rest = whole[start:]
            assert not [r for r in thin if kind(r[2]) in unused], thin
            # what is no text's piece is there as it was
            pieces = lambda rs: [r for r in rs if kind(r[2]) == "text_delta"]
            assert [r for r in thin if r not in pieces(thin)] == [r for r in rest if kind(r[2]) not in unused + ("text_delta",)], start
            # and the words are there, in fewer pieces, each at a time one had
            words = lambda rs: "".join(json.loads(r[2])["event"]["delta"]["text"] for r in pieces(rs))
            assert words(thin) == words(rest) and {r[1] for r in pieces(thin)} <= {r[1] for r in pieces(rest)}, start
        thin = printed("--lean")
        assert [json.loads(r[2])["event"]["delta"]["text"] for r in thin if kind(r[2]) == "text_delta"] == [
            "The same words \u2622 \U0001f600.", "The same words \u2622 \U0001f600.", "Mine, ", "the agent's, ", "and mine.", "A second turn.", "Never to be finished"]
        first = [r[1] for r in whole if kind(r[2]) == "text_delta" and json.loads(r[2])["event"]["delta"]["text"] not in ("same ", "words \u2622 \U0001f600.", "to be ", "finished")]
        assert [r[1] for r in thin if kind(r[2]) == "text_delta"] == first, first
        assert ("O", "not JSON at all") in [(r[0], r[2]) for r in thin] and any("one_to_come_delta" in r[2] for r in thin)

        # live: a text's pieces as they come
        p = b.script("run", "--key", "chat", "--id", "n2", "--first", "1", "--lean", "--", sys.executable, "-I", b.fake)
        p.stdin.write(("I " + host.message("stream 2") + "\n").encode())
        host.shut(p)
        out, code = host.finish(p)
        assert code == 0 and len([r for r in out if kind(r[2]) == "text_delta"]) > 30, len(out)
        b.call("stop", "--all", "--forget")


SEEN = """(function(c) {
    const log = [];
    for (let i = 0; i < c.log.count; i++) {
        const r = c.log.get(i);
        log.push([r.role, r.body, r.tag, r.outcome, r.ref, r.at, r.why]);
    }
    return {log: log, agents: c.agents, session: c.session, model: c.runModel, unseen: c.unseen, results: c.proc.results, status: c.status, busy: c.busy};
})(Assistant.chat)"""


def check_lean_relay_is_the_same_conversation(rig):
    """A journal with everything in it, taken by the shell with the lean
    relay and with the whole one: the same rows at the same times, the
    same agents, and as many replies."""
    with scene(rig):
        at = int(time.time() * 1000) - 60000
        got = []
        try:
            for thin in (True, False):
                rig.probe(host.CLEAR)
                rig.wait_for(lambda: not job_files(rig), 15, what="no job left")
                host.write_job(rig, "both1", every_kind(), at)
                rig.probe("Assistant.lean = %s" % json.dumps(thin))
                rig.probe("(function(c) { c.rejoin({job: {id: 'both1', base: 0, first: 'first', at: %d, dir: '', sent: [], results: 0, seen: 0}, unseen: false}); c.reattach(); })(Assistant.chat)" % at)
                rig.wait_probe("!Assistant.chat.proc.attaching && !Assistant.chat.proc.running && Assistant.chat.job === null", True, 15)
                assert ("--lean" in rig.probe("Array.from(Assistant.chat.proc.command)")) is thin
                got.append(rig.probe(SEEN))
        finally:
            rig.probe("Assistant.lean = true")
        # (the end of what claude left undone is told at the time of day)
        for g in got:
            for a in g["agents"]:
                assert a["status"] == "done", a
        for one, two in zip(got[0]["log"], got[1]["log"]):
            assert one[:5] == two[:5] and one[6] == two[6] and (one[5] == two[5] or (one[0] == "note" and one[5] > at + 50000)), (one, two)
        assert len(got[0]["log"]) == len(got[1]["log"]) and len(got[0]["log"]) > 10, got[0]["log"]
        same = [r for r in got[0]["log"] if r[1].startswith("The same words")]
        assert len(same) == 2 and got[0]["log"][-2][1] == "Never to be finished", got[0]["log"]
        assert {k: v for k, v in got[0].items() if k != "log"} == {k: v for k, v in got[1].items() if k != "log"}, got


# ---- how long the shell is held -----------------------------------------


def held(rig, mark):
    """What the shell's own log has of it since that place in it."""
    return [line.split("held the shell ", 1)[1] for line in rig.log_file()[mark:].splitlines() if "held the shell " in line]


def check_hold_is_logged(rig):
    """Work of the assistant's that holds the shell is one line in the log,
    with how long and what, and none of the words; quick work is none."""
    with scene(rig):
        # (thrice at most: on a busy machine anything can be slow once)
        for _ in range(3):
            time.sleep(0.5)
            rig.probe("Assistant.heldTold = {}")
            mark = len(rig.log_file())
            rig.probe("Assistant.save()")
            time.sleep(0.3)
            if not held(rig, mark):
                break
        assert not held(rig, mark), held(rig, mark)
        # A save made slow: a conversation too long for any that is had,
        # on a tab that no pane shows
        try:
            rig.probe("(function(c) { c.opened = true; for (let i = 0; i < 24; i++) c.add('claude', 'zebra '.repeat(500000)); })(Assistant.channel('codee'))")
            rig.probe("Assistant.heldTold = {}")
            mark = len(rig.log_file())
            for _ in range(3):
                rig.probe("Assistant.save()")
            time.sleep(0.3)
            lines = [line for line in held(rig, mark) if line.endswith(": keeping the conversations")]
            assert lines, held(rig, mark)
            times = [int(line.split(" ms: ")[0]) for line in lines]
            # (the same again only when it was longer than the last told)
            assert times[0] > 50 and times == sorted(set(times)), lines
            # The small file as well, though nobody waits for it: written
            # as any call from outside ends, before a timer can get to it
            rig.probe("Assistant.heldTold = {}")
            mark = len(rig.log_file())
            rig.probe("""(function(c) {
                c.job = {id: "slow", base: 0, first: "", sent: [], results: 0, seen: 0};
                c.later = [{id: "u-1", shown: "zebra", said: "", pics: "", line: "z".repeat(3e7)}];
                Assistant.saveLive();
            })(Assistant.channel('codee'))""")
            rig.wait_for(lambda: [line for line in held(rig, mark) if line.endswith(" ms: keeping what is under way")], 5, what="a line in the log: %s" % held(rig, mark))
            rig.probe("(function(c) { c.job = null; c.later = []; Assistant.saveLive(); })(Assistant.channel('codee'))")
            time.sleep(1)
            # Records are counted together, and what is within them is theirs
            rig.probe("Assistant.heldTold = {}")
            mark = len(rig.log_file())
            rig.probe("(function(c) { const t = Date.now(); for (let i = 0; i < 3; i++) { c.record('N ' + t + ' zebra'); c.spent += 30; } })(Assistant.chat)")
            # (told on the next turn of the event loop, which the saves
            # before this can hold up)
            rig.wait_for(lambda: held(rig, mark), 10, what="a line in the log")
            assert len(held(rig, mark)) == 1 and held(rig, mark)[0].endswith(" ms: taking the reply (chat)"), held(rig, mark)
            assert "zebra" not in rig.log_file()
        finally:
            rig.probe("(function(c) { c.job = null; c.clear(); c.opened = false; Assistant.save(); })(Assistant.channel('codee'))")
