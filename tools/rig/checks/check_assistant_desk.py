# tools/rig/checks/check_assistant_desk.py
"""The assistant's window laid out as a desk where it is wide enough
(PaneState `desk`): a column at the left with the tabs, the past
conversations by day and what is left of the plan's use, the conversation
and a box of one piece in the middle, what is under way at the right in a
wider one. Everything the narrow layout has is there to press, nothing is
over anything, and the change between the two keeps the place read, what
is typed, what is selected and the sheet that is up, and does not go back
and forth at the width it comes at. The plate never has it. The pictures
(in the results dir's shots/) are each size, at two text sizes."""

import json
import os

from check_assistant_bank_menu import _click
from check_assistant_header import WINDOW, box, overlap, seen
from check_assistant_low import flow, sized
from check_assistant_place import FILL, VIEW, _same_words, _scroll, _still

RIG = {
    "size": (1800, 1125),
    "config": {"appearance": {"fontScale": 1.0}, "assistant": {"directory": "~", "measure": 760}, "editor": {"bench": True}},
    "sway_config": ['for_window [title="^Assistant$"] floating enable, border none', "floating_maximum_size -1 x -1",
                    "floating_minimum_size 100 x 100"],
    "group": "assistant-desk",
    "timeout": 300,
}

# what has to be there to press, whatever the width: {what: names, any one of them}
WAYS = {
    "talk tab": ["chatKey", "sideTab", "railTab"], "code tab": ["codeKey", "sideTab", "railTab"],
    "past conversations": ["historyKey", "pastSearch"], "a new conversation": ["newKey"],
    "a new tab": ["codeKey", "sideAdd", "railTabs"], "the editor": ["benchKey"],
    "focus mode": ["headMoreKey", "deskFocusKey"], "the plate": ["headMoreKey", "deskPopKey"],
    "attach": ["attachKey"], "commands": ["commandKey"], "agents": ["agentKey"], "model": ["modelKey"],
    "mode": ["modeKey"], "dictate": ["dictateKey"], "send": ["sendKey"],
    "the plan's use": ["usage5h", "usageLine", "sideUnfold"],
}
OLD = ["headTitle", "chatKey", "codeKey", "headMoreKey", "usage5h"]


def _open(rig, w, h, tab="code"):
    rig.probe("(Assistant.used5h = 0.42, Assistant.used7d = 0.18, Assistant.resets5h = 0, Assistant.resets7d = 0)")
    rig.ipc("assistant-window", tab)
    rig.wait_for(lambda: rig.probe(WINDOW + "?.shown ?? false") or None, 15, what="the window's pane")
    return sized(rig, w, h)


def _tidy(rig):
    rig.probe("(function(p) { if (p) { p.sheet = ''; p.menu = ''; p.agentsOut = false; p.entry.clear(); } })(%s)" % WINDOW)
    rig.probe("(function(c) { if (c.lingering || c.busy) c.stop(); c.clear(); c.archive = []; })(Assistant.code)")
    rig.probe("(function() { for (const k of Assistant.openTabs) if (k !== 'chat' && k !== 'code') Assistant.closeTab(k); })()")
    rig.probe("(Assistant.used5h = -1, Assistant.used7d = -1, Assistant.deskSide = true, Assistant.deskWork = true, Config.appearance.fontScale = 1.0)")
    rig.ipc("assistant-window", "close")
    rig.wait_probe("Assistant.windowOpen", False, 10)


def _is(rig, what):
    return rig.probe("%s.%s" % (WINDOW, what))


def _past(rig):
    day = 86400000
    rig.probe("""(function(c) { const n = new Date(); n.setHours(12, 0, 0, 0);
        c.archive = [['The coolant loop never drains', 0], ['Rename the reader keys', 0], ['Why the bar stalls', 1], ['Rig slots', 20]]
            .map((a, i) => ({title: a[0], at: n.getTime() - a[1] * %d - i * 60000, session: 's' + i, dir: '', tab: 'code',
                             log: [{role: 'you', body: a[0]}, {role: 'claude', body: 'Yes.'}]})); })(Assistant.code)""" % day)


