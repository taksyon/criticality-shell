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
    rig.ipc("processes", "open")
    try:
        rig.wait_probe("Processes.total > 3", True)
        began = time.time()
        rig.probe("Processes.pick(Processes.shellPid)")
        rig.wait_for(lambda: rig.probe("Processes.cpuHistory.length") >= 2 or None, 10, what="a second sample")
        took = time.time() - began
        assert took < every - 0.4, "the second sample came %.1f s after the first: the stale one was kept" % took
        assert rig.probe("Processes.cpuHistory[0]") == 0, rig.probe("Processes.cpuHistory")
    finally:
        rig.probe("Processes.pick(-1)")
        rig.ipc("processes", "close")
    rig.wait_probe("Processes.sampling", False)
