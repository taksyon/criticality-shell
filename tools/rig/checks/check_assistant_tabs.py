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

And a folder for each tab: the one picked is the claude's working
directory, kept with the tab's settings; a folder that is not there is
refused; two tabs in one folder are warned of; each code tab's claude is
told its name, its folder and the other code tabs; a reply (or what is
selected in it) passed on to another tab starts a turn there, or is
queued there with that tab at work.

And a session made outside the panel (a terminal, another machine)
taken up on a code tab by its id.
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
        lit: Qt.colorEqual(caret.color, Colours.peach), plain: Qt.colorEqual(caret.color, Colours.text)};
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
    if ("folder" in Assistant.code)
        Assistant.code.folder = "";
    if ("label" in Assistant.code)
        Assistant.code.label = "";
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
        # (from before the archive file too: its conversations put away
        # are in assistant.json, moved over at the start)
        for name in ("assistant-live.json", "assistant-archive.json"):
            if os.path.exists(rig.state_path(name)):
                os.remove(rig.state_path(name))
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


def folder(rig, name):
    """A folder in the rig's home, made afresh."""
    path = os.path.join(rig.home, name)
    os.makedirs(path, exist_ok=True)
    return path


def set_folder(rig, key, path):
    return rig.probe("Assistant.setFolder(%s, %s)" % (json.dumps(key), json.dumps(path)))


def last_call(rig, since, text):
    """The args of the claude the shell started on that message."""
    found = [c["args"] for c in rig.claude_calls()[since:] if c["text"] == text]
    assert len(found) == 1, (text, [c["text"] for c in rig.claude_calls()[since:]])
    return found[0]


def told(args):
    return args[args.index("--append-system-prompt") + 1]


def check_each_tab_works_in_its_folder(rig):
    """The folder picked for a tab (the plate, IPC) is its claude's working
    directory; kept with the tab's settings, the same after a restart; a
    conversation moved to another folder starts a new session there; ""
    goes back to assistant.directory."""
    with scene(rig):
        a, b, b2 = folder(rig, "tab-a"), folder(rig, "tab-b"), folder(rig, "tab-b2")
        default = rig.probe("Assistant.code.directory")
        assert rig.probe("Assistant.openTab()") == "codeb"
        assert set_folder(rig, "code", a) == "set"
        assert rig.ipc("assistant", "folder", "codeb", "~/tab-b/") == "set"
        assert rig.probe("[%s.directory, %s.directory]" % (ch("code"), ch("codeb"))) == [a, b]
        lines = rig.ipc("assistant", "tabs").splitlines()
        assert lines[1].endswith("~/tab-a") and lines[2].endswith("~/tab-b"), lines
        send(rig, "code", "where")
        send(rig, "codeb", "where")
        idle(rig, "code")
        idle(rig, "codeb")
        assert rows(rig, "code")[-1][1].endswith(" in " + a), rows(rig, "code")
        assert rows(rig, "codeb")[-1][1].endswith(" in " + b), rows(rig, "codeb")
        kept = rig.read_state("assistant.json")
        assert kept["code"]["prefs"]["folder"] == a and kept["codeb"]["prefs"]["folder"] == b, (kept["code"]["prefs"], kept["codeb"]["prefs"])
        rig.restart_shell("TERM", sync=False)
        rig.wait_probe("Assistant.loaded", True, 20)
        assert rig.probe("[%s.directory, %s.directory, %s.folder]" % (ch("code"), ch("codeb"), ch("chat"))) == [a, b, ""]
        # moved: a new session (no --resume), a note saying so
        assert rig.probe(ch("codeb") + ".session") == "s-1"
        assert set_folder(rig, "codeb", b2) == "set"
        assert rows(rig, "codeb")[-1][0] == "note" and "~/tab-b2" in rows(rig, "codeb")[-1][1], rows(rig, "codeb")
        asked = len(rig.claude_calls())
        send(rig, "codeb", "where again")
        idle(rig, "codeb")
        assert "--resume" not in last_call(rig, asked, "where again")
        assert rows(rig, "codeb")[-1][1].endswith(" in " + b2), rows(rig, "codeb")
        # (and in it, the next turn resumes as before)
        asked = len(rig.claude_calls())
        send(rig, "codeb", "and again")
        idle(rig, "codeb")
        args = last_call(rig, asked, "and again")
        assert "--resume" in args and args[args.index("--resume") + 1] == "s-1", args
        # back to the setting's
        assert set_folder(rig, "code", "") == "set"
        send(rig, "code", "where now")
        idle(rig, "code")
        assert rows(rig, "code")[-1][1].endswith(" in " + default), rows(rig, "code")
        assert rig.probe(ch("code") + ".folder") == ""