def _whole(rig, what, laid):
    """Everything is there to press, inside the pane, in columns that keep
    clear of one another."""
    for way, names in WAYS.items():
        assert any(box(rig, n, WINDOW) for n in names), "%s: no way to %s" % (what, way)
    parts = {n: box(rig, n, WINDOW) for n in
             ["sideColumn", "sideRail", "deskTitle", "deskFolder", "deskFocusKey", "benchKey", "deskPopKey", "talkView", "messageBox", "workColumn"]}
    parts = {n: b for n, b in parts.items() if b}
    for n, b in parts.items():
        assert b["x"] >= -0.5 and b["x"] + b["w"] <= laid["w"] + 0.5 and b["y"] >= -0.5 and b["y"] + b["h"] <= laid["h"] + 0.5, "%s: %s %r" % (what, n, b)
    names = list(parts)
    for i, a in enumerate(names):
        for b in names[i + 1:]:
            assert not overlap(parts[a], parts[b]), "%s: %s is over %s: %r" % (what, a, b, parts)
    # the box is one piece: every key of it inside it, clear of the next
    keys = {n: box(rig, n, WINDOW) for n in ["attachKey", "commandKey", "agentKey", "modelKey", "effortKey", "modeKey", "dictateKey", "sendKey"]}
    keys = {n: b for n, b in keys.items() if b}
    m = parts["messageBox"]
    for n, b in keys.items():
        assert m["x"] <= b["x"] and b["x"] + b["w"] <= m["x"] + m["w"] and m["y"] <= b["y"] and b["y"] + b["h"] <= m["y"] + m["h"], "%s: %s %r is out of the box %r" % (what, n, b, m)
        assert not [o for o, c in keys.items() if o != n and overlap(b, c)], (what, n, keys)
        assert b["w"] <= rig.probe("Tokens.s(150)"), "%s: %s is stretched: %r" % (what, n, b)
    return parts


def check_a_wide_window_is_a_desk(rig):
    mark = rig.mark()
    try:
        rig.probe(FILL % ("code", "code"))
        _past(rig)
        flow(rig, "survey")
        for scale in (1.0, 1.2):
            rig.probe("Config.appearance.fontScale = %s" % scale)
            tag = "" if scale == 1.0 else "-x1.2"
            laid = _open(rig, 1700, 1040)
            rig.shot("desk-1700" + tag)
            assert _is(rig, "desk") and not [n for n in OLD if box(rig, n, WINDOW)], [n for n in OLD if box(rig, n, WINDOW)]
            p = _whole(rig, "1700", laid)
            assert "sideColumn" in p and "workColumn" in p, p
            # a column good to read, the box under it as wide, in the middle
            words = rig.probe("%s.view.columnWidth" % WINDOW)
            assert words <= rig.probe("Tokens.t(760)") + 1, words
            assert abs(p["messageBox"]["w"] - words) <= 30, (p["messageBox"], words)
            mid = p["sideColumn"]["x"] + p["sideColumn"]["w"], p["workColumn"]["x"]
            off = (p["messageBox"]["x"] - mid[0]) - (mid[1] - p["messageBox"]["x"] - p["messageBox"]["w"])
            assert abs(off) < 40, "not in the middle: %r of %r" % (p["messageBox"], mid)

            laid = _open(rig, 1000, 1000)
            rig.shot("desk-1000" + tag)
            p = _whole(rig, "1000", laid)
            assert "sideColumn" in p and "workColumn" not in p, p
            assert box(rig, "workflowBar", WINDOW), "the workflow at work is nowhere"

            laid = _open(rig, 760 if scale == 1.0 else 830, 1000)
            rig.shot("desk-rail" + tag)
            p = _whole(rig, "the narrowest desk", laid)
            assert "sideRail" in p and "sideColumn" not in p, p

            laid = _open(rig, 560, 1000)
            rig.shot("desk-none" + tag)
            assert not _is(rig, "desk") and all(box(rig, n, WINDOW) for n in ("headTitle", "chatKey", "codeKey")), laid
            assert not box(rig, "sideColumn", WINDOW) and not box(rig, "sideRail", WINDOW)
        # low and wide: a desk still, its keys behind the chevron, whose
        # menu rises in the middle column
        rig.probe("Config.appearance.fontScale = 1.0")
        laid = _open(rig, 1500, 500)
        assert _is(rig, "desk") and laid["low"] and box(rig, "sideColumn", WINDOW), laid
        _click(rig, "bankMenuKey")
        menu, key = box(rig, "lowMenu", WINDOW), box(rig, "bankMenuKey", WINDOW)
        rig.shot("desk-low")
        assert menu and abs(menu["x"] - key["x"]) <= 1, (menu, key)
        rig.probe("%s.shutKeys()" % WINDOW)
        # the plain look has the same
        rig.probe("(Config.appearance.fontScale = 1.0, Config.appearance.look = 'plain')")
        laid = _open(rig, 1300, 900)
        rig.shot("desk-plain")
        _whole(rig, "plain", laid)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Config.appearance.look = 'reactor'")
        _tidy(rig)


def check_the_change_does_not_flap(rig):
    """Over the width it comes at it is a desk, and stays one a little under
    it; gone, it takes that width again to come back."""
    try:
        _open(rig, 600, 900)
        at = round(rig.probe("Tokens.s(700)")) + (600 - round(_is(rig, "width")))
        got = []
        for w in (at - 6, at + 4, at - 4, at + 4, at - 12, at - 60, at - 12, at - 4, at + 4):
            sized(rig, w, 900)
            got.append(_is(rig, "desk"))
        assert got == [False, True, True, True, True, False, False, False, True], got
    finally:
        _tidy(rig)


