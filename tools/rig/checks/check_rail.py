# tools/rig/checks/check_rail.py
"""The dashboard and launch control run out on a rail and lock: the
leading edge flashes as a whole stroke puts the plate home (RailLock),
the plate never goes past its stop, and a plate put away at once, even
in the first moments of the flash, is left neither dimmed nor lit. The
lock's light keeps to the plate's outline. Launch control comes on with
a tear (components/Tear.qml), and nothing of it fades."""

import time

RIG = {"group": "rail", "timeout": 120}

# the plate's RailLock (it is hidden at rest, so root.find would skip it)
LOCK = """(function(){
 function walk(o){ if(!o) return null;
  if(o.lit!==undefined && o.band!==undefined && o.release) return o;
  const k=o.children||[]; for(let i=0;i<k.length;i++){const f=walk(k[i]); if(f) return f;}
  return null;}
 const p=root.panel("%s",""); const l=walk(p); %s })()"""

PLATES = (
    ("launcher", ("launcher", "open"), ("launcher", "close")),
    ("dashboard", ("dashboard", "toggle"), ("dashboard", "toggle")),
)


def _probe(rig, panel, body):
    return rig.probe(LOCK % (panel, body))


def check_rail_locks_with_a_flash(rig):
    """Each plate's run out ends in the lock's flash, and never past 1."""
    for panel, out, back in PLATES:
        rig.ipc(*out)
        most, lit = 0, False
        t0 = time.monotonic()
        while time.monotonic() - t0 < 2:
            s = _probe(rig, panel, "return {r: p.reveal, lit: l.lit};")
            most = max(most, s["r"])
            lit |= s["lit"] > 0
            if lit and s["r"] >= 1:
                break
        assert lit, (panel, "no flash at the lock")
        assert most <= 1.0001, (panel, "past the stop", most)
        rig.ipc(*back)
        rig.wait_probe(LOCK % (panel, "return p.reveal === 0;"), True, 3)


def check_put_away_at_the_lock_leaves_nothing(rig):
    """Closed at once, or a moment into the flash: no dim, no band."""
    for panel, out, back in PLATES:
        for wait in (0.0, 0.05, 0.15):
            rig.ipc(*out)
            t0 = time.monotonic()
            while not _probe(rig, panel, "return l.lit > 0;") and time.monotonic() - t0 < 3:
                pass
            time.sleep(wait)
            rig.ipc(*back)
            rig.settle(1.2)
            s = _probe(rig, panel, "return {lit: l.lit, band: l.band, dim: l.dim, op: l.fade ? l.fade.opacity : 1};")
            assert s == {"lit": 0, "band": 0, "dim": 0, "op": 1}, (panel, wait, s)
            if panel == "launcher":
                # nor is its console left torn (the tear's last frame is
                # at the lock, the moment this puts it away)
                assert rig.probe(TEAR % "return !t.active && t.bands.length === 0 && t.lines.length === 0;") is True, wait


def check_lock_light_keeps_to_the_plate(rig):
    """The lock's light is the plate's own outline: lit by hand on a plate
    at rest, it changes nothing in the corners cut off the plate's leading
    edge, and does light the edge between them."""
    for panel, out, back in PLATES:
        rig.ipc(*out)
        rig.wait_probe(LOCK % (panel, "return p.reveal === 1 && !l.visible;"), True, 5)
        try:
            b = _probe(rig, panel, "const a = l.mapToItem(null, 0, l.lead);"
                       " return {x: a.x, y: a.y, w: l.width, into: l.edge === 'bottom' ? -1 : 1, cut: Math.min(l.plate.cutStart, l.plate.cutEnd)};")
            assert b["cut"] >= 8, (panel, b)
            y = b["y"] + b["into"] * 2 - (1 if b["into"] < 0 else 0)
            # the row of the edge itself, where the strobe is
            rim = b["y"] - (1 if b["into"] < 0 else 0)
            # just inside the body's two leading corners, where the plate
            # is cut away, in the band's rows and in the strobe's, and the
            # middle of its leading edge in both
            spots = {"start": (b["x"] + 2, y), "end": (b["x"] + b["w"] - 3, y), "edge": (b["x"] + b["w"] / 2, y),
                     "start rim": (b["x"] + 2, rim), "end rim": (b["x"] + b["w"] - 3, rim), "edge rim": (b["x"] + b["w"] / 2, rim)}
            rig.wait_still((round(b["x"]), round(b["y"]) - 4, round(b["w"]), 8), timeout=8)
            dark = {k: rig.pixel(*at) for k, at in spots.items()}
            _probe(rig, panel, "l.lit = 1; l.band = 1; return true;")
            rig.settle(0.4)
            lit = {k: rig.pixel(*at) for k, at in spots.items()}
            for k in ("edge", "edge rim"):
                assert lit[k] != dark[k], (panel, "not lit: " + k, lit, dark)
            for k in ("start", "end", "start rim", "end rim"):
                assert lit[k] == dark[k], (panel, "light in the corner cut off at the " + k, lit[k], dark[k])
        finally:
            _probe(rig, panel, "l.clear(); return true;")
            rig.ipc(*back)
            rig.wait_probe(LOCK % (panel, "return p.reveal === 0;"), True, 3)


