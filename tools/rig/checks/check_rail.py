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
