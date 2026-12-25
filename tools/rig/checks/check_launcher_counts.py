# tools/rig/checks/check_launcher_counts.py
"""The launcher's "most used" counts an app whose first window Hyprland
opens (started by a key of Hyprland's or anything else), matched to its
desktop entry by class, once: not a second window, not the window of a
launch the launcher already counted."""

import os

# A rig of its own: the fake Hyprland cannot close a window, so the
# windows these checks open stay, and no other suite should meet them.
RIG = {"group": "launcher-counts"}

COUNT = "[Apps.counts['rigwin-alpha'] ?? 0, Apps.counts['rigwin-beta'] ?? 0]"
IDS = "Apps.entries.map(e => e.id).filter(i => i.startsWith('rigwin-')).sort()"


def check_window_of_an_app_started_elsewhere_counts(rig):
    """A first window of RigWinA counts one launch of rigwin-alpha; a second
    adds nothing; rigwin-beta counted by `launcher launched` and then its
    window counts once in all."""
    apps = os.path.join(rig.dir, "data", "applications")
    classes = {"alpha": "RigWinA", "beta": "RigWinB"}
    mark = rig.mark()
    try:
        for name, cls in classes.items():
            with open(os.path.join(apps, "rigwin-%s.desktop" % name), "w") as f:
                f.write("[Desktop Entry]\nType=Application\nName=Rigwin %s\nExec=rigwinprog-%s\nStartupWMClass=%s\n"
                        % (name.title(), name, cls))
        rig.wait_probe(IDS, ["rigwin-alpha", "rigwin-beta"], 20)
        assert rig.probe(COUNT) == [0, 0]
        rig.ctl("client", 1, "RigWinA", "Rigwin alpha one")
        rig.wait_probe(COUNT, [1, 0], 10)
        rig.wait_for(lambda: rig.read_state("launcher.json", {}).get("rigwin-alpha") == 1, 10, what="launcher.json")
        # a second window of it, once the shell knows the first, is no start
        rig.wait_probe("Hyprland.toplevels.values.some(t => t.lastIpcObject?.class === 'RigWinA')", True, 10)
        rig.ctl("client", 1, "RigWinA", "Rigwin alpha two")
        rig.wait_probe("Hyprland.toplevels.values.filter(t => t.lastIpcObject?.class === 'RigWinA').length", 2, 10)
        assert rig.probe(COUNT) == [1, 0], rig.probe(COUNT)
        # told by the key first, then its window: the same launch
        assert rig.ipc("launcher", "launched", "rigwin-beta") == "rigwin-beta"
        rig.ctl("client", 1, "RigWinB", "Rigwin beta")
        rig.wait_probe("Hyprland.toplevels.values.some(t => t.lastIpcObject?.class === 'RigWinB')", True, 10)
        assert rig.probe(COUNT) == [1, 1], rig.probe(COUNT)
        # the shell's own windows are no app's
        rig.ctl("client", 1, "org.quickshell", "Rigwin shell window")
        assert rig.probe(COUNT) == [1, 1]
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        for name in classes:
            p = os.path.join(apps, "rigwin-%s.desktop" % name)
            if os.path.exists(p):
                os.unlink(p)
