# tools/rig/checks/check_alarm_journal.py
"""The annunciator's journal window: a crash a test caused on purpose (its
core limit is 1, rig.py's no_core) is passed over, and every other critical
message, a crash nobody planned among them, is on it."""

import json
import os

from rig import ALARM_BOARD

RIG = {"group": "alarm-journal", "config": {"alarms": {"disabled": [k for k in ALARM_BOARD if k != "journal"], "interval": 10}}}

WINDOW = "Alarms.tiles.find(t => t.key === 'journal')"


def _crash(n):
    return "Process %d (.quickshell-wra) of user 1000 terminated abnormally without generating a coredump." % n


def check_only_planned_crashes_are_passed_over(rig):
    """Of two crashes alike but for the core limit and a message of another
    kind, the board shows all but the planned one."""
    entries = [
        ("1800000001.000001", _crash(101), "1"),
        ("1800000002.000002", _crash(102), "18446744073709551615"),
        ("1800000003.000003", "a critical message", None),
    ]
    path = os.path.join(rig.dir, "journal-short.jsonl")
    with open(path + ".new", "w") as f:
        for at, message, limit in entries:
            entry = {"line": "%s rig demo[7]: %s" % (at, message)}
            if limit:
                entry["COREDUMP_RLIMIT"] = limit
            f.write(json.dumps(entry) + "\n")
    os.replace(path + ".new", path)
    try:
        # (it looks every ten seconds, and may have looked just now; the
        # machine's own journal was on it until then)
        got = rig.wait_probe(WINDOW + ".report", lambda r: "a critical message" in r, 25)
        assert got == [_crash(102), "a critical message"], got
        assert rig.probe(WINDOW + ".active") is True
    finally:
        os.remove(path)
