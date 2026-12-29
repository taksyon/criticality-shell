# tools/rig/checks/check_window_header.py
"""The header the app windows share (components/WindowHeader.qml): at a
window's least width and a large text size, a status line and a title too
long for the room end in dots before the keys at the right."""

import json

from check_apps import _made, _unmake

RIG = {"group": "window-header", "config": {"appearance": {"fontScale": 1.35}}}

LONG = "A LINE THAT GOES ON  ·  " * 12
# (module, pane, its window's least width)
PANES = [("reader", "ReaderPane", 480), ("spreadsheet", "SpreadsheetPane", 480), ("maps", "MapsPane", 560), ("diff", "DiffPane", 720),
         ("journal", "JournalPane", 760), ("sysmon", "SysmonPane", 760), ("pdf", "PdfPane", 760), ("radios", "BluetoothPane", 760),
         ("storage", "StoragePane", 860), ("displays", "DisplaysPane", 860), ("hardware", "HardwarePane", 860), ("units", "UnitsPane", 860),
         ("plantroom", "PlantPane", 900)]


def check_a_long_line_stops_short_of_the_keys(rig):
    """Every window on the shared header, its line and its title made too
    long: both are cut short, and end clear of the keys."""
    mark = rig.mark()
    for module, pane, least in PANES:
        top = _made(rig, "header" + pane, module, least, pane)
        try:
            head = "root.find(%s, 'objectName', 'windowHeader')" % top
            rig.wait_for(lambda: rig.probe("%s.keys[0].parent.width > 0" % head) is True, 10, what="%s's keys laid out" % pane)
            rig.probe("(h => { h.line = %s; h.title = %s; return true; })(%s)" % (json.dumps(LONG), json.dumps(LONG), head))
            for text in ("status", "heading"):
                got = rig.probe("(h => [h.%s.truncated, h.%s.mapToItem(h, h.%s.contentWidth, 0).x, h.keys[0].parent.x, h.keys[0].parent.x + h.keys[0].parent.width, h.width])(%s)"
                                % (text, text, text, head))
                cut, end, keys, right, width = got
                assert cut, "%s: the %s is not cut short: %r" % (pane, text, got)
                assert end <= keys, "%s: the %s runs under the keys: %r" % (pane, text, got)
                assert keys > 0 and abs(right - width) < 1, "%s: the keys are not at the right: %r" % (pane, got)
        finally:
            _unmake(rig, "header" + pane)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_a_failed_survey_is_not_written_under_the_key(rig):
    """The penetrations window with a survey's whole complaint for its
    line: it ran under REFRESH, and out of the window."""
    pane = _made(rig, "headerSaid", "hardware", 860, "HardwarePane")
    try:
        rig.probe("(Hardware.error = %s, 1)" % json.dumps(LONG))
        line = "root.find(%s, 'text', %s)" % (pane, json.dumps(LONG))
        rig.wait_for(lambda: rig.probe("%s !== null" % line) is True, 5, what="the line")
        got = rig.probe("((l, k, p) => [l.mapToItem(p, l.contentWidth, 0).x, k.mapToItem(p, 0, 0).x])(%s, root.find(%s, 'text', 'REFRESH'), %s)" % (line, pane, pane))
        assert got[0] <= got[1], "the line runs under the key: ends at %d, the key begins at %d" % tuple(got)
    finally:
        rig.probe("(Hardware.error = '', 1)")
        _unmake(rig, "headerSaid")
