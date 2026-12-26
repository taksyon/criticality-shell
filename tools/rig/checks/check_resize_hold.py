# tools/rig/checks/check_resize_hold.py
"""Heavy windows being resized (windows.holdTextOnResize, ReflowHold): the
editor's text, the assistant's conversation, the shift log's page and the
grapher's paper keep their width while a run of resize steps comes in,
are laid out again once a moment after it stops, and a picture of them as
they were, at the size it was taken at, fades into the new. With
animations off nothing is held. What is judged is the part's own layout
(the width of an item of it, and how often that changed), not the hold's
idea of it. Prints, for each window, the shell's main-thread time per
resize step held and not held."""

import json
import os
import time

RIG = {"group": "resize-hold", "timeout": 300,
       "sway_config": ['for_window [title="^(Procedures|Shift Log|Graphing calculator|Assistant)$"] floating enable, border none',
                       "floating_maximum_size -1 x -1"]}

STEPS = 12
STEP = 24
FILE = "resize-hold.txt"
# The most a held step may cost the shell's main thread beyond a probe's
# round trip, in ms: what is left once the heavy part does nothing is
# the frame's own layout of its keys and panels and the frame itself.
STEP_MOST = 6


def _host(app):
    return "Windows.keeper('%s').window" % app


def _find(app, name):
    return "root.find(%s.contentItem, 'objectName', '%s')" % (_host(app), name)


def _gui_ns(rig):
    """The shell's main thread's time on a CPU so far (ns): the task whose
    id is the process's."""
    pid = rig.shell_pid()
    with open("/proc/%d/task/%d/schedstat" % (pid, pid)) as f:
        return int(f.read().split()[0])


def _rect(rig, title):
    found = [w["rect"] for w in rig.windows() if w["title"] == title]
    return found[0] if found else None


def _size(rig, title, w, h):
    rig.swaymsg('[title="^%s$"] resize set %d %d' % (title, w, h))


class Win:
    """A window to drag: its app, its title, the size it starts at, the
    hold over the heavy part and an item of the part laid out at the
    part's width (its width is the one probed, its changes counted)."""

    def __init__(self, app, title, start, hold, laid):
        self.app, self.title, self.start = app, title, start
        self.hold = _find(app, hold)
        self.laid = laid
        self.width = laid + ".width"
        self.host = _host(app)
        self.count = "root.made.find(o => o.objectName === 'rigLaid-%s').changes" % app


# a count of the times an item of the heavy part changed width, made by
# the rig (root.make), so it is the part's own layout that is counted
COUNTER = ("(t => { const c = root.made.find(o => o.objectName === 'rigLaid-%s') ?? root.make("
           "'import QtQuick\\nConnections { objectName: \"rigLaid-%s\"; property int changes: 0;"
           " function onWidthChanged() { changes++; } }'); c.target = t; return c.target === t; })(%s)")

# the held part's picture while it fades: its size, or null till then
SHOT = ("(h => { const s = root.find(h, 'objectName', 'reflowShot');"
        " return h.fades > %d && h.pictured && !h.taking ? [s.width, s.height] : null; })(%s)")


def _settled(rig, win):
    rig.wait_probe("(%s?.resizing ?? true) === false" % win.host, True, 8)
    rig.wait_probe("%s.pictured" % win.hold, False, 5)


def _drag(rig, win, fade=False):
    """A drag on the window's right edge as sway sends it, a step of width
    at a time, each waited for: the width the part was laid out at after
    each, the reflows in the steps and after them, the main thread's time
    per step (less the probes it answered) and the wall time per step.
    With `fade`, also the hold's size after the last step and its
    picture's size while it fades."""
    w0, h0 = win.start
    r0 = rig.probe(win.count)
    f0 = rig.probe(win.hold + ".fades")
    probes = 0
    laid = []
    ns0 = _gui_ns(rig)
    t0 = time.monotonic()
    for i in range(STEPS):
        w = w0 - STEP * (i + 1)
        _size(rig, win.title, w, h0)
        end = time.monotonic() + 5
        while True:
            probes += 1
            if rig.probe(win.host + ".width") == w:
                break
            assert time.monotonic() < end, "%s did not come to %d wide" % (win.title, w)
        probes += 1
        laid.append(rig.probe(win.width))
    ns = _gui_ns(rig) - ns0
    wall = (time.monotonic() - t0) / STEPS
    during = rig.probe(win.count) - r0
    held = rig.probe("[%s.width, %s.height]" % (win.hold, win.hold))
    shot = None
    if fade:
        end = time.monotonic() + 3
        while shot is None and time.monotonic() < end:
            shot = rig.probe(SHOT % (f0, win.hold))
    _settled(rig, win)
    after = rig.probe(win.count) - r0 - during
    fades = rig.probe(win.hold + ".fades") - f0
    # the probes alone, as many, with no resize: what they cost the thread
    b0 = _gui_ns(rig)
    for _ in range(probes):
        rig.probe(win.host + ".width")
    trip = (_gui_ns(rig) - b0) / probes
    step = max(0.0, (ns - trip * probes) / STEPS)
    return {"laid": laid, "during": during, "after": after, "fades": fades, "held": held, "shot": shot,
            "step_ms": step / 1e6, "trip_ms": trip / 1e6, "wall_ms": wall * 1000}


