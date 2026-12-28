# tools/rig/checks/check_assistant_engines.py
"""Who answers on the assistant's tabs: Claude, Codex or an open model.

State files from before there was any but Claude load as they did, their
conversations Claude's, and with nothing set claude is started exactly as
it was. A tab changes over to another engine only while it is idle; what
was said on it is put away and the tab begins empty; one put away goes on
with the engine it was had with, whatever the settings say since, also over
a restart, in the middle of a turn too. No session of one engine is ever
handed to another, nor kept where a shell from before there were engines
would take it for Claude's. The model picked is each engine's own. A
conversation with an open model is never sent to Anthropic, for its name
either, nor one with an engine this shell does not know.

Codex is the rig's fake one (fake_codex.py) behind the shell's own bridge;
the open model a list of two (checks/assistant/model-server) with the fake
claude behind the shell's own services/assistant-local.py.
"""

import contextlib
import http.server
import importlib.util
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time

from check_assistant_commands import _notes, _open, _type
from check_assistant_tabs import CLEAR, TEE, ch, idle, meta, rows, send, state
from rig import REPO, static

PORT = 18555
RIG = {"group": "assistant-engines", "config": {"assistant": {"command": TEE, "localUrl": "http://127.0.0.1:%d" % PORT}}, "timeout": 240}
SERVER = os.path.join(REPO, "tools", "rig", "checks", "assistant", "model-server")
PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
OWN = {"engine": "claude", "codeEngine": "claude", "codexModel": "", "localModel": "", "localKeyFile": "", "nameModel": ""}


def settle(rig, **assistant):
    """The settings changed, and the shell has them."""
    rig.write_config({"assistant": {"command": TEE, "localUrl": "http://127.0.0.1:%d" % PORT, **OWN, **assistant}})
    for key, value in {**OWN, **assistant}.items():
        rig.wait_probe("Config.assistant.%s" % key, value)


@contextlib.contextmanager
def scene(rig, **assistant):
    settle(rig, **assistant)
    empty(rig)
    mark = rig.mark()
    try:
        yield
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Assistant.channels.forEach(c => { if (c.busy || c.lingering) c.stop(); })")
        rig.wait_probe("Assistant.channels.every(c => c.idle)", True, 20)
        empty(rig)
        settle(rig)


def empty(rig):
    rig.probe("Assistant.channels.forEach(c => { c.clear(); c.pickEngine = ''; c.takePicks({}); c.mode = 'manual'; })")
    rig.probe(CLEAR)


@contextlib.contextmanager
def model_server(rig, key=""):
    p = subprocess.Popen([sys.executable, SERVER, str(rig.shell_pid()), str(PORT), key], stdout=subprocess.PIPE, text=True)
    try:
        assert p.stdout.readline().strip() == "ready", "the model server did not start"
        yield
    finally:
        p.kill()
        p.wait()


def engine(rig, key):
    return rig.probe("(c => [c.engine, c.talkEngine, c.title])(%s)" % ch(key))


def change(rig, key, name):
    return rig.ipc("assistant", "engine", key, name)


def threads(rig, method):
    return [c["params"].get("threadId") for c in rig.codex_calls() if c.get("method") == method]


def option(args, name):
    return args[args.index(name) + 1] if name in args else None


def check_a_state_file_of_before_is_claudes(rig):
    """No word on engines in it: the conversations there and put away are
    Claude's, and go on in their sessions, and the picks are Claude's."""
    said = [{"role": "you", "body": "from before"}, {"role": "claude", "body": "Yes."}]
    with scene(rig):
        home = rig.probe("Assistant.code.directory")
        rig.stop_shell("TERM")
        rig.write_state("assistant.json", {
            "tabs": ["chat", "code"], "tab": "code",
            "chat": {"session": "", "log": [], "prefs": {"model": "haiku", "effort": ""}},
            "code": {"session": "s-old", "dir": home, "log": said, "prefs": {"model": "opus", "effort": "high", "mode": "auto"}},
        })
        rig.write_state("assistant-archive.json", {"chat": [], "code": [{"title": "put away before", "at": 1766500000001, "session": "s-older", "dir": home, "log": said, "tab": "code"}]})
        # (whatever is set now: it was begun with claude)
        rig.write_config({"assistant": {"command": TEE, "localUrl": "http://127.0.0.1:%d" % PORT, **OWN, "codeEngine": "codex"}})
        rig.start_shell(sync=False)
        rig.wait_probe("Assistant.loaded", True, 20)
        assert engine(rig, "code") == ["claude", "claude", "CLAUDE CODE"], engine(rig, "code")
        assert engine(rig, "chat") == ["claude", "", "CLAUDE"], engine(rig, "chat")
        assert rig.probe("(c => [c.session, c.pickModel, c.effort, c.mode])(Assistant.code)") == ["s-old", "opus", "high", "auto"]
        assert rig.probe("Assistant.chat.pickModel") == "haiku"
        assert rows(rig, "code") == [["you", "from before"], ["claude", "Yes."]], rows(rig, "code")
        n = len(rig.claude_calls())
        send(rig, "code", "sess old go on")
        idle(rig, "code")
        args = rig.claude_calls()[n]["args"]
        assert option(args, "--resume") == "s-old" and option(args, "--model") == "opus" and option(args, "--effort") == "high", args
        rig.probe("Assistant.code.resume(0)")
        assert rig.probe("Assistant.code.session") == "s-older" and engine(rig, "code")[:2] == ["claude", "claude"]
        assert not [c for c in rig.codex_calls() if c.get("method", "").startswith(("thread/", "turn/"))], "codex was sent something of it"


