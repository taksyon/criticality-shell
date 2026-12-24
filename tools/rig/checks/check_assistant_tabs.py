# tools/rig/checks/check_assistant_tabs.py
"""The assistant's Claude Code tabs (services/Assistant.qml): the first
one and a fixed pool of four more (codeb to codee), each a conversation
of its own with its own session and its own claude.

Checked: a new tab is the first free key of the pool; two tabs at work
at once, each resuming its own session after; the tab that wants you; a
turn on another tab outliving the shell (TERM and KILL), with no row
twice; a tab closed only when it is idle, its conversation then in the
history the code tabs share, and still closed after a restart; an old
state file of two tabs; Ctrl+Tab and Ctrl+Shift+Tab through the tabs;
a tab closed leaving nothing (no file pasted on it, no words typed on
it), two closing at once; the code key's caret lit for another code tab
and clear of the key's name on a narrow plate; and pictures of the tab
row at text size 1.0 and 1.35 (kept with RIG_KEEP_SHOTS=1, in the
results directory).
"""

import contextlib
import json
import os

import rig as rigmod
from rig import REPO

TEE = os.path.join(REPO, "tools", "rig", "checks", "assistant", "claude-tee")
RIG = {"group": "assistant-tabs", "config": {"assistant": {"command": TEE}}, "timeout": 240}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
# a tab's channel, by its key
CH = "Assistant.channel(%s)"
ROWS = """(function(c) {
    const rows = [];
    for (let i = 0; i < c.log.count; i++)
        rows.push([c.log.get(i).role, c.log.get(i).body]);
    return rows;
})(""" + CH + ")"
STATE = """(function(c) {
    return {busy: c.busy, ask: c.ask ? c.ask.id : null, unseen: c.unseen, job: c.job ? c.job.id : null,
        running: c.proc.running, attaching: c.proc.attaching, replaying: c.replaying, session: c.session,
        opened: c.opened, rows: c.log.count};
})(""" + CH + ")"
# the code tabs' key on the tab row: its legend, and whether that is cut short
LEGEND = """(function(p) {
    const find = (i, test) => {
        if (!i) return null;
        if (test(i)) return i;
        for (const k of (i.children || [])) { const f = find(k, test); if (f) return f; }
        return null;
    };
    const key = find(p, i => i.objectName === "codeKey");
    const legend = key ? find(key, i => i.truncated !== undefined && i.text === key.text && i.visible) : null;
    return key && legend ? [key.text, legend.truncated] : null;
})(%s)"""
# the code key's legend and caret: the legend's right end and the caret's
# left, in the key; and what the caret is lit for
CARET = """(function(p) {
    const find = (i, test) => {
        if (!i) return null;
        if (test(i)) return i;
        for (const k of (i.children || [])) { const f = find(k, test); if (f) return f; }
        return null;
    };
    const key = find(p, i => i.objectName === "codeKey");
    const legend = find(key, i => i.truncated !== undefined && i.text === key.text && i.visible);
    const caret = find(key, i => i.objectName === "codeCaret");
    return {text: key.text, truncated: legend.truncated, legendEnd: legend.mapToItem(key, legend.width, 0).x,
        caretAt: caret.mapToItem(key, 0, 0).x, keyWidth: key.width, want: key.othersWant,
        lit: Qt.colorEqual(caret.color, Colours.peach), plain: Qt.colorEqual(caret.color, Colours.label)};
})(%s)"""
# every tab idle and empty, the pool shut, no history (and so on a shell
# of two tabs too, so a check there fails on its own assertions)
CLEAR = """(function() {
    for (const c of (Assistant.channels ?? [Assistant.chat, Assistant.code]))
        c.clear();
    for (const k of (Assistant.pool ?? []))
        if (k !== "code")
            Assistant.closeTab(k);
    Assistant.chat.archive = [];
    Assistant.code.archive = [];
    Assistant.handover = null;
    Assistant.lastTab = "chat";
    Assistant.save();
})()"""


def ch(key):
    return CH % json.dumps(key)


def rows(rig, key):
    return rig.probe(ROWS % json.dumps(key))


def state(rig, key):
    return rig.probe(STATE % json.dumps(key))