def check_a_past_conversation_takes_its_folder_back(rig):
    """A conversation had in a tab's folder, taken back out of the history
    on a tab working elsewhere, takes that tab to its folder (a note says
    so), and its session goes on there; one from the setting's folder
    takes it back to the setting."""
    with scene(rig):
        a = folder(rig, "tab-a")
        assert rig.probe("Assistant.openTab()") == "codeb"
        assert set_folder(rig, "codeb", a) == "set"
        send(rig, "codeb", "where sess pa")
        idle(rig, "codeb")
        assert rig.ipc("assistant", "closeTab", "codeb") == "closed"
        put = rig.probe("Assistant.code.archive[0]")
        assert put["dir"] == a and put["tab"] == "codeb" and put["session"] == "s-pa", put
        send(rig, "code", "here sess pb")
        idle(rig, "code")
        rig.probe("Assistant.code.resume(0)")
        assert rig.probe("[Assistant.code.folder, Assistant.code.directory, Assistant.code.session]") == [a, a, "s-pa"]
        assert rows(rig, "code")[-1] == ["note", "working in ~/tab-a again, where this conversation was had"], rows(rig, "code")
        asked = len(rig.claude_calls())
        send(rig, "code", "where again")
        idle(rig, "code")
        args = last_call(rig, asked, "where again")
        assert "--resume" in args and args[args.index("--resume") + 1] == "s-pa", args
        assert rows(rig, "code")[-1][1].endswith(" in " + a), rows(rig, "code")
        # (the one put away just now was had in the setting's folder)
        assert rig.probe("Assistant.code.archive[0].title") in titles("here sess pb")
        rig.probe("Assistant.code.resume(0)")
        assert rig.probe("[Assistant.code.folder, Assistant.code.session]") == ["", "s-pb"]


def check_missing_folder_is_refused(rig):
    """A folder that is not there, a file, a path that is not a full one,
    a tab that is not open, a tab at work: each refused, the folder left
    as it was. A folder picked that has gone since: the message is not
    sent, no claude is started, and a note says why; nothing makes it."""
    with scene(rig):
        a = folder(rig, "tab-gone")
        afile = os.path.join(rig.home, "a-file")
        with open(afile, "w") as f:
            f.write("not a folder")
        assert rig.probe("Assistant.openTab()") == "codeb"
        for path, said in ((os.path.join(rig.home, "nope"), "no such folder: ~/nope"), (afile, "not a folder: ~/a-file"),
                           ("rel/path", "not a full path: rel/path")):
            assert set_folder(rig, "codeb", path) == said, path
            assert rig.ipc("assistant", "folder", "codeb", path) == said, path
        assert rig.probe(ch("codeb") + ".folder") == ""
        assert set_folder(rig, "codec", a).startswith("no such tab")
        assert set_folder(rig, "chat", a).startswith("no such tab")
        send(rig, "codeb", "slow")
        rig.wait_for(lambda: state(rig, "codeb")["busy"], 5, what="codeb at work")
        assert set_folder(rig, "codeb", a).startswith("busy")
        idle(rig, "codeb")
        assert rig.probe(ch("codeb") + ".folder") == ""
        assert set_folder(rig, "codeb", a) == "set"
        os.rmdir(a)
        asked = len(rig.claude_calls())
        assert rig.probe("%s.send('where')" % ch("codeb")) is False
        last = rows(rig, "codeb")[-1]
        assert last[0] == "note" and "~/tab-gone" in last[1] and "not there" in last[1], last
        # (tried again, the note is not said twice)
        held = len(rows(rig, "codeb"))
        assert rig.probe("%s.send('where')" % ch("codeb")) is False
        assert len(rows(rig, "codeb")) == held, rows(rig, "codeb")
        rig.settle(1)
        assert len(rig.claude_calls()) == asked and not state(rig, "codeb")["running"]
        assert not os.path.exists(a)
        # (and passed on to, or asked over IPC, the same, saying why)
        assert rig.probe("Assistant.passTo('code', 'codeb', 'hello')") == "the folder ~/tab-gone of claude code 2 is not there"
        assert rig.ipc("assistant", "askTab", "codeb", "hello") == "no folder: ~/tab-gone is not there"
        assert len(rows(rig, "codeb")) == held, rows(rig, "codeb")
        assert len(rig.claude_calls()) == asked and not os.path.exists(a)


