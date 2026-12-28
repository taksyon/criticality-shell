# tools/rig/checks/check_editor_focus.py
"""The editor's keys go with the pointer: the part it comes into (the left
column, the text, each pane of a split, the vty) has them, with no click, and
is the one lit along its edge. They stay where they are while something is
half typed (a prompt, find, a path in the tree, Vim's command line) or a
selection was dragged out of the text, and where a key sent them while the
pointer rests. The same on the bench. Checked with a real pointer, and by
what typing reaches."""

import contextlib
import functools
import os
import shutil
import subprocess

from rig import Skip, tool

RIG = {"group": "editor-focus", "timeout": 180, "config": {"appearance": {"fontScale": 1.35}, "editor": {"restore": False}, "files": {"folders": "shell"}}}

# (known: check_windows.BUG_SEAT_LOOP)
NOISE = [r'QML EditorSeat at @modules/editor/EditorBench\.qml\[\d+:\d+\]: Binding loop detected for property "wanted"']

PANE = "Procedures.pane"
BUF = PANE + ".buffer"
TREE = "root.find(%s, 'objectName', 'editorTree')" % PANE
VTY = "root.find(%s, 'objectName', 'trayTerm')" % PANE
# the edges lit, by name, and how many texts are
LIT = """(function(top) {
    const out = [];
    (function walk(i) {
        if (!i || i.visible === false)
            return;
        if (/^editor(Side|Text|Vty)Edge$/.test(i.objectName ?? '') && i.on)
            out.push(i.objectName.slice(6, -4).toLowerCase());
        for (const k of (i.children || []))
            walk(k);
    })(top);
    return out.join(' ');
})(%s)""" % PANE


