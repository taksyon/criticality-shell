# tools/rig/checks/check_assistant_outside.py
"""The assistant's history lists the conversations Claude Code keeps
itself (services/Assistant.qml lookOutside, services/assistant-sessions.py):
one a transcript in <config dir>/projects/<project>/<session>.jsonl, had in
a terminal or on another machine, beside those the panel put away. Here
on fixture transcripts in the rig's own ~/.claude (its HOME is the scratch
dir's), never the real one.

Checked: nothing is listed while no pane shows the history, and the list is
made when the history key shows it; titles from the conversation's own
name or its first message, newest first; Syncthing's conflict copies,
subagent and sidechain transcripts, a slash command alone and scratch
projects under /tmp left out; an archive entry with the same session shown
once, as the archive has it; the chat tab's history lists its own folder's
alone; the cap; both histories asked at once, each list under its own. A
row clicked shows the conversation rebuilt from the transcript, and the
next message resumes that session in its folder; nothing is written
under projects. The bin leaves one out from then on.
"""

import contextlib
import json
import os

RIG = {"group": "assistant-outside", "config": {"assistant": {"nameModel": ""}}, "timeout": 180}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
ROWS = """(function(c) {
    const rows = [];
    for (let i = 0; i < c.log.count; i++) {
        const r = c.log.get(i);
        rows.push([r.role, r.body, r.tag, r.outcome, r.why]);
    }
    return rows;
})(Assistant.code)"""
TITLES = "Assistant.%s.history.map(a => [a.title, !!a.outside])"

S_WORK = "11111111-1111-4111-8111-111111111111"
S_NAMED = "22222222-2222-4222-8222-222222222222"
S_THERE = "33333333-3333-4333-8333-333333333333"
S_SIDE = "44444444-4444-4444-8444-444444444444"
S_TMP = "55555555-5555-4555-8555-555555555555"
S_KEPT = "66666666-6666-4666-8666-666666666666"
S_CHAT = "77777777-7777-4777-8777-777777777777"
S_CMD = "88888888-8888-4888-8888-888888888888"


def project(path):
    return "".join(c if c.isascii() and c.isalnum() else "-" for c in os.path.realpath(path))


def rec(kind, cwd, at, **more):
    o = {"type": kind, "cwd": cwd, "sessionId": "x", "timestamp": "2026-12-20T10:%02d:00.000Z" % at, "entrypoint": "cli", "isSidechain": False}
    o.update(more)
    return o


def user(cwd, at, content, **more):
    return rec("user", cwd, at, message={"role": "user", "content": content}, **more)


def claude(cwd, at, *blocks, **more):
    return rec("assistant", cwd, at, message={"role": "assistant", "content": list(blocks)}, **more)


def write(path, records, mtime):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        for r in records:
            f.write(json.dumps(r, separators=(",", ":")) + "\n")
    os.utime(path, (mtime, mtime))


def conversation(cwd):
    """The transcript the check opens: a reply, two tools (one failing), a
    slash command, a compaction and what the CLI adds that is no message."""
    return [
        {"type": "permission-mode", "permissionMode": "default", "sessionId": S_THERE},
        user(cwd, 0, "how big is the core"),
        claude(cwd, 1, {"type": "text", "text": "Let me look."}),
        claude(cwd, 2, {"type": "tool_use", "id": "t1", "name": "Bash", "input": {"command": "du -sh core", "description": "Size of the core"}}),
        user(cwd, 3, [{"type": "tool_result", "tool_use_id": "t1", "content": "4G core"}]),
        claude(cwd, 4, {"type": "tool_use", "id": "t2", "name": "Read", "input": {"file_path": "/nowhere"}}),
        user(cwd, 5, [{"type": "tool_result", "tool_use_id": "t2", "content": "no such file", "is_error": True}]),
        claude(cwd, 6, {"type": "thinking", "thinking": "not shown"}),
        claude(cwd, 7, {"type": "text", "text": "It is 4 GB."}),
        user(cwd, 8, "<local-command-caveat>Caveat: not for you</local-command-caveat>", isMeta=True),
        user(cwd, 9, "<command-name>/model</command-name>\n<command-message>model</command-message>\n<command-args>opus</command-args>"),
        claude(cwd, 10, {"type": "text", "text": "an agent's words"}, isSidechain=True),
        rec("system", cwd, 11, subtype="compact_boundary", content="Conversation compacted"),
        user(cwd, 12, "This session is being continued from a previous conversation.", isCompactSummary=True),
        user(cwd, 13, "<task-notification>an agent is done</task-notification>"),
        user(cwd, 14, [{"type": "text", "text": "and the fuel?"}, {"type": "image", "source": {"type": "base64", "media_type": "image/png", "data": "AA=="}}]),
        claude(cwd, 15, {"type": "text", "text": "Fuel is fine."}),
    ]


