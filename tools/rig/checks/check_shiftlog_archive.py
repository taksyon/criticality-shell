# tools/rig/checks/check_shiftlog_archive.py
"""The shift log's archive (services/ShiftArchive.qml, ArchiveSheet): a
scrapped order's words go into a file of their own and out of the log,
the file is read only while the page is up, the page lists them by day,
is searched, and goes on Escape; an archive that can't be read refuses
the scrap; a file taken in brings its orders once."""

import json
import os

import check_shiftlog as log

RIG = {"group": "shiftlog-archive", "timeout": 180}

PANE = log.PANE
FILE = "shiftlog-archive.json"
DAY = 86400000
# noon, 20 December 2026 in any zone near enough
NOON = 1797768000000

ORDERS = [
    {"id": "arc-fan", "title": "Replace the fan", "open": False, "created": NOON - 3 * DAY, "closed": NOON, "priority": "high", "spent": "40 min",
     "description": "It rattles:\n\n- under load\n- at **2,000 rpm**", "summary": "New bearing, and `fancontrol` set to 40 %.\nQuiet since.",
     "shots": ["gone-1.png"], "files": ["a1/bearing.pdf", "a2/run.log"]},
    {"id": "arc-door", "title": "Oil the <b>door</b> hinge", "open": False, "created": NOON - 2 * DAY, "closed": NOON + 60000},
    {"id": "arc-old", "title": "Clean the filter", "open": False, "created": NOON - 9 * DAY, "closed": NOON - 5 * DAY, "summary": "Vacuumed."},
    {"id": "arc-slip", "title": "Hung by mistake"},
    {"id": "arc-keep", "title": "Still to do"},
]


def _clear(rig):
    """No archive, and none held."""
    rig.probe("ShiftArchive.up = false")
    rig.wait_probe("ShiftArchive.read", False)
    path = rig.state_path(FILE)
    if os.path.exists(path):
        os.remove(path)


def _kept(rig):
    return {o["id"]: o for o in (rig.read_state(FILE) or {}).get("orders", [])}


def _scrap(rig, ids):
    for i in ids:
        assert rig.probe("ShiftLog.removeOrder(%s)" % json.dumps(i)) is True, i
    rig.wait_for(lambda: set(ids) <= set(_kept(rig)), what="the archive's file")


def check_scrapped_words_leave_the_log_for_the_archive(rig):
    # (the first scrap of the shell's life, no archive there yet: nothing
    # of it is looked at before)
    log._fresh(rig, ORDERS)
    mark = rig.mark()
    assert rig.ipc("shiftlog", "scrap", "arc-slip") == "scrapped: Hung by mistake"
    _scrap(rig, ["arc-fan", "arc-old"])
    kept = _kept(rig)
    assert set(kept) == {"arc-slip", "arc-fan", "arc-old"}, kept
    fan = kept["arc-fan"]
    assert fan["summary"] == ORDERS[0]["summary"] and fan["description"] == ORDERS[0]["description"] and fan["gone"] > fan["closed"], fan
    # the log has none of the words, only that they went
    rig.wait_for(lambda: len(rig.read_state("shiftlog.json")["orders"]) == 2, what="the log's file")
    text = json.dumps(rig.read_state("shiftlog.json"))
    assert "bearing" not in text and "Vacuumed" not in text, text
    # and nothing of the archive is held once it is written
    rig.wait_probe("[ShiftArchive.read, ShiftArchive.kept.length]", [False, 0])
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_archive_page_reads_and_searches(rig):
    """The ARCHIVE key brings the page up over the log: the orders under
    their days, newest first, their words laid out; the search keeps what
    holds every word; Escape empties it, then puts the page away."""
    log._fresh(rig, ORDERS)
    _clear(rig)
    _scrap(rig, ["arc-fan", "arc-door", "arc-old"])
    mark = rig.mark()
    listed = "ShiftArchive.up && root.find(%s, 'objectName', 'archivePage').model.map(r => r.order ? r.order.id : r.count)" % PANE
    field = "root.find(%s, 'objectName', 'archiveFind')" % PANE
    try:
        win = log._open(rig, "open")
        rig.click(*log._at(rig, win, "shiftArchive"))
        rig.wait_probe(listed, [2, "arc-door", "arc-fan", 1, "arc-old"])
        rig.settle(0.5)
        rig.shot("archive")
        # (it comes back with the window after a restart)
        assert rig.probe(PANE + ".leaves().archive") is True
        # a title is only words, whatever is in it
        assert rig.probe("root.find(%s, 'text', 'Oil the <b>door</b> hinge') !== null" % PANE), "the title is not on the page as written"
        assert "1 PICTURE, NOT HERE" in rig.probe("root.find(root.find(%s, 'objectName', 'archivePage').itemAtIndex(2), 'objectName', 'archiveFacts').text" % PANE).replace("\u00a0", " ")
        assert "2 FILES, NOT KEPT" in rig.probe("root.find(root.find(%s, 'objectName', 'archivePage').itemAtIndex(2), 'objectName', 'archiveFacts').text" % PANE).replace("\u00a0", " ")
        # the search takes the keys at once
        rig.type("bearing quiet")
        rig.wait_probe(listed, [1, "arc-fan"])
        rig.key("Escape")
        rig.wait_probe(field + ".text", "")
        rig.wait_probe(listed, [2, "arc-door", "arc-fan", 1, "arc-old"])
        rig.key("Escape")
        rig.wait_probe("ShiftArchive.up", False)
        assert rig.probe("ShiftLog.windowOpen") is True
        rig.wait_probe("[ShiftArchive.read, ShiftArchive.kept.length]", [False, 0])
        # an order that is in the log again is not listed, and a page of
        # the log asked for takes the archive off it
        rig.probe("ShiftLog.addOrder('x', 'normal')")
        rig.probe("ShiftLog.orders = ShiftLog.orders.map(o => o.title === 'x' ? Object.assign({}, o, {id: 'arc-old'}) : o)")
        rig.ipc("shiftlog", "archive")
        rig.wait_probe(listed, [2, "arc-door", "arc-fan"])
        rig.ipc("shiftlog", "today")
        rig.wait_probe("[ShiftArchive.up, ShiftLog.leaf]", [False, "log"])
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        log._shut(rig)
    assert rig.probe("ShiftArchive.up") is False


