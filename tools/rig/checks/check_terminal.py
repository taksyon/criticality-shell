# tools/rig/checks/check_terminal.py
"""The terminal's face: the panel font when it is monospaced, the system's
monospace when it is not (a sans panel font pulled the grid apart)."""

import subprocess

from rig import Skip

RIG = {"group": "terminal"}



def tray(rig):
    """[panelFaceFixed, face] of the tray on show, or None."""
    return rig.probe("(function(t) { return t ? [t.panelFaceFixed, t.face] : null; })(root.find(null, 'panelFaceFixed', true) ?? root.find(null, 'panelFaceFixed', false))")


def check_terminal_face(rig):
    """A sans panel font gives the screen the system's monospace; a
    monospaced one is kept."""
    have = subprocess.run(["fc-list", ":", "family"], stdout=subprocess.PIPE, text=True).stdout.splitlines()
    for family in ("DejaVu Sans", "DejaVu Sans Mono"):
        if family not in have:
            raise Skip("no %s here" % family)
    try:
        # the default panel font is kept
        if "Hack Nerd Font Propo" in have:
            rig.write_config({"appearance": {"font": "Hack Nerd Font Propo"}})
            rig.wait_probe("Config.appearance.font", "Hack Nerd Font Propo")
            rig.ipc("terminal", "open")
            rig.wait_for(lambda: tray(rig) == [True, "Hack Nerd Font Propo"], 10, what="the tray in the default panel font (now %r)" % (tray(rig),))
        rig.write_config({"appearance": {"font": "DejaVu Sans"}})
        rig.wait_probe("Config.appearance.font", "DejaVu Sans")
        rig.ipc("terminal", "open")
        rig.wait_for(lambda: tray(rig) == [False, "monospace"], 10, what="the tray in the system's monospace (now %r)" % (tray(rig),))
        rig.write_config({"appearance": {"font": "DejaVu Sans Mono"}})
        rig.wait_for(lambda: tray(rig) == [True, "DejaVu Sans Mono"], 10, what="the tray in the panel font (now %r)" % (tray(rig),))
    finally:
        rig.ipc("terminal", "close")
        rig.write_config({"appearance": {"font": "Hack Nerd Font Propo"}})