def check_claude_is_started_as_before(rig):
    """With nothing set, the command line of both tabs, word for word, and
    nothing kept for the engines but empty keys."""
    with scene(rig):
        for key in ("chat", "code"):
            args = rig.probe("%s.cliArgs()" % ch(key))
            assert args[:9] == [TEE, "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                                "--include-partial-messages", "--replay-user-messages"], args
            assert not any("assistant-local" in a or "assistant-codex" in a for a in args), args
        chat = rig.probe("Assistant.chat.cliArgs()")
        assert option(chat, "--system-prompt").startswith("You are Claude, made by Anthropic, answering in a narrow side panel"), chat
        assert rig.probe("Assistant.newTabWords") == "NEW CLAUDE CODE TAB"
        assert [engine(rig, k)[2] for k in ("chat", "code")] == ["CLAUDE", "CLAUDE CODE"]
        assert rig.probe("Assistant.allClaude") is True
        tabs = rig.ipc("assistant", "tabs")
        assert "claude" not in tabs.split("\n")[0].split("  ")[2:], tabs


def asked(rig, method="turn/start"):
    """The texts codex was given by that call."""
    return [c["params"]["input"][0]["text"] for c in rig.codex_calls() if c.get("method") == method]


def outcomes(rig, key):
    """The rows of tools: [name, how it went]."""
    return rig.probe("(function(l) { const o = []; for (let i = 0; i < l.count; i++) if (l.get(i).role === 'tool') o.push([l.get(i).tag, l.get(i).outcome]); return o; })(%s.log)" % ch(key))


def check_a_turn_with_codex(rig):
    """Through the shell's bridge: the reply once, the command it asks leave
    for on the same question as claude's, the session its own."""
    with scene(rig):
        assert change(rig, "code", "codex") == "set"
        assert engine(rig, "code") == ["codex", "", "CODEX"], engine(rig, "code")
        n = len(rig.claude_calls())
        send(rig, "code", "hello there")
        idle(rig, "code")
        said = rows(rig, "code")
        assert [r[0] for r in said] == ["you", "claude"] and said[1][1].startswith("Reply to **hello there**"), said
        thread = rig.probe("Assistant.code.session")
        assert len(thread) == 36, thread
        send(rig, "code", "ask for it")
        rig.wait_probe("Assistant.code.ask?.tool ?? ''", "Bash", 15)
        rig.probe("Assistant.code.respond(true)")
        idle(rig, "code")
        said = rows(rig, "code")
        assert said[-1] == ["claude", "Ran it: hi"], said
        assert rig.probe("Assistant.code.session") == thread and threads(rig, "thread/resume")[-1] == thread
        assert len(rig.claude_calls()) == n, "claude was sent something of it"


def check_codex_is_refused_leave(rig):
    """Its command is not run, and the turn goes on, or ends without a word
    where codex offers nothing else: no failure of it either way."""
    with scene(rig, codeEngine="codex"):
        for words, last in (("ask for it", ["claude", "Refused: no echo"]), ("ask cancel", None)):
            send(rig, "code", words)
            rig.wait_probe("Assistant.code.ask?.summary ?? ''", "echo hi", 15)
            rig.probe("Assistant.code.respond(false)")
            idle(rig, "code")
            assert outcomes(rig, "code")[-1] == ["Bash", "denied"], outcomes(rig, "code")
            said = rows(rig, "code")
            assert said[-1] == last if last else said[-1][0] == "tool", said
            assert rig.probe("Assistant.code.failed") is False and not [r for r in said if r[0] == "note"], said
            answer = [c["answer"] for c in rig.codex_calls() if "answer" in c][-1]
            assert answer == {"decision": "decline" if last else "cancel"}, answer


def check_codex_asks_for_more_than_a_command(rig):
    """A command that is to run outside the sandbox is asked for by a name
    of its own, with codex's reason: leave given to Bash for good is not
    leave for it. A tool of an MCP server is asked for as itself, on its
    own row; a form of a server's is not put to you as leave."""
    with scene(rig, codeEngine="codex"):
        send(rig, "code", "ask first")
        rig.wait_probe("Assistant.code.ask?.tool ?? ''", "Bash", 15)
        rig.probe("Assistant.code.respond(true, true)")
        idle(rig, "code")
        rig.ipc("assistant", "code")
        rig.wait_probe(PANE + "?.shown ?? false", True)
        # (in manual mode too, where only codex's record tells the two apart)
        for how, name in (("out", "Bash outside the sandbox"), ("script", "Bash, maybe outside the sandbox")):
            send(rig, "code", "ask %s of it" % how)
            rig.wait_probe("Assistant.code.ask?.tool ?? ''", name, 15)
            rig.settle(0.5)
            rig.shot("engines-leave-" + how)
            rig.probe("Assistant.code.respond(false)")
            idle(rig, "code")
        send(rig, "code", "ask it as before")
        idle(rig, "code")
        assert rows(rig, "code")[-1] == ["claude", "Ran it: hi"], "asked again for what ALWAYS was given: %r" % rows(rig, "code")
        assert rig.probe("Assistant.code.setMode('auto'), Assistant.code.mode") == "auto"
        send(rig, "code", "ask again")
        rig.wait_probe("(a => a ? [a.tool, a.summary, a.why] : [])(Assistant.code.ask)", ["Bash outside the sandbox", "echo hi", "to say hi"], 15)
        why = "(function(t) { return t ? [t.visible, t.text, t.truncated] : null; })(root.find(%s, 'objectName', 'leaveWhy'))" % PANE
        rig.wait_probe(why, [True, "to say hi", False], 5)
        rig.settle(0.5)
        rig.shot("engines-leave")
        rig.probe("Assistant.code.respond(true)")
        idle(rig, "code")
        for yes, how, last in ((True, "ok", "Touched it"), (False, "denied", "Refused: not touched")):
            send(rig, "code", "mcp it")
            rig.wait_probe("(a => a ? [a.tool, a.summary, a.why] : [])(Assistant.code.ask)", ["mcp__toy__touch", '{"a":"b"}', ""], 15)
            rig.probe("Assistant.code.respond(%s)" % json.dumps(yes))
            idle(rig, "code")
            assert outcomes(rig, "code")[-1] == ["mcp__toy__touch", how], outcomes(rig, "code")
            assert rows(rig, "code")[-1] == ["claude", last], rows(rig, "code")
        # (Codex deletes files as such, in focus mode's words too)
        assert rig.probe(PANE + ".toolSummary([{tag: 'Delete', body: '/a'}, {tag: 'Edit', body: '/b'}])") == "Deleted 1 file, edited 1 file"
        send(rig, "code", "mcp form")
        idle(rig, "code")
        assert rows(rig, "code")[-1] == ["claude", "Refused: not touched"], rows(rig, "code")
        rig.ipc("assistant", "close")
        rig.wait_probe("Assistant.panes.length", 0)


def check_codex_is_stopped(rig):
    """At once, its turn told to end and no failure; the next message goes
    on in the same thread."""
    with scene(rig, codeEngine="codex"):
        send(rig, "code", "slow 60 stop me")
        rig.wait_for(lambda: "slow 60 stop me" in asked(rig), 15, what="the turn begun")
        rig.wait_probe("Assistant.code.session !== ''", True, 10)
        thread = rig.probe("Assistant.code.session")
        n = len(threads(rig, "turn/interrupt"))
        rig.probe("Assistant.code.stop()")
        idle(rig, "code", 10)
        assert threads(rig, "turn/interrupt")[n:] == [thread], "codex was not told to stop"
        assert rig.probe("Assistant.code.failed") is False, rows(rig, "code")
        assert not [r for r in rows(rig, "code") if r[0] == "claude"], rows(rig, "code")
        send(rig, "code", "go on")
        idle(rig, "code")
        assert rows(rig, "code")[-1][1].startswith("Reply to **go on**"), rows(rig, "code")
        assert rig.probe("Assistant.code.session") == thread and threads(rig, "thread/resume")[-1] == thread


def check_a_message_in_a_turn_of_codexs(rig):
    """It is taken up by the turn under way, once, and shown once."""
    with scene(rig, codeEngine="codex"):
        send(rig, "code", "slow 4 first")
        rig.wait_for(lambda: "slow 4 first" in asked(rig), 15, what="the turn begun")
        send(rig, "code", "and second")
        idle(rig, "code")
        said = rows(rig, "code")
        assert [r[1] for r in said if r[0] == "you"] == ["slow 4 first", "and second"], said
        assert [r[1] for r in said if r[0] == "claude"] == ["Slow reply to: slow 4 first and: and second"], said
        assert asked(rig, "turn/steer")[-1] == "and second" and "and second" not in asked(rig), rig.codex_calls()[-6:]
        assert rig.probe("Assistant.code.queue?.length ?? 0") == 0


def check_a_change_of_engine_puts_the_conversation_away(rig):
    """Refused at work; idle, what was said is in the history as whose it
    is, and the tab begins empty. Taken back, each goes on with its own
    engine and session."""
    with scene(rig):
        send(rig, "code", "slow sess mine")
        rig.wait_probe("Assistant.code.busy", True, 5)
        assert change(rig, "code", "codex").startswith("busy"), "changed over in the middle of a turn"
        assert engine(rig, "code")[0] == "claude"
        idle(rig, "code")
        assert change(rig, "code", "gemini").startswith("no such engine")
        assert change(rig, "codeb", "codex").startswith("no such tab")
        assert change(rig, "code", "codex") == "set"
        assert state(rig, "code")["rows"] == 0 and rig.probe("Assistant.code.session") == ""
        put = rig.probe("Assistant.code.archive[0]")
        assert put["engine"] == "claude" and put["session"] == "s-mine" and len(put["log"]) == 2, put
        send(rig, "code", "to codex")
        idle(rig, "code")
        first = [c for c in rig.codex_calls() if c.get("method", "").startswith("thread/")][-1]
        assert first["method"] == "thread/start", "begun in somebody's session: %r" % first
        thread = rig.probe("Assistant.code.session")
        # the claude one taken back: codex's is put away in its place
        rig.probe("Assistant.code.resume(0)")
        assert engine(rig, "code")[:2] == ["claude", "claude"] and rig.probe("Assistant.code.session") == "s-mine"
        put = rig.probe("Assistant.code.archive[0]")
        assert put["engine"] == "codex" and (put["session"], put["thread"]) == ("", thread), put
        n = len(rig.claude_calls())
        send(rig, "code", "sess mine again")
        idle(rig, "code")
        assert option(rig.claude_calls()[n]["args"], "--resume") == "s-mine"
        # and codex's again, with its thread
        rig.probe("Assistant.code.resume(0)")
        assert engine(rig, "code")[:2] == ["codex", "codex"] and rig.probe("Assistant.code.session") == thread
        send(rig, "code", "and on")
        idle(rig, "code")
        assert threads(rig, "thread/resume")[-1] == thread
        assert all(thread not in json.dumps(c) for c in rig.claude_calls()), "claude was handed a thread of codex's"
        assert all("s-mine" not in json.dumps(c.get("params", {}).get("threadId", "")) for c in rig.codex_calls()), "codex was handed a session of claude's"


def check_a_change_that_would_lose_the_conversation_is_refused(rig):
    """The history's file can't be read, so nothing can be put away: the
    engine stays, and the conversation with it."""
    path = os.path.join(rig.dir, "state", "criticality", "assistant-archive.json")
    with scene(rig):
        send(rig, "code", "sess kept here")
        idle(rig, "code")
        rig.probe("Assistant.save()")
        rig.stop_shell("TERM")
        with open(path, "w") as f:
            f.write('{"chat": [{"title": "mend me"')
        rig.start_shell(sync=False)
        try:
            rig.wait_probe("Assistant.loaded && Assistant.archiveStore.broken !== ''", True, 20)
            assert "can't be read" in change(rig, "code", "codex")
            assert engine(rig, "code")[:2] == ["claude", "claude"] and len(rows(rig, "code")) == 2, rows(rig, "code")
            assert rig.probe("Assistant.code.session") == "s-kept"
        finally:
            rig.write_state("assistant-archive.json", {"chat": [], "code": []})
            rig.wait_probe("Assistant.archiveStore.broken", "", 10)
        assert change(rig, "code", "codex") == "set"
        assert rig.probe("Assistant.code.archive.map(a => a.session)") == ["s-kept"]


def check_a_long_turn_is_put_away_too(rig):
    """A turn of so many rows that the message it began with is no longer
    among those kept: another engine picked, or a new conversation, puts it
    away all the same, with its session. Nothing but the panel's own notes
    is nothing to put away."""
    log = [{"role": "tool", "tag": "Bash", "body": "ls %d" % i, "outcome": "ok"} for i in range(299)] + [{"role": "claude", "body": "All **done**.\nAt last."}]
    with scene(rig):
        home = rig.probe("Assistant.code.directory")
        rig.stop_shell("TERM")
        rig.write_state("assistant.json", {
            "tabs": ["chat", "code"], "tab": "code",
            "code": {"session": "", "thread": "th-long", "engine": "codex", "dir": home, "first": 40, "log": log, "prefs": {"engine": "codex"}},
        })
        rig.write_state("assistant-archive.json", {"chat": [], "code": []})
        rig.start_shell(sync=False)
        rig.wait_probe("Assistant.loaded", True, 20)
        assert rig.probe("(c => [c.engine, c.session, c.log.count])(Assistant.code)") == ["codex", "th-long", 300]
        assert change(rig, "code", "claude") == "set"
        assert rig.probe("(c => [c.engine, c.session, c.log.count])(Assistant.code)") == ["claude", "", 0]
        put = rig.probe("Assistant.code.archive.map(a => [a.title, a.engine, a.thread, a.log.length])")
        assert put == [["All **done**.", "codex", "th-long", 300]], put
        rig.probe("Assistant.code.resume(0)")
        assert rig.probe("(c => [c.engine, c.session, c.log.count])(Assistant.code)") == ["codex", "th-long", 300]
        rig.probe("(c => { c.clear(); c.add('note', 'a word of the panel'); c.reset(); })(Assistant.code)")
        assert rig.probe("[Assistant.code.archive.length, Assistant.code.log.count]") == [0, 0]


def check_an_engine_this_shell_does_not_know(rig):
    """A later shell's conversation: read, never sent to Anthropic for a
    name, and kept and put away as whose it is, with its session; the next
    message begins one of its own."""
    log = [{"role": "you", "body": "secret for gemini"}, {"role": "claude", "body": "Kept."}]
    whose = {"engine": "gemini", "session": "", "thread": "g-1"}
    with scene(rig, nameModel="haiku"):
        home = rig.probe("Assistant.code.directory")
        for by in ("reset", "send"):
            rig.stop_shell("TERM")
            rig.write_state("assistant.json", {"tabs": ["chat", "code"], "tab": "code", "code": {**whose, "dir": home, "log": log}})
            rig.write_state("assistant-archive.json", {"chat": [], "code": []})
            rig.start_shell(sync=False)
            rig.wait_probe("Assistant.loaded", True, 20)
            assert rows(rig, "code") == [["you", "secret for gemini"], ["claude", "Kept."]] and rig.probe("Assistant.code.session") == ""
            rig.probe("Assistant.save()")
            kept = rig.wait_for(lambda: (rig.read_state("assistant.json") or {}).get("code"), 5, what="the tab kept")
            assert {k: kept.get(k) for k in whose} == whose, kept
            n = len(rig.claude_calls())
            if by == "reset":
                rig.probe("Assistant.code.reset()")
                rig.settle(1.5)
                assert len(rig.claude_calls()) == n, "sent to claude: %r" % rig.claude_calls()[n:]
            else:
                send(rig, "code", "sess fresh start")
                idle(rig, "code")
                calls = rig.claude_calls()[n:]
                assert len(calls) == 1 and "--resume" not in calls[0]["args"] and "secret" not in json.dumps(calls), calls
                assert [r[0] for r in rows(rig, "code")] == ["you", "claude"] and rig.probe("Assistant.code.session") == "s-fresh", rows(rig, "code")
            put = rig.probe("Assistant.code.archive.map(a => ({engine: a.engine, session: a.session, thread: a.thread}))")
            assert put == [whose], put


def check_a_thread_codex_cannot_open_for_now(rig):
    """Its config is in the way: said, and the thread kept, so that it goes
    on once that is put right. Only one that is gone is let go of."""
    flag = os.path.join(rig.dir, "codex-unconfigured")
    with scene(rig, codeEngine="codex"):
        send(rig, "code", "hello")
        idle(rig, "code")
        thread = rig.probe("Assistant.code.session")
        kept = rig.wait_for(lambda: ((rig.read_state("assistant.json") or {}).get("code") or {}).get("log") and rig.read_state("assistant.json")["code"], 5, what="the tab kept")
        assert (kept["session"], kept["thread"], kept["engine"]) == ("", thread, "codex"), "an older shell would hand claude codex's thread: %r" % kept
        open(flag, "w").close()
        try:
            send(rig, "code", "and now")
            idle(rig, "code")
            assert "no longer configured" in rows(rig, "code")[-1][1], rows(rig, "code")
            assert rig.probe("Assistant.code.session") == thread, "the thread is lost"
        finally:
            os.unlink(flag)
        send(rig, "code", "once more")
        idle(rig, "code")
        assert rows(rig, "code")[-1][1].startswith("Reply to **once more**") and threads(rig, "thread/resume")[-1] == thread, rows(rig, "code")
        rig.probe("Assistant.code.session = '00000000-0000-0000-0000-000000000000'")
        send(rig, "code", "to nobody")
        idle(rig, "code")
        assert rig.probe("Assistant.code.session") == "", rows(rig, "code")


def check_a_changed_setting_moves_no_conversation(rig):
    with scene(rig):
        send(rig, "code", "sess stay")
        idle(rig, "code")
        settle(rig, codeEngine="codex", engine="codex")
        assert engine(rig, "code")[:2] == ["claude", "claude"], engine(rig, "code")
        assert engine(rig, "chat") == ["codex", "", "CODEX CHAT"], "a tab with nothing on it follows the setting"
        n = len(rig.claude_calls())
        send(rig, "code", "sess stay on")
        idle(rig, "code")
        assert option(rig.claude_calls()[n]["args"], "--resume") == "s-stay"
        # a new conversation there is as set
        rig.probe("Assistant.code.reset()")
        assert engine(rig, "code") == ["codex", "", "CODEX"], engine(rig, "code")
        # (anything it does not know is claude)
        settle(rig, codeEngine="somebody", engine="claude")
        assert engine(rig, "code") == ["claude", "", "CLAUDE CODE"], engine(rig, "code")


def check_a_codex_turn_outlives_the_shell(rig):
    """Stopped and killed in the middle of one: the same turn, once, and the
    tab is codex's still."""
    with scene(rig):
        assert change(rig, "code", "codex") == "set"
        for sig in ("TERM", "KILL"):
            text = "slow 7 " + sig.lower()
            send(rig, "code", text)
            rig.wait_for(lambda: meta(rig, "code"), 10, what="the job on record")
            rig.wait_probe("Assistant.code.session !== ''", True, 10)
            job = meta(rig, "code")
            rig.restart_shell(sig, sync=False)
            rig.wait_probe("Assistant.loaded && !%s.proc.attaching && !%s.replaying" % (ch("code"), ch("code")), True, 20)
            assert engine(rig, "code") == ["codex", "codex", "CODEX"], engine(rig, "code")
            s = state(rig, "code")
            assert s["busy"] and s["job"] == job["id"], s
            idle(rig, "code", 30)
            said = rows(rig, "code")
            assert said[-2:] == [["you", text], ["claude", "Slow reply to: " + text]], said
        assert len(said) == 4, said
        assert asked(rig)[-2:] == ["slow 7 term", "slow 7 kill"], "a turn was asked for twice"


def check_picks_are_each_engines_own(rig):
    with scene(rig):
        rig.probe("(c => { c.setModel('opus'); c.effort = 'high'; })(Assistant.code)")
        assert change(rig, "code", "codex") == "set"
        rig.probe("Assistant.askEngine('codex', true)")
        rig.wait_probe("Assistant.code.models", ["", "fake-large", "fake-small"], 15)
        picked = "(c => [c.pickModel, c.effort])(Assistant.code)"
        assert rig.probe(picked) == ["", ""], "claude's pick on codex: %r" % rig.probe(picked)
        rig.probe("(c => { c.setModel('fake-large'); c.effort = 'xhigh'; })(Assistant.code)")
        assert "xhigh" in rig.probe("Assistant.code.efforts")
        # an effort the smaller one has not goes
        rig.probe("Assistant.code.setModel('fake-small')")
        assert rig.probe("Assistant.code.efforts") == ["", "low", "medium"] and rig.probe(picked) == ["fake-small", ""], rig.probe(picked)
        rig.probe("(c => { c.effort = 'medium'; Assistant.save(); })(Assistant.code)")
        kept = rig.wait_for(lambda: (rig.read_state("assistant.json") or {}).get("code", {}).get("prefs"), 5, what="the prefs kept")
        assert kept["model"] == "opus" and kept["effort"] == "high", "an older shell would read codex's pick as claude's: %r" % kept
        rig.restart_shell("TERM", sync=False)
        rig.wait_probe("Assistant.loaded", True, 20)
        assert engine(rig, "code")[0] == "codex" and rig.probe(picked) == ["fake-small", "medium"], rig.probe(picked)
        send(rig, "code", "with these")
        idle(rig, "code")
        turn = [c["params"] for c in rig.codex_calls() if c.get("method") == "turn/start"][-1]
        assert turn.get("effort") == "medium", turn
        assert [c["params"] for c in rig.codex_calls() if c.get("method") == "thread/start"][-1].get("model") == "fake-small"
        assert change(rig, "code", "claude") == "set"
        assert rig.probe(picked) == ["opus", "high"], rig.probe(picked)


def check_codex_signed_out(rig):
    """Only codex is: the pane says how to sign in, claude goes on; and
    asked again, it is found signed in."""
    flag = os.path.join(rig.dir, "codex-signed-out")
    with scene(rig):
        assert change(rig, "code", "codex") == "set"
        send(rig, "code", "unauthorized now")
        idle(rig, "code")
        assert any("codex login" in r[1] for r in rows(rig, "code")), rows(rig, "code")
        assert rig.probe("[Assistant.codexSignedIn, Assistant.signedIn, Assistant.code.ready, Assistant.chat.ready]") == [False, True, False, True]
        open(flag, "w").close()
        try:
            rig.probe("Assistant.check('codex')")
            rig.wait_probe("Assistant.codexWhy.includes('codex login')", True, 15)
            assert rig.probe("Assistant.codexSignedIn") is False
        finally:
            os.unlink(flag)
        rig.probe("Assistant.check('codex')")
        rig.wait_probe("Assistant.codexSignedIn && Assistant.code.ready", True, 15)


def check_codex_that_is_not_there(rig):
    with scene(rig, codexCommand="no-such-codex", codeEngine="codex"):
        rig.probe("Assistant.askEngine('codex', true)")
        rig.wait_probe("Assistant.codexInstalled", False, 15)
        assert rig.probe("[Assistant.installed, Assistant.code.ready]") == [True, False]
    rig.write_config({"assistant": {"command": TEE, "localUrl": "http://127.0.0.1:%d" % PORT, **OWN, "codexCommand": "codex"}})
    rig.wait_probe("Assistant.codexCommand", "codex")
    assert rig.probe("Assistant.codexInstalled") is True, "still not there with another command"


def check_an_open_model(rig):
    """The claude CLI behind the wrapper: on the server's first model or the
    one set, the six tools; and its key is read, never said."""
    secret = "rig-secret-key"
    path = os.path.join(rig.dir, "model-key")
    with open(path, "w") as f:
        f.write(secret + "\n")
    with scene(rig, codeEngine="local", localKeyFile=path), model_server(rig, secret):
        assert engine(rig, "code") == ["local", "", "LOCAL CODE"], engine(rig, "code")
        rig.probe("Assistant.askEngine('local', true)")
        rig.wait_probe("Assistant.code.models", ["", "open-one", "open/two"], 15)
        assert rig.probe("Assistant.localUp") is True
        n = len(rig.claude_calls())
        send(rig, "code", "sess here hello")
        idle(rig, "code")
        args = rig.claude_calls()[n]["args"]
        assert option(args, "--model") == "open-one" and option(args, "--tools") == "Bash,Read,Edit,Write,Glob,Grep", args
        assert "--effort" not in args and secret not in json.dumps(args), args
        assert rows(rig, "code")[-1][0] == "claude", rows(rig, "code")
        rig.probe("Assistant.code.setModel('open/two')")
        assert rig.probe("Assistant.code.modelName") == "two"
        send(rig, "code", "sess here more")
        idle(rig, "code")
        args = rig.claude_calls()[-1]["args"]
        assert option(args, "--model") == "open/two" and option(args, "--resume") == "s-here", args
        assert secret not in rig.log()


def check_a_dead_model_server(rig):
    """Nothing answers: said on the empty tab and by a send, which is not
    blocked; nothing of claude's is marked for it."""
    with scene(rig, engine="local"):
        rig.ipc("assistant", "chat")
        rig.wait_probe(PANE + "?.shown ?? false", True)
        rig.wait_probe("Assistant.localUp", False, 15)
        assert rig.probe("Assistant.chat.ready") is True, "a send is blocked"
        rig.settle(0.5)
        rig.shot("engines-local-down")
        n = len(rig.claude_calls())
        send(rig, "chat", "anybody")
        idle(rig, "chat")
        assert "no model server answers at http://127.0.0.1:%d" % PORT in rows(rig, "chat")[-1][1], rows(rig, "chat")
        assert len(rig.claude_calls()) == n and rig.probe("[Assistant.installed, Assistant.signedIn]") == [True, True]
        rig.ipc("assistant", "close")
        rig.wait_probe("Assistant.panes.length", 0)


def check_an_open_models_conversation_is_named_at_home(rig):
    """The namer: an open model's by the wrapper, on the model server, and
    by nobody where that is down; codex's by nobody; claude's by the claude
    CLI as before."""
    with scene(rig, nameModel="haiku"), model_server(rig):
        assert change(rig, "chat", "local") == "set"
        send(rig, "chat", "private words")
        idle(rig, "chat")
        n = len(rig.claude_calls())
        rig.probe("Assistant.chat.reset()")
        rig.wait_for(lambda: len(rig.claude_calls()) > n, 15, what="the namer")
        rig.settle(0.5)
        named = rig.claude_calls()[n:]
        assert len(named) == 1 and "private words" in named[0]["text"], named
        assert option(named[0]["args"], "--model") == "open-one", "sent to claude for a name: %r" % named[0]["args"]
        assert option(named[0]["args"], "--system-prompt").startswith("You give conversations short names"), named[0]["args"]
        assert change(rig, "chat", "codex") == "set"
        send(rig, "chat", "for codex alone")
        idle(rig, "chat")
        n = len(rig.claude_calls())
        rig.probe("Assistant.chat.reset()")
        rig.settle(1.5)
        assert len(rig.claude_calls()) == n, rig.claude_calls()[n:]
        assert change(rig, "chat", "claude") == "set"
        send(rig, "chat", "for claude")
        idle(rig, "chat")
        n = len(rig.claude_calls())
        rig.probe("Assistant.chat.reset()")
        rig.wait_for(lambda: len(rig.claude_calls()) > n, 15, what="claude's namer")
        assert option(rig.claude_calls()[n]["args"], "--model") == "haiku", rig.claude_calls()[n]["args"]
        with_server = rig.probe("Assistant.chat.archive.map(a => a.engine)")
        assert with_server == ["claude", "codex", "local"], with_server
    with scene(rig, nameModel="haiku"):
        with model_server(rig):
            assert change(rig, "chat", "local") == "set"
            send(rig, "chat", "private words again")
            idle(rig, "chat")
        # (the server is gone now)
        n = len(rig.claude_calls())
        rig.probe("Assistant.chat.reset()")
        rig.settle(2)
        assert len(rig.claude_calls()) == n, "claude was asked for the name of an open model's: %r" % rig.claude_calls()[n:]
        assert rig.probe("Assistant.rowTitle(Assistant.chat.archive[0])") == "private words again"


def check_codex_chat_has_no_tools(rig):
    with scene(rig, engine="codex"):
        args = rig.probe("Assistant.chat.cliArgs()")
        assert "--chat" in args and "--permission-mode" not in args, args
        assert option(args, "--instructions").startswith("You are Codex, OpenAI's assistant, answering"), args
        # a turn there: by the setting alone, the model without its tools,
        # the user's servers out, nothing asked
        send(rig, "chat", "ask for nothing")
        idle(rig, "chat")
        assert rows(rig, "chat")[-1][0] == "claude" and engine(rig, "chat") == ["codex", "codex", "CODEX CHAT"], rows(rig, "chat")
        begun = [c for c in rig.codex_calls() if c.get("method") == "thread/start"][-1]
        assert any(a.startswith("model_catalog_json=") for a in begun["args"]), begun["args"]
        assert begun["params"]["approvalPolicy"] == "never" and begun["params"]["sandbox"] == "read-only", begun["params"]
        assert begun["params"]["baseInstructions"].startswith("You are Codex"), begun["params"]
        own = begun["params"]["config"]
        assert own["features"]["shell_tool"] is False and own["mcp_servers"] == {"fake": {"enabled": False}} and own["web_search"] == "disabled", own
        rig.probe("Assistant.code.pickEngine = 'codex'")
        assert "--chat" not in rig.probe("Assistant.code.cliArgs()")
        # and no /btw, said on the card
        rig.probe("Assistant.code.aside.ask('what of it')")
        card = rig.probe("Assistant.code.aside.asked")
        assert len(card) == 1 and card[0]["error"].startswith("Codex has no way"), card
        assert rig.probe("Assistant.code.hasAgents || Assistant.code.hasCommands") is False
        assert rig.probe("Assistant.code.ultracodeAvailable") == 0


def check_engine_is_a_command(rig):
    """/engine: alone the model menu, whose head it is; with a name that one,
    what was said put away; with none of theirs a word, and the draft left."""
    with scene(rig):
        try:
            _open(rig)
            _type(rig, "/engine")
            rig.key("Return")
            rig.wait_probe("[%s.menu, %s.draft()]" % (PANE, PANE), ["model", ""], 5)
            rig.key("Escape")
            rig.wait_probe(PANE + ".menu", "", 5)
            send(rig, "code", "sess typed said here")
            idle(rig, "code")
            _type(rig, "/engine codex")
            rig.key("Return")
            rig.wait_probe("[Assistant.code.engine, %s.draft(), Assistant.code.log.count]" % PANE, ["codex", "", 0], 5)
            put = rig.probe("Assistant.code.archive[0]")
            assert put["engine"] == "claude" and put["session"] == "s-typed", put
            _type(rig, "/engine gemini")
            rig.key("Return")
            rig.wait_for(lambda: _notes(rig) or None, 5, what="the word on an engine there is not")
            assert _notes(rig) == ["note: no such engine: gemini (claude codex local)"], _notes(rig)
            assert rig.probe("[Assistant.code.engine, %s.draft()]" % PANE) == ["codex", "/engine gemini"]
        finally:
            rig.probe("(%s?.entry.clear(), true)" % PANE)
            rig.ipc("assistant", "close")
            rig.wait_probe("Assistant.panes.length", 0)


def check_engine_is_picked_on_the_menu(rig):
    with scene(rig):
        rig.ipc("assistant", "code")
        rig.wait_probe(PANE + "?.shown && " + PANE + ".tab === 'code'", True)
        rig.settle(0.5)
        rig.probe(PANE + ".toggleMenu('model')")
        rig.wait_probe(PANE + ".menu", "model")
        rig.settle(0.3)
        rig.shot("engines-menu")
        done = rig.probe("""(function(p) { const m = root.find(p, 'objectName', 'bankMenu');
            const at = m.items.findIndex(i => /codex/i.test(i.label) && !i.head); if (at < 0) return false; m.picked(at); return true; })(%s)""" % PANE)
        assert done, "no codex on the menu"
        rig.wait_probe("Assistant.code.engine", "codex")
        rig.wait_probe("Assistant.codexModels.length", 2, 15)
        rig.settle(0.3)
        rig.shot("engines-codex")
        rig.ipc("assistant", "close")
        rig.wait_probe("Assistant.panes.length", 0)


class _Models(http.server.BaseHTTPRequestHandler):
    """Three models: with room for 32,768 tokens as llama-server says it, for
    200,000 as vLLM does, and one it says nothing of."""

    def do_GET(self):
        body = json.dumps({"data": [{"id": "small", "meta": {"n_ctx": 32768}}, {"id": "big", "max_model_len": 200000}, {"id": "mute", "meta": None}]}).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_args):
        pass