def check_archive_that_cannot_be_read_keeps_the_order(rig):
    """A garbled archive is left as it is, and the scrap refused: the
    order would be lost."""
    log._fresh(rig, ORDERS)
    _clear(rig)
    path = rig.state_path(FILE)
    with open(path, "w") as f:
        f.write('{"orders": [{"id": "half')
    try:
        said = rig.ipc("shiftlog", "scrap", "arc-slip")
        assert said == "%s can't be read: fix it first" % FILE, said
        assert "arc-slip" in [o["id"] for o in log._orders(rig)]
        assert rig.probe("ShiftLog.removeOrder('arc-fan')") is False
        with open(path) as f:
            assert f.read() == '{"orders": [{"id": "half'
    finally:
        with open(path, "w") as f:
            f.write('{"orders": []}\n')
    # mended, it takes them again
    rig.wait_for(lambda: rig.ipc("shiftlog", "scrap", "arc-slip") == "scrapped: Hung by mistake", what="the mended archive to be taken")
    rig.wait_for(lambda: set(_kept(rig)) == {"arc-slip"}, what="the archive's file")


def check_archive_takes_a_file_in_once(rig):
    """takeIn: an older copy of the log's file, read and not changed: its
    orders in, but for the one still hanging; again, no doubles; and a
    newer version kept here is not put back to the older."""
    log._fresh(rig, ORDERS)
    _clear(rig)
    rig.ipc("shiftlog", "retitle", "arc-slip", "Hung by mistake, twice")
    _scrap(rig, ["arc-slip"])
    old = os.path.join(rig.home, "an old log.json")
    text = json.dumps({"log": {}, "orders": ORDERS[3:] + [dict(ORDERS[0], id="arc-gone"), dict(ORDERS[2], id="arc-gone-2")]})
    with open(old, "w") as f:
        f.write(text)
    said = rig.ipc("shiftlog", "takeIn", old)
    assert said == "3 work orders into the archive, 1 left out (still in the log)", said
    want = {"arc-slip", "arc-gone", "arc-gone-2"}
    rig.wait_for(lambda: set(_kept(rig)) == want, what="the archive's file")
    rig.ipc("shiftlog", "takeIn", old)
    rig.settle(0.5)
    raw = [o["id"] for o in rig.read_state(FILE)["orders"]]
    assert sorted(raw) == sorted(want), raw
    assert _kept(rig)["arc-slip"]["title"] == "Hung by mistake, twice"
    with open(old) as f:
        assert f.read() == text
    # a plain list of orders is taken as well
    cut = os.path.join(rig.home, "cut.json")
    with open(cut, "w") as f:
        json.dump([dict(ORDERS[1], id="arc-cut")], f)
    assert rig.ipc("shiftlog", "takeIn", cut) == "1 work order into the archive"
    rig.wait_for(lambda: set(_kept(rig)) == want | {"arc-cut"}, what="the archive's file")
    # what is no such file is said
    assert "no such file" in rig.ipc("shiftlog", "takeIn", rig.home + "/none.json")
    assert "not a file" in rig.ipc("shiftlog", "takeIn", "/dev/zero")
    assert "no work orders" in rig.ipc("shiftlog", "takeIn", _other(rig))


def _other(rig):
    path = os.path.join(rig.home, "other.json")
    with open(path, "w") as f:
        f.write("{}")
    return path
