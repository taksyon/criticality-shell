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

And the name you give a conversation, in a file of its own beside the
transcript (Channel.nameFile): written there and nothing in the transcript,
listed and shown on a tab on another machine, changed there and followed.

And one carried on elsewhere: a tab, or one put away and taken back, gets
the rows its transcript has and it has not (Channel.catchUp), as the file
changes with the tab on show and never while a turn runs, and loses none of
its own, over a restart neither, with the view where it was.
"""

import contextlib
import datetime
import json
import os
import subprocess
import sys
import tempfile

from check_assistant_follow import _at, _follows, _wheel
from rig import static

RIG = {"group": "assistant-outside", "scale": 1.6, "config": {"assistant": {"nameModel": ""}, "appearance": {"fontScale": 1.35}}, "timeout": 180}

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


# ---- carried on elsewhere ----

SAID = "(function(c) { const o = []; for (let i = 0; i < c.log.count; i++) { const r = c.log.get(i); if (r.role !== 'note') o.push(r.body); } return o; })(Assistant.code)"
NOTES = "(function(c) { const o = []; for (let i = 0; i < c.log.count; i++) { const r = c.log.get(i); if (r.role === 'note') o.push(r.body); } return o; })(Assistant.code)"


def at_ms(minute):
    return int(datetime.datetime(2026, 12, 20, 10, minute, tzinfo=datetime.timezone.utc).timestamp() * 1000)


def grow(path, records, mtime):
    """More of a conversation in its transcript, as Syncthing puts it
    there: a whole new file in the old one's place, with the time it was
    changed on the other machine."""
    with open(path) as f:
        text = f.read()
    with open(path + ".tmp", "w") as f:
        f.write(text + "".join(json.dumps(r, separators=(",", ":")) + "\n" for r in records))
    os.utime(path + ".tmp", (mtime, mtime))
    os.rename(path + ".tmp", path)


def carried(rig):
    """A session of the code tab's own folder: (its transcript, the
    folder, what is in it)."""
    work = os.path.join(rig.home, "proj")
    os.makedirs(work, exist_ok=True)
    path = os.path.join(rig.home, ".claude", "projects", project(work), S_WORK + ".jsonl")
    write(path, [user(work, 0, "ok"), claude(work, 1, {"type": "text", "text": "The first reply."})], 1797000000)
    # (no name from the check before)
    with contextlib.suppress(FileNotFoundError):
        os.remove(path[:-5] + "name.json")
    return path, work


def there_on(rig, work, path, known=True, session=S_WORK):
    """The code tab with that conversation as it was at the second minute,
    from a shell that kept `known` or one from before it was."""
    rig.probe("(function(c) { c.clear(); c.folder = %s; c.restore({session: %s, dir: %s, known: %d, log: [{role: 'you', body: 'ok', at: %d}, {role: 'claude', body: 'The first reply.', at: %d}]}); c.catchUp(); return true; })(Assistant.code)"
              % (json.dumps(work), json.dumps(session), json.dumps(work), at_ms(1) if known else 0, at_ms(0), at_ms(1) - 20000))


def later(work, minute, asked, said):
    return [user(work, minute, asked), claude(work, minute + 1, {"type": "text", "text": said})]


def check_a_tab_is_filled_in_from_its_transcript(rig):
    """A conversation open on a tab and carried on on another machine: the
    transcript as it is synced here brings the new rows, once, under a note,
    with a draft and what the tab has left as they are; also for a tab from
    before the shell kept how far it knew, and with words that repeat."""
    with scene(rig):
        path, work = carried(rig)
        for known in (True, False):
            carried(rig)
            reads = rig.probe("Assistant.newerReads")
            there_on(rig, work, path, known)
            rig.wait_for(lambda: rig.probe("Assistant.newerReads") > reads or None, 10, what="the transcript read")
            assert rig.probe(SAID) == ["ok", "The first reply."] and rig.probe(NOTES) == [], rig.probe(ROWS)
            rig.ipc("assistant", "code")
            rig.wait_plate("assistant", True)
            rig.probe("%s.entry.text = 'half a thought'" % PANE)
            grow(path, later(work, 5, "ok", "Said over there."), 1797000300)
            want = ["ok", "The first reply.", "ok", "Said over there."]
            rig.wait_probe(SAID, want, 10)
            notes = rig.probe(NOTES)
            assert len(notes) == 1 and "carried on outside this panel" in notes[0] and "not in that record" not in notes[0], notes
            assert rig.probe(ROWS)[2][0] == "note", rig.probe(ROWS)
            assert rig.probe("%s.entry.text" % PANE) == "half a thought"
            if known:
                rig.settle(0.5)
                rig.shot("carried-on-elsewhere")
            # a call with no result yet, and then with one
            grow(path, [claude(work, 7, {"type": "tool_use", "id": "t9", "name": "Bash", "input": {"command": "make"}})], 1797000400)
            rig.wait_probe(SAID, want + ["make"], 10)
            grow(path, [user(work, 8, [{"type": "tool_result", "tool_use_id": "t9", "content": "built"}])] + later(work, 9, "and?", "Built."), 1797000500)
            rig.wait_probe(SAID, want + ["make", "and?", "Built."], 10)
            assert [r[3] for r in rig.probe(ROWS) if r[1] == "make"] == ["ok"], rig.probe(ROWS)
            assert len(rig.probe(NOTES)) == 1, "a note for each time it was read: %s" % rig.probe(NOTES)
            # nothing new in it: nothing added
            reads = rig.probe("Assistant.newerReads")
            grow(path, [{"type": "last-prompt", "sessionId": S_WORK}], 1797000600)
            rig.wait_for(lambda: rig.probe("Assistant.newerReads") > reads or None, 10, what="the transcript read again")
            assert rig.probe(SAID) == want + ["make", "and?", "Built."]
            # kept, and not read into it again by the next shell
            if known:
                rig.restart_shell()
                rig.wait_probe("Assistant.loaded", True, 20)
                rig.wait_for(lambda: rig.probe("Assistant.newerReads") > 0 or None, 10, what="the transcript read by the new shell")
                assert rig.probe(SAID) == want + ["make", "and?", "Built."], rig.probe(ROWS)
            else:
                rig.probe("%s.entry.clear()" % PANE)
                rig.ipc("assistant", "close")


def check_what_the_transcript_lacks_is_kept(rig):
    """A tab whose last message is not in the transcript keeps it, and says
    so; one from before `known` with nothing of its own found there adds
    only from the next message of yours."""
    with scene(rig):
        path, work = carried(rig)
        reads = rig.probe("Assistant.newerReads")
        there_on(rig, work, path)
        rig.wait_for(lambda: rig.probe("Assistant.newerReads") > reads or None, 10, what="the transcript read")
        rig.ipc("assistant", "code")
        rig.wait_plate("assistant", True)
        rig.probe("(function(c) { c.add('you', 'only here', '', '', '', %d); c.add('claude', 'Known only here.', '', '', '', %d); c.known = %d; return true; })(Assistant.code)" % (at_ms(2), at_ms(3), at_ms(3)))
        grow(path, later(work, 5, "over there", "Said over there."), 1797000300)
        rig.wait_probe(SAID, ["ok", "The first reply.", "only here", "Known only here.", "over there", "Said over there."], 10)
        notes = rig.probe(NOTES)
        assert len(notes) == 1 and "not in that record" in notes[0], notes
        # not known how far it went, and its words not found there
        rig.probe("(function(c) { c.clear(); c.restore({session: %s, dir: %s, log: [{role: 'you', body: 'ok', at: %d}, {role: 'claude', body: 'Other words.', at: %d}]}); c.catchUp(); return true; })(Assistant.code)"
                  % (json.dumps(S_WORK), json.dumps(work), at_ms(0), at_ms(1) - 20000))
        rig.wait_probe(SAID, ["ok", "Other words.", "over there", "Said over there."], 10)


def on_show(rig):
    rig.ipc("assistant", "code")
    rig.wait_plate("assistant", True)
    rig.wait_probe("Assistant.code.inView", True, 5)


OWN = """(function(c) {
    for (let i = 0; i < %d; i++)
        c.add(i %% 2 ? 'claude' : 'you', (i %% 2 ? 'My answer ' : 'My question ') + i, '', '', '', %d + i);
    c.known = %d;
    return true;
})(Assistant.code)"""


def many(work, minute, first, n):
    """`n` rows said elsewhere, question and answer, numbered from `first`."""
    return [r for i in range(first, first + n // 2) for r in later(work, minute, "question %d" % i, "answer %d" % i)]


def check_more_elsewhere_than_a_restart_brings_back(rig):
    """More said elsewhere than the rows a restart brings back (300): the
    tab's own last rows and the note over what came stay, over a restart
    too, and the note says that not all of it is there and, only where it
    is so, that the tab's last message is not in the transcript. So too
    where the rest comes a few at a time."""
    with scene(rig):
        path, work = carried(rig)
        # (how many of the tab's own rows the transcript has not, how many
        # rows are said there at once)
        for own, there in ((0, 400), (30, 400), (10, 290), (30, 100)):
            carried(rig)
            reads = rig.probe("Assistant.newerReads")
            there_on(rig, work, path)
            rig.wait_for(lambda: rig.probe("Assistant.newerReads") > reads or None, 10, what="the transcript read")
            if own:
                rig.probe(OWN % (own, at_ms(2), at_ms(3)))
            mine = rig.probe(SAID)
            assert len(mine) == own + 2, mine
            on_show(rig)
            grow(path, many(work, 5, 0, there), 1797000300)
            last = "answer %d" % (there // 2 - 1)
            rig.wait_for(lambda: rig.probe(SAID)[-1] == last or None, 15, what="what was said there")

            def judge(when, cut):
                said, notes = rig.probe(SAID), rig.probe(NOTES)
                kept = mine[-20:]
                at = said.index(kept[0])
                assert said[at:at + len(kept)] == kept, "%d own, %d there, %s: %s" % (own, there, when, said[:40])
                assert said[-1] == last, (when, said[-1])
                assert len(notes) == 1 and "carried on outside this panel" in notes[0], (when, notes)
                assert ("the end of it only" in notes[0]) is cut, (own, there, when, notes)
                assert ("not in that record" in notes[0]) is (own > 0), (own, there, when, notes)
                # (from the note on, nothing left out in the middle)
                came = said[at + len(kept):]
                assert len(came) == (300 - 1 - len(kept) if cut else there), (own, there, when, len(came))
                assert came == [w % i for i in range(there // 2) for w in ("question %d", "answer %d")][-len(came):], (when, came[:4], came[-4:])
            judge("as it came", there > 100)
            if there == 100:
                # a terminal's, by and by
                for minute, n in ((7, 100), (9, 100)):
                    grow(path, many(work, minute, there // 2, n), 1797000400 + there)
                    there += n
                    last = "answer %d" % (there // 2 - 1)
                    rig.wait_for(lambda: rig.probe(SAID)[-1] == last or None, 15, what="more of what was said there")
                judge("come by and by", True)
            rig.ipc("assistant", "close")
            rig.wait_plate("assistant", False)
            rig.restart_shell()
            rig.wait_probe("Assistant.loaded", True, 20)
            rig.wait_for(lambda: rig.probe("Assistant.newerReads") > 0 or None, 10, what="the transcript read by the new shell")
            judge("after a restart", True)


def check_not_read_while_nobody_looks(rig):
    """With the plate shut a transcript that changes is not read, however
    often; it is as the tab comes on show, once."""
    with scene(rig):
        path, work = carried(rig)
        reads = rig.probe("Assistant.newerReads")
        there_on(rig, work, path)
        rig.wait_for(lambda: rig.probe("Assistant.newerReads") > reads or None, 10, what="the transcript read")
        # (a shell just started looks once at each tab)
        rig.wait_probe("Assistant.code.newerSoon.running", False, 5)
        rig.settle(0.5)
        reads = rig.probe("Assistant.newerReads")
        want = ["ok", "The first reply."]
        for n in range(2):
            grow(path, later(work, 5 + n * 2, "over there %d" % n, "Said over there %d." % n), 1797000300 + n)
            rig.settle(2.5)
        assert rig.probe("Assistant.newerReads") == reads and rig.probe(SAID) == want, "read with the plate shut: %s" % rig.probe(ROWS)
        on_show(rig)
        want += ["over there 0", "Said over there 0.", "over there 1", "Said over there 1."]
        rig.wait_probe(SAID, want, 10)
        rig.settle(2.5)
        assert rig.probe("Assistant.newerReads") == reads + 1, "read again with nothing new"
        # (the tab on show: as it changes)
        grow(path, later(work, 10, "and now", "Said now."), 1797000400)
        rig.wait_probe(SAID, want + ["and now", "Said now."], 10)


# the row at the top of the view by its words, for its number changes as
# rows over it go
TOP = "(function(v) { return v.pane.talk.log.get(v.indexAt(1, v.contentY + 0.5)).body; })(%s.view)" % PANE


def check_many_rows_come_in_at_once(rig):
    """Hundreds of rows for a tab on show are put to the view in one go,
    not laid out again at each: at its end it is at the new one, scrolled
    up it stays on the very words, also where the oldest of what came
    before is let go of, for many rows and for a few."""
    with scene(rig):
        path, work = carried(rig)
        reads = rig.probe("Assistant.newerReads")
        there_on(rig, work, path)
        rig.wait_for(lambda: rig.probe("Assistant.newerReads") > reads or None, 10, what="the transcript read")
        rig.probe(OWN % (200, at_ms(2), at_ms(3)))
        on_show(rig)
        rig.settle(0.5)
        _follows(rig, "opened")
        rig.probe("(function(v) { const n = Assistant.readings.puts = {times: 0, on: true}; const l = Assistant.code.log; l.rowsInserted.connect(() => { if (n.on && v.model === l) n.times++; }); return true; })(%s.view)" % PANE)
        rig.probe("(Assistant.heldTold = {}, true)")
        try:
            grow(path, many(work, 5, 0, 250), 1797000300)
            rig.wait_for(lambda: rig.probe(SAID)[-1] == "answer 124" or None, 15, what="what was said there")
            _follows(rig, "250 rows come in at the end")
            # (all of them on the log before the view has any)
            puts = rig.probe("Assistant.readings.puts.times")
            assert puts <= 1, "the view was told of new rows %d times" % puts
            held = rig.probe("Object.keys(Assistant.heldTold).map(k => Assistant.heldTold[k].ms + ' ms ' + k)")
            _wheel(rig, -6)
            for minute, first, n in ((7, 125, 200), (9, 225, 4)):
                was, top = _at(rig), rig.probe(TOP)
                assert not was["stick"], was
                grow(path, many(work, minute, first, n), 1797000400 + minute)
                last = "answer %d" % (first + n // 2 - 1)
                rig.wait_for(lambda: rig.probe(SAID)[-1] == last or None, 15, what="more of it")
                rig.settle(0.5)
                now = _at(rig)
                assert not now["stick"] and rig.probe(TOP) == top and abs(now["into"] - was["into"]) < 0.6, "%d rows more: the view moved from %s (%s) to %s (%s)" % (n, was, top, now, rig.probe(TOP))
            return "250 rows filled in; pieces over 50 ms: %s" % (", ".join(held) or "none")
        finally:
            rig.probe("(Assistant.readings.puts.on = false, Assistant.readings = {}, true)")


def check_not_while_a_turn_runs(rig):
    """What comes while the tab is at work waits for the turn to end, and
    is not lost by a message sent before it was read; the tab's own turn,
    in the transcript too, is not read back into it."""
    def now():
        return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"
    with scene(rig):
        path, work = carried(rig)
        reads = rig.probe("Assistant.newerReads")
        there_on(rig, work, path)
        rig.wait_for(lambda: rig.probe("Assistant.newerReads") > reads or None, 10, what="the transcript read")
        rig.settle(0.3)
        reads = rig.probe("Assistant.newerReads")
        # (come, and a message sent at once; the fake claude keeps the
        # session's name: its own does not fit a transcript)
        grow(path, later(work, 5, "over there", "Said over there."), 1797000300)
        assert rig.probe("Assistant.code.send('slow sess %s one')" % S_WORK) is True
        rig.wait_probe("Assistant.code.busy", True, 5)
        rig.probe("Assistant.code.session = %s" % json.dumps(S_WORK))
        rig.settle(0.5)
        grow(path, [user(work, 0, "slow sess %s one" % S_WORK, timestamp=now())], 1797000400)
        rig.settle(2)
        grow(path, [claude(work, 0, {"type": "text", "text": "Slow reply, as the CLI wrote it."}, timestamp=now())], 1797000500)
        assert rig.probe("[Assistant.newerReads, Assistant.code.busy]") == [reads, True], "read while a turn ran"
        rig.wait_probe("Assistant.code.busy", False, 20)
        rig.probe("Assistant.code.session = %s" % json.dumps(S_WORK))
        rig.wait_for(lambda: "Said over there." in rig.probe(SAID) or None, 15, what="what was said there: %s" % rig.probe(ROWS))
        said = rig.probe(SAID)
        assert said[:2] == ["ok", "The first reply."] and said[-2:] == ["over there", "Said over there."] and len(said) == 6, said
        assert "before your last message" in rig.probe(NOTES)[-1], rig.probe(NOTES)


def check_resumed_by_id_shows_what_was_said(rig):
    """`assistant resume code ID`: the conversation is on the plate, not a
    note alone; the last 300 rows of a long one."""
    with scene(rig):
        path, work = carried(rig)
        rig.probe("Assistant.code.folder = %s" % json.dumps(work))
        assert rig.ipc("assistant", "resume", "code", S_WORK).strip() == "resumed"
        rig.wait_probe(SAID, ["ok", "The first reply."], 10)
        assert any("took up session" in n for n in rig.probe(NOTES)), rig.probe(NOTES)
        rig.probe("Assistant.code.clear()")
        write(path, [r for i in range(400) for r in later(work, 5, "question %d" % i, "answer %d" % i)], 1797000400)
        rig.probe("Assistant.code.folder = %s" % json.dumps(work))
        assert rig.ipc("assistant", "resume", "code", S_WORK).strip() == "resumed"
        rig.wait_for(lambda: len(rig.probe(SAID)) == 300 or None, 10, what="its last 300 rows")
        assert rig.probe(SAID)[0] == "question 250" and rig.probe(SAID)[-1] == "answer 399"


def check_one_put_away_and_carried_on(rig):
    """In the history at the time its transcript last changed, first of
    all; picked, with what was said since."""
    with scene(rig):
        fixtures(rig)
        path, work = carried(rig)
        grow(path, later(work, 5, "over there", "Said over there."), 1797900000)
        log = [{"role": "you", "body": "ok", "tag": "", "outcome": "", "at": at_ms(0)}, {"role": "claude", "body": "The first reply.", "tag": "", "outcome": "", "at": at_ms(1) - 20000}]
        put = {"title": "carried on", "at": 1797000010000, "session": S_WORK, "dir": work, "log": log, "named": True, "tab": "code"}
        still = {"title": "left as it was", "at": 1797000090000, "session": S_KEPT, "dir": work, "log": log, "named": True, "tab": "code"}
        rig.write_state("assistant-archive.json", {"code": [still, put]})
        rig.wait_probe("Assistant.code.archive.length", 2, 5)
        show_history(rig, "code")
        got = rig.probe("Assistant.code.history.map(a => [a.title, a.at])")
        assert got[0] == ["carried on", 1797900000000] and ["left as it was", 1797000090000] in got and len([t for t, _ in got if t == "carried on"]) == 1, got
        rig.probe("Assistant.code.resume(0)")
        rig.wait_probe(SAID, ["ok", "The first reply.", "over there", "Said over there."], 10)
        assert [a["title"] for a in rig.probe("Assistant.code.archive")] == ["left as it was"]


def name_file(rig, session=S_WORK):
    """What the file beside that session's transcript says its name is, or
    None for no file."""
    path = os.path.join(rig.home, ".claude", "projects", project(os.path.join(rig.home, "proj")), session + ".name.json")
    try:
        with open(path) as f:
            return json.load(f)["name"]
    except FileNotFoundError:
        return None


def check_a_name_goes_with_the_conversation(rig):
    """A tab named: the name is in a file beside the transcript, which
    stays as it was, and which another machine's shell (here this one with
    nothing kept of it) lists the conversation by and names the tab after.
    A new conversation on that tab has the tab's own name again, and one
    that another tab is called is not taken twice."""
    called = "[Assistant.code.title, Assistant.code.name, Assistant.code.label]"
    with scene(rig):
        path, work = carried(rig)
        there_on(rig, work, path)
        with open(path, "rb") as f:
            before = f.read()
        assert rig.probe("Assistant.renameTab('code', 'Handoff')") == "named"
        assert name_file(rig) == "Handoff", name_file(rig)
        assert rig.probe("Assistant.code.nameKept") is True, "written, and taken for not"
        # put away: the name first in the history, then what it was about
        rig.probe("Assistant.code.reset()")
        assert rig.probe(called) == ["HANDOFF", "Handoff", "Handoff"], "the tab's own name is gone"
        assert rig.probe("Assistant.code.history.map(a => Assistant.rowTitle(a))")[0] == "Handoff \u00b7 ok"
        # the other machine: nothing kept of it but what is synced
        rig.probe("(Assistant.renameTab('code', ''), Assistant.code.archive = [], Assistant.saveArchive(), true)")
        assert name_file(rig) == "Handoff", "an empty tab's name taken back reached the conversation"
        show_history(rig, "code")
        at = rig.wait_for(lambda: rig.spot("text", "Handoff \u00b7 ok", top=PANE), 5, what="the row by its name")
        rig.shot("assistant-outside-name")
        rig.click(*at)
        rig.wait_probe("Assistant.code.session", S_WORK, 10)
        assert rig.probe(called) == ["HANDOFF", "Handoff", ""], rig.probe(called)
        # given another there: the tab that has it goes along, on show again
        with open(path[:-5] + "name.json", "w") as f:
            json.dump({"name": "Night shift"}, f)
        rig.probe("Assistant.code.catchUp()")
        rig.wait_probe(called, ["NIGHT SHIFT", "Night shift", ""], 5)
        # kept over a restart with the conversation
        assert rig.wait_for(lambda: rig.read_state("assistant.json", {}).get("code", {}).get("name") == "Night shift", 5, what="kept with the conversation")
        # put away, and named elsewhere since: listed by the new one
        rig.probe("Assistant.code.reset()")
        assert rig.probe(called)[2] == "" and rig.probe("Assistant.code.title") == "CLAUDE CODE", rig.probe(called)
        with open(path[:-5] + "name.json", "w") as f:
            json.dump({"name": "Day shift"}, f)
        rig.probe("%s.sheet = ''" % PANE)
        show_history(rig, "code")
        rig.wait_for(lambda: rig.probe("Assistant.rowTitle(Assistant.code.history[0])") == "Day shift \u00b7 ok", 5, what="the archive's row by the new name")
        # another tab is called that: the tab keeps its number, and the
        # conversation its name
        key = rig.probe("Assistant.openTab()")
        try:
            assert rig.probe("Assistant.renameTab(%s, 'day shift')" % json.dumps(key)) == "named"
            rig.probe("Assistant.code.resume(0)")
            rig.wait_probe("[Assistant.code.session, Assistant.code.title]", [S_WORK, "CLAUDE CODE"], 5)
        finally:
            rig.probe("Assistant.closeTab(%s)" % json.dumps(key))
        assert name_file(rig) == "Day shift", name_file(rig)
        # taken back
        assert rig.probe("Assistant.renameTab('code', '')") == "unnamed"
        assert name_file(rig) == "", name_file(rig)
        with open(path, "rb") as f:
            assert f.read() == before, "the transcript was written to"


def check_a_named_tabs_conversation_is_named(rig):
    """A tab named before anything was said: its conversation has the name
    at the end of the first turn, with claude's transcript there; one that
    has a name of its own keeps it, whatever the tab was called."""
    with scene(rig):
        path, work = carried(rig)
        rig.probe("(Assistant.code.folder = %s, true)" % json.dumps(work))
        try:
            def turn():
                assert rig.probe("Assistant.code.send('sess %s')" % S_WORK) is True
                rig.wait_for(lambda: not rig.probe("Assistant.code.busy || Assistant.code.proc.running"), 20, what="the reply")
                assert rig.probe("Assistant.code.session") == S_WORK
            assert rig.probe("Assistant.renameTab('code', 'Reactor')") == "named"
            assert name_file(rig) is None
            turn()
            assert name_file(rig) == "Reactor", name_file(rig)
            # had elsewhere under a name: a tab of another name that takes it
            # up before it has looked does not write its own over it
            rig.probe("Assistant.code.reset()")
            with open(path[:-5] + "name.json", "w") as f:
                json.dump({"name": "Turbine"}, f)
            turn()
            assert name_file(rig) == "Turbine", "the tab's name went over the conversation's"
            assert rig.probe("[Assistant.code.title, Assistant.code.label]") == ["TURBINE", "Reactor"]
        finally:
            rig.probe("(Assistant.code.clear(), Assistant.renameTab('code', ''))")


@static
def check_a_title_given_late_is_found():
    """A name given far into a long transcript (/rename) is its title, the
    last given of two; and the name file beside it is its name."""
    with tempfile.TemporaryDirectory() as d:
        helper = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../../services/assistant-sessions.py")
        path = os.path.join(d, "-home-x", S_WORK + ".jsonl")
        x = "/home/x"

        def title(records, *more):
            write(path, records, 1797000000)
            return json.loads(subprocess.run([sys.executable, helper, "list", d, "--cap", "5", *more], capture_output=True, text=True, timeout=60, check=True).stdout)[0]

        def named(name):
            return {"type": "custom-title", "customTitle": name, "sessionId": S_WORK}
        fill = [user(x, 1, "z" * 9000) for _ in range(60)]
        said = [user(x, 0, "first words")]
        assert title(said + fill)["title"] == "first words"
        assert title(said + fill + [named("Late")])["title"] == "Late"
        assert title(said + [named("Early")] + fill + [named("Late"), user(x, 2, "more")])["title"] == "Late"
        assert title(said + [named("Early")] + fill)["title"] == "Early"
        assert title(said + [named("Short")])["title"] == "Short"
        assert "name" not in title(said)
        with open(path[:-5] + "name.json", "w") as f:
            json.dump({"name": "Handoff"}, f)
        got = title(said)
        assert (got["title"], got["name"]) == ("first words", "Handoff"), got
        assert title(said, "--time", S_WORK)["name"] == "Handoff"
        with open(path[:-5] + "name.json", "w") as f:
            f.write("{half")
        assert "name" not in title(said)


@static
def check_only_the_end_of_a_long_transcript_is_read():
    """A transcript of 80 MB, its messages far apart: no more than its last
    64 MB is read, and with --since no further than the row that is known."""
    with tempfile.TemporaryDirectory() as d:
        helper = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../../services/assistant-sessions.py")
        path = os.path.join(d, "-home-x", S_WORK + ".jsonl")
        os.makedirs(os.path.dirname(path))
        with open(path, "w") as f:
            for i in range(20):
                f.write(json.dumps(user("/home/x", i, "message %d" % i), separators=(",", ":")) + "\n")
                f.write(json.dumps(user("/home/x", i, [{"type": "tool_result", "tool_use_id": "t", "content": "x" * (4 << 20)}]), separators=(",", ":")) + "\n")
            f.write(json.dumps(user("/home/x", 20, "y" * 300000), separators=(",", ":")) + "\n")

        def read(*more):
            return json.loads(subprocess.run([sys.executable, helper, "read", d, path, *more], capture_output=True, text=True, timeout=60, check=True).stdout)
        all_ = read()
        assert all_["whole"] is False and [r["body"] for r in all_["log"]][:-1] == ["message %d" % i for i in range(5, 20)], [r["body"][:20] for r in all_["log"]]
        assert len(all_["log"][-1]["body"]) < 101000, len(all_["log"][-1]["body"])
        assert [r["body"][:10] for r in read("--since", str(at_ms(20)))["log"]] == ["y" * 10]


@static
def check_the_last_message_known_is_looked_for_past_the_rows_handed_over():
    """More new rows than are handed over: what was said about when the
    tab's last message was comes beside them, or null where the file was
    not read as far back as that."""
    with tempfile.TemporaryDirectory() as d:
        helper = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../../services/assistant-sessions.py")
        path = os.path.join(d, "-home-x", S_WORK + ".jsonl")
        x = "/home/x"

        def read(records, last):
            write(path, records, 1797000000)
            j = json.loads(subprocess.run([sys.executable, helper, "read", d, path, "--since", str(at_ms(20)), "--last", str(last)], capture_output=True, text=True, timeout=60, check=True).stdout)
            return len(j["log"]), j["beside"] if j["beside"] is None else [r["body"] for r in j["beside"]]
        said = [user(x, 0, "long before"), user(x, 15, "mine"), claude(x, 20, {"type": "text", "text": "the reply"})]
        assert read(said + many(x, 40, 0, 400), at_ms(20)) == (300, ["mine", "the reply"])
        # (past the first MB, which has rows enough)
        big = [user(x, 40 + i // 40, "z" * 9000) for i in range(400)]
        assert read(said + big, at_ms(20)) == (300, ["mine", "the reply"])
        # (and past the 64 MB)
        fat = [user(x, 40, [{"type": "tool_result", "tool_use_id": "t", "content": "x" * (4 << 20)}])] * 17
        assert read(said + fat + many(x, 41, 0, 400), at_ms(20)) == (300, None)
        # all of it handed over
        assert read(said + many(x, 40, 0, 10), at_ms(20)) == (13, [])
