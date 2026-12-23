# tools/rig/checks/check_fuelmap.py
"""The fuel map (modules/fuelmap/FuelMapWindow.qml) on its way into a
workspace: the card it zooms into shows the wallpaper round its windows,
as the workspace will look when it gets there."""

import time

from rig import on_rig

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


def _png(path, w, h, rgb):
    """A plain PNG of one colour, w x h (only the standard library)."""
    import struct
    import zlib

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    row = b"\x00" + bytes(rgb) * w
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(row * h, 9)) + chunk(b"IEND", b""))


def check_wallpaper_image_is_there_at_once(rig):
    """With a wallpaper image, the fuel map's wallpaper is held decoded
    before the map is asked for (FuelMap.wallpaperHeld: an 8K photo took
    about half a second to decode as the map opened), and it is behind the
    cards as soon as the map is out. (A plain PNG decodes too quickly here
    to tell the hold from none by the clock: the hold itself is what is
    checked.)"""
    import os
    path = os.path.join(rig.dir, "wall.png")
    _png(path, 6000, 3750, (255, 0, 255))
    mark = rig.mark()
    rig.probe("Wallpapers.setColour('')")
    rig.probe("Wallpapers.set(%r)" % path)
    try:
        rig.wait_probe("Wallpapers.current", path, 5)
        rig.wait_probe("FuelMap.wallpaperHeld", True, 20)
        rig.settle(0.5)
        x, y, w, h = rig.usable_area()
        band = (x + int(w * 0.2), y + int(h * 0.04), int(w * 0.6), int(h * 0.1))
        rig.ipc("fuelmap", "open")
        opened = time.monotonic()
        # (the rig's renderer gives the shell no picture of the screen, so
        # the wallpaper waits for the zoom to pass half way, and the
        # screenshots take their own time: about 0.4 s in all here)
        took = None
        while time.monotonic() - opened < 3:
            img = rig.image(band)
            if img.count_if(_wallpaper_dimmed) / float(img.width * img.height) >= 0.8:
                took = time.monotonic() - opened
                break
            time.sleep(0.03)
        rig.shot("there")
        assert took is not None, "no wallpaper behind the cards three seconds in"
        assert took <= 0.8, "the wallpaper came %.2f s after the map was asked for" % took
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("fuelmap", "close")
        rig.wait_probe("FuelMap.open", False, 10)
        rig.probe("Wallpapers.setColour('#ff00ff')")


@on_rig(scale=1.6)
def check_wallpaper_held_at_the_screen_scale(rig):
    """At a fractional scale (1.6, as the laptop's screen) the map's
    wallpaper comes out of the image cache as it opens: the copy held
    decoded is asked for at the very size the map asks for (the same
    request in a window of the same screen), so the map logs "the
    wallpaper there at once", not "decoding"."""
    import os
    path = os.path.join(rig.dir, "wall.png")
    _png(path, 4000, 2500, (255, 0, 255))
    rig.probe("Wallpapers.setColour('')")
    rig.probe("Wallpapers.set(%r)" % path)
    try:
        rig.wait_probe("Wallpapers.current", path, 5)
        rig.wait_probe("FuelMap.wallpaperHeld", True, 20)
        rig.settle(0.5)
        mark = rig.mark()
        before = len(rig.log_file().splitlines())
        rig.ipc("fuelmap", "open")
        rig.wait_probe("FuelMap.open", True, 5)
        said = rig.wait_for(lambda: [l for l in rig.log_file().splitlines()[before:] if "the wallpaper " in l], 5, what="the map's word on its wallpaper")
        assert "the wallpaper there at once" in said[0], said
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("fuelmap", "close")
        rig.wait_probe("FuelMap.open", False, 10)
        rig.probe("Wallpapers.setColour('#ff00ff')")