def send(rig, key, text):
    """Say it on that tab, with no plate out: nobody is looking."""
    assert rig.probe("%s.send(%s)" % (ch(key), json.dumps(text))) is True


def idle(rig, key, timeout=30):
    rig.wait_for(lambda: not state(rig, key)["busy"] and not state(rig, key)["running"], timeout, what="the %s tab done" % key)


def jobs_dir(rig):
    return os.path.join(rig.run_dir, "criticality", "assistant")


def job_files(rig):
    try:
        return sorted(n for n in os.listdir(jobs_dir(rig)) if n != "jobs" and not n.endswith((".tmp", ".stop")))
    except OSError:
        return []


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


def strays(rig):
    """The assistant's processes left in the rig: hosts, relays, claudes."""
    out = []
    for pid in rigmod.pids_of(rig.run_dir):
        try:
            with open("/proc/%d/cmdline" % pid, "rb") as f:
                cmd = f.read().replace(b"\0", b" ").decode(errors="replace").strip()
        except OSError:
            continue
        if any(w in cmd for w in ("assistant-host.py", "fake_claude.py", "claude-tee")):
            out.append((pid, cmd))
    return out


def pane(rig):
    return rig.probe("(function(p) { return p ? {tab: p.tab, shown: p.shown, sheet: p.sheet, confirming: p.confirming} : null; })(" + PANE + ")")


def wait_pane(rig, tab):
    return rig.wait_for(lambda: (pane(rig) or {}).get("shown") and pane(rig)["tab"] == tab and pane(rig), 10, what="the plate on the %s tab" % tab)


def close_plate(rig):
    rig.ipc("assistant", "close")
    rig.wait_probe("Assistant.plateOut === null && Assistant.panes.length === 0", True)


def keyboard_to_plate(rig):
    """Click a quiet spot of the plate: under sway that hands it the keys."""
    x, y = rig.probe("(function(p) { const a = p.mapToItem(null, p.width / 2, p.height / 2); return [a.x, a.y]; })(" + PANE + ")")
    rig.click(round(x), round(y))
    rig.settle(0.2)


def titles(first):
    """What a conversation put away is called: its first message, then
    the few words the naming turn sends back (fake_claude.py)."""
    return (first, "Fake name: " + first[:40])


def steps(n, text):
    out = [["you", text]]
    for i in range(1, n + 1):
        out += [["tool", "step %d" % i], ["claude", "Step %d done." % i]]
    return out + [["claude", "All steps done: " + text]]


@contextlib.contextmanager
def scene(rig):
    """A check's frame: only the first two tabs, nothing said, no job, no
    plate before; after, no process or file of a job and no error line."""
    def clean():
        rig.wait_probe("Assistant.loaded", True, 20)
        rig.probe(CLEAR)
        rig.wait_for(lambda: not strays(rig) and not job_files(rig), 15, what="no job left: %s %s" % (strays(rig), job_files(rig)))
        rig.probe("Notifs.clear()")
        if rig.probe("Assistant.windowOpen"):
            rig.ipc("assistant-window", "close")
            rig.wait_probe("Assistant.windowOpen", False)
        rig.probe("Windows.forget('assistant')")
        close_plate(rig)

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


# ---- the checks ------------------------------------------------------