def check_the_change_keeps_what_you_were_at(rig):
    """The words at the top, what is typed with its cursor, what is
    selected, and the sheet that is up, from narrow to desk and back."""
    mark = rig.mark()
    try:
        rig.probe(FILL % ("code", "code"))
        _open(rig, 600, 900)
        off = [w for w in rig.windows() if w["title"] == "Assistant"][0]["rect"][:2]
        rig.probe("(function(e) { e.text = 'half a question'; e.cursorPosition = 4; })(%s.entry)" % WINDOW)
        was = _scroll(rig, WINDOW, -9, off)
        assert rig.probe(VIEW % WINDOW)["stick"] is False
        # some words of a row on show, selected
        picked = rig.probe("""(function(v) { let e = null;
            (function walk(i) { if (!i || !i.visible || e) return; if (i.positionAt && i.select && i.length > 60) { e = i; return; }
                for (const k of (i.children || [])) walk(k); })(v.itemAtIndex(v.indexAt(1, v.contentY + v.height / 2)));
            if (!e) return ''; e.select(5, 30); return e.selectedText; })(%s.view)""" % WINDOW)
        assert len(picked) == 25, picked
        for w in (1500, 1000, 600, 1500, 600):
            sized(rig, w, 900)
            assert _is(rig, "desk") is (w > 700), w
            now = _still(rig, WINDOW)
            if w == 600:
                assert now == was, "%s, and back %s" % (was, now)
            else:
                _same_words(was, now)
            assert rig.probe("[%s.entry.text, %s.entry.cursorPosition]" % (WINDOW, WINDOW)) == ["half a question", 4]
            assert rig.probe("""(function(v) { let s = '';
                (function walk(i) { if (!i || !i.visible || s) return; if (i.selectedText) { s = i.selectedText; return; }
                    for (const k of (i.children || [])) walk(k); })(v.contentItem);
                return s; })(%s.view)""" % WINDOW) == picked, w
        for name in ("files", "history", "tabs"):
            rig.probe("%s.toggleSheet('%s')" % (WINDOW, name))
            for w in (1500, 600):
                sized(rig, w, 900)
                assert _is(rig, "sheet") == name, (name, w, _is(rig, "sheet"))
            rig.probe("%s.sheet = ''" % WINDOW)
        # at its end, it is at the end on the desk too
        rig.probe("(function(v) { v.stick = true; v.toEnd ? v.toEnd() : 0; })(%s.view)" % WINDOW)
        for w in (1500, 600):
            sized(rig, w, 900)
            _still(rig, WINDOW)
            at = rig.probe(VIEW % WINDOW)
            assert at["stick"] and abs(at["end"] - at["y"]) <= 2, (w, at)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_tool_rows_settle_at_any_width(rig):
    """A tool's row laid out narrower, where its words are cut and get the
    key that shows the whole of them, and wider again: its width is no
    binding loop."""
    mark = rig.mark()
    try:
        rig.probe("""(function(c) { c.clear();
            for (let i = 0; i < 40; i++) {
                c.add('tool', 'grep -n drain part.py' + ' && ls -la some/where'.repeat(i % 5), 'Bash', 'ok', 'u' + i);
                if (i % 2) c.log.setProperty(c.log.count - 1, 'why', 'Look for the drain in the part and say where it is, and what holds it back');
            } })(Assistant.code)""")
        _open(rig, 900, 900)
        cut = lambda: len(seen(rig, "toolMore", WINDOW))
        few = cut()
        for w in (300, 600, 900):
            sized(rig, w, 900)
            if w == 300:
                assert cut() > few, "no row was cut by the narrow window: nothing to tell"
        loops = [l for l in rig.log(since=mark).splitlines() if "inding loop" in l and "/assistant/" in l]
        assert not loops, "%d of them: %s" % (len(loops), loops[0])
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def _row(rig, name, words, button="left"):
    """A press on the item of that name with those words in it."""
    x, y = rig.wait_for(lambda: rig.probe("""(function(p) { let at = null;
        const said = i => typeof i.text === 'string' && i.text.includes(%s) || Array.from(i.children || []).some(k => k.visible && said(k));
        (function walk(i) { if (!i || !i.visible || at) return;
            if (i.objectName === %s && said(i)) { const a = i.mapToItem(null, Math.min(40, i.width / 3), i.height / 2); at = [a.x, a.y]; return; }
            for (const k of (i.children || [])) walk(k); })(p);
        return at; })(%s)""" % (json.dumps(words), json.dumps(name), WINDOW)), 5, what="%s: %s" % (name, words))
    ox, oy = [w for w in rig.windows() if w["title"] == "Assistant"][0]["rect"][:2]
    rig.click(round(ox + x), round(oy + y), button)
    rig.settle(0.5)


