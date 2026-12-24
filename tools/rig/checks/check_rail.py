# tools/rig/checks/check_rail.py
"""The dashboard and launch control run out on a rail and lock: the
leading edge flashes as a whole stroke puts the plate home (RailLock),
the plate never goes past its stop, and a plate put away at once, even
in the first moments of the flash, is left neither dimmed nor lit."""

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
            s = _probe(rig, panel, "return {lit: l.lit, band: l.band, dim: l.dim, op: l.fade.opacity};")
            assert s == {"lit": 0, "band": 0, "dim": 0, "op": 1}, (panel, wait, s)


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

