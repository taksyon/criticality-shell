# tools/rig/checks/check_assistant_delivery.py
"""A message sent to the assistant is never lost without a word, and never
sent twice: the shell, or the relay between it and the host, goes at the
worst moment, and what counts is what the fake claude was given.

What is lost in such a moment is a line the shell has written and the host
has not read. The checks bring that about by stopping the relay (SIGSTOP)
before the message is sent, and killing it with the line still unread.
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
from rig import on_rig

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