def check_the_left_column(rig):
    """A press on a tab goes to it, the add line opens one, the past ones
    are under their days, found by a word, and one pressed is taken back;
    Ctrl+B folds it to a rail, which is kept, and out again."""
    mark = rig.mark()
    try:
        _past(rig)
        _open(rig, 1200, 1000)
        _row(rig, "sideTab", "only talk")
        assert _is(rig, "tab") == "chat"
        _row(rig, "sideTab", "CLAUDE CODE")
        assert _is(rig, "tab") == "code"
        n = rig.probe("Assistant.openTabs.length")
        _click(rig, "sideAdd")
        rig.wait_probe("Assistant.openTabs.length", n + 1, 5)
        assert len(rig.probe("(function(p) { const o = []; (function w(i) { if (!i || !i.visible) return; if (i.objectName === 'sideTab') o.push(1); for (const k of (i.children || [])) w(k); })(p); return o; })(%s)" % WINDOW)) == n + 1
        rig.shot("desk-tabs")
        _row(rig, "sideTab", "CLAUDE CODE")
        rows = "(function(p) { const v = root.find(p, 'objectName', 'pastView'); return v.model.map(r => r.head ? '#' + r.head : r.title); })(%s)" % WINDOW
        got = rig.probe(rows)
        assert got[:5] == ["#TODAY", "The coolant loop never drains", "Rename the reader keys", "#YESTERDAY", "Why the bar stalls"], got
        rig.key("ctrl+h")
        rig.wait_for(lambda: rig.probe("root.find(%s, 'objectName', 'pastSearch').focus" % WINDOW) or None, 5, what="the search line by Ctrl+H")
        rig.type("bar")
        rig.wait_for(lambda: rig.probe(rows) == ["#YESTERDAY", "Why the bar stalls"] or None, 5, what="the ones with that word")
        rig.shot("desk-search")
        rig.key("Return")
        rig.wait_for(lambda: rig.probe("Assistant.code.log.count > 0 && Assistant.code.log.get(0).body") == "Why the bar stalls" or None, 5, what="it on the tab")
        # (`focus`: a key sent from outside leaves the rig's window inactive)
        assert _is(rig, "entry.focus"), "the box has not the keyboard"

        rig.key("ctrl+b")
        rig.wait_for(lambda: box(rig, "sideRail", WINDOW), 5, what="the rail")
        rig.shot("desk-folded")
        assert not box(rig, "sideColumn", WINDOW)
        rig.wait_for(lambda: rig.read_state("assistant.json", {}).get("desk", {}).get("side") is False or None, 5, what="it kept")
        # with the column folded, the past ones are the sheet's
        rig.key("ctrl+h")
        rig.wait_for(lambda: _is(rig, "sheet") == "history" or None, 5, what="the list of past ones")
        rig.key("Escape")
        _click(rig, "sideUnfold")
        rig.wait_for(lambda: box(rig, "sideColumn", WINDOW), 5, what="the column again")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


# how long after its row came under the pointer the tip came up, each time
TIP_WATCH = """import QtQuick
Connections {
    property var tip: null
    property var said: []
    property real since: 0
    objectName: "tipWatch"
    target: tip
    function onRowChanged() { since = Date.now(); }
    function onOpenedChanged() { if (tip.opened) said = said.concat([Date.now() - since]); }
}"""


