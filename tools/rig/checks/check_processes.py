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