def check_folders_have_their_colours(rig):
    """Each folder the code tabs work in has a colour of its own: two tabs
    in one folder (the setting's, or one picked, spelt with .. or through
    a link too) are in one colour, and in another folder in another, which
    a tab keeps as others come and go. Setting the folder says who works
    there too, and the empty conversation says it. Two folders of one git
    repository are in two colours, and warn in amber."""
    with scene(rig):
        a, b = folder(rig, "tab-a"), folder(rig, "tab-b")
        assert rig.probe("Assistant.openTab()") == "codeb"
        rig.ipc("assistant", "tab", "code")
        wait_pane(rig, "code")
        rows_ = lambda: rig.probe(PANE + ".tabRows.filter(r => !r.add).map(r => [r.place, String(r.placeInk), r.warn, r.note])")
        inks = rig.probe("Assistant.folderInks.map(c => String(c))")
        assert len(set(inks)) == 5 >= rig.probe("Assistant.pool.length"), inks
        assert rig.probe("[%s.sharing.map(c => c.key), %s.sharing.map(c => c.key)]" % (ch("code"), ch("codeb"))) == [["codeb"], ["code"]]
        here = rig.probe("Assistant.tilde(Assistant.code.directory)")
        said = rows_()
        assert [r[0] for r in said] == [here, here] and said[0][1] == said[1][1] and said[0][1] in inks, said
        assert not any(r[2] or "SAME" in r[3] for r in said), said
        assert set_folder(rig, "codeb", a) == "set"
        apart = rows_()
        assert apart[0][1] == said[0][1] and apart[1][0] == "~/tab-a" and apart[1][1] in inks and apart[1][1] != apart[0][1], apart
        assert set_folder(rig, "code", a) == "set: claude code 2 works there too"
        said = rows_()
        assert [r[:2] for r in said] == [apart[1][:2]] * 2, "%r, not both as %r" % (said, apart[1])
        # (the conversation on show, with nothing said yet)
        rig.wait_for(lambda: rig.probe("(function(p) { const find = (i) => { if (!i) return false; if (i.text !== undefined && String(i.text).includes('CLAUDE CODE 2 works there too') && i.visible) return true; return (i.children || []).some(find); }; return find(p); })(" + PANE + ")"),
                     5, what="the empty conversation saying who else works there")
        assert set_folder(rig, "code", b) == "set"
        # (three in one)
        assert rig.probe("Assistant.openTab()") == "codec"
        assert set_folder(rig, "codec", b) == "set: claude code works there too"
        said = rows_()
        assert said[0][1] == said[2][1] != said[1][1] == apart[1][1], said
        rig.probe(PANE + ".toggleSheet('tabs')")
        rig.settle(0.5)
        rig.shot("tabs-folder-colours")
        drawn = rig.probe("""(function(p) { const o = []; const go = i => { if (i.objectName === 'sheetPlace' && i.visible) o.push([i.text, String(i.color)]);
            for (const c of i.children || []) go(c); }; go(p); return o; })(%s)""" % PANE)
        assert drawn == [r[:2] for r in said], drawn
        rig.probe("(%s.sheet = '', true)" % PANE)
        assert set_folder(rig, "codeb", b) == "set: claude code, claude code 3 work there too"
        assert len({r[1] for r in rows_()}) == 1, rows_()
        # (spelt another way, through .. or a link: the same folder)
        assert set_folder(rig, "codec", os.path.join(a, "..", "tab-a")) == "set"
        assert rig.probe(ch("codec") + ".folder") == os.path.realpath(a)
        link = os.path.join(rig.home, "link-a")
        os.symlink(a, link)
        assert set_folder(rig, "codeb", link) == "set: claude code 3 works there too"
        assert rig.probe(ch("codeb") + ".folder") == link
        said = rows_()
        assert said[1][0] == "~/link-a" and said[1][1] == said[2][1] != said[0][1], said
        # (two folders of one git repository: one index)
        repo = folder(rig, "repo")
        os.makedirs(os.path.join(repo, ".git"), exist_ok=True)
        os.makedirs(os.path.join(repo, "sub"), exist_ok=True)
        assert set_folder(rig, "codeb", repo) == "set"
        assert set_folder(rig, "codec", os.path.join(repo, "sub")) == "set: claude code 2 works in the same repository too"
        said = rows_()
        assert said[1][2:] == [True, "SAME REPOSITORY AS CLAUDE CODE 3"] and len({r[1] for r in said}) == 3, said
        assert rig.ipc("assistant", "closeTab", "codec") == "closed"
        assert set_folder(rig, "codeb", a) == "set"
        assert set_folder(rig, "code", a) == "set: claude code 2 works there too"
        assert rig.ipc("assistant", "closeTab", "codeb") == "closed"
        # five folders at once: five colours, none of them moved by the next
        seen = []
        for n in range(5):
            key = "code" if n == 0 else rig.probe("Assistant.openTab()")
            assert set_folder(rig, key, folder(rig, "five-%d" % n)) == "set"
            now = [r[1] for r in rows_()]
            assert now[:n] == seen and len(set(now)) == n + 1, "%r after %r" % (now, seen)
            seen = now