def check_the_columns_folders_are_coloured(rig):
    """A tab in the left column has its folder's name under its own, in the
    folder's colour, before how it began: the same on two tabs in one
    folder, as at the top of the desk. In a column with a line a tab, a
    folder in that colour stands at the end of it."""
    mark = rig.mark()
    drawn = lambda name: rig.probe("""(function(p) { const o = {}; const go = (i, tab) => { if (!i || !i.visible) return;
        if (i.objectName === 'sideTab') tab = i;
        if (i.objectName === %s) o[tab.its.key] = [i.text, String(i.color), i.x >= 0 && i.x + i.width <= tab.width];
        for (const c of i.children || []) go(c, tab); }; go(p, null); return o; })(%s)""" % (json.dumps(name), WINDOW))
    try:
        rig.probe("Config.appearance.fontScale = 1.1")
        for n, words in enumerate(("Why the coolant loop never drains on a cold start", "", "Rename the reader keys")):
            key = "code" if n == 0 else rig.probe("Assistant.openTab()")
            at = os.path.join(rig.home, ("a-folder-with-a-long-name-of-its-own", "shell", "shell")[n])
            os.makedirs(at, exist_ok=True)
            rig.probe("Assistant.setFolder(%s, %s)" % (json.dumps(key), json.dumps(at)))
            if words:
                rig.probe("Assistant.%s.add('you', %s)" % ({"code": "code"}.get(key, "channel('%s')" % key), json.dumps(words)))
        _open(rig, 1300, 900)
        rig.settle(0.4)
        names = drawn("sideTabPlace")
        assert sorted(names) == ["code", "codeb", "codec"], names
        assert names["codeb"][:2] == names["codec"][:2] and names["codeb"][0] == "shell" and names["code"][1] != names["codeb"][1], names
        assert all(v[2] for v in names.values()), "out of its row: %r" % names
        for scheme, name in ((None, "desk-folders"), ("light", "desk-folders-light")):
            if scheme:
                rig.probe("Colours.setScheme(%s)" % json.dumps(scheme))
                rig.wait_probe("Colours.isLight", True, 5)
            rig.settle(0.6)
            rig.shot(name)
        rig.probe("Colours.setScheme(Colours.configured)")
        rig.wait_probe("Colours.isLight", False, 5)
        _open(rig, 1000, 360)
        rig.settle(0.4)
        rig.shot("desk-folders-low")
        marks = drawn("sideTabMark")
        assert marks["codeb"][1] == marks["codec"][1] == names["codeb"][1] and marks["code"][1] == names["code"][1], (marks, names)
        assert all(v[2] for v in marks.values()), marks
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(Colours.setScheme(Colours.configured), Assistant.setFolder('code', ''), true)")
        _tidy(rig)


def check_the_past_ones_tip_waits(rig):
    """The tip of a past conversation comes up for a pointer resting on its
    row well over a second, and not while it goes from row to row."""
    try:
        _past(rig)
        _open(rig, 1200, 1000)
        rows = rig.wait_for(lambda: rig.probe("""(function(p) { const o = []; (function w(i) { if (!i || !i.visible) return;
            if (i.objectName === 'pastRow') { const a = i.mapToItem(null, 60, i.height / 2); o.push([a.x, a.y]); }
            for (const k of (i.children || [])) w(k); })(p); return o; })(%s)""" % WINDOW) or None, 5, what="the past ones")
        assert len(rows) == 4, rows
        ox, oy = [w for w in rig.windows() if w["title"] == "Assistant"][0]["rect"][:2]
        # (kept as it happens: a probe a moment late would miss it)
        rig.probe("""(function(p) { const past = root.find(p, 'objectName', 'pastView').parent;
            const w = root.make(%s);
            w.tip = Array.from(past.data).find(r => r?.objectName === 'pastTip'); return !!w.tip; })(%s)""" % (json.dumps(TIP_WATCH), WINDOW))
        watch = "root.made.find(o => o.objectName === 'tipWatch')."
        for turn in range(3):
            for x, y in rows:
                rig.move(round(ox + x), round(oy + y))
                rig.settle(0.3)
        assert rig.probe(watch + "said") == [], "a tip came up on the way: %r" % rig.probe(watch + "said")
        said = rig.wait_for(lambda: rig.probe(watch + "said") or None, 5, what="the tip of the row the pointer rests on")
        assert said[0] >= 1300, "it came up after %d ms" % said[0]
        assert rig.probe(watch + "tip.text").startswith("Rig slots"), rig.probe(watch + "tip.text")
        rig.shot("desk-past-tip")
    finally:
        rig.move(5, 5)
        _tidy(rig)


def _keys(rig):
    """Who has the keyboard (`focus`: a key sent from outside leaves the
    rig's window inactive)."""
    return rig.probe("""(function(p) { return p.entry.focus ? 'box'
        : root.find(p, 'objectName', 'sheetNameField')?.focus ? 'name'
        : root.find(p, 'objectName', 'pastSearch')?.focus ? 'search' : 'nobody'; })(%s)""" % WINDOW)


