# tools/rig/checks/check_processes.py
"""The processes window reads /proc through the plugin's ProcessMonitor
only while it is on screen, with no shell reader of its own, and its list
keeps the shape the pane draws from: parents, owners and the shell."""


def check_sampled_in_cpp_while_shown(rig):
    rig.ipc("processes", "open")
    try:
        rig.wait_probe("Processes.sampling", True)
        rig.wait_probe("Processes.total > 3 && Processes.shellPid > 0", True)
        shape = rig.probe("(() => { const p = Processes.byPid[Processes.shellPid];"
                          " return p ? [typeof p.ppid, typeof p.uid, p.own, typeof p.cpu, p.mem > 0] : null })()")
        # the shell is the user's but not to be signalled
        assert shape == ["number", "number", False, "number", True], shape
        assert rig.probe("Processes.list.some(p => p.own && Processes.byPid[p.ppid] !== undefined)") is True
    finally:
        rig.ipc("processes", "close")
    rig.wait_probe("Processes.sampling", False)
    rig.wait_probe("Processes.total", 0)


def check_a_long_shut_window_starts_from_a_fresh_sample(rig):
    """Shut for longer than a few samples and opened again, the window does
    not show the average of the time away as the load of this second: the
    old sample is let go, the first figures are 0, and a second sample
    follows in half a second, as on a first opening."""
    import time

    every = rig.probe("Math.max(1000, Processes.interval)") / 1000.0
    rig.ipc("processes", "open")
    rig.wait_probe("Processes.total > 3 && Processes.shellPid > 0", True)
    rig.settle(every + 0.5)
    rig.ipc("processes", "close")
    rig.wait_probe("Processes.sampling", False)
    rig.settle(3 * every + 0.5)
    # (the load of all of them together, at each read)
    rig.probe("(() => { const seen = root.made = []; Processes.reader.updated.connect(() => seen.push(Processes.list.reduce((s, p) => s + p.cpu, 0))); return true; })()")
    rig.ipc("processes", "open")
    try:
        rig.wait_probe("root.made.length >= 1", True)
        began = time.time()
        rig.wait_for(lambda: rig.probe("root.made.length") >= 2 or None, 10, what="a second sample")
        took = time.time() - began
        assert took < every - 0.4, "the second sample came %.1f s after the first: the stale one was kept" % took
        assert rig.probe("root.made[0]") == 0, rig.probe("root.made")
    finally:
        rig.probe("(root.made = [], true)")
        rig.ipc("processes", "close")
    rig.wait_probe("Processes.sampling", False)


def check_the_picked_one_is_read_four_times_a_second(rig):
    """The process picked is read by itself, four times a second, between
    the reads of the whole list, for charts that move smoothly: a process
    that keeps a core busy half the time reads as about half of one, with
    no jump from reading to reading; and nothing is read of one that is
    gone, or with the window shut."""
    import subprocess
    import sys
    import time

    busy = subprocess.Popen([sys.executable, "-c", "import time\nwhile True:\n e = time.time() + 0.02\n while time.time() < e: pass\n time.sleep(0.02)"])
    try:
        rig.ipc("processes", "open")
        rig.wait_probe("Processes.byPid[%d] !== undefined" % busy.pid, True, 10)
        rig.probe("Processes.pick(%d)" % busy.pid)
        rig.settle(1.5)
        rig.probe("(() => { const n = root.made = [0, 0]; Processes.reader.watchedRead.connect(() => n[0]++); Processes.reader.updated.connect(() => n[1]++); return true; })()")
        rig.settle(4)
        reads, lists = rig.probe("root.made")
        assert 12 <= reads <= 18, "%d readings of the picked one in four seconds" % reads
        assert lists <= 4, "the whole list was read %d times in four seconds" % lists
        got = rig.probe("Processes.cpuHistory")[-12:]
        # (a busy machine gives it less than it asks for)
        assert all(5 < v < 75 for v in got), got
        assert rig.probe("Processes.memHistory.length === Processes.cpuHistory.length && Processes.pickedMem > 0") is True
        busy.kill()
        busy.wait()
        rig.settle(0.6)
        n = rig.probe("Processes.cpuHistory.length")
        rig.settle(1)
        assert rig.probe("Processes.cpuHistory.length") == n, "a process that is gone is read on"
        rig.probe("Processes.pick(Processes.shellPid)")
        rig.wait_probe("Processes.cpuHistory.length > 2", True, 5)
        rig.ipc("processes", "close")
        rig.wait_probe("Processes.sampling", False)
        n = rig.probe("root.made[0]")
        rig.settle(1)
        assert rig.probe("root.made[0]") == n, "the picked one is read with the window shut"
    finally:
        if busy.poll() is None:
            busy.kill()
            busy.wait()
        rig.probe("Processes.pick(-1)")
        rig.probe("(root.made = [], true)")
        rig.ipc("processes", "close")