def check_folder_picked_in_the_tabs_list(rig):
    """The folder key on a tab's row of the tabs list opens the folder
    list on the folder the tab works in, hidden folders too; going into
    one and WORK IN THIS FOLDER sets it and brings the tabs list back;
    Escape goes back to the tabs list; THE SETTINGS' FOLDER undoes it."""
    with scene(rig):
        top = folder(rig, "tree")
        for sub in ("one", ".hidden", "two"):
            os.makedirs(os.path.join(top, sub), exist_ok=True)
        with open(os.path.join(top, "a-file"), "w") as f:
            f.write("x")
        assert rig.probe("Assistant.openTab()") == "codeb"
        assert set_folder(rig, "codeb", top) == "set"
        rig.ipc("assistant", "tab", "codeb")
        wait_pane(rig, "codeb")
        rig.probe(PANE + ".toggleSheet('tabs')")
        assert rig.probe(PANE + ".tabRows.map(r => r.act ?? '')") == ["folder_open", "folder_open", ""]
        rig.probe(PANE + ".pickFolder('codeb')")
        assert pane(rig)["sheet"] == "folder"
        rig.wait_probe(PANE + ".folderList", [".hidden", "one", "two"], 5)
        assert rig.probe(PANE + ".folderDir") == top
        rig.settle(0.4)
        keep(rig, "assistant-tabs-folder")
        labels = lambda: rig.probe("(function(p) { const find = (i, test) => { if (!i) return null; if (test(i)) return i; for (const k of (i.children || [])) { const f = find(k, test); if (f) return f; } return null; }; "
                                   "const s = find(p, i => i.items !== undefined && i.visible && i.title !== undefined && String(i.title).startsWith('FOLDER')); return s ? s.items.map(r => r.label) : null; })(" + PANE + ")")
        assert labels() == ["WORK IN THIS FOLDER", "FILE PICKER…", "THE SETTINGS' FOLDER", "..", ".hidden", "one", "two"], labels()
        rig.probe(PANE + ".browseFolders(%s)" % json.dumps(os.path.join(top, "two")))
        rig.wait_probe(PANE + ".folderList", [], 5)
        rig.probe(PANE + ".useFolder(%s.folderDir)" % PANE)
        assert pane(rig)["sheet"] == "tabs"
        assert rig.probe(ch("codeb") + ".folder") == os.path.join(top, "two")
        # Escape from the folder list: the tabs list
        rig.probe(PANE + ".pickFolder('codeb')")
        rig.settle(0.4)
        keyboard_to_plate(rig)
        rig.key_until("Escape", lambda: (pane(rig) or {}).get("sheet") == "tabs", what="the tabs list back after Escape")
        rig.probe(PANE + ".pickFolder('codeb')")
        rig.probe(PANE + ".useFolder('')")
        assert pane(rig)["sheet"] == "tabs" and rig.probe(ch("codeb") + ".folder") == ""
        # WORK IN THIS FOLDER on the setting's own folder: it follows the
        # setting still, and the list has no THE SETTINGS' FOLDER
        rig.probe(PANE + ".pickFolder('codeb')")
        assert rig.probe(PANE + ".folderDir") == rig.probe("Assistant.code.directory")
        rig.probe(PANE + ".useFolder(%s.folderDir)" % PANE)
        assert pane(rig)["sheet"] == "tabs" and rig.probe(ch("codeb") + ".folder") == ""
        rig.probe(PANE + ".pickFolder('codeb')")
        rig.wait_for(lambda: (labels() or [""])[0] == "WORK IN THIS FOLDER", 5, what="the folder list")
        assert "THE SETTINGS' FOLDER" not in labels(), labels()
        rig.probe(PANE + ".sheet = 'tabs'")
        # a refusal stays on the folder list, said on its first row
        send(rig, "codeb", "slow")
        rig.wait_for(lambda: state(rig, "codeb")["busy"], 5, what="codeb at work")
        rig.probe(PANE + ".pickFolder('codeb')")
        rig.probe(PANE + ".useFolder(%s)" % json.dumps(top))
        assert pane(rig)["sheet"] == "folder" and rig.probe(PANE + ".folderSaid").startswith("busy")
        idle(rig, "codeb")


