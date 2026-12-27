# tools/rig/checks/check_journal.py
"""The sequence of events, the journal window: journalctl's follow runs
only while the window is open and seen and goes on from its last line when
seen again, its lines are held in a bounded buffer, filtered by unit,
priority and text, held still on HOLD, and shown as plain text only; the
unit list and hostile lines stay bounded. The box on the shift log's page
shares that follow, with lines, a filter and a place of its own. The
rig's journalctl (tools/rig/fake_journalctl.py) is fed by the check."""

import json
import os
import time

RIG = {"group": "journal", "timeout": 150}

TITLE = "Sequence of events"
PANE = "Journal.pane"
USEC = 1_800_000_000_000_000


def _entry(n, unit="demo.service", priority=6, message=None, user=False):
    e = {
        "__CURSOR": "s=rig;i=%x" % n,
        "__REALTIME_TIMESTAMP": str(USEC + n * 1_000_000),
        "PRIORITY": str(priority),
        "MESSAGE": message if message is not None else "line %d" % n,
        "_PID": "4%03d" % (n % 1000),
        "_HOSTNAME": "rig",
    }
    e["_SYSTEMD_USER_UNIT" if user else "_SYSTEMD_UNIT"] = unit
    if user:
        e["_SYSTEMD_UNIT"] = "user@1000.service"
    return e


def _feed(rig, entries):
    with open(os.path.join(rig.dir, "journal.jsonl"), "a") as f:
        for e in entries:
            f.write((e if isinstance(e, str) else json.dumps(e)) + "\n")


def _follows(rig):
    try:
        with open(os.path.join(rig.dir, "journalctl.log")) as f:
            return [json.loads(line) for line in f if line.strip()]
    except OSError:
        return []