def check_new_tab_is_the_first_free_one(rig):
    """openTab gives codeb, then codec; five at most; a closed key is the
    next one given; the first code tab and chat can't be closed; the IPC
    names them all."""
    with scene(rig):
        assert rig.probe("Assistant.openTabs") == ["chat", "code"]
        assert rig.probe("Assistant.openTab()") == "codeb"
        assert rig.probe("Assistant.openTabs") == ["chat", "code", "codeb"]
        # (over IPC: and the plate out on it)
        assert rig.ipc("assistant", "newTab") == "codec"
        wait_pane(rig, "codec")
        lines = rig.ipc("assistant", "tabs").splitlines()
        assert [line.split()[0] for line in lines] == ["chat", "code", "codeb", "codec"], lines
        assert "CLAUDE CODE 3" in lines[3], lines
        assert rig.probe("[Assistant.openTab(), Assistant.openTab(), Assistant.openTab()]") == ["coded", "codee", ""]
        assert rig.ipc("assistant", "newTab").startswith("no room"), rig.ipc("assistant", "newTab")
        assert rig.ipc("assistant", "closeTab", "codec") == "closed"
        # (the plate on it goes over to the first code tab)
        wait_pane(rig, "code")
        assert rig.probe("Assistant.openTabs") == ["chat", "code", "codeb", "coded", "codee"]
        assert rig.probe("Assistant.openTab()") == "codec"
        for key in ("code", "chat"):
            assert rig.ipc("assistant", "closeTab", key).startswith("kept"), key
        assert rig.ipc("assistant", "closeTab", "codex").startswith("no such tab")
        # straight to a tab, on the plate and in the window
        assert rig.ipc("assistant", "tab", "coded") == "shown"
        wait_pane(rig, "coded")
        assert rig.ipc("assistant", "tab", "nope").startswith("no such tab")
        rig.probe('Assistant.summonWindow(false, "codee")')
        rig.wait_probe("[Assistant.windowOpen, Assistant.windowTab]", [True, "codee"])
        rig.ipc("assistant-window", "close")
        rig.wait_probe("Assistant.windowOpen", False)
        # kept: the state file lists the tabs open
        rig.wait_for(lambda: (rig.read_state("assistant.json") or {}).get("tabs") == ["chat", "code", "codeb", "codec", "coded", "codee"], 5,
                     what="the tabs in the state file: %s" % (rig.read_state("assistant.json") or {}).get("tabs"))


def check_two_tabs_at_work_at_once(rig):
    """A slow turn on the first code tab and one on codeb are under way at
    the same time, each a job of its own; each next turn resumes its own
    session."""
    with scene(rig):
        assert rig.probe("Assistant.openTab()") == "codeb"
        send(rig, "code", "slow sess a")
        assert rig.ipc("assistant", "askTab", "codeb", "slow sess b") == "sent"
        wait_pane(rig, "codeb")
        close_plate(rig)
        rig.wait_for(lambda: state(rig, "code")["busy"] and state(rig, "codeb")["busy"] and state(rig, "code")["running"] and state(rig, "codeb")["running"],
                     5, what="both tabs at work")
        jobs = {state(rig, "code")["job"], state(rig, "codeb")["job"]}
        assert None not in jobs and len(jobs) == 2, jobs

        def listed():
            out = rig.ipc("assistant", "jobs").splitlines()
            keys = sorted(line.split("-")[0] for line in out if "this shell's" in line and "running" in line)
            return keys == ["code", "codeb"] and out
        rig.wait_for(listed, 5, what="both jobs listed: %s" % rig.ipc("assistant", "jobs"))
        # (each its own claude; the first still at work as the second is)
        assert meta(rig, "code")["claude"] != meta(rig, "codeb")["claude"]
        idle(rig, "code")
        idle(rig, "codeb")
        assert rig.probe("[%s.session, %s.session]" % (ch("code"), ch("codeb"))) == ["s-a", "s-b"]
        assert rows(rig, "code") == [["you", "slow sess a"], ["claude", "Slow reply to: slow sess a"]]
        assert rows(rig, "codeb") == [["you", "slow sess b"], ["claude", "Slow reply to: slow sess b"]]
        asked = len(rig.claude_calls())
        # (the fake claude says its session again only when told it)
        send(rig, "codeb", "again sess b")
        send(rig, "code", "again sess a")
        idle(rig, "code")
        idle(rig, "codeb")
        calls = {c["text"]: c["args"] for c in rig.claude_calls()[asked:]}
        assert set(calls) == {"again sess a", "again sess b"}, calls
        for text, session in (("again sess a", "s-a"), ("again sess b", "s-b")):
            args = calls[text]
            assert "--resume" in args and args[args.index("--resume") + 1] == session, (text, args)
            # (both Claude Code: tools, asked leave on the panel)
            assert "--permission-prompt-tool" in args, args
        assert rig.probe("[%s.session, %s.session]" % (ch("code"), ch("codeb"))) == ["s-a", "s-b"]