def check_folders_sorted_by_name(rig):
    """The key by the folder list's title puts the folders in order of
    name (hidden ones first, whatever their case, 9 before 10) and back in
    the order they are listed in; the order picked is there in the next
    folder, on another tab and after a restart. The other lists have no
    such key."""
    names = ["run 10", "run 9", "Beta", "alpha", ".zeta", ".Eta", "gamma", "run 9b", "007", "Élan"]
    want = [".Eta", ".zeta", "007", "alpha", "Beta", "Élan", "gamma", "run 9", "run 9b", "run 10"]
    shown = PANE + ".folderList"
    # the list as it is with no sort of the shell's
    plain = PANE + ".foldersListed"
    with scene(rig):
        top = folder(rig, "sorted")
        for n in names:
            os.makedirs(os.path.join(top, n), exist_ok=True)
        assert rig.probe("Assistant.openTab()") == "codeb"
        assert set_folder(rig, "codeb", top) == "set"
        try:
            rig.ipc("assistant", "tab", "codeb")
            wait_pane(rig, "codeb")
            key = lambda: rig.spot("objectName", "sheetSort", top=PANE)
            rig.probe(PANE + ".toggleSheet('tabs')")
            rig.settle(0.3)
            assert key() is None, "a sort key on the list of tabs"
            rig.probe(PANE + ".pickFolder('codeb')")
            rig.wait_probe(shown + ".length", len(names), 5)
            listed = rig.probe(plain)
            assert rig.probe(shown) == listed != want, (listed, rig.probe(shown))
            at = rig.wait_for(key, 5, what="the sort key")
            rig.click(*at)
            rig.wait_probe(shown, want, 5)
            rig.settle(0.3)
            keep(rig, "assistant-folders-by-name")
            rig.write_config({"appearance": {"fontScale": 1.35}})
            rig.wait_probe("Config.appearance.fontScale", 1.35)
            rig.settle(0.5)
            keep(rig, "assistant-folders-by-name-large")
            rig.write_config({"appearance": {"fontScale": 1}})
            # (the next folder, and another tab)
            rig.probe(PANE + ".browseFolders(%s)" % json.dumps(os.path.dirname(top)))
            rig.wait_probe(shown + ".length > 0", True, 5)
            rig.probe(PANE + ".pickFolder('code')")
            rig.probe(PANE + ".browseFolders(%s)" % json.dumps(top))
            rig.wait_probe(shown, want, 5)
            rig.wait_for(lambda: rig.read_state("assistant.json").get("foldersByName") is True, 10, what="the order in assistant.json")
            rig.restart_shell()
            rig.wait_probe("Assistant.foldersByName", True, 15)
            rig.probe("Assistant.sortFolders(false)")
            rig.wait_for(lambda: rig.read_state("assistant.json").get("foldersByName") is False, 10, what="the other order in assistant.json")
        finally:
            rig.write_config({"appearance": {"fontScale": 1}})
            rig.probe("Assistant.sortFolders(false)")


# every item on show under the plate with that objectName: its middle
NAMED_JS = """(function(p, name) {
    const out = [];
    const walk = i => {
        if (!i || i.visible === false)
            return;
        if (i.objectName === name)
            out.push(root.spot(i));
        for (const k of (i.children || []))
            walk(k);
    };
    walk(p);
    return out;
})(%s, %s)"""


def named(rig, name):
    return rig.probe(NAMED_JS % (PANE, json.dumps(name)))


def check_a_session_from_elsewhere_taken_up(rig):
    """`assistant resume <tab> <id>` takes up a Claude Code session made
    outside the panel (a terminal, another machine): only a session id,
    only a code tab, only one made in the tab's folder (its file under
    ~/.claude/projects), not one another tab has, not while the tab is at
    work. What was on the plate goes to the history, a note says what was
    taken up, it is kept in the state file, and the tab's next message
    resumes it."""
    sid = "0a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d"
    with scene(rig):
        assert rig.probe("Assistant.openTab()") == "codeb"
        home = rig.probe(ch("code") + ".directory")
        for key, arg, why in (("code", "not-an-id", "not a session id"), ("chat", sid, "no such tab"), ("codec", sid, "no such tab"),
                              ("code", sid, "no session " + sid + " made in ")):
            said = rig.ipc("assistant", "resume", key, arg)
            assert said.startswith(why), (key, arg, said)
        made = os.path.join(rig.home, ".claude", "projects", "".join(c if c.isalnum() and c.isascii() else "-" for c in os.path.realpath(home)))
        os.makedirs(made, exist_ok=True)
        with open(os.path.join(made, sid + ".jsonl"), "w") as f:
            f.write("{}\n")
        # something on the plate: put away in the history first
        send(rig, "code", "before the move")
        idle(rig, "code")
        assert rig.ipc("assistant", "resume", "code", sid.upper()) == "resumed"
        assert rig.probe("[%s.session, %s.sessionDir]" % (ch("code"), ch("code"))) == [sid, home]
        assert [r[0] for r in rows(rig, "code")] == ["note"] and sid in rows(rig, "code")[0][1], rows(rig, "code")
        assert rig.probe(ch("code") + ".archive[0].log.some(r => r.body === 'before the move')") is True
        assert rig.ipc("assistant", "resume", "code", sid).startswith("resumed: ")
        assert rig.ipc("assistant", "resume", "codeb", sid) == "taken: code has that session"
        rig.wait_for(lambda: ((rig.read_state("assistant.json") or {}).get("code") or {}).get("session") == sid, 5, what="the session in the state file")
        asked = len(rig.claude_calls())
        send(rig, "code", "after the move")
        idle(rig, "code")
        args = last_call(rig, asked, "after the move")
        assert args[args.index("--resume") + 1] == sid, args