def _alive(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    # (a child let go but not yet reaped is a zombie: gone all the same)
    try:
        with open("/proc/%d/stat" % pid) as f:
            return f.read().rsplit(")", 1)[1].split()[0] != "Z"
    except OSError:
        return False


def _messages(rig):
    return rig.probe("(() => { const m = Journal.lines; const out = []; for (let i = 0; i < m.count; i++) out.push(m.lineAt(i).replace(/^.*?: /, '')); return out; })()")


def check_follow_runs_only_while_seen(rig):
    """Shut, no journalctl runs. Opened, one follow starts with a backlog
    and its lines show, newest last; lines written later come in. Hidden,
    the follow is stopped; shown again it goes on after the last line read,
    so the lines written meanwhile come once each. Shut, it stops and the
    lines are let go."""
    mark = rig.mark()
    assert rig.probe("Journal.open") is False
    assert _follows(rig) == [], "a follow ran with the window shut"
    _feed(rig, [_entry(n) for n in range(5)])
    rig.ipc("journal", "open")
    try:
        rig.wait_probe(PANE + " !== null", True)
        rig.wait_probe("Journal.following", True)
        rig.wait_for(lambda: len(_follows(rig)) == 1, 10, what="one follow")
        first = _follows(rig)[0]
        assert "--follow" in first["args"] and "--output=json" in first["args"], first
        assert any(a.startswith("--lines=") for a in first["args"]), first
        rig.wait_probe("Journal.lines.count", 5)
        _feed(rig, [_entry(n) for n in range(5, 8)])
        rig.wait_probe("Journal.lines.count", 8)
        assert _messages(rig)[-1] == "line 7", _messages(rig)
        rig.wait_for(lambda: rig.spot("text", "line 7", top=PANE), 10, what="the newest line drawn")
        assert rig.probe("Journal.lines.unit") == ""
        # hidden: the follow stops
        rig.probe("Journal.window.visible = false")
        rig.wait_probe("Journal.following", False)
        rig.wait_for(lambda: not _alive(first["pid"]), 10, what="journalctl gone")
        _feed(rig, [_entry(n) for n in range(8, 11)])
        time.sleep(0.5)
        assert rig.probe("Journal.lines.count") == 8, "lines came in while hidden"
        # seen again: on from the cursor of the last line read
        rig.probe("Journal.window.visible = true")
        rig.wait_probe("Journal.following", True)
        rig.wait_for(lambda: len(_follows(rig)) == 2, 10, what="a second follow")
        again = _follows(rig)[1]
        assert "--after-cursor=s=rig;i=7" in again["args"], again
        assert not any(a.startswith("--lines=") for a in again["args"]), again
        rig.wait_probe("Journal.lines.count", 11)
        assert _messages(rig) == ["line %d" % n for n in range(11)], _messages(rig)
        # Escape is the window's own: it stays open
        rig.key("Escape")
        rig.settle(0.3)
        assert rig.probe("Journal.open") is True
    finally:
        rig.ipc("journal", "close")
    rig.wait_probe("Journal.open", False)
    rig.wait_probe("Journal.following", False)
    rig.wait_for(lambda: not any(_alive(f["pid"]) for f in _follows(rig)), 10, what="every journalctl gone")
    assert rig.probe("Journal.lines.total") == 0
    assert not rig.log_errors(since=mark)


def check_filters_hold_and_the_cap(rig):
    """Priority, unit and text narrow the rows (a user unit is named as
    such, not by its user@ service); HOLD keeps the rows still while lines
    wait, FOLLOW lets them in; the buffer keeps its capacity and drops the
    oldest."""
    open(os.path.join(rig.dir, "journal.jsonl"), "w").close()
    mark = rig.mark()
    rig.ipc("journal", "open")
    try:
        rig.wait_probe("Journal.following", True)
        _feed(rig, [
            _entry(100, "sshd.service", 3, "error: auth failed"),
            _entry(101, "sshd.service", 6, "accepted key"),
            _entry(102, "pipewire.service", 4, "underrun", user=True),
            _entry(103, "kernel", 7, "debug noise"),
            "not json at all",
        ])
        rig.wait_probe("Journal.lines.total", 4)
        assert rig.probe("Journal.lines.unreadable") == 1
        assert rig.probe("Journal.lines.units") == ["kernel", "pipewire.service", "sshd.service"], rig.probe("Journal.lines.units")
        rig.probe("Journal.lines.priority = 4")
        assert _messages(rig) == ["error: auth failed", "underrun"], _messages(rig)
        rig.probe("Journal.lines.priority = 7")
        rig.probe("Journal.lines.unit = 'sshd.service'")
        assert _messages(rig) == ["error: auth failed", "accepted key"], _messages(rig)
        rig.probe("Journal.lines.unit = ''")
        rig.probe("Journal.lines.text = 'PIPEWIRE'")
        assert _messages(rig) == ["underrun"], _messages(rig)
        rig.probe("Journal.lines.text = ''")
        # a click on a cell of the priority gauge sets the priority shown
        at = rig.spot("text", "WARN", top=PANE)
        assert at, "no priority gauge"
        rect = [w["rect"] for w in rig.windows() if w["title"] == TITLE][0]
        rig.click(rect[0] + rect[2] // 2, rect[1] + 30)
        rig.settle(0.3)
        rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))
        rig.wait_probe("Journal.lines.priority", 4)
        rig.probe("Journal.lines.priority = 7")
        # on hold: the rows stay, the lines wait
        rig.probe(PANE + ".hold(true)")
        _feed(rig, [_entry(n) for n in range(104, 107)])
        rig.wait_probe("Journal.lines.held", 3)
        assert rig.probe("Journal.lines.count") == 4
        rig.wait_for(lambda: rig.spot("text", "FOLLOW", top=PANE), 10, what="the FOLLOW key")
        rig.probe(PANE + ".hold(false)")
        rig.wait_probe("Journal.lines.count", 7)
        assert rig.probe("Journal.lines.held") == 0
        # the cap: a burst over it keeps the newest
        cap = rig.probe("Journal.lines.capacity")
        assert 2000 <= cap <= 10000, cap
        rig.probe("(() => { for (let i = 0; i < %d; i++) Journal.lines.feed(JSON.stringify({ MESSAGE: 'burst ' + i, PRIORITY: '6', _SYSTEMD_UNIT: 'burst.service' })); return 0; })()" % (cap + 500))
        assert rig.probe("Journal.lines.total") == cap
        assert rig.probe("Journal.lines.count") == cap
        assert rig.probe("Journal.lines.lineAt(Journal.lines.count - 1).endsWith('burst %d')" % (cap + 499)) is True
        assert rig.probe("Journal.lines.lineAt(0).endsWith('burst 500')") is True
        assert rig.probe("Journal.lines.dropped") == 507
    finally:
        rig.ipc("journal", "close")
    rig.wait_probe("Journal.open", False)
    assert not rig.log_errors(since=mark)


