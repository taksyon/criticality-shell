# tools/rig/checks/check_launcher_counts.py
"""The launcher's "most used" counts an app whose first window Hyprland
opens (started by a key of Hyprland's or anything else), matched to its
desktop entry by class, once: not a second window, not the window of a
launch the launcher already counted, and word of the launch that comes
after its window is not another."""

import os

# A rig of its own: the fake Hyprland cannot close a window, so the
# windows these checks open stay, and no other suite should meet them.
RIG = {"group": "launcher-counts"}

COUNT = "[Apps.counts['rigwin-alpha'] ?? 0, Apps.counts['rigwin-beta'] ?? 0]"
# every launch counted, whatever the app
TOTAL = "Object.values(Apps.counts).reduce((a, b) => a + b, 0)"
IDS = "Apps.entries.map(e => e.id)"
# the shell has asked the fake Hyprland about a window of that title, which
# it does after the window's `openwindow` event: Apps has seen it by then
KNOWN = "Hyprland.toplevels.values.some(t => t.lastIpcObject?.title === '%s')"


def _entries(rig, classes):
    """A desktop entry per id, for windows of that class, installed; gives
    their paths."""
    apps = os.path.join(rig.dir, "data", "applications")
    paths = []
    for ident, cls in classes.items():
        paths.append(os.path.join(apps, ident + ".desktop"))
        with open(paths[-1], "w") as f:
            f.write("[Desktop Entry]\nType=Application\nName=Rigwin %s\nExec=rigwinprog-%s\nStartupWMClass=%s\n"
                    % (cls, cls.lower(), cls))
    rig.wait_for(lambda: set(classes) <= set(rig.probe(IDS)), 20, what="the desktop entries")
    return paths


def _remove(paths):
    for p in paths:
        if os.path.exists(p):
            os.unlink(p)


def check_window_of_an_app_started_elsewhere_counts(rig):
    """A first window of RigWinA counts one launch of rigwin-alpha; a second
    adds nothing; rigwin-beta counted by `launcher launched` and then its
    window counts once in all; a window of the shell's own counts for no
    app, not even one whose entry names its class."""
    mark = rig.mark()
    # (an entry named as the shell's windows are: found for their class, so
    # only the rule keeps them out)
    paths = _entries(rig, {"rigwin-alpha": "RigWinA", "rigwin-beta": "RigWinB", "org.quickshell": "org.quickshell"})
    try:
        assert rig.probe(COUNT) == [0, 0]
        rig.ctl("client", 1, "RigWinA", "Rigwin alpha one")
        rig.wait_probe(COUNT, [1, 0], 10)
        rig.wait_for(lambda: rig.read_state("launcher.json", {}).get("rigwin-alpha") == 1, 10, what="launcher.json")
        # a second window of it, once the shell knows the first, is no start
        rig.wait_probe(KNOWN % "Rigwin alpha one", True, 10)
        rig.ctl("client", 1, "RigWinA", "Rigwin alpha two")
        rig.wait_probe(KNOWN % "Rigwin alpha two", True, 10)
        assert rig.probe(COUNT) == [1, 0], rig.probe(COUNT)
        # told by the key first, then its window: the same launch
        assert rig.ipc("launcher", "launched", "rigwin-beta") == "rigwin-beta"
        rig.ctl("client", 1, "RigWinB", "Rigwin beta")
        rig.wait_probe(KNOWN % "Rigwin beta", True, 10)
        assert rig.probe(COUNT) == [1, 1], rig.probe(COUNT)
        # the shell's own windows are no app's
        total = rig.probe(TOTAL)
        rig.ctl("client", 1, "org.quickshell", "Rigwin shell window")
        rig.wait_probe(KNOWN % "Rigwin shell window", True, 10)
        assert rig.probe(TOTAL) == total, rig.probe("Apps.counts")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _remove(paths)


def check_word_after_the_window_is_the_same_launch(rig):
    """A key tells the shell on the side as it starts the app, so a quick
    app's window can be counted before `launcher launched` comes in: that
    word is then the same launch. The next word of it is another."""
    mark = rig.mark()
    paths = _entries(rig, {"rigwin-gamma": "RigWinC"})
    count = "Apps.counts['rigwin-gamma'] ?? 0"
    try:
        assert rig.probe(count) == 0
        rig.ctl("client", 1, "RigWinC", "Rigwin gamma")
        rig.wait_probe(count, 1, 10)
        # (the call has been handled when it answers)
        assert rig.ipc("launcher", "launched", "rigwin-gamma") == "rigwin-gamma"
        assert rig.probe(count) == 1, "the window and the word of it counted as two launches"
        assert rig.ipc("launcher", "launched", "rigwin-gamma") == "rigwin-gamma"
        assert rig.probe(count) == 2, rig.probe(count)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _remove(paths)