def check_wanted_is_the_tab_that_wants_you(rig):
    """Leave asked on a pool tab brings the plate there; the first code
    tab asking comes before the others; a reply unread on chat comes
    after any leave asked, and before an unread reply on a code tab."""
    with scene(rig):
        assert rig.probe("Assistant.openTab()") == "codeb"
        send(rig, "chat", "hello")
        idle(rig, "chat")
        assert rig.probe("[Assistant.unseen, Assistant.wanted]") == [True, "chat"]
        send(rig, "codeb", "ask b")
        rig.wait_for(lambda: state(rig, "codeb")["ask"] is not None, 10, what="codeb asking leave")
        assert rig.probe("[Assistant.asking, Assistant.wanted]") == [True, "codeb"]
        send(rig, "code", "ask a")
        rig.wait_for(lambda: state(rig, "code")["ask"] is not None, 10, what="code asking leave")
        assert rig.probe("Assistant.wanted") == "code"
        rig.probe(ch("code") + ".respond(true)")
        rig.wait_probe("Assistant.wanted", "codeb")
        # the slot's way in: onto the tab that wants you
        rig.ipc("assistant", "open")
        wait_pane(rig, "codeb")
        rig.probe(ch("codeb") + ".respond(true)")
        idle(rig, "codeb")
        idle(rig, "code")
        close_plate(rig)
        rig.probe("Assistant.chat.unseen = false")
        rig.wait_probe("Assistant.wanted", "code")
        rig.probe("Assistant.code.unseen = false")
        # (codeb's reply came with the plate on it: seen)
        rig.wait_probe("Assistant.wanted", "")


def restarted_mid_turn(rig, sig):
    with scene(rig):
        assert rig.probe("Assistant.openTab()") == "codeb"
        asked = len(rig.claude_calls())
        send(rig, "codeb", "said before")
        idle(rig, "codeb", 20)
        before = rows(rig, "codeb")
        assert len(before) == 2, before
        text = "steps 20 go"
        send(rig, "codeb", text)
        rig.wait_for(lambda: len(rows(rig, "codeb")) >= 6, 10, what="the turn under way")
        job = meta(rig, "codeb")
        assert job, "no job on record for the turn: %s" % rig.log()[-600:]
        rig.restart_shell(sig, sync=False)
        rig.wait_probe("Assistant.loaded && !%s.proc.attaching && !%s.replaying" % (ch("codeb"), ch("codeb")), True, 20)
        assert rig.probe("Assistant.openTabs") == ["chat", "code", "codeb"]
        s = state(rig, "codeb")
        # still at it, and the same claude
        assert s["busy"] and s["job"] == job["id"] and s["running"] and s["opened"], s
        assert rigmod.start_time(job["claude"]) == job["claudeStart"]
        mid = rows(rig, "codeb")
        assert mid == (before + steps(20, text))[:len(mid)] and len(mid) >= len(before) + 4, mid
        idle(rig, "codeb", 30)
        assert rows(rig, "codeb") == before + steps(20, text), rows(rig, "codeb")
        # nothing of it on the other tabs, and one claude for it
        assert rows(rig, "code") == [] and rows(rig, "chat") == []
        assert [c["text"] for c in rig.claude_calls()[asked:]] == ["said before", text]
        assert rig.probe(ch("codeb") + ".session") == "s-1"


def check_turn_on_another_tab_outlives_a_terminated_shell(rig):
    """The shell stopped with SIGTERM in the middle of a turn on codeb and
    started again: codeb is open, the reply so far is there, the rest
    arrives, no row twice."""
    restarted_mid_turn(rig, "TERM")


def check_turn_on_another_tab_outlives_a_killed_shell(rig):
    """The same with SIGKILL."""
    restarted_mid_turn(rig, "KILL")