@static
def check_the_wrapper_of_an_open_model():
    """services/assistant-local.py alone, with a command that says what it
    was given: nothing of the user's own Claude in its environment, the
    server and the model put in, and the CLI told how much room the model
    has (it takes one it does not know for one of a million tokens, and
    would never sum a long conversation up)."""
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), _Models)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = "http://127.0.0.1:%d" % server.server_port
    script = os.path.join(REPO, "services", "assistant-local.py")
    try:
        with tempfile.TemporaryDirectory(prefix="crit-local-") as d:
            tell = os.path.join(d, "tell")
            with open(tell, "w") as f:
                f.write("#!%s -I\nimport json, os, sys\nlayer = json.load(open(sys.argv[sys.argv.index('--settings') + 1]))\n"
                        "print(json.dumps([sys.argv[1:], {k: v for k, v in os.environ.items() if k.startswith(('ANTHROPIC', 'CLAUDE'))}, layer]))\n" % sys.executable)
            os.chmod(tell, 0o755)

            def run(*args, at=url):
                env = {"PATH": os.environ.get("PATH", ""), "HOME": d, "ANTHROPIC_API_KEY": "mine", "CLAUDE_CODE_OAUTH_TOKEN": "mine", "CLAUDE_CODE_USE_BEDROCK": "1"}
                return subprocess.run([sys.executable, script, "--url", at, "--config-dir", d + "/own", *args, "--", tell, "-p"], env=env, stdin=subprocess.DEVNULL,
                                      stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=30)

            for model, size, reply in (("", "42492", "8192"), ("big", "200000", None), ("mute", None, None), ("not-listed", None, None)):
                r = run(*(["--model", model] if model else []))
                assert r.returncode == 0, r.stderr
                args, env, layer = json.loads(r.stdout)
                assert layer["skipWebFetchPreflight"] is True, "Anthropic is asked about each page's host: %r" % layer
                assert option(args, "--model") == (model or "small") and args[-1] == "-p", args
                assert "mine" not in r.stdout and "CLAUDE_CODE_USE_BEDROCK" not in env, env
                assert env["ANTHROPIC_BASE_URL"] == url and env["CLAUDE_CONFIG_DIR"] == d + "/own", env
                for given in (env, layer["env"]):
                    assert (given.get("CLAUDE_CODE_MAX_CONTEXT_TOKENS"), given.get("CLAUDE_CODE_MAX_OUTPUT_TOKENS")) == (size, reply), (model, given)
    finally:
        server.shutdown()
        server.server_close()
    r = subprocess.run([sys.executable, script, "--url", url, "--", "true"], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=30)
    assert (r.returncode, r.stderr.strip()) == (1, "no model server answers at " + url), r
    # one that sends a little at a time has no longer than one that is silent
    with socket.create_server(("127.0.0.1", 0)) as slow:
        def drip():
            c = slow.accept()[0]
            with c, contextlib.suppress(OSError):
                c.sendall(b"HTTP/1.0 200 OK\r\n\r\n")
                for _ in range(40):
                    c.sendall(b" ")
                    time.sleep(0.5)
        threading.Thread(target=drip, daemon=True).start()
        url = "http://127.0.0.1:%d" % slow.getsockname()[1]
        began = time.monotonic()
        r = subprocess.run([sys.executable, script, "--url", url, "--", "true"], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=30)
        assert (r.returncode, r.stderr.strip()) == (1, "no model server answers at " + url) and time.monotonic() - began < 8, (r, time.monotonic() - began)


