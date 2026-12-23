# tools/rig/checks/check_fuelmap.py
"""The fuel map (modules/fuelmap/FuelMapWindow.qml) on its way into a
workspace: the card it zooms into shows the wallpaper round its windows,
as the workspace will look when it gets there."""

import time

# a rig of this file's own, with the zoom slowed so a picture can be taken
# half way, and a wallpaper of a colour nothing else on the screen has
RIG = {
    "group": "fuelmap",
    "config": {"appearance": {"animationSpeed": 6}, "wallpaper": {"colour": "#ff00ff"}},
}


def _magenta(p):
    return p[0] >= 140 and p[2] >= 140 and p[1] <= 80


def check_zoom_shows_the_wallpaper(rig):
    """Picked, workspace 5's card (one floating window, the rest of it
    bare) grows to the screen with the wallpaper round its window, not on
    a dark card: the middle of the screen half way through is mostly the
    wallpaper's colour."""
    mark = rig.mark()
    try:
        rig.ipc("fuelmap", "open")
        rig.wait_probe("FuelMap.open", True, 5)
        rig.settle(2.5)
        rig.key("5")
        time.sleep(1.0)
        x, y, w, h = rig.usable_area()
        img = rig.image((x + int(w * 0.3), y + int(h * 0.3), int(w * 0.4), int(h * 0.4)))
        rig.shot("half-way")
        share = img.count_if(_magenta) / float(img.width * img.height)
        rig.wait_probe("FuelMap.open", False, 10)
        assert share >= 0.3, "the middle half way in is %.0f%% wallpaper, a dark card" % (share * 100)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("fuelmap", "close")


def _wallpaper_dimmed(p):
    return p[0] >= 120 and p[2] >= 120 and p[1] <= 80


def check_cards_lie_on_the_wallpaper(rig):
    """Out, the cards lie on the wallpaper (lightly dimmed), not on the
    screen's windows under a dark veil: the work area above the cards is
    mostly the wallpaper's colour."""
    mark = rig.mark()
    try:
        rig.ipc("fuelmap", "open")
        rig.wait_probe("FuelMap.open", True, 5)
        rig.settle(3.5)
        x, y, w, h = rig.usable_area()
        img = rig.image((x + int(w * 0.2), y + int(h * 0.04), int(w * 0.6), int(h * 0.1)))
        rig.shot("out")
        share = img.count_if(_wallpaper_dimmed) / float(img.width * img.height)
        assert share >= 0.8, "the work area above the cards is %.0f%% wallpaper" % (share * 100)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("fuelmap", "close")
        rig.wait_probe("FuelMap.open", False, 10)