@contextlib.contextmanager
def _keyboard(rig):
    """A keyboard that stays: wtype's goes as it ends, and the window has no
    keys then, nor any light."""
    p = subprocess.Popen([tool("wtype"), "-s", "170000"], env=rig.env(), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        yield
    finally:
        p.terminate()
        p.wait()


def _with_keyboard(check):
    @functools.wraps(check)
    def run(rig):
        with _keyboard(rig):
            check(rig)
    return run


def _rect(rig):
    def look():
        rects = []
        for _ in range(2):
            rig.settle(0.15)
            rects.append(next((w["rect"] for w in rig.windows() if w["title"].startswith("Procedures")), None))
        return rects[0] if rects[0] and rects[0] == rects[1] and rects[0][3] > 100 else None
    return rig.wait_for(look, 10, what="the editor's window")


def _middle(rig, item, off=(0, 0), at=(0.5, 0.5)):
    """A point of an item, on the screen."""
    x, y = rig.wait_for(lambda: rig.probe("(i => { const p = i.mapToItem(null, i.width * %s, i.height * %s); return [p.x, p.y]; })(%s)" % (at[0], at[1], item)), 5, what=item)
    return round(off[0] + x), round(off[1] + y)


def _to(rig, at):
    """The pointer to a place, and a little on, as a hand moves it."""
    rig.move(at[0] - 5, at[1])
    rig.move(*at)


def _has(rig, part, what):
    rig.wait_for(lambda: rig.probe(PANE + ".keysIn") == part and rig.probe(LIT) == part, 3,
                 what="the keys and the light in %s %s (they are in %r, lit: %r)" % (part, what, rig.probe(PANE + ".keysIn"), rig.probe(LIT)))


def _stays(rig, part, what):
    rig.settle(0.3)
    got = rig.probe(PANE + ".keysIn")
    assert got == part, "the keys left %r for %r %s" % (part, got, what)


def _open(rig, *names):
    proj = os.path.join(rig.home, "focus")
    os.makedirs(proj, exist_ok=True)
    for n in names:
        with open(os.path.join(proj, n), "w") as f:
            f.write("".join("%s line %d\n" % (n[0], i) for i in range(1, 6)))
    rig.ipc("editor", "open", proj)
    rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
    for n in names:
        rig.ipc("editor", "open", os.path.join(proj, n))
    rig.wait_probe(BUF + "?.name ?? ''", names[-1], 5)
    rig.wait_probe(BUF + ".doc.status", "ready", 5)
    r = _rect(rig)
    # (sway gives the window the keys at a click)
    at = _middle(rig, BUF, r)
    rig.click(*at)
    rig.settle(0.3)
    rig.click(*at)
    _has(rig, "text", "at a click")
    return r


def _shut(rig):
    rig.probe("(p => { while (p.buffers.length > 0) p.closeBuffer(0, true); return true; })(%s)" % PANE)
    rig.ipc("editor", "close")
    rig.wait_probe("Procedures.windowOpen", False)


@_with_keyboard
def check_the_keys_go_with_the_pointer(rig):
    mark = rig.mark()
    r = _open(rig, "a.txt")
    try:
        rig.key("F4")
        rig.wait_probe(VTY + " !== null && %s.running" % VTY, True, 10)
        _has(rig, "vty", "as F4 brings it up")
        rig.settle(0.6)
        text, tree, vty = _middle(rig, BUF, r, (0.5, 0.4)), _middle(rig, TREE, r, (0.5, 0.8)), _middle(rig, VTY, r)
        # the pointer has rested in the text all along: the keys stay in the vty
        rig.move(text[0] + 40, text[1])
        _stays(rig, "vty", "for a pointer that crossed no edge")
        _to(rig, tree)
        _has(rig, "side", "as the pointer comes in")
        rig.shot("editor-focus-tree")
        _to(rig, text)
        _has(rig, "text", "as the pointer comes in")
        rig.shot("editor-focus-text")
        rig.key("ctrl+Home")
        rig.type("QQ")
        rig.wait_for(lambda: rig.probe(BUF + ".doc.text()").startswith("QQa line"), 3, what="typed into the text")
        _to(rig, vty)
        _has(rig, "vty", "as the pointer comes in")
        rig.shot("editor-focus-vty")
        there = os.path.join(rig.home, "typed-there")
        rig.type("touch %s" % there)
        rig.key("Return")
        rig.wait_for(lambda: os.path.exists(there), 5, what="typed into the vty")
        assert "touch" not in rig.probe(BUF + ".doc.text()")
        # a selection dragged out of it, up over the text
        rig.drag(vty, text)
        rig.move(text[0] + 6, text[1])
        _stays(rig, "vty", "with a selection just dragged out of it")
        _to(rig, vty)
        # a key sends them on with the pointer at rest, and a nudge does not
        # bring them back; over an edge again it does
        rig.key("ctrl+shift+e")
        _has(rig, "side", "by Ctrl+Shift+E")
        rig.move(vty[0] + 30, vty[1])
        _stays(rig, "side", "for a pointer that crossed no edge")
        _to(rig, text)
        _has(rig, "text", "as the pointer comes in")
        assert not rig.log_errors(mark, NOISE), rig.log_errors(mark, NOISE)
    finally:
        rig.probe("(i => { while (i && !i.hangUp) i = i.parent; i?.hangUp(); return true; })(%s)" % VTY)
        _shut(rig)


@_with_keyboard
def check_a_half_typed_thing_keeps_the_keys(rig):
    mark = rig.mark()
    r = _open(rig, "a.txt")
    try:
        text, tree = _middle(rig, BUF, r, (0.5, 0.5)), _middle(rig, TREE, r, (0.5, 0.8))
        # a new file's name, in the prompt along the foot
        rig.probe("(%s.ask('newfile', ['%s'], null), true)" % (PANE, os.path.join(rig.home, "focus")))
        rig.wait_probe(PANE + ".asking", "newfile")
        rig.type("ha")
        _to(rig, tree)
        _to(rig, text)
        rig.settle(0.2)
        rig.type("lf.txt")
        rig.key("Return")
        rig.wait_for(lambda: os.path.exists(os.path.join(rig.home, "focus", "half.txt")) or rig.probe(BUF + ".name") == "half.txt", 5, what="the whole name typed in the prompt")
        rig.wait_probe(PANE + ".asking", "")
        # a path at the tree's head
        rig.key("ctrl+shift+e")
        _has(rig, "side", "by Ctrl+Shift+E")
        rig.key("ctrl+l")
        rig.wait_probe("root.find(%s, 'objectName', 'treePath').visible" % TREE, True)
        rig.type("~/no")
        _to(rig, tree)
        _to(rig, text)
        _stays(rig, "side", "with a path half typed")
        assert rig.probe("root.find(%s, 'objectName', 'treePath').visible" % TREE), "the path field went"
        rig.key("Escape")
        # let go of: the pointer over the next edge has them again
        _to(rig, tree)
        _to(rig, text)
        _has(rig, "text", "once the path is put away")
        # find
        rig.key("ctrl+f")
        rig.wait_probe(PANE + ".finder.mode", "find")
        rig.type("li")
        _to(rig, tree)
        _to(rig, text)
        rig.settle(0.2)
        rig.type("ne 3")
        rig.key("Return")
        assert "line 1ne" not in rig.probe(BUF + ".doc.text()")
        rig.key("Escape")
        rig.wait_probe(PANE + ".finder.mode", "")
        assert not rig.log_errors(mark, NOISE), rig.log_errors(mark, NOISE)
    finally:
        _shut(rig)


def check_vims_command_line_keeps_the_keys(rig):
    """And with the window's own keys gone, as when the pointer comes back
    from another window: there is no keyboard between two runs of wtype."""
    mark = rig.mark()
    rig.write_config({"editor": {"vim": True}})
    rig.wait_probe("Config.editor.vim", True, 5)
    try:
        with _keyboard(rig):
            r = _open(rig, "a.txt")
            rig.wait_probe(BUF + ".vim !== null", True, 5)
            text, tree = _middle(rig, BUF, r, (0.5, 0.5)), _middle(rig, TREE, r, (0.5, 0.8))
            rig.type(":s/li")
            rig.wait_probe(BUF + ".vimState.line?.text ?? ''", "s/li", 3)
            _to(rig, tree)
            _stays(rig, "text", "with a command half typed")
            _to(rig, text)
        rig.wait_probe(PANE + ".keysNow", None, 3)
        _to(rig, tree)
        rig.type("ne/LINE/")
        rig.key_until("Return", lambda: " LINE " in rig.probe(BUF + ".doc.text()"), 3, what="the whole command")
        with _keyboard(rig):
            # (the pointer is over the tree still: it goes there at an edge)
            _to(rig, text)
            _to(rig, tree)
            _has(rig, "side", "once the command is done")
        assert not rig.log_errors(mark, NOISE), rig.log_errors(mark, NOISE)
    finally:
        rig.write_config({"editor": {"vim": False}})
        rig.wait_probe("Config.editor.vim", False, 5)
        _shut(rig)


@_with_keyboard
def check_a_selection_dragged_out_keeps_the_keys(rig):
    mark = rig.mark()
    r = _open(rig, "a.txt")
    try:
        text, tree = _middle(rig, BUF, r, (0.5, 0.5)), _middle(rig, TREE, r, (0.5, 0.8))
        # up to the left, out of the text, and let go over the tree
        at = rig.probe("(e => { const c = e.positionToRectangle(e.text.indexOf('line 3') + 6); const p = e.mapToItem(null, c.x, c.y + c.height / 2); return [p.x, p.y]; })(%s.edit)" % BUF)
        rig.drag((round(r[0] + at[0]), round(r[1] + at[1])), (tree[0], round(r[1] + at[1])))
        rig.wait_for(lambda: rig.probe(BUF + ".edit.selectedText") == "a line 3", 3, what="the line selected")
        rig.move(tree[0] + 6, round(r[1] + at[1]) + 6)
        _stays(rig, "text", "with a selection just dragged out of it")
        # back, and over the edge with no button down
        _to(rig, text)
        _to(rig, tree)
        _has(rig, "side", "at the next edge")
        assert not rig.log_errors(mark, NOISE), rig.log_errors(mark, NOISE)
    finally:
        _shut(rig)


@_with_keyboard
def check_the_panes_of_a_split(rig):
    mark = rig.mark()
    r = _open(rig, "a.txt", "b.txt")
    try:
        rig.key_until("ctrl+backslash", lambda: rig.probe(PANE + ".splitShown"), 3, what="the split")
        rig.settle(0.3)
        here, there = rig.probe(BUF + ".name"), rig.probe(PANE + ".twin.name")
        assert {here, there} == {"a.txt", "b.txt"}
        a, b = _middle(rig, BUF, r, (0.5, 0.6)), _middle(rig, PANE + ".twin", r, (0.5, 0.6))
        for at, name in ((b, there), (a, here), (b, there)):
            _to(rig, at)
            rig.wait_probe(BUF + ".name", name, 3)
            _has(rig, "text", "in " + name)
        rig.shot("editor-focus-split")
        rig.type("ZZ")
        rig.wait_for(lambda: "ZZ" in rig.probe(BUF + ".doc.text()"), 3, what="typed into " + there)
        assert "ZZ" not in rig.probe(PANE + ".twin.doc.text()")
        # F6 with the pointer at rest: a nudge brings nothing back
        rig.key("F6")
        rig.wait_probe(BUF + ".name", here, 3)
        rig.move(b[0] + 20, b[1])
        rig.settle(0.3)
        assert rig.probe(BUF + ".name") == here, "a pointer that crossed no edge took the keys back"
        assert not rig.log_errors(mark, NOISE), rig.log_errors(mark, NOISE)
    finally:
        _shut(rig)


@_with_keyboard
def check_another_editor_in_a_tab(rig):
    """editor.engine: its screen is the text there."""
    if not shutil.which("vim"):
        raise Skip("no vim here")
    mark = rig.mark()
    r = _open(rig, "a.txt")
    try:
        rig.write_config({"editor": {"engine": "vim"}})
        rig.wait_probe("Config.editor.engine", "vim", 5)
        proj = os.path.join(rig.home, "focus")
        with open(os.path.join(proj, "engine.txt"), "w") as f:
            f.write("e line 1\n")
        rig.ipc("editor", "open", os.path.join(proj, "engine.txt"))
        rig.wait_probe("(%s.term?.running ?? false) && %s.term.visible" % (PANE, PANE), True, 10)
        text, tree = _middle(rig, PANE + ".term", r, (0.5, 0.5)), _middle(rig, TREE, r, (0.5, 0.8))
        _to(rig, tree)
        _has(rig, "side", "as the pointer comes in")
        _to(rig, text)
        _has(rig, "text", "as the pointer comes in")
        rig.shot("editor-focus-engine")
        assert not rig.log_errors(mark, NOISE), rig.log_errors(mark, NOISE)
    finally:
        rig.write_config({"editor": {"engine": "builtin"}})
        rig.probe("((%s?.terms ?? []).forEach(t => t.close(true)), true)" % PANE)
        rig.wait_probe("(%s?.terms.length ?? 0)" % PANE, 0, 8)
        _shut(rig)


@_with_keyboard
def check_on_the_bench(rig):
    """There only while the editor has the keys: Claude's box gives them up
    to a press, as before."""
    mark = rig.mark()
    proj = os.path.join(rig.home, "focus")
    os.makedirs(proj, exist_ok=True)
    with open(os.path.join(proj, "bench.txt"), "w") as f:
        f.write("on the bench\n")
    try:
        rig.ipc("editor", "bench", os.path.join(proj, "bench.txt"))
        rig.wait_probe("(Procedures.seat?.objectName ?? '').startsWith('bench')", True, 10)
        rig.wait_probe(PANE + " !== null", True, 10)
        rig.wait_probe(BUF + "?.name ?? ''", "bench.txt", 5)
        rig.settle(1.2)
        text, tree = _middle(rig, BUF, at=(0.5, 0.6)), _middle(rig, TREE, at=(0.5, 0.8))
        rig.click(*text)
        _has(rig, "text", "at a click")
        _to(rig, tree)
        _has(rig, "side", "as the pointer comes in")
        rig.shot("editor-focus-bench")
        _to(rig, text)
        _has(rig, "text", "as the pointer comes in")
        box = _middle(rig, "Assistant.panes.find(p => p.place === 'plate').entry")
        rig.click(*box)
        rig.wait_probe("Assistant.panes.find(p => p.place === 'plate').typing", True, 3)
        rig.type("half a mess")
        _to(rig, tree)
        _to(rig, text)
        rig.settle(0.3)
        rig.type("age")
        rig.wait_probe("Assistant.panes.find(p => p.place === 'plate').entry.text", "half a message", 3)
        assert not rig.log_errors(mark, NOISE), rig.log_errors(mark, NOISE)
    finally:
        rig.probe("(p => { Assistant.panes.find(a => a.place === 'plate')?.entry.clear(); while ((p?.buffers.length ?? 0) > 0) p.closeBuffer(0, true); return true; })(%s)" % PANE)
        rig.ipc("assistant", "close")
        rig.wait_probe("Assistant.plateOut === null", True)
