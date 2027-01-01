# tools/rig/checks/check_windows.py
"""Every window, panel and plate the shell has: asked for over IPC it
really comes up, once, with no error in the log, and goes away again.

Three kinds, a check each:

- window_*: a window of its own (FloatingWindow). Seen in sway's tree by
  its title.
- panel_*, bar_*: a plate of the frame window (the launcher, the
  dashboard, the bar's panels and the rest). They are all one layer
  surface, so they are seen four ways: the plate's own `isOpen` (and for
  the bar's panels which one is out), read through the probe's
  root.plates(); the state the shell mirrors in a singleton where it
  does; `panels dismiss` (which says "closed" only when a plate was
  out); and the screen changing and coming back.
- layer_*: a layer surface of its own (the cheatsheet, the switcher, the
  fuel map and so on). Seen by the state its LazyLoader in shell.qml is
  bound to, and the screen.

The lock screen and the polkit plate are left out: a locked rig can only
be unlocked with a real password, and the rig runs with polkit off."""

import json
import os
import re
import time

from rig import KnownBug, RigError, Skip, known_bug, on_rig, tool

# the default rig, but one of this file's own (`group`): with -j it runs
# beside the other files. A check here takes a few seconds, the slow ones
# about 20
RIG = {"group": "windows", "split": 4}

# Known faults of the shell these checks run into. A check that meets one
# (and nothing else) is an expected failure (XFAIL) with the reason, and
# says XPASS once the fault is mended.
BUG_PANEL_LOOP = (
    r'QML Panel at @modules/tools/\w+\.qml\[\d+:\d+\]: Binding loop detected for property "implicitWidth"',
    "components/Panel.qml's implicitWidth loops in the tool rack's windows",
)
BUG_SEAT_LOOP = (
    r'QML EditorSeat at @modules/editor/EditorBench\.qml\[\d+:\d+\]: Binding loop detected for property "wanted"',
    "the editor bench's seat has a binding loop on `wanted`",
)

# how many pixels of the screen (the bar left out) a plate changes at
# least, and how few differ once it is away again
OUT = 2500
BACK = 900


# ---- helpers -----------------------------------------------------------


def _titled(rig, title):
    return [w for w in rig.windows() if w["title"] == title]


def _dismiss_all(rig):
    """Put every plate away. Says how many calls closed something."""
    closed = 0
    while rig.ipc("panels", "dismiss") == "closed":
        closed += 1
        assert closed < 6, "panels dismiss keeps saying closed"
    return closed


def _empty(rig):
    """Start from an empty desktop: no plate out, no window."""
    _dismiss_all(rig)
    rig.wait_for(lambda: rig.windows() == [], 10, what="no window to be left")


# The annunciator reads the real machine (its load, its disks), so one of
# its toasts can come up at any moment and change the screen under a check
# that compares pictures. Those checks run with toasts off: _rest turns
# them off and _errors, the last step of every check, turns them on again.
_toasts_were = {}


def _toasts_off(rig):
    if rig.probe("Config.toasts.enabled"):
        _toasts_were[rig.dir] = True
        rig.write_config({"toasts": {"enabled": False}})
        rig.wait_probe("Config.toasts.enabled", False, 10)
    rig.ipc("toast", "clear")


def _toasts_back(rig):
    if _toasts_were.pop(rig.dir, False):
        rig.write_config({"toasts": {"enabled": True}})
        rig.wait_probe("Config.toasts.enabled", True, 10)


def _rest(rig):
    """Start from an empty desktop with no toast on it. Returns the
    picture of it, once the screen has stopped moving."""
    _toasts_off(rig)
    _empty(rig)
    return rig.wait_still(rig.view(), 15, tolerance=24, slack=60)


def _changed(rig, base):
    return rig.image(rig.view()).diff(base, 24)


def _out(rig, base, least=OUT, what="the plate"):
    """Wait until the screen shows something that was not there, and for
    it to stop moving. Returns the picture."""
    view = rig.view()
    rig.wait_for(lambda: rig.image(view).diff(base, 24) >= least, 10, interval=0.2, what="%s to show on the screen (%d px)" % (what, least))
    last = [rig.image(view)]
    end = time.monotonic() + 4
    while time.monotonic() < end:
        time.sleep(0.3)
        now = rig.image(view)
        moved = now.diff(last[0], 24)
        last[0] = now
        if moved <= 60:
            break
    assert last[0].diff(base, 24) >= least, "%s showed and went" % what
    return last[0]


def _back(rig, base, most=BACK, what="the plate"):
    """Wait until the screen is as it was."""
    view = rig.view()
    seen = []

    def gone():
        seen[:] = [rig.image(view).diff(base, 24)]
        return seen[0] <= most

    try:
        rig.wait_for(gone, 12, interval=0.25, what="%s to leave the screen" % what)
    except RigError as e:
        raise AssertionError("%s: %d px still differ" % (e, seen[0] if seen else -1))