def _back(rig, win):
    _size(rig, win.title, *win.start)
    rig.wait_for(lambda: rig.probe(win.host + ".width") == win.start[0], 5, what="%s back at its width" % win.title)
    _settled(rig, win)
    rig.settle(0.5)


def _hold(rig, on, speed=1):
    rig.write_config({"windows": {"holdTextOnResize": on}, "editor": {"wrap": True},
                      "assistant": {"measure": 0}, "appearance": {"animationSpeed": speed}})
    rig.wait_probe("Config.windows.holdTextOnResize", on)
    rig.wait_probe("Config.appearance.animationSpeed", speed)


def _up(rig, win):
    rig.wait_for(lambda: _rect(rig, win.title), 10, what="the %s window" % win.title)
    rig.wait_probe("%s !== null" % win.host, True, 8)
    _size(rig, win.title, *win.start)
    rig.wait_for(lambda: rig.probe(win.host + ".width") == win.start[0], 8, what="%s at %r (%r)" % (win.title, win.start, rig.windows()))
    rig.wait_probe("%s !== null" % win.hold, True, 8)
    rig.wait_probe("%s !== null" % win.laid, True, 8)
    assert rig.probe(COUNTER % (win.app, win.app, win.laid)), "%s: no count of its layout" % win.title
    rig.settle(1.0)


def _judge(rig, win):
    """Not held, then held: the held part's width put through a drag, its
    reflows, its fade, and the main thread's time per step either way."""
    mark = rig.mark()
    try:
        return _judged(rig, win)
    finally:
        errors = rig.log_errors(since=mark)
        assert not errors, "%s: errors in the log: %s" % (win.title, errors[:5])


def _judged(rig, win):
    _hold(rig, False)
    rig.settle(0.5)
    off = _drag(rig, win)
    _back(rig, win)
    _hold(rig, True)
    rig.settle(0.5)
    width = rig.probe(win.width)
    on = _drag(rig, win, fade=True)
    now = rig.probe(win.width)
    assert all(abs(w - width) < 1 for w in on["laid"]), "%s: the held width moved during the drag: %r (from %r)" % (win.title, on["laid"], width)
    assert on["during"] == 0, "%s: held, laid out %d times during %d steps" % (win.title, on["during"], STEPS)
    assert on["after"] == 1, "%s: held, laid out %d times after the drag, not once" % (win.title, on["after"])
    assert now < width - STEP * STEPS / 2, "%s: after the drag it is still laid out %r wide (was %r)" % (win.title, now, width)
    assert on["fades"] == 1, "%s: %d fades after the drag, not one" % (win.title, on["fades"])
    # (the picture keeps the size it was taken at: where the hold's own
    # size is the held one, it takes the new size as the part does)
    assert on["shot"] is not None, "%s: the picture was not seen fading" % win.title
    assert all(abs(a - b) < 1 for a, b in zip(on["shot"], on["held"])), "%s: the picture faded at %r, taken at %r" % (win.title, on["shot"], on["held"])
    assert off["during"] >= STEPS // 2, "%s: not held, laid out only %d times in %d steps: the drag did not reach it" % (win.title, off["during"], STEPS)
    assert off["fades"] == 0, "%s: a fade with the hold off" % win.title
    _back(rig, win)
    # a held step costs the main thread little beyond the probes' round
    # trip: the best of three drags, as a busy machine only ever adds to it
    for _ in range(2):
        if on["step_ms"] <= STEP_MOST:
            break
        rig.settle(1.0)
        on = min(on, _drag(rig, win), key=lambda d: d["step_ms"])
        _back(rig, win)
    assert on["step_ms"] <= STEP_MOST, "%s: a held step took %.1f ms of the main thread, over %d ms (a probe %.1f ms)" % (win.title, on["step_ms"], STEP_MOST, on["trip_ms"])
    return "%s: %.1f ms a step held, %.1f not held (probe %.1f; wall %.0f/%.0f ms)" % (
        win.app, on["step_ms"], off["step_ms"], on["trip_ms"], on["wall_ms"], off["wall_ms"])