def check_journal_text_is_plain(rig):
    """A message with terminal escapes, control characters, marks that
    reorder text, markup and a link is shown as plain text: the escapes and
    controls taken out, the markup left as the characters it is, never
    taken as rich text; a message that is not UTF-8 (journalctl's array of
    bytes) is read as text."""
    open(os.path.join(rig.dir, "journal.jsonl"), "w").close()
    mark = rig.mark()
    rig.ipc("journal", "open")
    try:
        rig.wait_probe("Journal.following", True)
        _feed(rig, [
            _entry(200, message="\x1b[31mred\x1b[0m \x1b]8;;http://x\x07link\x1b]8;;\x07 bell\x07 ‮evil"),
            _entry(201, message="<b>bold</b> <a href=\"http://example.com\">here</a> <img src=\"http://x/y.png\">"),
            dict(_entry(202), MESSAGE=list(b"caf\xc3\xa9 ok")),
        ])
        rig.wait_probe("Journal.lines.count", 3)
        got = _messages(rig)
        assert got[0] == "red link bell evil", repr(got[0])
        assert got[1] == "<b>bold</b> <a href=\"http://example.com\">here</a> <img src=\"http://x/y.png\">", repr(got[1])
        assert got[2] == "café ok", repr(got[2])
        rig.wait_for(lambda: rig.spot("text", got[1], top=PANE), 10, what="the markup drawn as it is")
        # Text.PlainText is 0
        assert rig.probe("root.find(%s, 'text', %s).textFormat" % (PANE, json.dumps(got[1]))) == 0
    finally:
        rig.ipc("journal", "close")
    rig.wait_probe("Journal.open", False)
    assert not rig.log_errors(since=mark)


def _burst(rig, start, n, unit_js):
    """n lines fed in one go, the unit of line i what unit_js says; the
    seconds it took, with what the shell did after (a combo made again)."""
    t = time.monotonic()
    rig.probe("(() => { for (let i = %d; i < %d; i++) Journal.lines.feed(JSON.stringify({ MESSAGE: 'u ' + i, PRIORITY: '6', SYSLOG_IDENTIFIER: %s })); return 0; })()"
              % (start, start + n, unit_js))
    rig.probe("1+1")
    return time.monotonic() - t