BRIDGE = os.path.join(REPO, "services", "assistant-codex.py")


@contextlib.contextmanager
def bridge_alone():
    """The bridge on the fake codex, with no shell. Gives (dir, talk):
    talk(message, mode, ...) sends one, refuses all it is asked, and says
    (what it was asked: [name, input], status, stderr)."""
    with tempfile.TemporaryDirectory(prefix="crit-codex-") as d:
        work = os.path.join(d, "home", "work")
        os.makedirs(work)
        shutil.copy(os.path.join(REPO, "tools", "rig", "fake_codex.py"), d)
        codex = os.path.join(d, "codex")
        with open(codex, "w") as f:
            f.write("#!/bin/sh\nexec %s %s/fake_codex.py \"$@\"\n" % (sys.executable, d))
        os.chmod(codex, 0o755)
        env = {**os.environ, "HOME": os.path.join(d, "home"), "XDG_CACHE_HOME": os.path.join(d, "cache")}

        def talk(message, mode="manual", *args):
            p = subprocess.Popen([sys.executable, BRIDGE, "--command", codex, "--permission-mode", mode, *args], cwd=work, env=env, text=True,
                                 stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            late = threading.Timer(30, p.kill)
            late.start()
            try:
                asks = []
                with contextlib.suppress(BrokenPipeError):
                    p.stdin.write(json.dumps({"type": "user", "uuid": "u", "message": {"role": "user", "content": message}}) + "\n")
                    p.stdin.flush()
                for line in p.stdout:
                    m = json.loads(line)
                    if m["type"] == "control_request":
                        asks.append([m["request"]["tool_name"], m["request"]["input"]])
                        p.stdin.write(json.dumps({"type": "control_response", "response": {"subtype": "success", "request_id": m["request_id"], "response": {"behavior": "deny"}}}) + "\n")
                        p.stdin.flush()
                    elif m["type"] == "result":
                        p.stdin.close()
                return asks, p.wait(), p.stderr.read()
            finally:
                late.cancel()
                p.kill()
                p.wait()
                p.stdout.close()
                p.stderr.close()

        yield d, talk


@static
def check_what_the_bridge_to_codex_asks_for():
    """What is asked about is what is run: outside the sandbox, or maybe,
    by names of their own, and the folder where it is not the tab's. A
    change of files outside the folder or to a guarded place of it is asked
    for with edits accepted too, by a name that ALWAYS for an ordinary one
    does not cover."""
    with bridge_alone() as (d, talk):
        for message, name, command in (("ask it", "Bash", "echo hi"), ("ask out it", "Bash outside the sandbox", "echo hi"),
                                       ("ask script it", "Bash, maybe outside the sandbox", "echo hi"), ("ask there it", "Bash", "cd /usr; echo hi"),
                                       ("ask within it", "Bash", "echo hi"), ("ask escape it", "Bash outside the sandbox", "echo hi")):
            asks, status, err = talk(message)
            assert status == 0 and [(a[0], a[1]["command"]) for a in asks] == [(name, command)], (message, asks, status, err)
        for message, mode, names in (("edit it", "manual", ["Edit"]), ("edit it", "acceptEdits", []), ("edit outside it", "manual", ["Edit outside the folder"]),
                                     ("edit outside it", "acceptEdits", ["Edit outside the folder"]), ("edit hook it", "manual", ["Edit in a guarded place"]),
                                     ("edit hook it", "acceptEdits", ["Edit in a guarded place"])):
            asks, status, err = talk(message, mode)
            assert status == 0 and [a[0] for a in asks] == names, (message, mode, asks, status, err)
        # and the places themselves
        spec = importlib.util.spec_from_file_location("assistant_codex", BRIDGE)
        codex = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(codex)
        # a script of the model's: what it runs, or that it can't be told
        for script, runs in (('text(await tools.exec_command({cmd:"ls -la"}))', [("ls -la", True)]),
                             ("const r = await tools.exec_command({cmd: 'echo \\'a\\'', workdir: \"/usr\", login: true,}); text(r.output)", [("echo 'a'", True)]),
                             ('// both\nawait Promise.all([tools.exec_command({cmd:"a"}), tools.exec_command({"cmd":"b", sandbox_permissions:"require_escalated"})])', [("a", True), ("b", False)]),
                             ('tools.exec_command({cmd:"cat tools exec_command eval"})', [("cat tools exec_command eval", True)]),
                             ('tools.exec_command({cmd:"a", sandbox_permissions:"require_" + "escalated"})', None),
                             ('tools.exec_command({cmd:"a", ...more})', None), ('tools.exec_command({cmd:"a", cmd:"b"})', None),
                             ('const p = {cmd:"a"}; tools.exec_command(p)', None), ('tools.exec_command({cmd:`a`})', None),
                             ('const t = tools; t.exec_command({cmd:"a"})', None), ('tools["exec_" + "command"]({cmd:"a"})', None),
                             ('const {exec_command: x} = tools; x({cmd:"a"})', None), ('t\\u006fols.exec_command({cmd:"a"})', None),
                             ('text["constr" + "uctor"]("x")()', None), ('eval("x")', None), ('tools.exec_command({cmd:"a\\x41"})', None),
                             ('tools.exec_command({cmd:"a", [k]: "require_escalated"})', None), ('tools.exec_command({cmd:"a"}', None)):
            assert codex.commands_of(script) == runs, (script, codex.commands_of(script))
        home = os.path.join(d, "home")
        os.symlink("/usr", os.path.join(home, "link"))
        os.makedirs(os.path.join(home, ".dots"))
        was = os.environ.get("HOME")
        os.environ["HOME"] = home
        try:
            bridge = codex.Bridge.__new__(codex.Bridge)
            for top, path, place in ((home, "work/a.py", ""), (home, ".zshrc", "in a guarded place"), (home, ".ssh/authorized_keys", "in a guarded place"),
                                     (home, ".anything", "in a guarded place"), (d, "home/.anything", "in a guarded place"), (home, "link/x", "outside the folder"),
                                     (home + "/work", ".claude/settings.json", "in a guarded place"), (home + "/work", "sub/.GIT/hooks/x", "in a guarded place"),
                                     (home + "/work", ".mcp.json", "in a guarded place"), (home + "/work", ".gitignore", ""), (home + "/work", "../a", "outside the folder"),
                                     (home + "/work", ".", "outside the folder"), (home + "/.dots", "nix/a.nix", "")):
                bridge.cwd = top
                assert bridge.place({"path": path, "kind": {"type": "update"}}) == place, (top, path, bridge.place({"path": path}))
                assert bridge.place({"path": "b", "kind": {"type": "update", "move_path": path}}) == place, (top, path)
        finally:
            os.environ["HOME"] = was or ""


@static
def check_how_the_bridge_to_codex_leaves():
    """With its reason as the last line on stderr, whatever else runs on the
    machine: a process whose name the kernel cut in the middle of a letter
    too."""
    with bridge_alone() as (d, talk):
        # (15 bytes of the name are kept: the last is half of the letter)
        name = os.path.join(d, "backup-meiner-\u00fcbersicht")
        with open(name, "w") as f:
            f.write("#!/bin/sh\nread -r _\n")
        os.chmod(name, 0o755)
        other = subprocess.Popen([name], stdin=subprocess.PIPE)
        try:
            with open("/proc/%d/comm" % other.pid, "rb") as f:
                assert f.read().endswith(b"-\xc3\n"), "the name is not cut as this check has it"
            _, status, err = talk("hello", "manual", "--resume", "nope")
            assert (status, err.strip().split("\n")[-1]) == (1, "No conversation found with the id nope"), (status, err)
        finally:
            other.stdin.close()
            other.wait()
        with open(os.path.join(d, "codex-unconfigured"), "w"):
            pass
        _, status, err = talk("hello", "manual", "--resume", "nope")
        assert status == 1 and "no longer configured" in err and "No conversation found" not in err, (status, err)
        _, status, err = talk("die now")
        assert (status, err.strip()) == (1, "codex left with code 3: leaving as told"), (status, err)
        _, status, err = talk("die killed")
        assert (status, err.strip()) == (1, "codex was ended by SIGKILL"), (status, err)