def fixtures(rig):
    """The rig's ~/.claude/projects: returns (projects dir, the folder the
    opened conversation was had in)."""
    projects = os.path.join(rig.home, ".claude", "projects")
    # (in the home directory: the rig's is under /tmp, where a project
    # outside it is scratch)
    work = os.path.join(rig.home, "proj")
    os.makedirs(work, exist_ok=True)
    there = os.path.join(rig.home, "elsewhere")
    os.makedirs(there, exist_ok=True)
    chat_dir = rig.probe("Assistant.chat.directory")
    os.makedirs(chat_dir, exist_ok=True)
    pw, pt = os.path.join(projects, project(work)), os.path.join(projects, project(there))
    t = 1797000000
    write(os.path.join(pw, S_WORK + ".jsonl"), [user(work, 0, "why is the fan loud\nsecond line"), claude(work, 1, {"type": "text", "text": "dust"})], t + 50)
    # Syncthing's copy of the same session, newer: left out
    write(os.path.join(pw, S_WORK + ".sync-conflict-20261224-101010-ABCDEFG.jsonl"), [user(work, 0, "the conflict copy")], t + 90)
    # a subagent's, in the session's folder and as a sidechain file
    write(os.path.join(pw, S_WORK, "subagents", "agent-a1b2c3.jsonl"), [user(work, 0, "a subagent's task", isSidechain=True)], t + 80)
    write(os.path.join(pw, S_SIDE + ".jsonl"), [user(work, 0, "a sidechain's task", isSidechain=True)], t + 70)
    write(os.path.join(pw, S_NAMED + ".jsonl"), [user(work, 0, "first words"), {"type": "custom-title", "customTitle": "Named in the terminal", "sessionId": S_NAMED}], t + 40)
    write(os.path.join(pw, S_CMD + ".jsonl"), [user(work, 0, "<command-name>/config</command-name>\n<command-args></command-args>")], t + 85)
    write(os.path.join(pw, S_KEPT + ".jsonl"), [user(work, 0, "the transcript's own words")], t + 30)
    write(os.path.join(pt, S_THERE + ".jsonl"), conversation(there), t + 60)
    write(os.path.join(projects, "-tmp-claude-1000-scratchpad", S_TMP + ".jsonl"), [user("/tmp/claude-1000/scratchpad", 0, "a scratch session")], t + 95)
    write(os.path.join(projects, project(chat_dir), S_CHAT + ".jsonl"), [user(chat_dir, 0, "a chat had on the other laptop")], t + 20)
    return projects, work, there


def tree(path):
    out = {}
    for d, _, files in os.walk(path):
        for n in files:
            p = os.path.join(d, n)
            with open(p, "rb") as f:
                out[p] = (f.read(), os.stat(p).st_mtime_ns)
    return out


@contextlib.contextmanager
def scene(rig):
    def clean():
        rig.wait_probe("Assistant.loaded", True, 20)
        rig.wait_probe("Assistant.archiveStore.ready", True, 10)
        rig.probe("(Assistant.chat.clear(), Assistant.code.clear(), Assistant.code.folder = '', Assistant.chat.archive = [], Assistant.code.archive = [], Assistant.hiddenSessions = [], Assistant.saveArchive(), Assistant.save(), true)")
        if rig.probe("Assistant.plateOut !== null"):
            rig.probe("(function(p) { if (p) p.sheet = ''; })(%s)" % PANE)
            rig.ipc("assistant", "close")
            rig.wait_probe("Assistant.plateOut === null && Assistant.panes.length === 0", True)

    clean()
    mark = rig.mark()
    try:
        yield
        errors = rig.log_errors(since=mark)
        assert not errors, errors
    finally:
        clean()


def show_history(rig, tab):
    """The plate out on that tab, and its history key clicked."""
    lists = rig.probe("Assistant.outsideLists")
    rig.ipc("assistant", tab)
    rig.wait_probe("(function(p) { return p ? [p.shown, p.tab] : null; })(%s)" % PANE, [True, tab], 10)
    rig.wait_probe("Assistant.plateOut.settled ?? true", True, 5)
    rig.settle(0.5)
    assert rig.probe("Assistant.outsideLists") == lists, "listed with the plate out but no history on show"
    at = rig.spot("objectName", "historyKey", top=PANE)
    assert at, "no history key"
    rig.click(*at)
    rig.wait_probe("%s.sheet" % PANE, "history", 5)
    rig.wait_for(lambda: rig.probe("Assistant.outsideLists") > lists, 10, what="the listing made")


