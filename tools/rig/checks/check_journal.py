# tools/rig/checks/check_journal.py
"""The sequence of events, the journal window: journalctl's follow runs
only while the window is open and seen and goes on from its last line when
seen again, its lines are held in a bounded buffer, filtered by unit,
priority and text, held still on HOLD, and shown as plain text only. The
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