def check_unit_list_is_bounded(rig):
    """A program writing a new identifier on every line (logger -t) cannot
    grow the unit list without end: 6,000 lines of distinct units in
    batches of 2,000 hold it to the cap, each batch stays quick, a unit
    whose lines have all gone leaves the list, the unit with the most lines
    stays in it, the unit shown is always listed, and a unit with lines
    waiting on hold is listed."""
    open(os.path.join(rig.dir, "journal.jsonl"), "w").close()
    mark = rig.mark()
    rig.ipc("journal", "open")
    try:
        rig.wait_probe("Journal.following", True)
        rig.wait_probe(PANE + " !== null", True)
        cap = rig.probe("Journal.lines.capacity")
        times = []
        for b in range(3):
            # every hundredth line is one busy unit, the rest each their own
            times.append(_burst(rig, b * 2000, 2000, "i % 100 === 0 ? 'busy' : 'tag-' + i"))
        units = rig.probe("Journal.lines.units")
        assert len(units) == 500, len(units)
        assert units == sorted(units), units[:5]
        assert "busy" in units, "the unit with the most lines is not listed"
        assert "tag-1" not in units, "a unit with no line held is listed"
        assert rig.probe("Journal.lines.total") == cap
        slowest = max(times)
        assert slowest < 1.0, "a batch of 2,000 lines took %s s" % ["%.2f" % x for x in times]
        # the unit shown stays listed when its lines are not among the most
        rig.probe("Journal.lines.unit = 'tag-5999'")
        _burst(rig, 6000, 2000, "'tag-' + i")
        assert "tag-5999" in rig.probe("Journal.lines.units")
        rig.probe("Journal.lines.unit = ''")
        # held lines count: their unit is listed while they wait
        rig.probe(PANE + ".hold(true)")
        rig.probe("(() => { for (let i = 0; i < 3; i++) Journal.lines.feed(JSON.stringify({ MESSAGE: 'w', SYSLOG_IDENTIFIER: 'waiting' })); return 0; })()")
        assert rig.probe("Journal.lines.held") == 3
        assert "waiting" in rig.probe("Journal.lines.units")
        rig.probe(PANE + ".hold(false)")
        assert "waiting" in rig.probe("Journal.lines.units")
        # a few units: every one listed, the old ones gone once trimmed out
        _burst(rig, 0, cap, "'only-' + (i % 3)")
        assert rig.probe("Journal.lines.units") == ["only-0", "only-1", "only-2"], rig.probe("Journal.lines.units")
        # cleared while a unit is shown: that unit, still the filter, stays listed
        rig.probe("Journal.lines.unit = 'only-1'")
        rig.probe("Journal.lines.clear()")
        assert rig.probe("Journal.lines.units") == ["only-1"], rig.probe("Journal.lines.units")
        rig.probe("Journal.lines.unit = ''")
        rig.wait_probe("Journal.lines.units.length", 0)
    finally:
        rig.ipc("journal", "close")
    rig.wait_probe("Journal.open", False)
    assert rig.probe("Journal.lines.units") == []
    assert not rig.log_errors(since=mark)
    return "batches of 2,000 distinct units took %s s" % ", ".join("%.2f" % x for x in times)


def check_hostile_lines_stay_bounded(rig):
    """A message of 10 MB in one line, 100,000 lines in one feed, a message
    that is not UTF-8, NUL bytes, every reordering mark and terminal
    escapes: each taken in quickly, held cut to length, and plain text."""
    open(os.path.join(rig.dir, "journal.jsonl"), "w").close()
    mark = rig.mark()
    rig.ipc("journal", "open")
    try:
        rig.wait_probe("Journal.following", True)
        t = time.monotonic()
        rig.probe("Journal.lines.feed(JSON.stringify({ MESSAGE: '\\x1b[1m' + 'x'.repeat(10000000), SYSLOG_IDENTIFIER: 'huge' })) || 0")
        huge = time.monotonic() - t
        n = rig.probe("Journal.lines.count")
        got = rig.probe("Journal.lines.lineAt(%d)" % (n - 1)).split(": ", 1)[1]
        assert got == "x" * 4000 + "\u2026", (len(got), got[:20])
        assert huge < 2.0, "a 10 MB line took %.2f s" % huge
        # one character cut between its halves is never left half
        rig.probe("Journal.lines.feed(JSON.stringify({ MESSAGE: 'a'.repeat(3999) + '\\u{1F600}' + 'b', SYSLOG_IDENTIFIER: 'pair' })) || 0")
        got = rig.probe("Journal.lines.lineAt(Journal.lines.count - 1)").split(": ", 1)[1]
        assert got == "a" * 3999 + "\U0001F600\u2026", repr(got[-4:])
        _feed(rig, [
            dict(_entry(300), MESSAGE=list(b"bad \xff\xfe bytes")),
            _entry(301, message="nul\u0000here"),
            _entry(302, message="\u202a\u202b\u202c\u202d\u202e\u2066\u2067\u2068\u2069\u200e\u200f\u061c\u200b\u200c\u200d\u2028\u2029\u2060\ufeffmarks"),
            _entry(303, message="\x1b[2J\x1b[H\x1bPq#0\x1b\\\x9b31mcsi\x1b]0;title\x1b\\ end"),
            _entry(304, unit="\u202eevil\x1b[31m.service"),
        ])
        rig.wait_probe("Journal.lines.total", n + 6)
        got = _messages(rig)[-5:]
        assert got[0] == "bad \ufffd\ufffd bytes", repr(got[0])
        assert got[1] == "nulhere", repr(got[1])
        assert got[2] == "marks", repr(got[2])
        assert "\x1b" not in got[3] and "\x9b" not in got[3] and got[3].endswith(" end"), repr(got[3])
        assert " evil.service[" in rig.probe("Journal.lines.lineAt(Journal.lines.count - 1)")
        # 100,000 lines in one go: the cap holds, in bounded time
        t = time.monotonic()
        rig.probe("(() => { for (let i = 0; i < 100000; i++) Journal.lines.feed(JSON.stringify({ MESSAGE: 'flood ' + i, SYSLOG_IDENTIFIER: 'flood' })); return 0; })()")
        rig.probe("1+1")
        flood = time.monotonic() - t
        cap = rig.probe("Journal.lines.capacity")
        assert rig.probe("Journal.lines.total") == cap
        assert rig.probe("Journal.lines.lineAt(Journal.lines.count - 1).endsWith('flood 99999')") is True
        assert flood < 15.0, "100,000 lines took %.1f s" % flood
    finally:
        rig.ipc("journal", "close")
    rig.wait_probe("Journal.open", False)
    assert not rig.log_errors(since=mark)
    return "10 MB line %.2f s, 100,000 lines %.1f s" % (huge, flood)