def check_history_lists_claude_codes_own(rig):
    """While the plate is shut nothing is listed; the history key lists the
    code tabs' ones, newest first, with the archive's entry for a session
    it has; the chat tab's lists its own folder's alone; the cap holds."""
    with scene(rig):
        projects, work, there = fixtures(rig)
        archived = {"title": "the archive's name", "at": 1797000035000, "session": S_KEPT, "dir": work,
                    "log": [{"role": "you", "body": "kept", "tag": "", "outcome": "", "at": 1}], "named": True, "tab": "code"}
        rig.write_state("assistant-archive.json", {"code": [archived]})
        rig.wait_probe("Assistant.code.archive.length", 1, 5)
        rig.settle(1.0)
        assert rig.probe("Assistant.outsideLists") == 0, "listed with no history on show"
        show_history(rig, "code")
        got = rig.probe(TITLES % "code")
        assert got == [["how big is the core", True], ["why is the fan loud", True], ["Named in the terminal", True], ["the archive's name", False]], got
        found = rig.probe("Assistant.outside.code")
        assert {f["session"]: f["dir"] for f in found} == {S_THERE: there, S_WORK: work, S_NAMED: work}, found
        assert rig.spot("text", "the conflict copy") is None and rig.spot("text", "IN A TERMINAL · ~/elsewhere") is not None
        # the chat tab: its own folder's alone
        rig.probe("%s.sheet = ''" % PANE)
        show_history(rig, "chat")
        assert rig.probe(TITLES % "chat") == [["a chat had on the other laptop", True]]
        # the cap
        rig.write_config({"assistant": {"outsideSessions": 2}})
        rig.wait_probe("Config.assistant.outsideSessions", 2, 5)
        rig.probe("%s.sheet = ''" % PANE)
        show_history(rig, "code")
        assert rig.probe(TITLES % "code") == [["how big is the core", True], ["why is the fan loud", True], ["the archive's name", False]]
        rig.write_config({"assistant": {"outsideSessions": 40}})
        rig.wait_probe("Config.assistant.outsideSessions", 40, 5)


def check_opened_conversation_resumes_there(rig):
    """A row clicked: the conversation as the transcript has it, on the
    code tab, in the folder it was had in; the next message resumes its
    session there; nothing under projects changed. One binned is not
    listed again."""
    with scene(rig):
        projects, _, there = fixtures(rig)
        before = tree(projects)
        show_history(rig, "code")
        at = rig.wait_for(lambda: rig.spot("text", "how big is the core", top=PANE), 5, what="the row")
        rig.click(*at)
        rig.wait_probe("Assistant.code.session", S_THERE, 10)
        assert rig.probe("Assistant.outsideReads") >= 1
        got = rig.probe(ROWS)
        want = [
            ["you", "how big is the core", "", "", ""],
            ["claude", "Let me look.", "", "", ""],
            ["tool", "du -sh core", "Bash", "ok", "Size of the core"],
            ["tool", "/nowhere", "Read", "err", ""],
            ["claude", "It is 4 GB.", "", "", ""],
            ["you", "/model opus", "", "", ""],
            ["note", "the conversation was compacted here: Claude went on from a summary of what came before", "", "", ""],
            ["you", "and the fuel?", "", "", ""],
            ["claude", "Fuel is fine.", "", "", ""],
        ]
        assert got[:len(want)] == want, got
        assert [r[0] for r in got[len(want):]] == ["note", "note"] and "working in ~/elsewhere again" in got[-1][1], got[len(want):]
        assert rig.probe("[Assistant.code.directory, Assistant.code.sessionDir]") == [there, there]
        # the row is the tab's now, not the history's
        assert ["how big is the core", True] not in rig.probe(TITLES % "code")
        asked = len(rig.claude_calls())
        assert rig.probe("Assistant.code.send('where are you')") is True
        rig.wait_for(lambda: not rig.probe("Assistant.code.busy || Assistant.code.proc.running"), 20, what="the reply")
        call = [c for c in rig.claude_calls()[asked:] if c["text"] == "where are you"][-1]
        assert call["args"][call["args"].index("--resume") + 1] == S_THERE, call["args"]
        assert rig.probe(ROWS)[-1][1].endswith(" in " + os.path.realpath(there)), rig.probe(ROWS)[-1]
        # binned: gone from the list, and kept so in the archive file
        rig.probe("%s.sheet = ''" % PANE)
        show_history(rig, "code")
        i = [t for t, _ in rig.probe(TITLES % "code")].index("why is the fan loud")
        rig.probe("Assistant.code.forget(%d)" % i)
        rig.wait_for(lambda: S_WORK in rig.read_state("assistant-archive.json", {}).get("hidden", []), 5, what="hidden in the archive file")
        assert "why is the fan loud" not in [t for t, _ in rig.probe(TITLES % "code")]
        assert tree(projects) == before, "something under projects changed"


def check_two_listings_back_to_back(rig):
    """The chat tab's history and the code tabs' asked for at once: the
    second waits for the first's output, and each list is filed under its
    own history (the one the listing was made for, not the one asked
    next)."""
    with scene(rig):
        fixtures(rig)
        lists = rig.probe("Assistant.outsideLists")
        rig.probe("(Assistant.outside = {chat: [], code: []}, Assistant.lookOutside('chat'), Assistant.lookOutside('code'), true)")
        rig.wait_for(lambda: rig.probe("Assistant.outsideLists") >= lists + 2, 10, what="both listings made")
        rig.settle(0.5)
        assert rig.probe("Assistant.outsideLists") == lists + 2, "listed more than twice"
        chat = [o["session"] for o in rig.probe("Assistant.outside.chat")]
        code = sorted(o["session"] for o in rig.probe("Assistant.outside.code"))
        assert chat == [S_CHAT], chat
        assert code == sorted([S_THERE, S_WORK, S_NAMED, S_KEPT]), code