def check_a_tab_takes_a_name_of_your_own(rig):
    """A code tab can be named: over IPC (spaces run together, cut to 20
    characters; its own name or "" takes the number back; a name another
    tab has, or one the tabs have of themselves, is refused, and chat has
    none), on its title, in the tabs IPC lists, kept in the state file and
    there after a restart, and what its claude and its sibling's are told.
    On the plate the pencil on a tab's row opens a field: Enter names the
    tab and the code key reads it, a refusal is said in the list's
    heading, Escape leaves the name and the list as they were. A tab
    closed and opened again has its number back."""
    with scene(rig):
        assert rig.probe("Assistant.openTab()") == "codeb"
        assert rig.ipc("assistant", "rename", "codeb", "  Shell   work ") == "named"
        assert rig.probe("[%s.label, %s.title, %s.name]" % ((ch("codeb"),) * 3)) == ["Shell work", "SHELL WORK", "Shell work"]
        assert "SHELL WORK" in rig.ipc("assistant", "tabs").splitlines()[2]
        for key, name, why in (("code", "shell WORK", "taken: codeb"), ("code", "Claude Code 2", "taken: that is a name"), ("codeb", "claude", "taken: that is a name"),
                               ("chat", "talk", "kept"), ("codex", "x", "no such tab"), ("codec", "x", "no such tab")):
            said = rig.ipc("assistant", "rename", key, name)
            assert said.startswith(why), (key, name, said)
        assert rig.probe("[%s.label, %s.label]" % (ch("code"), ch("codeb"))) == ["", "Shell work"]
        assert rig.ipc("assistant", "rename", "code", "a very long name for a tab indeed") == "named"
        assert rig.probe(ch("code") + ".label") == "a very long name for"
        assert rig.ipc("assistant", "rename", "code", "claude CODE") == "unnamed"
        assert rig.probe("[%s.label, %s.title]" % (ch("code"), ch("code"))) == ["", "CLAUDE CODE"]
        # what the claudes are told
        a = folder(rig, "tab-a")
        assert set_folder(rig, "codeb", a) == "set"
        asked = len(rig.claude_calls())
        send(rig, "codeb", "hello b")
        idle(rig, "codeb")
        assert 'the panel\'s "Shell work" tab, working in ~/tab-a.' in told(last_call(rig, asked, "hello b"))
        asked = len(rig.claude_calls())
        send(rig, "code", "hello a")
        idle(rig, "code")
        assert '"Shell work" in ~/tab-a' in told(last_call(rig, asked, "hello a"))
        # kept, and there after a restart
        rig.wait_for(lambda: ((rig.read_state("assistant.json") or {}).get("codeb") or {}).get("prefs", {}).get("label") == "Shell work", 5, what="the name in the state file")
        rig.restart_shell("TERM", sync=False)
        rig.wait_probe("Assistant.loaded", True, 20)
        assert rig.probe("[%s.label, %s.label]" % (ch("code"), ch("codeb"))) == ["", "Shell work"]
        # on the plate: the pencil of the first code tab's row
        rig.ipc("assistant", "tab", "codeb")
        wait_pane(rig, "codeb")
        code_key = "root.find(%s, 'objectName', 'codeKey').text" % PANE
        assert rig.probe(code_key) == "SHELL WORK"
        rig.probe(PANE + ".toggleSheet('tabs')")
        rig.wait_for(lambda: len(named(rig, "sheetRename")) == 2, 5, what="a pencil on each tab's row")
        rig.settle(0.4)
        rig.click(*named(rig, "sheetRename")[0])
        rig.wait_for(lambda: len(named(rig, "sheetNameField")) == 1, 5, what="the name's field")
        rig.type("Reactor")
        rig.key("Return")
        rig.wait_probe(ch("code") + ".label", "Reactor")
        assert pane(rig)["sheet"] == "tabs" and not named(rig, "sheetNameField")
        assert rig.probe(PANE + ".tabRows.map(r => r.label)") == ["REACTOR", "SHELL WORK", "NEW CLAUDE CODE TAB"]
        keep(rig, "assistant-tabs-named")
        # a name another tab has: refused, said in the heading
        rig.click(*named(rig, "sheetRename")[0])
        rig.wait_for(lambda: len(named(rig, "sheetNameField")) == 1, 5, what="the name's field")
        rig.key("ctrl+a")
        rig.type("shell work")
        rig.key("Return")
        rig.wait_for(lambda: rig.probe(PANE + ".nameSaid").startswith("taken"), 5, what="the refusal")
        assert rig.probe(ch("code") + ".label") == "Reactor"
        assert rig.spot("text", "NOT NAMED · TAKEN: CODEB IS CALLED THAT", top=PANE) is not None
        # Escape: the name and the list as they were
        rig.click(*named(rig, "sheetRename")[1])
        rig.wait_for(lambda: len(named(rig, "sheetNameField")) == 1, 5, what="the name's field")
        rig.type("zzz")
        rig.key("Escape")
        rig.wait_for(lambda: not named(rig, "sheetNameField"), 5, what="the field gone")
        assert pane(rig)["sheet"] == "tabs"
        assert rig.probe(ch("codeb") + ".label") == "Shell work"
        # emptied: its number again
        rig.click(*named(rig, "sheetRename")[0])
        rig.wait_for(lambda: len(named(rig, "sheetNameField")) == 1, 5, what="the name's field")
        rig.key("ctrl+a")
        rig.key("BackSpace")
        rig.key("Return")
        rig.wait_probe(ch("code") + ".label", "")
        rig.probe(PANE + ".sheet = ''")
        # (the pointer off the plate: left on it, it lights the keys of
        # whatever row the next check puts there)
        rig.move(600, 400)
        # closed and opened again: its number
        assert rig.ipc("assistant", "closeTab", "codeb") == "closed"
        assert rig.probe("Assistant.openTab()") == "codeb"
        assert rig.probe("[%s.label, %s.title]" % (ch("codeb"), ch("codeb"))) == ["", "CLAUDE CODE 2"]