# launch control's Tear, and what it tears
TEAR = """(function(){
 function walk(o){ if(!o) return null;
  if(o.bands!==undefined && o.lines!==undefined && o.hit) return o;
  const k=o.children||[]; for(let i=0;i<k.length;i++){const f=walk(k[i]); if(f) return f;}
  return null;}
 const p=root.panel("launcher",""); const t=walk(p); %s })()"""


def _torn(rig, s):
    """One frame of a tear, as read: bands that cover the console's rows
    from the first to the last, one or two of them aside."""
    bands = s["bands"]
    torn = [b for b in bands if b["dx"] != 0]
    assert 1 <= len(torn) <= 2, bands
    most = s["shove"] * s["dpr"] + 1
    assert all(0 < abs(b["dx"]) <= most for b in torn), (bands, most)
    at = 0
    for b in bands:
        assert b["row"] == at and b["rows"] > 0, bands
        at = b["row"] + b["rows"]
    rows = (s["h"] + s["oy"]) * s["dpr"]
    assert rows - 0.01 <= at < rows + 1, (bands, rows)
    return torn


def check_launcher_tears_and_never_fades(rig):
    """Launch control comes on with its picture torn for a few frames,
    once it is far enough out to show it, and once more at the lock; then
    it is whole, to the pixel. A frame of it is the console in bands from
    top to bottom, one or two of them a few px aside, and only where the
    console is on show. Its console and plate are never less than fully
    there."""
    frame = ("{bands: t.bands, lines: t.lines.length, h: t.target.height, oy: t.oy, dpr: t.dpr, shove: t.shove,"
             " active: t.active}")
    # (the lock's dimming is 34 ms long, too short to be sure of catching:
    # that it has nothing to dim is read off the lock itself)
    assert _probe(rig, "launcher", "return l.fade === null;") is True, "launch control's lock dims something"
    runs = rig.probe(TEAR % "return t.runs;")
    least = 1.0
    rig.ipc("launcher", "open")
    try:
        t0 = time.monotonic()
        while time.monotonic() - t0 < 1.0:
            least = min(least, rig.probe(TEAR % "return Math.min(t.target.opacity, t.target.parent.opacity);"))
        assert least == 1, "it faded: %s" % least
        rig.wait_probe(TEAR % "return p.reveal === 1 && !t.active && t.bands.length === 0 && t.lines.length === 0;", True, 3)
        # one run on the way out, one at the lock
        assert rig.probe(TEAR % "return t.runs;") == runs + 2, (runs, rig.probe(TEAR % "return t.runs;"))
        # the console's heading, which nothing moves on
        b = rig.probe(TEAR % "const a = t.mapToItem(null, 0, 0); return [a.x, a.y, t.width];")
        heading = (round(b[0]), round(b[1]), round(b[2]), 16)
        whole = rig.wait_still(heading, timeout=8)
        # frames of it, each made and read in one go
        for _ in range(25):
            s = rig.probe(TEAR % ("t.restart(); return %s;" % frame))
            assert s["active"] is True, s
            _torn(rig, s)
        # with only the top of the console on show, the band is in it
        for _ in range(25):
            s = rig.probe(TEAR % ("t.seen = 40; t.restart(); return %s;" % frame))
            for band in _torn(rig, s):
                assert (band["row"] + band["rows"]) / s["dpr"] - s["oy"] <= 40, (band, s)
        # and with next to none of it, nothing is torn or hidden
        s = rig.probe(TEAR % ("t.seen = 1; t.restart(); return %s;" % frame))
        assert s["bands"] == [] and s["lines"] == 0, s
        # a band left where it belongs is the console as it draws itself:
        # one frame held, all of it one band
        rig.probe(TEAR % "t.clear(); t.seen = -1; t.ahead = 1000; t.roll(); t.lines = [];"
                  " t.bands = [{row: 0, rows: Math.ceil((t.target.height + t.oy) * t.dpr - 0.001), dx: 0}]; return true;")
        rig.settle(0.4)
        off = rig.image(heading).diff(whole, 12)
        assert off == 0, "%d px of the heading differ when it is drawn as a band" % off
        rig.probe(TEAR % "t.clear(); return true;")
        rig.settle(0.3)
        assert rig.image(heading).diff(whole, 0) == 0, "the console is not as it was before it was torn"
    finally:
        # (`seen` was the launcher's to say and is no longer bound: all of
        # the console, for whatever opens it next on this rig)
        rig.probe(TEAR % "t.clear(); t.seen = -1; return true;")
        rig.ipc("launcher", "close")
        rig.wait_probe(LOCK % ("launcher", "return p.reveal === 0;"), True, 3)