LOG = "ShiftLog.pane"
FEED = "root.find(%s, 'objectName', 'feedLines')" % LOG
TAIL = "(() => { const m = Journal.tail; const out = []; for (let i = 0; i < m.count; i++) out.push(m.lineAt(i).replace(/^.*?: /, '')); return out; })()"


def check_shift_log_box_shares_the_follow(rig):
    """The journal's box on the shift log's LOG tab: journalctl runs only
    while the box is on show (not on another tab, on another day's page,
    in a hidden window, with the screens off, or shut) and is the one the
    journal window follows too. Each has the lines read before it opened,
    once each; the window's filter and hold leave the box as it is, and
    either goes on when the other is shut. The box keeps at the newest
    line, and where it is once scrolled up; its text is plain; its key
    opens the journal window."""
    feed = os.path.join(rig.dir, "journal.jsonl")
    open(feed, "w").close()
    mark = rig.mark()
    ran = len(_follows(rig))
    running = lambda: [f["pid"] for f in _follows(rig) if _alive(f["pid"])]  # noqa: E731

    def rests(what):
        rig.wait_probe("Journal.following", False)
        rig.wait_for(lambda: not running(), 10, what="journalctl gone, " + what)

    def runs(what):
        rig.wait_probe("Journal.following", True)
        rig.wait_for(lambda: len(running()) == 1, 10, what="one journalctl, " + what)

    said = ["<b>line</b> 299" if n == 299 else "line %d" % n for n in range(300)]
    _feed(rig, [_entry(n, message=said[n]) for n in range(300)])
    try:
        rig.ipc("shiftlog", "open")
        rig.wait_probe(LOG + " !== null && ShiftLog.leaf", "orders")
        rig.settle(0.5)
        assert len(_follows(rig)) == ran and rig.probe("Journal.wanted") is False, "a follow for a box not on show"
        rig.ipc("shiftlog", "today")
        runs("the box on show")
        rig.wait_probe("Journal.tail.count", 300)
        at_end = "(l => l.atYEnd && l.count > 0)(%s)" % FEED
        rig.wait_probe(at_end, True)
        rig.wait_for(lambda: rig.spot("text", said[299], top=LOG), 10, what="the markup drawn as it is")
        assert rig.probe("root.find(%s, 'text', %s).textFormat" % (LOG, json.dumps(said[299]))) == 0
        # the window beside it: the same follow, all the lines, and a
        # filter and a hold that are its own
        rig.ipc("journal", "open")
        rig.wait_probe(PANE + " !== null", True)
        rig.wait_probe("Journal.lines.count", 300)
        rig.probe("(Journal.lines.priority = 3, 1)")
        rig.probe(PANE + ".hold(true)")
        _feed(rig, [_entry(n) for n in range(300, 303)])
        rig.wait_probe("Journal.tail.count", 303)
        assert rig.probe("[Journal.lines.count, Journal.lines.held]") == [0, 3]
        assert len(_follows(rig)) == ran + 1, "the two views have a follow each"
        rig.probe("(Journal.lines.priority = 7, 1)")
        rig.probe(PANE + ".hold(false)")
        rig.wait_probe("Journal.lines.count", 303)
        # scrolled up, the box stays there while lines come in
        rig.probe("(l => { l.contentY = l.originY + 40; return 1; })(%s)" % FEED)
        rig.wait_probe(FEED + ".pinned", False)
        _feed(rig, [_entry(n) for n in range(303, 306)])
        rig.wait_probe("Journal.tail.count", 306)
        rig.settle(0.3)
        assert rig.probe("(l => l.contentY - l.originY)(%s)" % FEED) == 40
        rig.probe(FEED + ".pin()")
        # another tab: the window's follow goes on, the box's lines go
        rig.probe("ShiftLog.leaf = 'notes'")
        rig.wait_probe("Journal.tail.total", 0)
        assert rig.probe("Journal.following") is True
        _feed(rig, [_entry(306)])
        rig.wait_probe("Journal.lines.count", 307)
        # back: what the window holds
        rig.probe("ShiftLog.leaf = 'log'")
        rig.wait_probe("Journal.tail.count", 307)
        assert len(_follows(rig)) == ran + 1, "a follow started again with one running"
        # the window shut: the box goes on
        rig.ipc("journal", "close")
        rig.wait_probe("Journal.open", False)
        _feed(rig, [_entry(307)])
        rig.wait_probe("Journal.tail.count", 308)
        got = rig.probe(TAIL)
        assert got == said + ["line %d" % n for n in range(300, 308)], got[-12:]
        assert rig.probe("Journal.lines.total") == 0 and len(_follows(rig)) == ran + 1
        # out of sight, each way; seen again it goes on after its last line
        for n, (what, off, on) in enumerate((
                ("the screens off", "Idle.screensOff = true", "Idle.screensOff = false"),
                ("the window hidden", LOG + ".host.visible = false", LOG + ".host.visible = true"))):
            rig.probe("(%s, 1)" % off)
            rests(what)
            _feed(rig, [_entry(308 + n)])
            rig.probe("(%s, 1)" % on)
            runs(what + " no more")
            rig.wait_probe("Journal.tail.count", 309 + n)
            assert rig.probe(TAIL)[-1] == "line %d" % (308 + n)
        # another day's page, and another tab with no journal window
        rig.probe("ShiftLog.page = ShiftLog.shift(ShiftLog.page, -1)")
        rests("on another day")
        rig.probe("ShiftLog.page = ShiftLog.todayKey()")
        runs("back on today")
        rig.wait_probe("Journal.tail.count", 310)
        # away and back at once: the follow that is ending is followed by
        # another
        rig.probe("(ShiftLog.leaf = 'orders', ShiftLog.leaf = 'log', 1)")
        rig.wait_probe("Journal.tail.count", 310)
        runs("away and back")
        rig.probe("ShiftLog.leaf = 'orders'")
        rests("on WORK ORDERS")
        rig.probe("ShiftLog.leaf = 'log'")
        runs("on the LOG")
        # its key: the whole journal
        rect = [w["rect"] for w in rig.windows() if w["title"] == "Shift Log"][0]
        rig.click(rect[0] + rect[2] // 2, rect[1] + 30)
        rig.settle(0.3)
        at = rig.wait_for(lambda: rig.spot("objectName", "feedWhole", top=LOG), 10, what="the box's key")
        rect = [w["rect"] for w in rig.windows() if w["title"] == "Shift Log"][0]
        rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))
        rig.wait_probe("Journal.open", True)
        rig.wait_probe("Journal.lines.count", 310)
        rig.ipc("journal", "close")
        rig.ipc("shiftlog", "close")
        rests("both shut")
        assert rig.probe("[Journal.tail.total, Journal.tailOpen]") == [0, False]
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(Idle.screensOff = false, 1)")
        rig.ipc("journal", "close")
        rig.ipc("shiftlog", "close")
        rig.probe("(ShiftLog.leaf = 'orders', 1)")