def check_close_refused_while_busy(rig):
    """closeTab is refused while the tab works; idle, the tab closes, its
    conversation is the first of the shared history (naming its tab),
    and after a restart the tab is still closed and the history still
    has it."""
    with scene(rig):
        assert rig.probe("Assistant.openTab()") == "codeb"
        send(rig, "codeb", "slow sess c")
        rig.wait_for(lambda: state(rig, "codeb")["busy"], 5, what="codeb at work")
        said = rig.ipc("assistant", "closeTab", "codeb")
        assert said.startswith("busy"), said
        assert rig.probe("Assistant.closeTab('codeb')").startswith("busy")
        assert rig.probe("Assistant.openTabs") == ["chat", "code", "codeb"]
        idle(rig, "codeb")
        assert rig.ipc("assistant", "closeTab", "codeb") == "closed"
        assert rig.probe("Assistant.openTabs") == ["chat", "code"]
        assert state(rig, "codeb")["rows"] == 0
        put = rig.probe("Assistant.code.archive[0]")
        assert put["title"] in titles("slow sess c") and put["tab"] == "codeb" and put["session"] == "s-c", put
        assert [r["body"] for r in put["log"]] == ["slow sess c", "Slow reply to: slow sess c"], put["log"]
        # (the history the pane shows a code tab: the shared one)
        assert rig.probe(ch("codeb") + ".history[0].tab") == "codeb"
        kept = rig.read_state("assistant.json")
        assert kept["tabs"] == ["chat", "code"] and "codeb" not in kept, sorted(kept)
        rig.restart_shell("TERM", sync=False)
        rig.wait_probe("Assistant.loaded", True, 20)
        assert rig.probe("Assistant.openTabs") == ["chat", "code"]
        put = rig.probe("Assistant.code.archive[0]")
        assert put["title"] in titles("slow sess c") and put["tab"] == "codeb", put
        # taken back out on the first code tab, it goes on in its session
        rig.probe("Assistant.code.resume(0)")
        assert rig.probe("Assistant.code.session") == "s-c"
        assert rows(rig, "code") == [["you", "slow sess c"], ["claude", "Slow reply to: slow sess c"]]


def check_closing_a_busy_tab_asks_first(rig):
    """On the plate, the bin on a busy tab's row of the tabs list asks
    ARE YOU SURE? first; yes stops the turn and closes the tab."""
    with scene(rig):
        assert rig.probe("Assistant.openTab()") == "codeb"
        rig.ipc("assistant", "tab", "codeb")
        wait_pane(rig, "codeb")
        send(rig, "codeb", "slow sess d")
        rig.wait_for(lambda: state(rig, "codeb")["busy"], 5, what="codeb at work")
        rig.probe(PANE + ".toggleSheet('tabs')")
        assert pane(rig)["sheet"] == "tabs"
        rig.probe(PANE + ".dropTab('codeb')")
        assert pane(rig)["confirming"] == "close", pane(rig)
        assert rig.probe("Assistant.openTabs") == ["chat", "code", "codeb"]
        rig.probe(PANE + ".confirmed(true)")
        rig.wait_probe("Assistant.openTabs", ["chat", "code"], 10)
        wait_pane(rig, "code")
        put = rig.probe("Assistant.code.archive[0]")
        assert put["title"] in titles("slow sess d") and put["tab"] == "codeb", put
        # (and an idle one goes at once)
        assert rig.probe("Assistant.openTab()") == "codeb"
        rig.probe(PANE + ".dropTab('codeb')")
        rig.wait_probe("Assistant.openTabs", ["chat", "code"], 5)
        assert pane(rig)["confirming"] == ""


def check_a_closed_tab_leaves_nothing(rig):
    """Two tabs told to close once they stop, stopping in the same pass,
    both close; a picture pasted on a tab goes with it; what was typed on
    it is not there when its key is opened again."""
    with scene(rig):
        assert rig.probe("[Assistant.openTab(), Assistant.openTab()]") == ["codeb", "codec"]
        # (held up by a message waiting, then let go both at once)
        rig.probe("""(function() {
            for (const k of ["codeb", "codec"]) {
                const c = Assistant.channel(k);
                c.queue = [{id: "q", shown: "x", said: "x", line: ""}];
                c.closing = true;
            }
        })()""")
        assert rig.probe("Assistant.openTabs") == ["chat", "code", "codeb", "codec"]
        rig.probe("""(function() {
            for (const k of ["codeb", "codec"])
                Assistant.channel(k).queue = [];
        })()""")
        rig.wait_probe("Assistant.openTabs", ["chat", "code"], 5)
        assert rig.probe("[%s.closing, %s.closing]" % (ch("codeb"), ch("codec"))) == [False, False]
        # a pasted picture's file, gone with its tab
        assert rig.probe("Assistant.openTab()") == "codeb"
        pasted = os.path.join(rig.run_dir, "pasted-on-codeb.png")
        with open(pasted, "wb") as f:
            f.write(b"not really a png")
        rig.probe("%s.attachments = [{name: 'pasted.png', path: %s, kind: 'image', media: 'image/png', data: 'AA==', temp: true}]"
                  % (ch("codeb"), json.dumps(pasted)))
        # and words typed on it, on the plate
        rig.ipc("assistant", "tab", "codeb")
        wait_pane(rig, "codeb")
        rig.settle(0.6)
        keyboard_to_plate(rig)
        rig.type("half typed words")
        rig.wait_for(lambda: rig.probe(PANE + ".draft()") == "half typed words", 10, what="the words typed on codeb")
        assert rig.ipc("assistant", "closeTab", "codeb") == "closed"
        wait_pane(rig, "code")
        rig.wait_for(lambda: not os.path.exists(pasted), 5, what="the pasted file gone with its tab")
        assert rig.probe("Assistant.openTab()") == "codeb"
        assert rig.probe(ch("codeb") + ".attachments.length") == 0
        rig.ipc("assistant", "tab", "codeb")
        wait_pane(rig, "codeb")
        assert rig.probe(PANE + ".draft()") == ""
        assert "codeb" not in rig.probe(PANE + ".drafts")


