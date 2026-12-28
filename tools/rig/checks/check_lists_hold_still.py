# tools/rig/checks/check_lists_hold_still.py
"""The lists whose rows are as high as what is in them, scrolled fast from
end to end: the event log, the shift log's cards (standing up and lying
down), the assistant's UNDER WAY column and the file manager's jobs. No row
moves under the view as it goes (each is put in its place at the height it
has, not at the one the row it was before had). The assistant's own
conversation is check_assistant_scroll.py's."""

from check_assistant_low import WINDOW, sized
from check_files_header import PANE as FILES
from check_notif_history import VIEW as EVENTS
from check_shiftlog_many import PANE, _fresh, _sized

RIG = {
    "size": (1800, 1125),
    "group": "lists-hold-still",
    "timeout": 240,
    "config": {"notifications": {"history": 200}},
    "sway_config": ['for_window [title="^(Shift Log|Assistant|Files)$"] floating enable, border none',
                    "floating_maximum_size -1 x -1"],
}

PAGE = "root.find(%s, 'objectName', 'shiftPage')" % PANE
WORDS = ("the pump of the second loop has been running over its rated speed since the last watch, "
         "and what it hands on is colder than the plate says it should be; ")

# A flick kept at its fastest, down for `n` frames and up again (or to the
# end and back, where that comes first), through the list's own Coast; at
# each frame where the rows in sight are in the content. One in sight at the
# frame before that is elsewhere now has moved: [frame, row, px].
SCROLL = """(function(v, n) {
    const c = Array.from(v.children).find(k => k.samples !== undefined && k.target === v);
    const b = Assistant.readings.bench = {moved: [], at: [], turn: 0, seen: {}, dir: 1, togo: n, on: true, rows: 0};
    const go = () => {
        if (!b.on) return;
        const seen = {};
        for (let i = 0; i < v.count; i++) {
            const it = v.itemAtIndex(i);
            if (!it || it.y + it.height <= v.contentY || it.y >= v.contentY + v.height) continue;
            seen[i] = it.y;
            b.rows = Math.max(b.rows, i);
            if (b.seen[i] !== undefined && Math.abs(b.seen[i] - it.y) > 0.5) b.moved.push([b.at.length, i, Math.round(it.y - b.seen[i])]);
        }
        b.seen = seen;
        b.at.push(Math.round(v.contentY));
        // (just short of it: a coast that comes to an end stops there)
        const left = b.dir > 0 ? v.originY + v.contentHeight - v.height - v.contentY : v.contentY - v.originY;
        const end = left < c.vy * b.dir / 20;
        if (--b.togo <= 0 || end) {
            if (b.dir < 0) { b.on = false; c.stop(); v.contentYChanged.disconnect(go); return; }
            b.dir = -1; b.togo = n * 2; b.turn = b.at.length;
        }
        c.vy = b.dir * %d;
    };
    v.contentYChanged.connect(go);
    c.active = v;
    c.vy = %d;
    return true;
})(%s, 150)"""


def scrolls(rig, view, rows, speed=5000):
    """The list goes past `rows` rows and back, and none moves."""
    rig.settle(0.8)
    try:
        rig.probe(SCROLL % (speed, speed, view))
        was = -1
        while True:
            rig.settle(0.7)
            b = rig.probe("Assistant.readings.bench")
            if not b["on"] or len(b["at"]) == was:
                break
            was = len(b["at"])
        assert not b["moved"], "rows moved under the view, %d times in %d frames: [frame, row, px] %r" % (len(b["moved"]), len(b["at"]), b["moved"][:12])
        assert b["rows"] >= rows, "scrolled only to row %d in %d frames: %r" % (b["rows"], len(b["at"]), b["at"][-6:])
        assert not b["on"] and b["turn"] < len(b["at"]) - 20, "came to a stop at frame %d (turned at %d): %r" % (len(b["at"]), b["turn"], b["at"][-6:])
        return "%d rows, %d frames" % (b["rows"], len(b["at"]))
    finally:
        rig.probe("(function() { Assistant.readings.bench = undefined; return true; })()")


def check_event_log(rig):
    """Events of a word, of two lines and of six."""
    rig.ipc("notifs", "clear")
    rig.ipc("notifs", "open")
    rig.wait_probe("Notifs.logOpen", True)
    try:
        for i in range(120):
            rig.notify("bench %d %s" % (i, WORDS[:70] if i % 5 == 2 else ""), (WORDS * 3)[:(0, 30, 90, 160, 400)[i * 7 % 5]], timeout=500)
        rig.wait_probe("Notifs.list.length", 120, 30)
        rig.wait_for(lambda: rig.probe(EVENTS + " !== null"), 10, what="the log's list")
        rig.probe("%s.positionViewAtBeginning()" % EVENTS)
        return scrolls(rig, EVENTS, 60)
    finally:
        rig.ipc("notifs", "close")
        rig.ipc("notifs", "clear")