def check_the_keyboard_outlives_the_column(rig):
    """The keyboard in the left column's search line or in a tab's name as
    the column goes (a narrower window, the rail, the fold key's Ctrl+B): it
    is in the box, and a name half typed is there again with the column."""
    mark = rig.mark()
    try:
        _open(rig, 1500, 900)
        for w in (600, 760):
            sized(rig, 1500, 900)
            rig.probe("%s.searchAsked()" % WINDOW)
            assert _keys(rig) == "search", _keys(rig)
            sized(rig, w, 900)
            assert _keys(rig) == "box", "searching, then %d px wide: the keyboard is with %s" % (w, _keys(rig))
            rig.type("zq")
            rig.wait_for(lambda: _is(rig, "entry.text") == "zq" or None, 5, what="what is typed in the box")
            rig.probe("%s.entry.clear()" % WINDOW)
        # Ctrl+B is the column's key from inside it too
        sized(rig, 1500, 900)
        rig.probe("%s.searchAsked()" % WINDOW)
        rig.key("ctrl+b")
        rig.wait_for(lambda: box(rig, "sideRail", WINDOW), 5, what="the rail by Ctrl+B from the search line")
        assert _keys(rig) == "box", _keys(rig)
        rig.key("ctrl+b")
        rig.wait_for(lambda: box(rig, "sideColumn", WINDOW), 5, what="the column again")
        # the editor brought out: the keys are its own, as they are from the box
        rig.probe("%s.searchAsked()" % WINDOW)
        rig.probe("%s.host.toggleBench()" % WINDOW)
        rig.wait_for(lambda: _is(rig, "benchOut") and not _is(rig, "sideOpen") or None, 10, what="the editor, and the rail")
        rig.wait_for(lambda: rig.probe("Procedures.pane?.focus ?? false") or None, 10, what="the editor with the keyboard")
        assert _keys(rig) == "nobody" and _is(rig, "host.editorEngaged"), (_keys(rig), _is(rig, "host.editorEngaged"))
        rig.probe("%s.host.toggleBench()" % WINDOW)
        rig.wait_for(lambda: _is(rig, "sideOpen") or None, 5, what="the column again")
        assert _keys(rig) == "box", _keys(rig)
        # a name begun: its pencil shows with the pointer on the row
        name = lambda: rig.probe("root.find(%s, 'objectName', 'sheetNameField')?.text ?? null" % WINDOW)
        ox, oy = [w for w in rig.windows() if w["title"] == "Assistant"][0]["rect"][:2]
        x, y = rig.probe("(function(p) { let r = null; (function walk(i) { if (!i || !i.visible) return; if (i.objectName === 'sideTab' && i.its.key === 'code') r = i; for (const k of (i.children || [])) walk(k); })(p); const a = r.mapToItem(null, r.width / 2, r.height / 2); return [a.x, a.y]; })(%s)" % WINDOW)
        rig.move(round(ox + x), round(oy + y))
        rig.wait_for(lambda: box(rig, "sideTabAct", WINDOW), 5, what="the pencil")
        _click(rig, "sideTabAct")
        rig.wait_for(lambda: _keys(rig) == "name" or None, 5, what="the name's field")
        rig.type("reac")
        rig.wait_for(lambda: name() == "reac" or None, 5, what="the name half typed")
        sized(rig, 600, 900)
        assert _keys(rig) == "box", "naming, then narrow: the keyboard is with %s" % _keys(rig)
        rig.type("zq")
        rig.wait_for(lambda: _is(rig, "entry.text") == "zq" or None, 5, what="what is typed in the box")
        sized(rig, 1500, 900)
        assert name() == "reac", "the name half typed is %r" % name()
        assert _keys(rig) == "box", "the name's field took the keyboard from the box"
        # taken up again, and still with the keyboard as the rows are made anew
        _click(rig, "sheetNameField")
        assert _keys(rig) == "name", _keys(rig)
        rig.probe("Assistant.openTab()")
        rig.settle(0.5)
        assert _keys(rig) == "name" and name() == "reac", (_keys(rig), name())
        rig.key("End")
        rig.type("tor")
        rig.wait_for(lambda: name() == "reactor" or None, 5, what="the rest of the name")
        rig.key("Return")
        rig.wait_probe("Assistant.code.label", "reactor", 5)
        assert _keys(rig) == "box" and name() is None, (_keys(rig), name())
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(Assistant.renameTab('code', ''), %s.namingTab = '')" % WINDOW)
        _tidy(rig)