def check_code_key_caret(rig):
    """On a code tab, the code key's caret lights for a reply unread on
    another code tab (its lamp is lit for the one on show); on a narrow
    plate at a big text size the key's name stays clear of the caret."""
    saved = rig.read_config()
    with scene(rig):
        try:
            assert rig.probe("Assistant.openTab()") == "codeb"
            rig.ipc("assistant", "tab", "code")
            wait_pane(rig, "code")
            rig.settle(0.4)
            plain = rig.probe(CARET % PANE)
            assert plain["want"] == "" and plain["plain"], plain
            rig.probe(ch("codeb") + ".unseen = true")
            rig.settle(0.4)
            lit = rig.probe(CARET % PANE)
            assert lit["want"] == "unseen" and lit["lit"], lit
            rig.probe(ch("codeb") + ".unseen = false")
            rig.ipc("assistant", "tab", "codeb")
            wait_pane(rig, "codeb")
            for width, scale in ((320, 1.0), (320, 1.35), (360, 1.0), (520, 1.35)):
                rig.write_config({"assistant": {"width": width}, "appearance": {"fontScale": scale}})
                rig.wait_probe("[Config.assistant.width, Config.appearance.fontScale]", [width, scale], 15)
                rig.settle(0.8)
                at = rig.probe(CARET % PANE)
                assert at["text"] in ("CLAUDE CODE 2", "CODE 2") and not at["truncated"], (width, scale, at)
                assert at["legendEnd"] <= at["caretAt"], (width, scale, at)
                if width == 520:
                    assert at["text"] == "CLAUDE CODE 2", at
                keep(rig, "assistant-tabs-caret-%d-%s" % (width, scale))
        finally:
            rig.write_config(saved, replace=True)
            rig.wait_probe("Config.appearance.fontScale", saved.get("appearance", {}).get("fontScale", 1), 15)


def check_old_state_file_is_two_tabs(rig):
    """A state file from before the tabs (chat and code, no list of tabs)
    loads as the two; one naming a closed tab as the last on show, and a
    plate kept on one, come back on the first code tab."""
    with scene(rig):
        rig.stop_shell("TERM")
        row = lambda role, body: {"role": role, "body": body, "tag": "", "outcome": "", "at": 1766570000000}
        prefs = {"model": "", "effort": "", "mode": "manual", "ultracode": False}
        old = {
            "chat": {"session": "s-chat", "dir": "", "first": 0, "log": [row("you", "old chat"), row("claude", "old chat reply")], "prefs": prefs, "archive": []},
            "code": {"session": "s-code", "dir": "", "first": 0, "log": [row("you", "old code"), row("claude", "old code reply")], "prefs": prefs,
                     "archive": [{"title": "put away", "at": 1766500000000, "session": "s-x", "dir": "", "log": [row("you", "put away")], "named": True}]},
            "tab": "code",
        }
        rig.write_state("assistant.json", old)
        live = rig.state_path("assistant-live.json")
        if os.path.exists(live):
            os.remove(live)
        rig.start_shell(sync=False)
        rig.wait_probe("Assistant.loaded", True, 20)
        assert rig.probe("Assistant.openTabs") == ["chat", "code"]
        assert rig.probe("[Assistant.lastTab, Assistant.code.session, Assistant.chat.session]") == ["code", "s-code", "s-chat"]
        assert rows(rig, "code") == [["you", "old code"], ["claude", "old code reply"]]
        assert rows(rig, "chat") == [["you", "old chat"], ["claude", "old chat reply"]]
        assert rig.probe("Assistant.code.archive.map(a => a.title)") == ["put away"]
        assert all(rows(rig, k) == [] for k in ("codeb", "codec", "coded", "codee"))
        # a closed tab named where a tab is kept
        rig.stop_shell("TERM")
        rig.write_state("assistant.json", dict(old, tab="codec"))
        with open(os.path.join(rig.run_dir, "criticality-assistant-plate"), "w") as f:
            json.dump({"screen": "HEADLESS-1", "tab": "coded", "locked": False, "engaged": True}, f)
        rig.start_shell(sync=False)
        rig.wait_probe("Assistant.loaded", True, 20)
        assert rig.probe("[Assistant.openTabs, Assistant.lastTab]") == [["chat", "code"], "code"]
        wait_pane(rig, "code")