def _same_as(rig, shown, base, what):
    """The screen is still what `shown` was: asked for again, nothing more
    came out and nothing went away."""
    time.sleep(0.6)
    view = rig.view()
    out = shown.diff(base, 24)
    seen = []

    def same():
        seen[:] = [rig.image(view).diff(shown, 24)]
        return seen[0] <= max(600, out // 5)

    try:
        rig.wait_for(same, 6, interval=0.3, what="%s to be as it was" % what)
    except RigError:
        raise AssertionError("%s asked for twice: %d px changed (it changes %d px coming out)" % (what, seen[0], out))


def _errors(rig, mark, bug=None):
    """No error in the shell's output since `mark`. A known fault (a
    BUG_* above) is an expected failure; any other line fails the check."""
    _toasts_back(rig)
    time.sleep(0.4)
    lines = rig.log_errors(since=mark)
    known = [line for line in lines if bug and re.search(bug[0], line)]
    other = [line for line in lines if line not in known]
    assert not other, "%d error lines:\n%s" % (len(other), "\n".join(other[:12]))
    if known:
        raise KnownBug("%s: %s" % (bug[1], known[0].strip()))


def _instruments(rig):
    """The tool rack's state (Instruments, a singleton of modules/tools)."""
    return rig.probe("({lens: Instruments.lens, archive: Instruments.archiveOpen, trim: VideoTrim.open, soundtrim: Instruments.soundTrimOpen, qr: Instruments.qrMode, hash: Instruments.hashOpen, scratch: Instruments.scratchOpen, regex: Instruments.regexOpen})")


def _named(name, doc, fn, bug=None):
    fn.__name__ = fn.__qualname__ = name
    fn.__doc__ = doc
    if bug:
        fn.known_bug = (bug[1], False)
    globals()[name] = fn


# ---- windows of their own ----------------------------------------------


def _one_window(rig, title, state):
    """Exactly one window of the shell's with that title, and the state
    that makes it set."""
    wins = rig.wait_for(lambda: _titled(rig, title), 20, what='a window titled "%s"' % title)
    assert len(wins) == 1, wins
    win = wins[0]
    assert win["pid"] == rig.shell_pid(), "not the shell's window: %r" % (win,)
    assert win["visible"], win
    assert win["rect"][2] >= 200 and win["rect"][3] >= 150, "too small to be a window: %r" % (win,)
    if state:
        rig.wait_probe(state, True, 5)
    return win


def _no_window(rig, title, state):
    rig.wait_for(lambda: not _titled(rig, title), 15, what='the window "%s" to go' % title)
    if state:
        rig.wait_probe(state, False, 5)


def _still_one(rig, title, state):
    """Over a second, never a second window."""
    for _ in range(5):
        time.sleep(0.2)
        wins = rig.windows()
        assert len(_titled(rig, title)) == 1 and len(wins) == 1, "asked for twice, the windows are %r" % ([w["title"] for w in wins],)
    if state:
        assert rig.probe(state) is True, state


def _window(name, title, state, open_, close, toggle=None, bug=None, before=None, after=None):
    """A check of one window. `open_`, `close` and `toggle` are IPC calls
    (tuples); `open_` may be a function of the rig that returns one."""

    def check(rig):
        _empty(rig)
        if state:
            assert rig.probe(state) is False, state + " before it is asked for"
        if before:
            before(rig)
        call = open_(rig) if callable(open_) else open_
        mark = rig.mark()
        try:
            rig.ipc(*call)
            _one_window(rig, title, state)
            # asked for again: still the one
            rig.ipc(*call)
            _still_one(rig, title, state)
            if toggle:
                rig.ipc(*toggle)
                _no_window(rig, title, state)
                rig.ipc(*toggle)
                _one_window(rig, title, state)
            rig.ipc(*close)
            _no_window(rig, title, state)
            # put away twice: nothing comes back
            rig.ipc(*close)
            time.sleep(0.5)
            assert rig.windows() == [], rig.windows()
        finally:
            try:
                if _titled(rig, title):
                    rig.ipc(*close)
            except RigError:
                pass
            if after:
                after(rig)
        _errors(rig, mark, bug)

    _named("check_window_" + name, 'The "%s" window comes up once and goes (`%s`).' % (title, _call_text(open_, close)), check, bug)


def _call_text(open_, close):
    """The IPC call that opens it, for the check's line in --list."""
    return close[0] + " open" if callable(open_) else " ".join(open_[:2])


# (name, title, the state shell.qml's LazyLoader is bound to, open, close, toggle)
_window("settings", "Shell settings", "ShellState.settingsOpen", ("settings", "open"), ("settings", "close"), ("settings", "toggle"))
_window("network", "Network settings", "ShellState.networkWindowOpen", ("network-window", "open"), ("network-window", "close"), ("network-window", "toggle"))
_window("bluetooth", "Bluetooth settings", "ShellState.bluetoothWindowOpen", ("bluetooth-window", "open"), ("bluetooth-window", "close"), ("bluetooth-window", "toggle"))
_window("alarm_history", "Alarm history", "ShellState.alarmHistoryOpen", ("alarm-history", "open"), ("alarm-history", "close"), ("alarm-history", "toggle"))
_window("grapher", "Graphing calculator", "ShellState.grapherOpen", ("grapher", "open"), ("grapher", "close"), ("grapher", "toggle"))
_window("plant_room", "Plant room", "ShellState.plantRoomOpen", ("plant-room", "open"), ("plant-room", "close"), ("plant-room", "toggle"))
_window("displays", "Displays", "ShellState.displaysWindowOpen", ("displays", "open"), ("displays", "close"), ("displays", "toggle"))
_window("units", "Units", "Units.windowOpen", ("units", "open"), ("units", "close"), ("units", "toggle"))
_window("reader", "Document control", "Reader.windowOpen", ("reader", "open"), ("reader", "close"), ("reader", "toggle"))
_window("spreadsheet", "Heat balance", "Spreadsheet.windowOpen", ("spreadsheet", "open"), ("spreadsheet", "close"), ("spreadsheet", "toggle"))
_window("maps", "Site survey", "Maps.windowOpen", ("maps", "open"), ("maps", "close"), ("maps", "toggle"))
_window("touchtest", "Touch test", "TouchTest.open", ("touchtest", "open"), ("touchtest", "close"), ("touchtest", "toggle"))
_window("storage", "Spent fuel pool", "Storage.open", ("storage", "open", ""), ("storage", "close"), ("storage", "toggle"))
_window("diff", "Channel check", "ChannelCheck.open", ("diff", "open", "", ""), ("diff", "close"), ("diff", "toggle"))
_window("gitconsole", "Configuration control", "GitConsole.open", ("gitconsole", "open", ""), ("gitconsole", "close"), ("gitconsole", "toggle"))
_window("hardware", "Penetrations", "Hardware.open", ("hardware", "open"), ("hardware", "close"), ("hardware", "toggle"))
_window("sysmon", "Parameter display", "Sysmon.open", ("sysmon", "open", ""), ("sysmon", "close"), ("sysmon", "toggle"))
_window("journal", "Sequence of events", "Journal.open", ("journal", "open"), ("journal", "close"), ("journal", "toggle"))
_window("pdf", "Records room", "PdfReader.open", ("pdf", "open", ""), ("pdf", "close"), ("pdf", "toggle"))
_window("pictures", "Radiography", "PictureViewer.open", ("pictures", "open", ""), ("pictures", "close"), ("pictures", "toggle"))
_window("processes", "Processes", "Processes.windowOpen", ("processes", "open"), ("processes", "close"), ("processes", "toggle"))
_window("netmon", "Effluent monitor", "NetMon.windowOpen", ("netmon", "open"), ("netmon", "close"), ("netmon", "toggle"))
_window("shiftlog", "Shift Log", "ShiftLog.windowOpen", ("shiftlog", "open"), ("shiftlog", "close"), ("shiftlog", "toggle"))
_window("files", "Fuel handling", "Files.windowOpen", ("files", "open", ""), ("files", "close"), ("files", "toggle"))
_window("editor", "Procedures", "Procedures.windowOpen", ("editor", "open", ""), ("editor", "close"), ("editor", "toggle"))
_window("assistant", "Assistant", "Assistant.windowOpen", ("assistant-window", "open"), ("assistant-window", "close"), ("assistant-window", "toggle"))
_window("calendar", "Shift calendar", "Agenda.windowOpen", ("calendar", "open"), ("calendar", "close"), ("calendar", "toggle"))


def check_editor_window_seat(rig):
    """The editor's window holds the editor's seat while it is open
    (Procedures.windowSeat), and gives it up as it closes."""
    _empty(rig)
    assert rig.probe("Procedures.windowSeat === null")
    mark = rig.mark()
    try:
        rig.ipc("editor", "open", "")
        _one_window(rig, "Procedures", "Procedures.windowOpen")
        rig.wait_probe("Procedures.windowSeat !== null && Procedures.seat === Procedures.windowSeat", True, 5)
        rig.ipc("editor", "close")
        _no_window(rig, "Procedures", "Procedures.windowOpen")
        rig.wait_probe("Procedures.windowSeat === null", True, 5)
    finally:
        rig.ipc("editor", "close")
    _errors(rig, mark)


def check_files_window_shuts_from_inside(rig):
    """Ctrl+W in the file manager shuts its window as closing it does: the
    window goes, Files.windowOpen is false, and `files open` puts one up
    again."""
    _empty(rig)
    mark = rig.mark()
    try:
        rig.ipc("files", "open", "")
        win = _one_window(rig, "Fuel handling", "Files.windowOpen")
        x, y, w, h = win["rect"]
        rig.click(x + w // 2, y + h // 2)
        rig.key_until("ctrl+w", lambda: not _titled(rig, "Fuel handling"), what="the window to go")
        rig.wait_probe("Files.windowOpen", False, 5)
        rig.ipc("files", "open", "")
        _one_window(rig, "Fuel handling", "Files.windowOpen")
    finally:
        rig.ipc("files", "close")
    _no_window(rig, "Fuel handling", "Files.windowOpen")
    _errors(rig, mark)


def _closed_by_you(name, title, state, open_, close, bug=None):
    """A check that a window closed through the compositor (as you close
    it, not asked over IPC) is closed for the shell too. `bug` is a known
    fault whose lines in the log are let by: these checks are about the
    close, and the window's own check marks the fault."""

    def check(rig):
        _empty(rig)
        assert rig.probe(state) is False, state + " before it is asked for"
        mark = rig.mark()
        try:
            rig.ipc(*open_)
            _one_window(rig, title, state)
            rig.swaymsg('[title="^%s$"] kill' % re.escape(title))
            _no_window(rig, title, state)
            # closed, not hidden: asked for again, it comes up
            rig.ipc(*open_)
            _one_window(rig, title, state)
            rig.ipc(*close)
            _no_window(rig, title, state)
        finally:
            try:
                if _titled(rig, title):
                    rig.ipc(*close)
            except RigError:
                pass
        _toasts_back(rig)
        time.sleep(0.4)
        lines = [line for line in rig.log_errors(since=mark) if not (bug and re.search(bug[0], line))]
        assert not lines, "%d error lines:\n%s" % (len(lines), "\n".join(lines[:12]))

    _named("check_window_%s_closed_by_you" % name, 'The "%s" window closed by you (through the compositor) is closed: its flag is false and it opens again.' % title, check)


# a plain window of the frame, one with handlers of its own beside the
# frame's, and one with no app (its own onClosed does it)
_closed_by_you("storage", "Spent fuel pool", "Storage.open", ("storage", "open", ""), ("storage", "close"))
_closed_by_you("assistant", "Assistant", "Assistant.windowOpen", ("assistant-window", "open"), ("assistant-window", "close"))
_closed_by_you("hash", "Checksum", "Instruments.hashOpen", ("instruments", "hash"), ("instruments", "close"), bug=BUG_PANEL_LOOP)


def _escape_leaves(name, title, state, open_, close, bug=None):
    """A check that Escape in a window does not put the window away. A
    window is closed by you through the compositor, over IPC or by its
    toggle; Escape is for what is inside it. `open_` is an IPC call, or
    an expression for the probe. `bug` as in _closed_by_you."""

    def check(rig):
        _empty(rig)
        assert rig.probe(state) is False, state + " before it is asked for"
        mark = rig.mark()
        try:
            if isinstance(open_, str):
                rig.probe(open_)
            else:
                rig.ipc(*open_)
            _one_window(rig, title, state)
            # (a new window has the keys under sway)
            rig.settle(0.8)
            # twice: once for anything of its own it has to back out of
            for _ in range(2):
                rig.key("Escape")
                rig.settle(0.5)
                wins = _titled(rig, title)
                assert len(wins) == 1 and wins[0]["visible"], "Escape put the window away: %r" % (wins,)
                assert rig.probe(state) is True, state + " after Escape"
            # closed, it goes and its flag with it
            rig.ipc(*close)
            _no_window(rig, title, state)
        finally:
            try:
                if _titled(rig, title):
                    rig.ipc(*close)
            except RigError:
                pass
        _toasts_back(rig)
        time.sleep(0.4)
        lines = [line for line in rig.log_errors(since=mark) if not (bug and re.search(bug[0], line))]
        assert not lines, "%d error lines:\n%s" % (len(lines), "\n".join(lines[:12]))

    _named("check_escape_leaves_%s" % name, 'Escape in the "%s" window leaves it open and on show, its flag true.' % title, check)


# every window on the frame (components/AppWindow.qml): the apps' and the
# tool rack's
_escape_leaves("settings", "Shell settings", "ShellState.settingsOpen", ("settings", "open"), ("settings", "close"))
_escape_leaves("network", "Network settings", "ShellState.networkWindowOpen", ("network-window", "open"), ("network-window", "close"))
_escape_leaves("bluetooth", "Bluetooth settings", "ShellState.bluetoothWindowOpen", ("bluetooth-window", "open"), ("bluetooth-window", "close"))
_escape_leaves("alarm_history", "Alarm history", "ShellState.alarmHistoryOpen", ("alarm-history", "open"), ("alarm-history", "close"))
_escape_leaves("grapher", "Graphing calculator", "ShellState.grapherOpen", ("grapher", "open"), ("grapher", "close"))
_escape_leaves("plant_room", "Plant room", "ShellState.plantRoomOpen", ("plant-room", "open"), ("plant-room", "close"))
_escape_leaves("displays", "Displays", "ShellState.displaysWindowOpen", ("displays", "open"), ("displays", "close"))
_escape_leaves("units", "Units", "Units.windowOpen", ("units", "open"), ("units", "close"))
_escape_leaves("reader", "Document control", "Reader.windowOpen", ("reader", "open"), ("reader", "close"))
_escape_leaves("spreadsheet", "Heat balance", "Spreadsheet.windowOpen", ("spreadsheet", "open"), ("spreadsheet", "close"))
_escape_leaves("maps", "Site survey", "Maps.windowOpen", ("maps", "open"), ("maps", "close"))
_escape_leaves("touchtest", "Touch test", "TouchTest.open", ("touchtest", "open"), ("touchtest", "close"))
_escape_leaves("storage", "Spent fuel pool", "Storage.open", ("storage", "open", ""), ("storage", "close"))
_escape_leaves("diff", "Channel check", "ChannelCheck.open", ("diff", "open", "", ""), ("diff", "close"))
_escape_leaves("gitconsole", "Configuration control", "GitConsole.open", ("gitconsole", "open", ""), ("gitconsole", "close"))
_escape_leaves("hardware", "Penetrations", "Hardware.open", ("hardware", "open"), ("hardware", "close"))
_escape_leaves("sysmon", "Parameter display", "Sysmon.open", ("sysmon", "open", ""), ("sysmon", "close"))
_escape_leaves("journal", "Sequence of events", "Journal.open", ("journal", "open"), ("journal", "close"))
_escape_leaves("pdf", "Records room", "PdfReader.open", ("pdf", "open", ""), ("pdf", "close"))
_escape_leaves("pictures", "Radiography", "PictureViewer.open", ("pictures", "open", ""), ("pictures", "close"))
_escape_leaves("processes", "Processes", "Processes.windowOpen", ("processes", "open"), ("processes", "close"))
_escape_leaves("netmon", "Effluent monitor", "NetMon.windowOpen", ("netmon", "open"), ("netmon", "close"))
_escape_leaves("shiftlog", "Shift Log", "ShiftLog.windowOpen", ("shiftlog", "open"), ("shiftlog", "close"))
_escape_leaves("files", "Fuel handling", "Files.windowOpen", ("files", "open", ""), ("files", "close"))
_escape_leaves("editor", "Procedures", "Procedures.windowOpen", ("editor", "open", ""), ("editor", "close"))
_escape_leaves("assistant", "Assistant", "Assistant.windowOpen", ("assistant-window", "open"), ("assistant-window", "close"))
_escape_leaves("calendar", "Shift calendar", "Agenda.windowOpen", ("calendar", "open"), ("calendar", "close"))
_escape_leaves("hash", "Checksum", "Instruments.hashOpen", ("instruments", "hash"), ("instruments", "close"), bug=BUG_PANEL_LOOP)
_escape_leaves("scratch", "Scratch pad", "Instruments.scratchOpen", ("instruments", "scratch"), ("instruments", "close"), bug=BUG_PANEL_LOOP)
_escape_leaves("regex", "Regex", "Instruments.regexOpen", ("instruments", "regex"), ("instruments", "close"), bug=BUG_PANEL_LOOP)
_escape_leaves("archive", "Capture archive", "Instruments.archiveOpen", ("instruments", "archive"), ("instruments", "close"), bug=BUG_PANEL_LOOP)
# (the trimmer with no file: its line to type a path in has the keys)
_escape_leaves("trim", "Trim video", "VideoTrim.open", ("instruments", "trim"), ("instruments", "close"))
_escape_leaves("soundtrim", "Trim sound", "Instruments.soundTrimOpen", ("instruments", "soundtrim"), ("instruments", "close"))
# (the reader's window, with nothing read: no clipboard or qrencode wanted)
_escape_leaves("qr", "QR code", "Instruments.qrMode !== ''", "Instruments.qrMode = 'read'", ("instruments", "close"), bug=BUG_PANEL_LOOP)


def check_escape_keeps_its_own_jobs(rig):
    """Escape still does what it does inside a window: in the assistant's
    it clears what is typed, in the shift log's it puts the search of the
    work orders away. Neither window goes."""
    _empty(rig)
    mark = rig.mark()
    draft = '(Assistant.panes.find(p => p.place === "window")?.draft() ?? null)'
    try:
        rig.ipc("assistant-window", "open")
        _one_window(rig, "Assistant", "Assistant.windowOpen")
        rig.wait_probe(draft, "", 10)
        rig.settle(0.6)
        x, y, w, h = _titled(rig, "Assistant")[0]["rect"]
        rig.click(x + w // 2, y + h // 2)
        rig.settle(0.3)
        rig.type("words to rub out")
        rig.wait_probe(draft, "words to rub out", 10)
        rig.key_until("Escape", lambda: rig.probe(draft) == "", what="the box cleared")
        _still_one(rig, "Assistant", "Assistant.windowOpen")
        rig.ipc("assistant-window", "close")
        _no_window(rig, "Assistant", "Assistant.windowOpen")

        rig.ipc("shiftlog", "open")
        _one_window(rig, "Shift Log", "ShiftLog.windowOpen")
        rig.wait_probe("ShiftLog.pane !== null", True)
        rig.settle(0.6)
        x, y, w, h = _titled(rig, "Shift Log")[0]["rect"]
        rig.click(x + w // 2, y + 40)
        rig.settle(0.3)
        # (the search key is on the WORK ORDERS tab)
        rig.probe("ShiftLog.leaf = 'orders'")
        at = rig.wait_for(lambda: rig.spot("objectName", "orderSearch", top="ShiftLog.pane"), 10, what="the search key")
        rig.settle(0.4)
        at = rig.spot("objectName", "orderSearch", top="ShiftLog.pane")
        x, y = _titled(rig, "Shift Log")[0]["rect"][:2]
        rig.click(round(x + at[0]), round(y + at[1]))
        rig.wait_probe("ShiftLog.pane.searching", True)
        rig.settle(0.3)
        at = rig.spot("objectName", "orderFind", top="ShiftLog.pane")
        rig.click(round(x + at[0]), round(y + at[1]))
        rig.settle(0.2)
        rig.key_until("Escape", lambda: rig.probe("ShiftLog.pane.searching") is False, what="the search put away")
        _still_one(rig, "Shift Log", "ShiftLog.windowOpen")
    finally:
        rig.ipc("assistant-window", "close")
        rig.ipc("shiftlog", "close")
        rig.probe("ShiftLog.leaf = 'log'")
    _no_window(rig, "Shift Log", "ShiftLog.windowOpen")
    _errors(rig, mark)


def _a_picture(rig):
    """A PNG for the preview to hold up: the rig's own screen."""
    path = rig.shot("windows-preview")
    return ("screenshot", "open", path)


def _drop_picture(rig):
    for path in (os.path.join(os.path.dirname(rig.shot("windows-preview")), "windows-preview.png"),):
        if os.path.exists(path):
            os.remove(path)


# the screenshot preview: its state is inside modules/shutter, so the
# window alone says it is up
_window("preview", "Exposure", None, _a_picture, ("screenshot", "close"), after=_drop_picture)

# the tool rack's windows. `instruments trimfile` opens the trimmer (the
# file need not be there: the window says so); `instruments trim` toggles.
# The sound trimmer the same.
_window("trim", "Trim video", None, ("instruments", "trimfile", "/nonexistent/rig.mp4"), ("instruments", "close"), ("instruments", "trim"))
_window("soundtrim", "Trim sound", "Instruments.soundTrimOpen", ("instruments", "soundtrimfile", "/nonexistent/rig.wav"), ("instruments", "close"), ("instruments", "soundtrim"))


@known_bug(BUG_PANEL_LOOP[1])
def check_window_archive(rig):
    """The "Capture archive" window: `instruments archive` is a toggle."""
    _empty(rig)
    assert _instruments(rig)["archive"] is False
    mark = rig.mark()
    try:
        rig.ipc("instruments", "archive")
        _one_window(rig, "Capture archive", None)
        assert _instruments(rig)["archive"] is True
        rig.ipc("instruments", "archive")
        _no_window(rig, "Capture archive", None)
        assert _instruments(rig)["archive"] is False
        rig.ipc("instruments", "archive")
        _one_window(rig, "Capture archive", None)
        rig.ipc("instruments", "close")
        _no_window(rig, "Capture archive", None)
        assert _instruments(rig)["archive"] is False
    finally:
        rig.ipc("instruments", "close")
    _errors(rig, mark, BUG_PANEL_LOOP)


@known_bug(BUG_PANEL_LOOP[1])
def check_window_hash(rig):
    """The "Checksum" window: `instruments hash` is a toggle; a text's and
    a file's sums are the sum tools' own, and a sum given is matched."""
    _empty(rig)
    sums = "Instruments.hashSums"
    want = {
        "md5": "900150983cd24fb0d6963f7d28e17f72",
        "sha1": "a9993e364706816aba3e25717850c26c9cd0d89d",
        "sha256": "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        "sha512": "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a"
                  "2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f",
    }
    path = os.path.join(rig.work_dir, "rig-hash.txt")
    mark = rig.mark()
    try:
        rig.ipc("instruments", "hash")
        _one_window(rig, "Checksum", None)
        rig.ipc("instruments", "hash")
        _no_window(rig, "Checksum", None)
        # a text ("abc": the standards' own test vector)
        rig.ipc("instruments", "hashtext", "abc")
        _one_window(rig, "Checksum", None)
        rig.wait_probe(sums, want)
        assert rig.probe("Instruments.sumMatch('  %s  rig.iso')" % want["sha256"].upper()) == "SHA-256"
        assert rig.probe("Instruments.sumMatch('%s')" % want["md5"]) == "MD5"
        assert rig.probe("Instruments.sumMatch('0123')") == ""
        # a file with the same bytes has the same sums; one that isn't there says so
        with open(path, "w") as f:
            f.write("abc")
        rig.ipc("instruments", "hashfile", path)
        rig.wait_probe("[Instruments.hashMode, Instruments.hashSums.sha1 ?? '']", ["file", want["sha1"]])
        assert rig.ipc("instruments", "sums").splitlines()[2] == "sha256 " + want["sha256"]
        rig.ipc("instruments", "hashfile", path + ".gone")
        rig.wait_probe("Instruments.hashNote", "NO SUCH FILE, OR IT CAN'T BE READ")
        assert rig.probe(sums) == {}
        _still_one(rig, "Checksum", None)
        rig.ipc("instruments", "close")
        _no_window(rig, "Checksum", None)
        assert rig.probe("[Instruments.hashOpen, Instruments.hashText, Instruments.hashPath]") == [False, "", ""]
        # nothing of the text is left in the runtime directory
        left = [n for n in os.listdir(rig.probe("Instruments.runtimeDir")) if n.startswith("hash-in")]
        assert left == [], left
    finally:
        rig.ipc("instruments", "close")
        if os.path.exists(path):
            os.unlink(path)
    _errors(rig, mark, BUG_PANEL_LOOP)


@known_bug(BUG_PANEL_LOOP[1])
def check_window_scratch(rig):
    """The "Scratch pad" window: a toggle; base64, URL and JSON turn and
    turn back, and what can't be turned says so."""
    _empty(rig)
    turn = lambda op, text: rig.probe("Instruments.convert(%s, %s)" % (json.dumps(op), json.dumps(text)))
    said = "h\u00e9llo w\u00f6rld & more?"
    mark = rig.mark()
    try:
        assert turn("b64enc", "abc") == {"text": "YWJj", "error": ""}
        b64 = turn("b64enc", said)["text"]
        assert b64 == "aMOpbGxvIHfDtnJsZCAmIG1vcmU/", b64
        assert turn("b64dec", b64)["text"] == said
        # wrapped, URL-safe and without its padding
        assert turn("b64dec", " aMOpbGxvIHfDtnJs\nZCAmIG1vcmU_ ")["text"] == said
        assert turn("b64dec", "YQ")["text"] == "a"
        assert turn("b64dec", "not base64!")["error"] == "NOT BASE64"
        assert turn("b64dec", "/w==")["error"].startswith("BASE64, BUT NOT OF A TEXT")
        assert turn("b64enc", "ab")["text"] == "YWI=" and turn("b64enc", "a")["text"] == "YQ=="
        url = turn("urlenc", said)["text"]
        assert url == "h%C3%A9llo%20w%C3%B6rld%20%26%20more%3F", url
        assert turn("urldec", url)["text"] == said
        assert turn("urldec", "a+b%2Bc")["text"] == "a b+c"
        assert turn("urldec", "100%")["error"].startswith("NOT URL-ENCODED")
        assert turn("minify", '{ "a": [1, 2],\n "b": null }')["text"] == '{"a":[1,2],"b":null}'
        assert turn("pretty", '{"a":[1]}')["text"] == '{\n    "a": [\n        1\n    ]\n}'
        assert turn("pretty", "{a}")["error"].startswith("NOT JSON")
        assert rig.ipc("instruments", "convert", "b64dec", "YWJj") == "abc"
        rig.ipc("instruments", "scratch")
        _one_window(rig, "Scratch pad", None)
        assert _instruments(rig)["scratch"] is True
        rig.ipc("instruments", "scratch")
        _no_window(rig, "Scratch pad", None)
        rig.ipc("instruments", "scratch")
        _one_window(rig, "Scratch pad", None)
        rig.ipc("instruments", "close")
        _no_window(rig, "Scratch pad", None)
        assert _instruments(rig)["scratch"] is False
    finally:
        rig.ipc("instruments", "close")
    _errors(rig, mark, BUG_PANEL_LOOP)


@known_bug(BUG_PANEL_LOOP[1])
def check_window_regex(rig):
    """The "Regex" window: a toggle; the matches of a pattern with their
    places and groups, the flags, an empty match, a pattern that is wrong."""
    _empty(rig)
    run = lambda pattern, flags, text: rig.probe("Instruments.regexRun(%s, %s, %s)" % (json.dumps(pattern), json.dumps(flags), json.dumps(text)))
    mark = rig.mark()
    try:
        r = run("(\\d+)-(?<unit>[a-z]+)?", "g", "pump 12-kw, rod 7-, fan")
        assert r["error"] == "" and r["more"] is False
        assert [(m["index"], m["text"], m["groups"]) for m in r["matches"]] == [(5, "12-kw", ["12", "kw"]), (16, "7-", ["7", None])], r
        assert r["names"] == ["", "unit"], r["names"]
        assert run("\\((a)(?:b)[(](?<n>c)(?=d)", "g", "x")["names"] == ["", "n"]
        # without g, the first alone; i for any case; m for each line
        assert len(run("o", "", "rod door")["matches"]) == 1
        assert len(run("ROD", "gi", "rod Rod")["matches"]) == 2
        assert [m["index"] for m in run("^b", "gm", "a\nb\nb")["matches"]] == [2, 4]
        assert run("^b", "g", "a\nb")["matches"] == []
        # an empty match at every place, and it ends
        assert [m["index"] for m in run("x*", "g", "ab")["matches"]] == [0, 1, 2]
        assert run("(", "g", "a")["error"] != ""
        assert run("", "g", "a") == {"error": "", "matches": [], "names": [], "more": False}
        many = run("a", "g", "a" * 600)
        assert len(many["matches"]) == 500 and many["more"] is True
        rig.ipc("instruments", "regex")
        _one_window(rig, "Regex", None)
        assert _instruments(rig)["regex"] is True
        rig.ipc("instruments", "regex")
        _no_window(rig, "Regex", None)
        rig.ipc("instruments", "regex")
        _one_window(rig, "Regex", None)
        rig.ipc("instruments", "close")
        _no_window(rig, "Regex", None)
        assert _instruments(rig)["regex"] is False
    finally:
        rig.ipc("instruments", "close")
    _errors(rig, mark, BUG_PANEL_LOOP)


@known_bug(BUG_PANEL_LOOP[1])
def check_window_qr(rig):
    """The "QR code" window: `instruments qrmake` makes a code of the
    clipboard's text and shows it, once."""
    _empty(rig)
    assert _instruments(rig)["qr"] == ""
    text = "criticality rig %d" % os.getpid()
    try:
        rig.spawn([tool("wl-copy"), "--", text])
    except RigError as e:
        raise Skip(str(e))
    mark = rig.mark()
    try:
        rig.ipc("instruments", "qrmake")
        try:
            _one_window(rig, "QR code", None)
        except RigError:
            said = rig.probe("Toasts.toasts.map(t => t.title + ': ' + t.message)")
            if any("isn't installed" in s for s in said):
                raise Skip("qrencode is not on the rig's PATH")
            raise AssertionError("no QR window; the toasts say %r" % (said,))
        assert _instruments(rig)["qr"] == "make"
        rig.ipc("instruments", "qrmake")
        _still_one(rig, "QR code", None)
        rig.ipc("instruments", "close")
        _no_window(rig, "QR code", None)
        assert _instruments(rig)["qr"] == ""
    finally:
        rig.ipc("instruments", "close")
        rig.ipc("toast", "clear")
    _errors(rig, mark, BUG_PANEL_LOOP)


# sway tiles a new window over the whole screen; floated, it keeps the
# size it asks for
_FLOATED = ("Spent fuel pool", "Fuel handling", "Checksum")
# (and sway holds no floating window to the screen's size, so a check
# sees the size a window really asks for)
_FLOAT = ['for_window [title="^%s$"] floating enable, border none' % t for t in _FLOATED] + ["floating_maximum_size -1 x -1"]


@on_rig(sway_config=_FLOAT)
def check_window_opens_at_its_size(rig):
    """A window opens at the size it asks for: settings.size of the
    screen's area in the screen's shape (the storage window), the file
    manager never under three quarters of its width and seven tenths of
    its height, a tool rack's window at a size of its own; none under its
    smallest."""
    _empty(rig)
    rig.probe("Windows.forget('')")
    size, t, s = rig.probe("[Config.settings.size, Tokens.t(1000) / 1000, Tokens.s(1000) / 1000]")
    screen = rig.probe("[Quickshell.screens[0].width, Quickshell.screens[0].height]")
    share = max(0.1, min(0.9, size)) ** 0.5
    # (as Math.round does it: a half goes up)
    rnd = lambda v: int(v + 0.5)
    want = {
        "Spent fuel pool": (max(rnd(860 * t), rnd(screen[0] * share)), max(rnd(540 * t), rnd(screen[1] * share))),
        "Fuel handling": (max(rnd(560 * t), rnd(screen[0] * max(0.75, share))), max(rnd(480 * t), rnd(screen[1] * max(0.7, share)))),
        "Checksum": (rnd(640 * s), rnd(620 * s)),
    }
    calls = {
        "Spent fuel pool": (("storage", "open", ""), ("storage", "close")),
        "Fuel handling": (("files", "open", ""), ("files", "close")),
        "Checksum": (("instruments", "hash"), ("instruments", "close")),
    }
    mark = rig.mark()
    for title in _FLOATED:
        open_, close = calls[title]
        try:
            rig.ipc(*open_)
            win = _one_window(rig, title, None)
            assert win["floating"], win
            got = rig.wait_for(lambda: [tuple(w["rect"][2:]) for w in _titled(rig, title) if abs(w["rect"][2] - want[title][0]) <= 1 and abs(w["rect"][3] - want[title][1]) <= 1], 5,
                               what='"%s" to be %dx%d (it is %r)' % (title, want[title][0], want[title][1], [w["rect"] for w in _titled(rig, title)]))
            assert got, got
        finally:
            rig.ipc(*close)
        _no_window(rig, title, None)
    lines = [line for line in rig.log_errors(since=mark) if not re.search(BUG_PANEL_LOOP[0], line)]
    assert not lines, lines


def check_window_put_up_at_another_size_keeps_none(rig):
    """A window the compositor puts up at another size than it asked for
    (sway tiles it here; a rule or a tile on Hyprland) was not resized by
    you: closed untouched, no size is kept for it."""
    title, keeper = "Spent fuel pool", "Windows.keeper('storage')"
    _empty(rig)
    rig.probe("Windows.forget('')")
    mark = rig.mark()
    try:
        rig.ipc("storage", "open", "")
        win = _one_window(rig, title, "Storage.open")
        assert not win["floating"], win
        rig.settle(1.2)
        got = _titled(rig, title)[0]["rect"][2:]
        came = rig.probe(keeper + ".came")
        # (sway's own size for it has its border in it)
        assert came and abs(came[0] - got[0]) <= 8 and abs(came[1] - got[1]) <= 8, "it came up at %r and sway has it at %r" % (came, got)
        share = max(0.1, min(0.9, rig.probe("Config.settings.size"))) ** 0.5
        assert abs(got[0] - rig.probe("Quickshell.screens[0].width") * share) > 50, "sway gave it the size it asked for: %r" % (got,)
    finally:
        rig.ipc("storage", "close")
    _no_window(rig, title, "Storage.open")
    rig.settle(0.5)
    assert rig.probe("[%s.openW, %s.openH]" % (keeper, keeper)) == [0, 0]
    assert "storage" not in (rig.read_state("windows.json") or {}), rig.read_state("windows.json")
    _errors(rig, mark)


def _size_of(rig, title, want, what):
    """The window's size in sway, once it is `want` (within a pixel)."""
    return rig.wait_for(lambda: [tuple(w["rect"][2:]) for w in _titled(rig, title) if abs(w["rect"][2] - want[0]) <= 1 and abs(w["rect"][3] - want[1]) <= 1], 8,
                        what='"%s" to be %dx%d %s (it is %r)' % (title, want[0], want[1], what, [w["rect"] for w in _titled(rig, title)]))


@on_rig(sway_config=_FLOAT)
def check_window_keeps_the_size_you_gave(rig):
    """A window of an app opens at the size you last gave it, after a
    restart of the shell too (windows.json in the state directory); one
    never resized keeps none and goes on following settings.size; and
    Windows.forget gives a window its own size back."""
    title, keeper = "Spent fuel pool", "Windows.keeper('storage')"
    kept = "[%s.openW, %s.openH]" % (keeper, keeper)
    file_ = lambda: (rig.read_state("windows.json") or {}).get("storage")
    _empty(rig)
    rig.probe("Windows.forget('')")
    rig.wait_for(lambda: file_() is None, what="no size in windows.json")
    mark = rig.mark()
    try:
        # opened and closed as it came up: nothing is kept
        rig.ipc("storage", "open", "")
        first = tuple(_one_window(rig, title, "Storage.open")["rect"][2:])
        rig.settle(0.8)
        first = tuple(_titled(rig, title)[0]["rect"][2:])
        rig.ipc("storage", "close")
        _no_window(rig, title, "Storage.open")
        rig.settle(0.5)
        assert rig.probe(kept) == [0, 0], rig.probe(kept)
        assert file_() is None, rig.read_state("windows.json")
        # resized by you: kept as it closes, and written down
        give = (first[0] + 120, first[1] + 60)
        rig.ipc("storage", "open", "")
        _one_window(rig, title, "Storage.open")
        _size_of(rig, title, first, "as it comes up")
        # (for a moment the size it has is still the one it came up at)
        rig.settle(1.0)
        rig.swaymsg('[title="^%s$"] resize set %d %d' % (re.escape(title), give[0], give[1]))
        _size_of(rig, title, give, "resized")
        rig.wait_probe(keeper + ".place?.w ?? 0", give[0], 5)
        assert rig.probe(kept) == [0, 0], "the size it opens at changed under the open window"
        rig.ipc("storage", "close")
        _no_window(rig, title, "Storage.open")
        rig.wait_probe(kept, list(give), 5)
        rig.wait_for(lambda: file_() == list(give), what="the size in windows.json (%r)" % (rig.read_state("windows.json"),))
        # it opens at that size; closed untouched, the size stays
        rig.ipc("storage", "open", "")
        _one_window(rig, title, "Storage.open")
        _size_of(rig, title, give, "as it opens again")
        rig.ipc("storage", "close")
        _no_window(rig, title, "Storage.open")
        rig.settle(0.5)
        assert rig.probe(kept) == list(give) and file_() == list(give)
        # another app's window, untouched, keeps none either
        rig.ipc("assistant-window", "open")
        _one_window(rig, "Assistant", "Assistant.windowOpen")
        rig.settle(0.5)
        rig.ipc("assistant-window", "close")
        _no_window(rig, "Assistant", "Assistant.windowOpen")
        assert rig.probe("[Windows.keeper('assistant').openW, Windows.keeper('assistant').place]") == [0, None]
        assert "assistant" not in rig.read_state("windows.json")
        # the shell started again reads it
        rig.restart_shell()
        rig.wait_probe(kept, list(give), 10)
        rig.ipc("storage", "open", "")
        _one_window(rig, title, "Storage.open")
        _size_of(rig, title, give, "after a restart")
        # forgotten while open: nothing changes under the window
        rig.probe("Windows.forget('storage')")
        assert rig.probe(kept) == list(give)
        rig.ipc("storage", "close")
        _no_window(rig, title, "Storage.open")
        # forgotten: its own size again
        rig.probe("Windows.forget('storage')")
        assert rig.probe(kept) == [0, 0]
        rig.wait_for(lambda: file_() is None, what="the size gone from windows.json")
        rig.ipc("storage", "open", "")
        _one_window(rig, title, "Storage.open")
        _size_of(rig, title, first, "once forgotten")
    finally:
        rig.ipc("storage", "close")
        rig.ipc("assistant-window", "close")
        _no_window(rig, title, None)
        rig.probe("Windows.forget('')")
    lines = [line for line in rig.log_errors(since=mark) if not re.search(BUG_PANEL_LOOP[0], line)]
    assert not lines, lines


def _storage_resized(rig, give):
    """The storage window open, floated, and resized by you to `give`
    once the size it came up at is settled."""
    title, keeper = "Spent fuel pool", "Windows.keeper('storage')"
    rig.ipc("storage", "open", "")
    _one_window(rig, title, "Storage.open")
    rig.settle(1.0)
    rig.swaymsg('[title="^%s$"] resize set %d %d' % (re.escape(title), give[0], give[1]))
    _size_of(rig, title, give, "resized")
    rig.wait_probe("[%s.place?.w ?? 0, %s.place?.h ?? 0]" % (keeper, keeper), list(give), 5)


@on_rig(sway_config=_FLOAT)
def check_window_fullscreen_is_no_size_you_gave(rig):
    """A window made fullscreen has the screen's size, which is not a
    size you gave it: closed so, one untouched keeps none, and one you
    resized first keeps the size you gave."""
    title, keeper = "Spent fuel pool", "Windows.keeper('storage')"
    kept = "[%s.openW, %s.openH]" % (keeper, keeper)
    file_ = lambda: (rig.read_state("windows.json") or {}).get("storage")
    screen = tuple(rig.probe("[Quickshell.screens[0].width, Quickshell.screens[0].height]"))
    full = lambda on: rig.swaymsg('[title="^%s$"] fullscreen %s' % (re.escape(title), "enable" if on else "disable"))
    _empty(rig)
    rig.probe("Windows.forget('')")
    rig.wait_for(lambda: file_() is None, what="no size in windows.json")
    mark = rig.mark()
    try:
        rig.ipc("storage", "open", "")
        first = tuple(_one_window(rig, title, "Storage.open")["rect"][2:])
        rig.settle(1.0)
        first = tuple(_titled(rig, title)[0]["rect"][2:])
        assert first != screen, first
        full(True)
        _size_of(rig, title, screen, "fullscreen")
        rig.settle(0.8)
        rig.ipc("storage", "close")
        _no_window(rig, title, "Storage.open")
        rig.settle(0.5)
        assert rig.probe(kept) == [0, 0], rig.probe(kept)
        assert file_() is None, rig.read_state("windows.json")
        # resized, then fullscreen, then back: the size you gave is known
        # all the while, and is the one kept
        give = (first[0] + 100, first[1] + 80)
        _storage_resized(rig, give)
        full(True)
        _size_of(rig, title, screen, "fullscreen")
        rig.settle(0.8)
        assert rig.probe("[%s.place.w, %s.place.h]" % (keeper, keeper)) == list(give)
        rig.ipc("storage", "close")
        _no_window(rig, title, "Storage.open")
        rig.wait_probe(kept, list(give), 5)
        rig.wait_for(lambda: file_() == list(give), what="the size in windows.json (%r)" % (rig.read_state("windows.json"),))
    finally:
        rig.ipc("storage", "close")
        _no_window(rig, title, None)
        rig.probe("Windows.forget('')")
    _errors(rig, mark)


@on_rig(sway_config=_FLOAT)
def check_window_left_open_keeps_its_size(rig):
    """The shell stopped with a window still open (a restart, the end of
    the session; here SIGTERM, which the shell dies of at once): the size
    you gave that window was written down a moment after you gave it, and
    is kept as if you had shut it; one left open untouched keeps none."""
    title, keeper = "Spent fuel pool", "Windows.keeper('storage')"
    kept = "[%s.openW, %s.openH]" % (keeper, keeper)
    file_ = lambda: (rig.read_state("windows.json") or {}).get("storage")
    _empty(rig)
    rig.probe("Windows.forget('')")
    rig.wait_for(lambda: file_() is None, what="no size in windows.json")
    try:
        rig.ipc("storage", "open", "")
        first = tuple(_one_window(rig, title, "Storage.open")["rect"][2:])
        rig.settle(1.2)
        first = tuple(_titled(rig, title)[0]["rect"][2:])
        rig.settle(1.5)
        rig.restart_shell()
        # (it comes back at that size, which is still not one you gave)
        _one_window(rig, title, "Storage.open")
        _size_of(rig, title, first, "back after the restart")
        rig.settle(1.5)
        assert file_() is None, rig.read_state("windows.json")
        rig.ipc("storage", "close")
        _no_window(rig, title, "Storage.open")
        assert rig.probe(kept) == [0, 0] and file_() is None, (rig.probe(kept), rig.read_state("windows.json"))
        give = (first[0] + 100, first[1] + 80)
        _storage_resized(rig, give)
        rig.wait_for(lambda: file_() == list(give), 5, what="the size in windows.json while the window is open (%r)" % (rig.read_state("windows.json"),))
        assert rig.probe(kept) == [0, 0], "the size it opens at changed under the open window"
        rig.restart_shell()
        mark = rig.mark()
        _one_window(rig, title, "Storage.open")
        _size_of(rig, title, give, "back after the restart")
        rig.wait_probe(kept, list(give), 10)
        assert file_() == list(give), rig.read_state("windows.json")
        rig.ipc("storage", "close")
        _no_window(rig, title, "Storage.open")
        rig.ipc("storage", "open", "")
        _one_window(rig, title, "Storage.open")
        _size_of(rig, title, give, "after the restart")
        rig.ipc("storage", "close")
        _no_window(rig, title, "Storage.open")
    finally:
        rig.ipc("storage", "close")
        _no_window(rig, title, None)
        rig.probe("Windows.forget('')")
    _errors(rig, mark)


@on_rig(sway_config=_FLOAT)
def check_window_kept_size_is_held_to_the_screen(rig):
    """A size kept on a larger screen is held to the screen the window
    opens on (and stays kept as it was); a size in windows.json that is
    no size at all is not taken."""
    title, keeper = "Spent fuel pool", "Windows.keeper('storage')"
    sizes = "['storage', 'units', 'files', 'netmon'].map(k => [Windows.keeper(k).openW, Windows.keeper(k).openH])"
    screen = tuple(rig.probe("[Quickshell.screens[0].width, Quickshell.screens[0].height]"))
    _empty(rig)
    rig.probe("Windows.forget('')")
    mark = None
    try:
        rig.stop_shell()
        big = [screen[0] + 900, screen[1] + 700]
        rig.write_state("windows.json", {"storage": big, "units": [1e9, 5], "files": ["800", "600"], "netmon": [700, "wide"]})
        rig.start_shell()
        mark = rig.mark()
        assert rig.probe(sizes) == [big, [0, 0], [800, 600], [0, 0]], rig.probe(sizes)
        rig.ipc("storage", "open", "")
        _one_window(rig, title, "Storage.open")
        _size_of(rig, title, screen, "held to the screen")
        rig.settle(1.0)
        rig.ipc("storage", "close")
        _no_window(rig, title, "Storage.open")
        rig.settle(0.5)
        assert rig.probe("[%s.openW, %s.openH]" % (keeper, keeper)) == big
    finally:
        if not rig.shell_pid():
            rig.start_shell()
        rig.ipc("storage", "close")
        _no_window(rig, title, None)
        rig.probe("Windows.forget('')")
    _errors(rig, mark or 0)


# ---- the frame's plates ------------------------------------------------


def _plate(name, stack, open_, close, toggle=None, mirror=None, least=OUT, again=True):
    """A check of one plate of the frame window. `stack` is its name in
    services/Stacking.qml, `mirror` a singleton's property that follows
    it, where the shell has one. `again` False: the call that opens it is
    itself the toggle, so asking twice is not tried."""
    # a panel of the bar is known by its own name: which one is out counts
    mine = name if open_[0] == "bar" else stack

    def is_out(rig):
        """This plate is out, and no other: asked for the audio panel, the
        clock's would not do."""
        rig.wait_plate(mine, True, 5)
        p = rig.plates()
        others = sorted(k for k, v in p.items() if v is True and k != stack)
        assert not others, "%s came out with %s" % (name, others)
        if open_[0] == "bar":
            assert p["current"] == name and p["popouts"] is True, p

    def is_away(rig):
        rig.wait_plate(mine, False, 5)
        p = rig.plates()
        assert p[stack] is False and p["current"] == "", p

    def check(rig):
        base = _rest(rig)
        if mirror:
            assert rig.probe(mirror) in (False, None), mirror + " before it is asked for"
        p = rig.plates()
        assert not any(v is True for v in p.values()) and p["current"] == "", "a plate is out before any is asked for: %s" % p
        mark = rig.mark()
        try:
            rig.ipc(*open_)
            is_out(rig)
            shown = _out(rig, base, least, name)
            if mirror:
                rig.wait_probe("!!(%s)" % mirror, True, 5)
            # it was actuated, so it is the top of the pile
            assert rig.probe("Stacking.order").count(stack) == 1
            assert rig.probe("Stacking.order")[-1] == stack, rig.probe("Stacking.order")
            if again:
                # asked for again: the same plate, not another
                rig.ipc(*open_)
                _same_as(rig, shown, base, name)
                is_out(rig)
                if mirror:
                    assert rig.probe("!!(%s)" % mirror) is True
            if toggle:
                rig.ipc(*toggle)
                is_away(rig)
                _back(rig, base, what=name)
                if mirror:
                    rig.wait_probe("!!(%s)" % mirror, False, 5)
                # nothing was left out for the shell to put away
                assert rig.ipc("panels", "dismiss") == "none"
                rig.ipc(*toggle)
                is_out(rig)
                _out(rig, base, least, name)
            # one plate out, so one dismiss closes it and a second finds nothing
            assert rig.ipc("panels", "dismiss") == "closed"
            is_away(rig)
            _back(rig, base, what=name)
            assert rig.ipc("panels", "dismiss") == "none"
            rig.ipc(*open_)
            is_out(rig)
            _out(rig, base, least, name)
            rig.ipc(*close)
            is_away(rig)
            _back(rig, base, what=name)
            if mirror:
                rig.wait_probe("!!(%s)" % mirror, False, 5)
            assert rig.ipc("panels", "dismiss") == "none"
        finally:
            rig.ipc(*close)
            _dismiss_all(rig)
        _errors(rig, mark)

    if open_[0] == "bar":
        _named("check_bar_" + name, "`%s` hangs that panel (and no other) out of the bar, the same again puts it back." % " ".join(open_), check)
    else:
        _named("check_panel_" + name, "`%s` puts the plate out once, and it goes away again." % " ".join(open_), check)


_plate("launcher", "launcher", ("launcher", "open"), ("launcher", "close"), ("launcher", "toggle"), mirror="ShellState.launcherOpen")
_plate("launcher_command", "launcher", ("launcher", "command", "term"), ("launcher", "close"), mirror="ShellState.launcherOpen")
_plate("dashboard", "dashboard", ("dashboard", "open", "dashboard"), ("dashboard", "close"), ("dashboard", "toggle"), mirror="ShellState.dashboardOpen")
_plate("controls", "controls", ("controls", "open"), ("controls", "close"), ("controls", "toggle"))
_plate("apps", "apps", ("apps", "open"), ("apps", "close"), ("apps", "toggle"))
_plate("emoji", "emoji", ("emoji", "open"), ("emoji", "close"), ("emoji", "toggle"))
_plate("event_log", "log", ("notifs", "open"), ("notifs", "close"), ("notifs", "toggle"), mirror="Notifs.logOpen")
_plate("calculator", "calc", ("calc", "open"), ("calc", "close"), ("calc", "toggle"))
_plate("assistant", "assistant", ("assistant", "open"), ("assistant", "close"), ("assistant", "toggle"), mirror="Assistant.plateOut")
_plate("timer", "chrono", ("timer", "open"), ("timer", "close"), ("timer", "toggle"))
_plate("stopwatch", "chrono", ("stopwatch", "open"), ("timer", "close"), ("stopwatch", "toggle"))
_plate("checklist", "checklist", ("checklist", "open"), ("checklist", "close"), ("checklist", "toggle"))
_plate("handover", "handover", ("handover", "open"), ("handover", "close"), ("handover", "toggle"))
_plate("tools", "tools", ("tools", "open"), ("tools", "close"), ("tools", "toggle"))

# The bar's panels (docs/crit-shell.txt, "bar open <panel>"). Asked for
# while it is out, a panel goes back (Popouts.openPinned, as a second
# click on its bar item does), so `bar open` is the toggle here.
for _panel in ("core", "channels", "alarms", "audio", "network", "bluetooth", "battery", "notifs", "clock", "session", "window", "kblayout", "updates", "drives"):
    _plate(_panel, "popouts", ("bar", "open", _panel), ("bar", "close"), ("bar", "open", _panel), again=False)


def check_no_cold_standby_without_hibernate(rig):
    """The power panel's COLD STANDBY key is there while there is a command
    to hibernate with, and gone, with its room, on a machine without one."""
    key = "root.find(null, 'label', 'COLD STANDBY') !== null"
    panel = "root.find(null, 'label', 'SCRAM').parent.height"
    _rest(rig)
    try:
        rig.ipc("bar", "open", "session")
        rig.wait_plate("session", True, 5)
        rig.wait_probe(key, True, 5)
        tall = rig.probe(panel)
        rig.write_config({"session": {"hibernate": []}})
        rig.wait_probe(key, False, 15)
        rig.wait_for(lambda: rig.probe(panel) < tall - 40, 5, what="the panel closing up over the key")
    finally:
        rig.write_config({"session": {"hibernate": ["systemctl", "hibernate"]}})
        rig.wait_probe("Session.canHibernate", True, 15)
        rig.ipc("bar", "close")
        rig.wait_plate("session", False, 5)


def check_panel_clipboard(rig):
    """`tools clipboard` is a toggle of the tool rack on its clipboard page."""
    base = _rest(rig)
    mark = rig.mark()
    try:
        rig.ipc("tools", "clipboard")
        rig.wait_plate("tools", True, 5)
        _out(rig, base, what="the clipboard history")
        assert rig.probe("Stacking.order")[-1] == "tools"
        rig.ipc("tools", "clipboard")
        rig.wait_plate("tools", False, 5)
        _back(rig, base, what="the clipboard history")
        assert rig.ipc("panels", "dismiss") == "none"
    finally:
        rig.ipc("tools", "close")
    _errors(rig, mark)


def check_dashboard_first_page_after_stowing(rig):
    """Opened on another page and stowed, the dashboard comes down on its
    first page the next time."""
    try:
        rig.ipc("dashboard", "open", "performance")
        rig.wait_probe("ShellState.dashboardOpen", True, 5)
        rig.wait_probe("ShellState.dashboardTab", 2, 5)
        rig.ipc("dashboard", "close")
        rig.wait_probe("ShellState.dashboardOpen", False, 5)
        rig.wait_probe("ShellState.dashboardTab", 0, 8)
        rig.ipc("dashboard", "toggle")
        rig.wait_probe("ShellState.dashboardOpen", True, 5)
        assert rig.probe("ShellState.dashboardTab") == 0
    finally:
        rig.ipc("dashboard", "close")


def check_panel_terminal(rig):
    """`terminal open` brings the dashboard down with its terminal tray
    out; `terminal close` puts the tray back and leaves the dashboard."""
    base = _rest(rig)
    mark = rig.mark()
    try:
        rig.ipc("dashboard", "open", "dashboard")
        _out(rig, base, what="the dashboard")
        alone = _changed(rig, base)
        rig.ipc("dashboard", "close")
        _back(rig, base, what="the dashboard")

        rig.ipc("terminal", "open")
        rig.wait_probe("ShellState.dashboardOpen", True, 5)
        shown = _out(rig, base, alone + 4000, "the dashboard with its terminal tray")
        rig.ipc("terminal", "open")
        _same_as(rig, shown, base, "the terminal tray")
        rig.ipc("terminal", "close")
        # the tray alone goes: less of the screen is covered, the dashboard stays
        rig.wait_for(lambda: OUT <= _changed(rig, base) <= shown.diff(base, 24) - 4000, 10, interval=0.3, what="the tray to go back in")
        assert rig.probe("ShellState.dashboardOpen") is True
        rig.ipc("dashboard", "close")
        _back(rig, base, what="the dashboard")
        rig.wait_probe("ShellState.dashboardOpen", False, 5)
    finally:
        rig.ipc("terminal", "close")
        rig.ipc("dashboard", "close")
    _errors(rig, mark)


def check_panel_levels(rig):
    """`osd open` shows the level gauges, which go back by themselves
    (osd.hideDelay)."""
    base = _rest(rig)
    assert rig.probe("Config.osd.enabled") is True
    delay = rig.probe("Config.osd.hideDelay")
    mark = rig.mark()
    view = rig.view()
    rig.ipc("osd", "open")
    rig.wait_plate("levels", True, 5)
    rig.wait_for(lambda: rig.image(view).diff(base, 24) >= 1000, 5, interval=0.1, what="the level gauges to show")
    assert rig.probe("Stacking.order")[-1] == "levels"
    # not a plate that takes the keyboard: dismiss has nothing to close
    assert rig.ipc("panels", "dismiss") == "none"
    _back(rig, base, what="the level gauges (after %s ms)" % delay)
    assert rig.plates()["levels"] is False
    _errors(rig, mark)


def check_panel_service_bay(rig):
    """With border.tools "bay" the frame's tools are one service bay:
    `bay open` puts its rail out, toggle and close put it back."""
    was = rig.read_config().get("border", {}).get("tools", "slots")
    mark = rig.mark()
    try:
        rig.write_config({"border": {"tools": "bay"}})
        rig.wait_probe("FrameTools.bay", True, 10)
        base = _rest(rig)
        rig.ipc("bay", "open")
        shown = _out(rig, base, what="the bay's rail")
        rig.ipc("bay", "open")
        _same_as(rig, shown, base, "the bay's rail")
        rig.ipc("bay", "toggle")
        _back(rig, base, what="the bay's rail")
        rig.ipc("bay", "toggle")
        _out(rig, base, what="the bay's rail")
        rig.ipc("bay", "close")
        _back(rig, base, what="the bay's rail")
    finally:
        rig.ipc("bay", "close")
        rig.write_config({"border": {"tools": was}})
        rig.wait_probe("FrameTools.mode", was, 10)
    _errors(rig, mark)


@known_bug(BUG_SEAT_LOOP[1])
def check_panel_editor_bench(rig):
    """`editor bench ""` brings the assistant plate out with the editor on
    the bench beside it; asked again the bench goes back in and the plate
    stays."""
    base = _rest(rig)
    assert rig.probe("[Config.editor.enabled, Config.assistant.enabled]") == [True, True]
    assert rig.probe("Procedures.seat === null") is True
    mark = rig.mark()
    try:
        rig.ipc("assistant", "open")
        _out(rig, base, what="the assistant plate")
        plate = _changed(rig, base)
        rig.ipc("assistant", "close")
        _back(rig, base, what="the assistant plate")

        assert rig.ipc("editor", "bench", "") == ""
        rig.wait_probe("Procedures.seat !== null", True, 15)
        rig.wait_probe("!!Assistant.plateOut", True, 5)
        both = _out(rig, base, plate + 4000, "the plate with the bench")
        rig.ipc("editor", "bench", "")
        rig.wait_for(lambda: _changed(rig, base) <= both.diff(base, 24) - 4000, 10, interval=0.3, what="the bench to go back in")
        assert rig.probe("!!Assistant.plateOut") is True, "the plate went with the bench"
        assert rig.ipc("panels", "dismiss") == "closed"
        _back(rig, base, what="the assistant plate")
        rig.wait_probe("Procedures.seat === null", True, 10)
        assert rig.windows() == [], rig.windows()
    finally:
        rig.ipc("assistant", "close")
    _errors(rig, mark, BUG_SEAT_LOOP)


def check_panel_toast(rig):
    """`toast post` raises one toast (the same title again replaces it),
    and `toast clear` puts it away."""
    _empty(rig)
    assert rig.probe("Config.toasts.enabled") is True
    mine = "Toasts.toasts.filter(t => t.title === 'Rig toast').map(t => t.message)"
    rig.ipc("toast", "clear")
    rig.wait_probe("Toasts.toasts.length", 0, 5)
    view = rig.view()
    base = rig.image(view)
    mark = rig.mark()
    try:
        rig.ipc("toast", "post", "Rig toast", "from check_windows", "science", "info")
        rig.wait_probe(mine, ["from check_windows"], 5)
        rig.wait_for(lambda: rig.image(view).diff(base, 24) >= 800, 10, interval=0.2, what="the toast to show on the screen")
        rig.ipc("toast", "post", "Rig toast", "said again", "science", "info")
        rig.wait_probe(mine, ["said again"], 5)
        rig.ipc("toast", "clear")
        rig.wait_probe("Toasts.toasts.length", 0, 5)
        # (a toast of the annunciator's may have come meanwhile, so the
        # picture is only compared while none is up)
        rig.wait_for(lambda: rig.probe("Toasts.toasts.length") == 0 and rig.image(view).diff(base, 24) <= BACK, 15, interval=0.3, what="the toast to leave the screen")
    finally:
        rig.ipc("toast", "clear")
    _errors(rig, mark)


# ---- layer surfaces of their own ---------------------------------------


def _layer(name, state, open_, close, toggle, least=OUT, dismissed=False, doc=None):
    """A check of a panel that is its own layer surface, made by a
    LazyLoader of shell.qml bound to `state`. `dismissed`: `panels
    dismiss` closes it too."""

    def check(rig):
        base = _rest(rig)
        assert rig.probe(state) is False, state + " before it is asked for"
        mark = rig.mark()
        try:
            rig.ipc(*open_)
            rig.wait_probe(state, True, 5)
            shown = _out(rig, base, least, name)
            rig.ipc(*open_)
            _same_as(rig, shown, base, name)
            assert rig.probe(state) is True
            rig.ipc(*toggle)
            rig.wait_probe(state, False, 10)
            _back(rig, base, what=name)
            rig.ipc(*toggle)
            rig.wait_probe(state, True, 5)
            _out(rig, base, least, name)
            if dismissed:
                assert rig.ipc("panels", "dismiss") == "closed"
                rig.wait_probe(state, False, 5)
                _back(rig, base, what=name)
                assert rig.ipc("panels", "dismiss") == "none"
                rig.ipc(*open_)
                rig.wait_probe(state, True, 5)
                _out(rig, base, least, name)
            rig.ipc(*close)
            rig.wait_probe(state, False, 10)
            _back(rig, base, what=name)
            assert rig.windows() == [], rig.windows()
        finally:
            rig.ipc(*close)
        _errors(rig, mark)

    _named("check_layer_" + name, doc or "`%s` puts the panel up once, and it goes away again." % " ".join(open_), check)


_layer("cheatsheet", "ShellState.cheatsheetOpen && ShellState.cheatsheetWindow !== null", ("cheatsheet", "open"), ("cheatsheet", "close"), ("cheatsheet", "toggle"), dismissed=True)
_layer("switcher", "ShellState.switcherOpen", ("switcher", "open"), ("switcher", "close"), ("switcher", "toggle"), dismissed=True)
_layer("fuelmap", "FuelMap.open", ("fuelmap", "open"), ("fuelmap", "close"), ("fuelmap", "toggle"))
_layer("mimic", "Mimic.open", ("mimic", "open"), ("mimic", "close"), ("mimic", "toggle"))


def check_layer_keyboard(rig):
    """With osk.enabled the on-screen keyboard has a window, and `osk
    open`, `toggle` and `close` show and hide it."""
    was = bool(rig.read_config().get("osk", {}).get("enabled", False))
    mark = rig.mark()
    try:
        rig.write_config({"osk": {"enabled": True}})
        rig.wait_probe("Osk.enabled && Osk.window !== null", True, 10)
        base = _rest(rig)
        up = "Osk.shown && Osk.window.visible"
        assert rig.probe(up) is False
        rig.ipc("osk", "open")
        rig.wait_probe(up, True, 5)
        shown = _out(rig, base, what="the keyboard")
        assert '"shown":true' in rig.ipc("osk", "state")
        rig.ipc("osk", "open")
        _same_as(rig, shown, base, "the keyboard")
        rig.ipc("osk", "toggle")
        rig.wait_probe(up, False, 5)
        _back(rig, base, what="the keyboard")
        rig.ipc("osk", "toggle")
        rig.wait_probe(up, True, 5)
        _out(rig, base, what="the keyboard")
        rig.ipc("osk", "close")
        rig.wait_probe(up, False, 5)
        _back(rig, base, what="the keyboard")
        assert '"shown":false' in rig.ipc("osk", "state")
    finally:
        rig.ipc("osk", "close")
        rig.write_config({"osk": {"enabled": was}})
        rig.wait_probe("Osk.enabled", was, 10)
    if not was:
        rig.wait_probe("Osk.window === null", True, 10)
    _errors(rig, mark)


def check_layer_vigilance(rig):
    """`idle test` brings the VIGILANCE count down (with no lock at its
    end), once, and `idle cancel` puts it away."""
    base = _rest(rig)
    assert rig.probe("Idle.counting") is False
    mark = rig.mark()
    try:
        rig.ipc("idle", "test")
        rig.wait_probe("Idle.counting && Idle.trial", True, 5)
        _out(rig, base, what="the vigilance plate")
        assert rig.probe("Idle.left") >= 5, "the count: %r" % rig.probe("Idle.left")
        rig.ipc("idle", "test")
        assert rig.probe("Idle.counting") is True
        rig.ipc("idle", "cancel")
        rig.wait_probe("Idle.counting", False, 5)
        _back(rig, base, what="the vigilance plate")
        assert rig.probe("ShellState.sessionLocked") is False
    finally:
        rig.ipc("idle", "cancel")
    _errors(rig, mark)


def check_layer_ruler(rig):
    """`instruments ruler` lays the ruler's overlay over the screen, and
    again (or `instruments close`) takes it off."""
    base = _rest(rig)
    assert _instruments(rig)["lens"] == ""
    mark = rig.mark()
    try:
        rig.ipc("instruments", "ruler")
        assert _instruments(rig)["lens"] == "ruler"
        _out(rig, base, what="the ruler")
        rig.ipc("instruments", "ruler")
        assert _instruments(rig)["lens"] == ""
        _back(rig, base, what="the ruler")
        rig.ipc("instruments", "ruler")
        _out(rig, base, what="the ruler")
        rig.ipc("instruments", "close")
        assert _instruments(rig)["lens"] == ""
        _back(rig, base, what="the ruler")
    finally:
        rig.ipc("instruments", "close")
    _errors(rig, mark)


def check_lens_magnifier_state(rig):
    """`instruments magnifier` takes the ruler's place as the lens in use
    and goes the same ways. Only the tool rack's state (Instruments.lens)
    is checked, not the lens on the screen: it draws a copy of the screen,
    which the rig's pixman sway cannot give, so nothing shows there, and
    its LazyLoader in modules/tools/InstrumentWindows.qml is out of the
    probe's reach. check_layer_ruler does look at the screen."""
    _empty(rig)
    assert _instruments(rig)["lens"] == ""
    mark = rig.mark()
    try:
        rig.ipc("instruments", "ruler")
        assert _instruments(rig)["lens"] == "ruler"
        rig.ipc("instruments", "magnifier")
        assert _instruments(rig)["lens"] == "magnifier"
        rig.ipc("instruments", "magnifier")
        assert _instruments(rig)["lens"] == ""
        rig.ipc("instruments", "magnifier")
        assert _instruments(rig)["lens"] == "magnifier"
        rig.ipc("instruments", "close")
        assert _instruments(rig)["lens"] == ""
        assert rig.windows() == [], rig.windows()
    finally:
        rig.ipc("instruments", "close")
    _errors(rig, mark)


def check_layer_session_doors(rig):
    """`session scramTest` shuts the doors over the screen and opens them
    again, and powers nothing off."""
    base = _rest(rig)
    assert rig.probe("Session.curtain") is False
    calls = len(rig.stub_calls())
    mark = rig.mark()
    rig.ipc("session", "scramTest")
    rig.wait_probe("Session.curtain && Session.closing", True, 5)
    _out(rig, base, 20000, "the doors")
    # a second test while the doors are shutting is not a second pair
    rig.ipc("session", "scramTest")
    rig.wait_for(lambda: "Session: scram test, would run:" in rig.log(mark), 15, what="the dry run to say what it would run")
    rig.wait_probe("Session.curtain", False, 20)
    _back(rig, base, what="the doors")
    assert rig.log(mark).count("Session: scram test, would run:") == 1, "the test ran twice"
    acted = [c for c in rig.stub_calls()[calls:] if c["cmd"] in ("systemctl", "loginctl", "shutdown", "poweroff", "reboot") and not c["passed"]]
    assert not acted, acted
    _errors(rig, mark)