def check_a_low_column_draws_over_nothing(rig):
    """A desk too low for its past conversations has one line for them,
    which brings them up in the conversation's place, as Ctrl+H does; its
    tabs scroll over that and the plan's figures."""
    mark = rig.mark()
    try:
        _past(rig)
        for w, h, tabs in ((1000, 360, 2), (1000, 360, 6), (1500, 500, 6)):
            while rig.probe("Assistant.openTabs.length") < tabs:
                rig.probe("Assistant.openTab()")
            _open(rig, w, h)
            what = "%dx%d with %d tabs" % (w, h, tabs)
            rig.shot("desk-low-%d-%d" % (h, tabs))
            side = box(rig, "sideColumn", WINDOW)
            parts = {n: box(rig, n, WINDOW) for n in ("sideTabs", "historyKey", "pastSearch", "pastView", "usageRods")}
            parts = {n: b for n, b in parts.items() if b}
            assert "usageRods" in parts and ("pastSearch" in parts) is not ("historyKey" in parts), (what, parts)
            for n, b in parts.items():
                assert b["y"] >= side["y"] and b["y"] + b["h"] <= side["y"] + side["h"] + 0.5, "%s: %s hangs out of the column: %r of %r" % (what, n, b, side)
                assert not [o for o, c in parts.items() if o != n and overlap(b, c)], "%s: %s is over another: %r" % (what, n, parts)
            assert parts["sideTabs"]["h"] >= 40, (what, parts)
            if "pastView" in parts:
                assert parts["pastView"]["h"] >= 40, "%s: a list of no height: %r" % (what, parts)
        sized(rig, 1000, 360)
        assert box(rig, "historyKey", WINDOW), "a list of past conversations in a column with no room for it"
        _click(rig, "historyKey")
        rig.wait_for(lambda: _is(rig, "sheet") == "history" or None, 5, what="the list of past ones")
        rig.probe("%s.sheet = ''" % WINDOW)
        rig.key("ctrl+h")
        rig.wait_for(lambda: _is(rig, "sheet") == "history" or None, 5, what="the list by Ctrl+H")
        rig.probe("%s.sheet = ''" % WINDOW)
        # searching as the window is made that low: the keys go to the box
        sized(rig, 1000, 900)
        rig.probe("%s.searchAsked()" % WINDOW)
        assert _keys(rig) == "search", _keys(rig)
        sized(rig, 1000, 360)
        assert _keys(rig) == "box", _keys(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_the_agents_plate_follows_its_key(rig):
    """The agents up in a low window's menu, and the window made taller:
    their plate stands over its key, not over the box; where the right
    column has them, the plate is gone."""
    mark = rig.mark()
    try:
        flow(rig, "survey")
        for w in (1000, 640):
            _open(rig, 875, 510)
            rig.probe("%s.toggleAgents()" % WINDOW)
            assert _is(rig, "keysPage") == "agents", _is(rig, "keysPage")
            sized(rig, w, 1000)
            plate, key = box(rig, "agentPlate", WINDOW), box(rig, "agentKey", WINDOW)
            assert plate and key, (w, plate, key)
            assert 0 <= key["y"] - plate["y"] - plate["h"] < 12 and abs(plate["x"] - key["x"]) < 12, "%d: the plate %r is not over its key %r" % (w, plate, key)
            rig.probe("%s.agentsOut = false" % WINDOW)
        _open(rig, 875, 510)
        rig.probe("%s.toggleAgents()" % WINDOW)
        sized(rig, 1500, 900)
        assert box(rig, "workColumn", WINDOW) and not box(rig, "agentPlate", WINDOW), "the agents said twice"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_what_is_under_way(rig):
    """The right column: the workflow with its stage, the files changed,
    each once with the last first; the AGENTS key shows where in it the
    agents are, and brings it out folded; folded by its own key, a key at the end of the strip over the
    conversation brings it back, in a narrow middle too, and is there only
    then."""
    mark = rig.mark()
    proj = os.path.join(rig.home, "proj")
    os.makedirs(proj, exist_ok=True)
    for f in "abc":
        with open(os.path.join(proj, f + ".py"), "w") as out:
            out.write("pass\n")
    try:
        rig.probe("""(function(c, dir) { c.clear(); c.add('you', 'Do it');
            for (const [f, t] of [['a', 'Edit'], ['b', 'Write'], ['a', 'Edit']]) c.add('tool', dir + '/' + f + '.py', t, 'ok', 'u' + f + t);
            c.add('tool', dir + '/c.py', 'Read', 'ok', 'ur'); })(Assistant.code, %s)""" % json.dumps(proj))
        _open(rig, 1500, 900)
        flow(rig, "survey")
        names = lambda: seen(rig, "workName", WINDOW)
        rig.wait_for(lambda: names() == ["survey", "a.py", "b.py"] or None, 5, what="what is under way, not %r" % names())
        assert "×2" in rig.probe("(function(p) { const o = []; (function w(i) { if (!i || !i.visible) return; if (typeof i.text === 'string') o.push(i.text); for (const k of (i.children || [])) w(k); })(p); return o; })(root.find(%s, 'objectName', 'workColumn'))" % WINDOW)
        assert not box(rig, "workflowBar", WINDOW), "the workflow said twice"
        # a press opens a file that is there, a right click has a link's menu
        _row(rig, "workRow", "a.py", "right")
        rig.wait_for(lambda: rig.probe("(Array.from(%s.resources).find(r => r.objectName === 'linkMenu') ?? null)?.visible" % WINDOW) or None, 5, what="the file's menu")
        rig.shot("desk-work-menu")
        rig.key("Escape")
        rig.settle(0.4)
        n = len(rig.stub_calls("xdg-open"))
        _row(rig, "workRow", "a.py")
        rig.wait_for(lambda: len(rig.stub_calls("xdg-open")) > n or None, 5, what="the file opened")
        assert rig.stub_calls("xdg-open")[-1]["args"][0].endswith("/a.py"), rig.stub_calls("xdg-open")[-1]
        rig.shot("desk-work")
        _click(rig, "workFold")
        rig.wait_for(lambda: not box(rig, "workColumn", WINDOW) or None, 5, what="the column folded by its own key")
        assert box(rig, "workflowBar", WINDOW) and rig.probe("Assistant.deskWork") is False
        for scale in (1.0, 1.2):
            rig.probe("Config.appearance.fontScale = %s" % scale)
            for w in (1500, 1260 if scale == 1.0 else 1480):
                sized(rig, w, 900)
                key, middle = box(rig, "workUnfold", WINDOW), box(rig, "deskPopKey", WINDOW)
                rig.shot("desk-work-folded-%d-%s" % (w, scale))
                assert key and middle and not overlap(key, middle), "%d px at %s: folded, with no key to bring it back: %r" % (w, scale, key)
                assert key["x"] >= middle["x"] and key["x"] + key["w"] <= rig.probe(WINDOW + ".width") + 0.5, (key, middle)
        rig.probe("Config.appearance.fontScale = 1.0")
        sized(rig, 1500, 900)
        # (nothing under way on the tab that only talks: no key for it)
        rig.probe("%s.goToTab('chat')" % WINDOW)
        rig.wait_for(lambda: not box(rig, "workUnfold", WINDOW) or None, 5, what="no such key on the chat tab")
        rig.probe("%s.goToTab('code')" % WINDOW)
        _click(rig, "workUnfold")
        rig.wait_for(lambda: box(rig, "workColumn", WINDOW), 5, what="the column brought back by the strip's key")
        assert not box(rig, "workUnfold", WINDOW), "the key is still there with the column out"
        # a window with no room for the column has no key for it either
        _click(rig, "workFold")
        sized(rig, 1000, 900)
        assert not box(rig, "workUnfold", WINDOW)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_agents_key_shows_the_agents(rig):
    """AGENTS in a window wide enough for the right column: with the column
    out the conversation stays where it is and the column marks where the
    agents are, or says that there are none yet; with it folded the column
    comes out, marked at once; no press of it puts the column away."""
    mark = rig.mark()
    said = lambda: rig.probe("(function(p) { const o = []; (function w(i) { if (!i || !i.visible) return; if (typeof i.text === 'string' && i.text) o.push(i.text); for (const k of (i.children || [])) w(k); if (i.contentItem) w(i.contentItem); })(p); return o; })(root.find(%s, 'objectName', 'workColumn'))" % WINDOW)
    lit = lambda: rig.probe("root.find(%s, 'objectName', 'workColumn')?.pointed" % WINDOW)
    try:
        rig.probe("(function(c) { c.clear(); c.add('you', 'Do it'); })(Assistant.code)")
        _open(rig, 1500, 900)
        assert not any("AGENTS" in s for s in said()), said()
        where = box(rig, "talkView", WINDOW)
        for n in range(2):
            _click(rig, "agentKey")
            rig.wait_for(lambda: lit() or None, 3, what="the column to mark the agents' place (press %d)" % (n + 1))
            assert any("NONE YET" in s for s in said()), said()
            rig.shot("desk-agents-none")
            assert box(rig, "talkView", WINDOW) == where, "the conversation moved"
            rig.wait_for(lambda: lit() is False or None, 5, what="the mark to go")
        _click(rig, "workFold")
        rig.wait_for(lambda: not box(rig, "workColumn", WINDOW) or None, 5, what="the column folded")
        flow(rig, "survey")
        _click(rig, "agentKey")
        rig.wait_for(lambda: box(rig, "workColumn", WINDOW), 5, what="the column out")
        rig.wait_for(lambda: lit() or None, 1.4, what="the agents marked in a column just out")
        rig.shot("desk-agents-some")
        assert "survey" in seen(rig, "workName", WINDOW) and not any("NONE YET" in s for s in said()), said()
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_the_plate_is_no_desk(rig):
    """The plate has its own layout at any width."""
    try:
        rig.probe("Config.assistant.width = 1100")
        rig.ipc("assistant", "code")
        plate = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
        rig.wait_for(lambda: rig.probe(plate + "?.shown ?? false") or None, 10, what="the plate's pane")
        rig.settle(0.8)
        rig.shot("desk-plate")
        assert rig.probe(plate + ".desk") is False and box(rig, "chatKey", plate) and not box(rig, "sideColumn", plate)
    finally:
        rig.probe("Config.assistant.width = 540")
        rig.ipc("assistant", "close")
        rig.wait_probe("Assistant.panes.length", 0, 10)