def check_system_prompt_names_the_tab_and_its_siblings(rig):
    """Each code tab's claude is told, beside its own system prompt, its
    tab's name and folder, and the other code tabs open with theirs; with
    none open, that there is none; chat is told nothing of them."""
    with scene(rig):
        a, c = folder(rig, "tab-a"), folder(rig, "tab-c")
        assert rig.probe("[Assistant.openTab(), Assistant.openTab()]") == ["codeb", "codec"]
        assert set_folder(rig, "codeb", a) == "set"
        assert set_folder(rig, "codec", c) == "set"
        home = rig.probe("Assistant.tilde(Assistant.code.directory)")
        asked = len(rig.claude_calls())
        send(rig, "codeb", "hello b")
        idle(rig, "codeb")
        said = told(last_call(rig, asked, "hello b"))
        assert 'the panel\'s "Claude Code 2" tab, working in ~/tab-a.' in said, said
        assert '"Claude Code" in %s, "Claude Code 3" in ~/tab-c.' % home in said, said
        assert "narrow side panel" in said and len(said) < 700, said
        assert rig.ipc("assistant", "closeTab", "codec") == "closed"
        assert rig.ipc("assistant", "closeTab", "codeb") == "closed"
        asked = len(rig.claude_calls())
        send(rig, "code", "hello a")
        idle(rig, "code")
        said = told(last_call(rig, asked, "hello a"))
        assert 'the panel\'s "Claude Code" tab, working in %s. No other Claude Code tab is open.' % home in said, said
        asked = len(rig.claude_calls())
        send(rig, "chat", "hello chat")
        idle(rig, "chat")
        args = last_call(rig, asked, "hello chat")
        assert "--append-system-prompt" not in args and not any("Claude Code" in x for x in args), args


PASSED = "Passed on by the user from the Claude Code tab:\n\n"


def plate_on_reply(rig):
    """The plate on the first code tab with a reply there: its row."""
    send(rig, "code", "hello")
    idle(rig, "code")
    rig.ipc("assistant", "tab", "code")
    wait_pane(rig, "code")
    rig.settle(0.4)
    got = rows(rig, "code")
    assert [r[0] for r in got] == ["you", "claude"], got
    return 1, got[1][1]


