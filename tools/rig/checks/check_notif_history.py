# tools/rig/checks/check_notif_history.py
"""The event log at length: 500 notifications on record, what adding one,
opening the log, marking them read and clearing them cost the shell's main
thread."""

import statistics
import time

from check_cpu import Work

RIG = {"group": "notif_history", "timeout": 300, "config": {"notifications": {"history": 600}}}

N = 500


class Meter:
    """The main thread's instructions (millions), or its time (ms) where
    the counter cannot be had."""

    def __init__(self, rig):
        self.pid = rig.shell_pid()
        self.work = Work(self.pid)
        self.unit = "M" if self.work.read() is not None else "ms"

    def read(self):
        n = self.work.read()
        if n is not None:
            return n / 1e6
        with open("/proc/%d/task/%d/schedstat" % (self.pid, self.pid)) as f:
            return int(f.read().split()[0]) / 1e6


def _cost(meter, action, settle=0.8, runs=5, before=None):
    """What an action costs the main thread, over an idle window as long."""
    out = []
    for _ in range(runs):
        if before:
            before()
        time.sleep(0.3)
        a = meter.read()
        time.sleep(settle)
        idle = meter.read() - a
        a = meter.read()
        t = time.monotonic()
        action()
        time.sleep(max(0, settle - (time.monotonic() - t)))
        out.append(meter.read() - a - idle)
    return "%.1f%s" % (statistics.median(out), meter.unit)


def _measure(rig, meter, label):
    lines = []
    rig.ipc("notifs", "close")
    rig.wait_probe("Notifs.logOpen", False)
    lines.append("add (log shut) " + _cost(meter, lambda: rig.notify("bench", "", timeout=500)))
    rig.ipc("notifs", "open")
    rig.wait_probe("Notifs.logOpen", True)
    lines.append("add (log open) " + _cost(meter, lambda: rig.notify("bench", "", timeout=500)))

    def shut_unread():
        rig.ipc("notifs", "close")
        rig.wait_probe("Notifs.logOpen", False)
        rig.probe("Notifs.list.forEach(e => e.read = false)")
    lines.append("open, all unread " + _cost(meter, lambda: rig.ipc("notifs", "open"), settle=1.2, before=shut_unread))
    ms = []
    for _ in range(3):
        rig.probe("Notifs.list.forEach(e => e.read = false)")
        ms.append(rig.probe("(() => { const t = Date.now(); Notifs.markRead(); return Date.now() - t; })()"))
    lines.append("markRead %d ms" % statistics.median(ms))
    return "%s n=%d: %s" % (label, rig.probe("Notifs.list.length"), ", ".join(lines))


def check_history_cost(rig):
    """What the log costs with a few events and with 500 on record."""
    meter = Meter(rig)
    rig.ipc("notifs", "clear")
    rig.ipc("notifs", "open")
    rig.wait_probe("Notifs.logOpen", True)
    small = _measure(rig, meter, "few")
    rig.ipc("notifs", "clear")
    rig.ipc("notifs", "open")
    a = meter.read()
    for i in range(N):
        rig.notify("bench %d" % i, "body %d" % i, timeout=500)
    rig.wait_probe("Notifs.list.length", N, 30)
    fill = "fill %d: %.0f%s" % (N, meter.read() - a, meter.unit)
    big = _measure(rig, meter, "many")
    clear = _cost(meter, lambda: rig.ipc("notifs", "clear"), runs=1)
    return "; ".join([small, fill, big, "clear " + clear])
