# tools/rig/checks/check_bar_rail.py
"""The bar's workspace rail up the side of the screen
(modules/bar/Workspaces.qml): it is one side of a hex long and stands
beside the active cell's left side, and a switch runs it round the hexes
on legs that are each parallel to a side of them, at that same length
all the way, on a narrow bar and on a wide one."""

import math

RIG = {"group": "bar_rail"}

# the bar's workspaces, its rail (the Rectangle with railTop) and the
# spark that runs it on a switch (the Item with travel()); the spark is
# hidden at rest, so the shell's own find would skip it
FIND = """(function(){
 const w = root.find(null, 'objectName', 'barWorkspaces');
 function walk(o, f){ if(!o) return null; if(f(o)) return o;
  const k=o.children||[]; for(let i=0;i<k.length;i++){const r=walk(k[i], f); if(r) return r;} return null;}
 const rail = walk(w, o => o.railTop !== undefined && o.targetX !== undefined);
 const spark = walk(w, o => typeof o.travel === 'function');
 %s })()"""

# the hexes' sides, pointy-topped: upright, or 30 degrees off level
SIDES = (30, 90, 150)


def _angle(a, b):
    return math.degrees(math.atan2(b[1] - a[1], b[0] - a[0])) % 180


def _switch(rig, ws, wide):
    rig.probe(FIND % "spark.pts = []; spark.lens = []; return true;")
    rig.ctl("workspace", ws)
    rig.wait_probe("Hyprland.focusedWorkspace?.id ?? null", ws)
    rig.wait_probe(FIND % "return spark.pts.length > 0 && !spark.running && w.wide === %s;" % ("true" if wide else "false"), True, 5)
    return rig.probe(FIND % """
 const pts = spark.pts.map(p => [p.x, p.y]);
 return {pts: pts, side: w.hexSide, cs: w.cellSize, top: rail.railTop, bottom: rail.railBottom,
  h: rail.height, x: rail.x, cx: w.mapFromItem(null, 0, 0).x, first: spark.firstLen, last: spark.lastLen};""")


def _route_keeps_to_the_sides(rig, wide):
    rig.write_config({"bar": {"width": 100 if wide else 52}})
    rig.wait_probe(FIND % "return w.wide;", wide)
    rig.ctl("workspace", 1)
    rig.wait_probe("Hyprland.focusedWorkspace?.id ?? null", 1)
    rig.settle(1)
    slanted = False
    for ws in (4, 2, 5, 1):
        r = _switch(rig, ws, wide)
        side = r["side"]
        assert abs(r["h"] - side) < 0.6, ("the rail is not one hex side long", ws, r["h"], side)
        assert abs(r["first"] - side) < 0.6 and abs(r["last"] - side) < 0.6, ("the rails at either end", r)
        pts = r["pts"]
        assert len(pts) >= 4, ("no way round the hexes", ws, pts)
        for a, b in zip(pts, pts[1:]):
            if math.hypot(b[0] - a[0], b[1] - a[1]) < 0.5:
                continue
            ang = _angle(a, b)
            assert any(abs(ang - s) < 2 for s in SIDES), ("a leg parallel to no side of the hexes", ws, a, b, round(ang, 1))
            slanted |= abs(ang - 90) > 2
    # round the hexes, not straight up the plate beside them
    assert slanted, "every leg upright: the rail ran straight past the hexes"


def check_narrow_bar_rail_runs_round_the_hexes(rig):
    """A narrow bar: the rail is a hex side long and travels on their lines."""
    _route_keeps_to_the_sides(rig, False)


def check_wide_bar_rail_runs_round_the_hexes(rig):
    """A wide bar (two cells a row), the same."""
    _route_keeps_to_the_sides(rig, True)


def check_pulse_keeps_its_length(rig):
    """Mid-way the running line is still one side long."""
    got = rig.probe(FIND % """
 spark.headP = 0.5;
 const l = spark.headD - spark.tailD; spark.headP = 1; return [l, w.hexSide];""")
    assert abs(got[0] - got[1]) < 0.6, got