def check_pass_on_to_an_idle_tab(rig):
    """A reply's pass-on key lists the other code tabs and a new one;
    passed to an idle tab it is that tab's next message, saying where it
    came from, and a turn begins there; what is selected in a reply goes
    on alone, here to a new tab."""
    with scene(rig):
        assert rig.probe("Assistant.openTab()") == "codeb"
        at, reply = plate_on_reply(rig)
        # the key, on the reply under the pointer (none on what you said)
        keys = """(function(p) {
            const all = [];
            const walk = (i) => { if (!i) return; if (i.objectName === "passKey") all.push(i); for (const k of (i.children || [])) walk(k); };
            walk(p);
            return all.map(k => { const a = k.mapToItem(null, k.width / 2, k.height / 2); return [Math.round(a.x), Math.round(a.y), k.visible]; });
        })(""" + PANE + ")"
        spots = rig.probe(keys)
        assert len(spots) == 2 and not any(v for _, _, v in spots), spots
        x, y, _ = spots[1]
        rig.move(x - 60, y + 20)
        rig.wait_for(lambda: [v for _, _, v in rig.probe(keys)] == [False, True], 5, what="the pass-on key on the reply under the pointer: %s" % rig.probe(keys))
        keep(rig, "assistant-tabs-pass-key")
        rig.click(x, y)
        rig.wait_for(lambda: pane(rig)["sheet"] == "pass", 5, what="the pass-on list after a click on the key")
        assert rig.probe(PANE + ".passRows.map(r => r.label)") == ["CLAUDE CODE 2", "NEW CLAUDE CODE TAB"]
        assert rig.probe(PANE + ".passing") == {"from": "code", "text": reply, "part": False}
        rig.settle(0.3)
        keep(rig, "assistant-tabs-pass")
        rig.probe(PANE + ".passTo(0)")
        assert pane(rig)["sheet"] == "" and pane(rig)["tab"] == "code"
        idle(rig, "codeb")
        got = rows(rig, "codeb")
        assert got[0] == ["you", PASSED + reply] and got[1][0] == "claude" and got[1][1].startswith("Reply to **Passed on"), got
        assert rows(rig, "code") == [["you", "hello"], ["claude", reply]]
        # what is selected: a word of the reply's code
        picked = rig.probe("""(function(p) {
            const find = (i, test) => { if (!i) return null; if (test(i)) return i; for (const k of (i.children || [])) { const f = find(k, test); if (f) return f; } return null; };
            const code = find(p, i => i.objectName === "replyCode" && i.visible && String(i.text).length > 0);
            code.forceActiveFocus();
            code.select(0, 5);
            return code.selectedText;
        })(""" + PANE + ")")
        assert picked == "print", picked
        rig.probe(PANE + ".passReply(%d)" % at)
        assert rig.probe(PANE + ".passing") == {"from": "code", "text": "print", "part": True}
        rig.probe(PANE + ".passTo(1)")
        rig.wait_probe("Assistant.openTabs", ["chat", "code", "codeb", "codec"], 5)
        idle(rig, "codec")
        assert rows(rig, "codec")[0] == ["you", PASSED + "print"], rows(rig, "codec")
        # (from chat, to the code tabs; none to itself)
        assert rig.probe("Assistant.passTo('code', 'code', 'x')").startswith("the same tab")
        assert rig.probe("Assistant.passTo('code', 'chat', 'x')").startswith("no such tab")
        assert rig.probe("Assistant.passTo('code', 'coded', 'x')").startswith("no such tab")


def check_pass_on_to_a_busy_tab(rig):
    """Passed to a tab at work, a reply waits there as a message sent
    mid-turn does (QUEUED), and the CLI takes it up after its turn."""
    with scene(rig):
        assert rig.probe("Assistant.openTab()") == "codeb"
        at, reply = plate_on_reply(rig)
        send(rig, "codeb", "chain 4 go")
        rig.wait_for(lambda: state(rig, "codeb")["busy"] and state(rig, "codeb")["running"], 5, what="codeb at work")
        rig.probe(PANE + ".passReply(%d)" % at)
        assert rig.probe(PANE + ".passRows[0].detail") == "AT WORK: QUEUED THERE"
        rig.probe(PANE + ".passTo(0)")
        assert pane(rig)["sheet"] == ""
        assert rig.probe(ch("codeb") + ".queue.map(q => q.shown)") == [PASSED + reply]
        rig.wait_for(lambda: len(rows(rig, "codeb")) >= 4, 15, what="the passed reply taken up: %s" % rows(rig, "codeb"))
        idle(rig, "codeb")
        assert rows(rig, "codeb") == [["you", "chain 4 go"], ["claude", "Chain reply to: chain 4 go"], ["you", PASSED + reply],
                                      ["claude", "Chain reply to: " + PASSED + reply]], rows(rig, "codeb")
        assert rig.probe("Assistant.passTo('code', 'codeb', '   ')") == "nothing to pass on"
        # with its reply done and an agent still at work there, a turn
        # begins at once: sent, not queued
        send(rig, "codeb", "agents 6 go")
        rig.wait_for(lambda: rig.probe(ch("codeb") + ".lingering"), 15, what="codeb's reply, its agent at work")
        rig.probe(PANE + ".passReply(%d)" % at)
        assert rig.probe(PANE + ".passRows[0].detail") == "AGENTS AT WORK"
        rig.probe(PANE + ".sheet = ''")
        assert rig.probe("Assistant.passTo('code', 'codeb', 'hello there')") == "sent"
        assert state(rig, "codeb")["busy"]
        rig.wait_for(lambda: any(r == ["you", PASSED + "hello there"] for r in rows(rig, "codeb")), 20, what="the passed words taken up: %s" % rows(rig, "codeb"))
        idle(rig, "codeb")


def keep(rig, name):
    path = rig.shot(name)
    assert os.path.getsize(path) > 2000, "the screenshot %s is empty" % path
    if os.environ.get("RIG_KEEP_SHOTS") != "1":
        os.remove(path)