def check_ctrl_tab_steps_through_the_tabs(rig):
    """Ctrl+Tab goes on to the next open tab, round from the last to chat;
    Ctrl+Shift+Tab goes back."""
    with scene(rig):
        assert rig.probe("[Assistant.openTab(), Assistant.openTab()]") == ["codeb", "codec"]
        rig.ipc("assistant", "chat")
        wait_pane(rig, "chat")
        rig.settle(0.6)
        keyboard_to_plate(rig)
        for tab in ("code", "codeb", "codec", "chat"):
            rig.key_until("ctrl+Tab", lambda: (pane(rig) or {}).get("tab") == tab, what="the plate on %s after Ctrl+Tab" % tab)
        for tab in ("codec", "codeb"):
            rig.key_until("ctrl+shift+Tab", lambda: (pane(rig) or {}).get("tab") == tab, what="the plate on %s after Ctrl+Shift+Tab" % tab)


def check_tab_row_pictures(rig):
    """The tab row with three code tabs, codeb at work, at text size 1.0
    and 1.35: the code key reads the tab's whole title, and the tabs list
    has a row a tab and the key for another. Pictures of both are kept
    with RIG_KEEP_SHOTS=1."""
    saved = rig.read_config()
    with scene(rig):
        try:
            assert rig.probe("[Assistant.openTab(), Assistant.openTab()]") == ["codeb", "codec"]
            send(rig, "codec", "hello")
            idle(rig, "codec")
            rig.ipc("assistant", "tab", "codeb")
            wait_pane(rig, "codeb")
            send(rig, "codeb", "slow")
            # (codec's reply read, and its notification off the picture)
            rig.probe(ch("codec") + ".unseen = false")
            rig.probe("Notifs.clear()")
            for scale in (1.0, 1.35):
                rig.write_config({"appearance": {"fontScale": scale}})
                rig.wait_probe("Config.appearance.fontScale", scale, 15)
                rig.probe(PANE + ".sheet = ''")
                rig.settle(0.8)
                legend = rig.probe(LEGEND % PANE)
                assert legend == ["CLAUDE CODE 2", False], legend
                keep(rig, "assistant-tabs-row-%s" % scale)
                rig.probe(PANE + ".toggleSheet('tabs')")
                rig.settle(0.5)
                listed = rig.probe(PANE + ".tabRows.map(r => r.label)")
                assert listed == ["CLAUDE CODE", "CLAUDE CODE 2", "CLAUDE CODE 3", "NEW CLAUDE CODE TAB"], listed
                keep(rig, "assistant-tabs-sheet-%s" % scale)
            rig.probe(PANE + ".sheet = ''")
            idle(rig, "codeb")
        finally:
            rig.write_config(saved, replace=True)
            rig.wait_probe("Config.appearance.fontScale", saved.get("appearance", {}).get("fontScale", 1), 15)


def keep(rig, name):
    path = rig.shot(name)
    assert os.path.getsize(path) > 2000, "the screenshot %s is empty" % path
    if os.environ.get("RIG_KEEP_SHOTS") != "1":
        os.remove(path)