def _follows_without_animations(rig, win):
    """With animations off there is no rest to wait for (the wait is
    Tokens.anim.slow): the part follows every step, with no fade."""
    _hold(rig, True, speed=0)
    try:
        rig.settle(0.5)
        width = rig.probe(win.width)
        got = _drag(rig, win)
        assert got["during"] >= STEPS // 2, "%s at animation speed 0: laid out only %d times in %d steps: %r" % (win.title, got["during"], STEPS, got)
        assert got["laid"][-1] < width - STEP * STEPS / 2, "%s at animation speed 0: held at %r during the drag (was %r)" % (win.title, got["laid"], width)
        assert got["fades"] == 0, "%s at animation speed 0: a fade: %r" % (win.title, got)
        _back(rig, win)
    finally:
        _hold(rig, True)


def check_editor_text_held_while_resizing(rig):
    """The editor's wrapped text: off, every step of a drag lays it out
    again; on, none does until the size rests, then it is laid out once
    at the width the view came to, the old glass fading into it."""
    path = os.path.join(rig.home, FILE)
    with open(path, "w") as f:
        f.write(("a long line that wraps across the editor's view " * 6 + "\n") * 400)
    win = Win("editor", "Procedures", (1500, 900), "codeHold", "Procedures.pane.buffer.edit")
    try:
        _hold(rig, False)
        rig.ipc("editor", "open", path)
        rig.wait_probe("Procedures.pane !== null && Procedures.windowOpen", True, 8)
        rig.wait_probe("(Procedures.pane.buffer?.path ?? '').endsWith('%s')" % FILE, True, 8)
        _up(rig, win)
        line = _judge(rig, win)
        _follows_without_animations(rig, win)
        return line
    finally:
        rig.write_config({})
        rig.ipc("editor", "close")


def check_assistant_conversation_held_while_resizing(rig):
    """The assistant's conversation column, in its window. (On the way it
    goes from the desk's layout to the narrow one, so a step costs a
    little more here than within either.)"""
    long = "a reply that runs on across the column of the conversation " * 12
    for i in range(30):
        rig.probe("Assistant.chat.add('you', %s)" % json.dumps("question %d about the pumps" % i))
        rig.probe("Assistant.chat.add('claude', %s)" % json.dumps(long))
    title = rig.probe("Assistant.windowTitle")
    # (the column's foot, laid out at the column's width as its rows are)
    win = Win("assistant", title, (800, 900), "talkHold", _find("assistant", "talkEnd"))
    try:
        _hold(rig, False)
        rig.ipc("assistant-window", "open")
        _up(rig, win)
        return _judge(rig, win)
    finally:
        rig.write_config({})
        rig.ipc("assistant-window", "close")
        rig.probe("Assistant.chat.reset()")


def check_shiftlog_page_held_while_resizing(rig):
    """The shift log's page, its work orders cut into rows by its width."""
    orders = [{"id": "r%03d" % i, "title": "order %d about the valve on the loop" % i,
               "description": "what it needs, at some length " * 4, "priority": ["low", "normal", "high", "urgent"][i % 4],
               "open": True, "created": 1797900000000 + i, "closed": 0, "changed": 1797900000000 + i, "shots": []}
              for i in range(60)]
    rig.wait_probe("ShiftLog.loaded", True)
    if rig.read_state("shiftlog.json") is None:
        rig.ipc("shiftlog", "add", "the first note")
        rig.wait_for(lambda: rig.read_state("shiftlog.json") is not None, what="the log's file")

    def taken():
        rig.write_state("shiftlog.json", {"log": {}, "orders": orders})
        try:
            rig.wait_probe("ShiftLog.orders.length", len(orders), 1.5)
        except Exception:
            return False
        return True

    rig.wait_for(taken, 20, what="the shell to read the log's file")
    rig.probe("ShiftLog.leaf = 'orders'")
    win = Win("shiftlog", "Shift Log", (1400, 900), "pageHold", _find("shiftlog", "shiftPage"))
    try:
        _hold(rig, False)
        rig.ipc("shiftlog", "open")
        _up(rig, win)
        return _judge(rig, win)
    finally:
        rig.write_config({})
        rig.ipc("shiftlog", "close")


def check_grapher_paper_held_while_resizing(rig):
    """The grapher's paper, drawn afresh at every size it is given: a
    sheet with a curve and a relation of x and y to draw."""
    rig.write_state("grapher.json", {"rows": [{"expr": "y = sin 3x"}, {"expr": "x^2 + y^2 = 9"}]})
    # (the paper itself, drawn afresh at each new width)
    win = Win("grapher", "Graphing calculator", (1300, 800), "plotHold", _find("grapher", "plotPaper"))
    try:
        _hold(rig, False)
        rig.ipc("grapher", "open")
        _up(rig, win)
        return _judge(rig, win)
    finally:
        rig.write_config({})
        rig.ipc("grapher", "close")