# Markdown as orders have it: a heading, a list and a block of code; and a
# whole document, more than a card shows
MARKED = "## What it does\n\n- squeals\n- %s\n\n```sh\npump --loop 2 \\\n  --slow\n```\n" % WORDS[:90]
PAPER = "\n".join("## Part %d\n\n%s\n\n- one\n- two\n" % (i, WORDS) for i in range(60))


def _says(i):
    if i % 7 == 3:
        return PAPER if i % 2 else MARKED
    return (WORDS * 4)[:(0, 40, 200, 520)[i * 5 % 4 if i % 3 else 0]]


def _orders():
    return [{"id": "h%03d" % i, "title": "panels: order %d %s" % (i, WORDS[:120] if i % 4 == 1 else ""),
             "description": _says(i), "priority": ["low", "normal", "high", "urgent"][i % 4],
             "open": i % 5 != 0, "created": 1797900000000 + i * 1000, "closed": 1797990000000 + i * 1000 if i % 5 == 0 else 0,
             "changed": 1797900000000 + i * 1000, "estimate": "2 h" if i % 6 == 0 else "", "shots": ["gone.png"] if i % 9 == 4 else [],
             "files": ["a%d/gone.pdf" % k for k in range(i % 3)] if i % 9 == 5 else []} for i in range(160)]


def _shift(rig, size):
    """The shift log's cards with those orders, in a window of this size."""
    _fresh(rig)
    rig.write_state("shiftlog.json", {"log": {}, "orders": _orders()})
    rig.wait_probe("ShiftLog.orders.length", 160, 10)
    _sized(rig, size)
    rig.probe("ShiftLog.show('')")
    rig.wait_probe(PANE + " !== null", True, 20)
    try:
        rig.wait_for(lambda: rig.probe(PAGE + ".count") > 10, what="the cards")
        assert rig.probe(PANE + ".grouped") is (size is not None)
        return scrolls(rig, PAGE, 25)
    finally:
        rig.ipc("shiftlog", "close")
        rig.probe("Windows.forget('shiftlog')")
        rig.probe("ShiftLog.leaf = 'log'")


def check_shift_log_standing(rig):
    return _shift(rig, None)


def check_shift_log_lying(rig):
    return _shift(rig, (1700, 900))


def check_under_way(rig):
    """The assistant's right column: agents with a note of none to two
    lines, workflows and files."""
    view = "root.find(%s, 'objectName', 'workView')" % WINDOW
    rig.ipc("assistant-window", "code")
    rig.wait_for(lambda: rig.probe(WINDOW + "?.shown ?? false") or None, 15, what="the window's pane")
    try:
        sized(rig, 1700, 900)
        # (its lines as `take` makes them)
        rig.probe("""(function(w, words) {
            const out = [];
            for (let i = 0; i < 90; i++)
                out.push(i %% 15 === 0 ? {kind: 'head', text: 'PART ' + i, more: '15'}
                    : i %% 4 === 1 ? {kind: 'flow', its: {name: 'flow ' + i, share: i %% 8 === 1 ? 0.4 : -1}}
                    : i %% 4 === 3 ? {kind: 'file', its: {path: '/srv/loop/part' + i + '/pump.py', n: i %% 3, at: i}}
                    : {kind: 'agent', its: {label: 'agent ' + i, detail: 'DONE', note: words.slice(0, [0, 20, 150][i %% 3])}});
            w.rows = out;
            return true;
        })(root.find(%s, 'objectName', 'workColumn'), %r)""" % (WINDOW, WORDS))
        rig.wait_probe(view + ".count", 90, 5)
        return scrolls(rig, view, 60)
    finally:
        rig.ipc("assistant-window", "close")
        rig.wait_probe("Assistant.windowOpen", False, 10)


def check_file_jobs(rig):
    """The jobs that ended, with none to a dozen items each could not do."""
    view = "root.find(%s, 'objectName', 'jobsList')" % FILES
    rig.ipc("files", "open", rig.home)
    rig.wait_probe(FILES + " !== null && Files.windowOpen", True, 8)
    try:
        rig.probe("(function(p) { p.jobsOpen = true; return true; })(%s)" % FILES)
        # (thirty is the most it keeps)
        rig.probe("""(function(v, words) {
            v.model = Array.from({length: 30}, (_, i) => ({at: new Date(), words: 'copy of part ' + i, cancelled: i %% 7 === 6,
                failures: Array.from({length: i * 5 %% 13}, (_, k) => ({path: '/srv/loop/part' + i + '/pump' + k, error: words.slice(0, k %% 3 ? 20 : 170)}))}));
            return true;
        })(%s, %r)""" % (view, WORDS * 2))
        rig.wait_probe(view + ".count", 30, 5)
        return scrolls(rig, view, 25, 2500)
    finally:
        rig.ipc("files", "close")
