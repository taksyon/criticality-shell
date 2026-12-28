# tools/rig/checks/check_bar_rail.py
"""The bar's workspace rail up the side of the screen
(modules/bar/Workspaces.qml): it is one side of a hex long and stands
beside the active cell's left side, and a switch runs it round the hexes
on legs that are each parallel to a side of them, at that same length
all the way, on a narrow bar and on a wide one, between any two cells and
into and out of the special cells' drawer."""

import math

RIG = {"group": "bar_rail"}

# the bar's workspaces, its rail (the Rectangle with railTop), the spark
# that runs it on a switch (the Item with travel()) and the spark's
# animation; the spark is hidden at rest, so the shell's own find would
# skip it
FIND = """(function(){
 const w = root.find(null, 'objectName', 'barWorkspaces');
 function walk(o, f){ if(!o) return null; if(f(o)) return o;
  const k=o.children||[]; for(let i=0;i<k.length;i++){const r=walk(k[i], f); if(r) return r;} return null;}
 const rail = walk(w, o => o.railTop !== undefined && o.targetX !== undefined);
 const spark = walk(w, o => typeof o.travel === 'function');
 let run = null; const rs = spark.resources;
 for (let i = 0; i < rs.length; i++) if (typeof rs[i].pause === 'function') run = rs[i];
 // where the rail stands beside the cell with its centre at h
 const railAt = h => { const top = h.y - w.cellSize / 2 + Math.round((w.cellSize - w.hexSide) / 2);
  return [w.railX(h.x - w.cellSize / 2), top, top + w.hexSide]; };
 %s })()"""

# the hexes' sides, pointy-topped: upright, or 30 degrees off level
SIDES = (30, 90, 150)

# the bar as the order's author has it: five cells shown, two abreast with
# the fifth centred under them, and the special cells tucked in a drawer
FIVE = {"shown": 5, "showEmpty": True, "tuckSpecials": True}
STOCK = {"shown": 6, "showEmpty": True, "tuckSpecials": True}


def _legs(pts):
    """The route's legs with any length to them: (length, degrees, unit vector, from, to)."""
    out = []
    for a, b in zip(pts, pts[1:]):
        d = math.hypot(b[0] - a[0], b[1] - a[1])
        if d >= 0.5:
            out.append((d, math.degrees(math.atan2(b[1] - a[1], b[0] - a[0])) % 180, ((b[0] - a[0]) / d, (b[1] - a[1]) / d), a, b))
    return out


def _near(p, a, b):
    """How near the leg a..b comes to p."""
    dx, dy = b[0] - a[0], b[1] - a[1]
    t = max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / (dx * dx + dy * dy)))
    return math.hypot(a[0] + dx * t - p[0], a[1] + dy * t - p[1])


def _keeps_to_the_sides(what, pts, side, hexes=()):
    """Every leg parallel to a side of the hexes, none doubling back on the
    one before, none through a hex. Returns whether any leg is on a slant."""
    legs = _legs(pts)
    assert len(legs) >= 3, ("no way round the hexes", what, pts)
    for d, ang, _, a, b in legs:
        assert any(abs(ang - s) < 2 for s in SIDES), ("a leg parallel to no side of the hexes", what, a, b, round(ang, 1))
        for h in hexes:
            # (the track's corners are further out than this from every hex)
            assert _near(h, a, b) > side * 0.9 - 0.5, ("a leg through a hex", what, a, b, h)
    for (d0, a0, u0, _, _), (d1, a1, u1, _, _) in zip(legs, legs[1:]):
        assert u0[0] * u1[0] + u0[1] * u1[1] > -0.9, ("the line doubles back on itself", what, round(d0, 1), round(d1, 1), pts)
    assert abs(legs[0][0] - side) < 0.6 and abs(legs[-1][0] - side) < 0.6, ("the rails at either end", what, legs[0][0], legs[-1][0], side)
    return any(abs(ang - 90) > 2 for _, ang, _, _, _ in legs)


def _switch(rig, go, there, value):
    """Do go(), wait for the switch and for the rail's run to be over; the
    route it took and where the rail stands now."""
    # (the lengths first: the shell reads the two together)
    rig.probe(FIND % "spark.lens = []; spark.pts = []; return true;")
    go()
    rig.wait_probe(there, value)
    rig.wait_probe(FIND % "return spark.pts.length > 0 && !spark.running;", True, 8)
    return rig.probe(FIND % """
 return {pts: spark.pts.map(p => [p.x, p.y]), hexes: spark.hexes().map(p => [p.x, p.y]), side: w.hexSide, h: rail.height};""")


def _to_workspace(rig, ws):
    return _switch(rig, lambda: rig.ctl("workspace", ws), "Hyprland.focusedWorkspace?.id ?? null", ws)


def _to_special(rig, name):
    return _switch(rig, lambda: rig.ctl("special", name), FIND % "return w.specialName;", "" if name == "off" else name)


def _bar(rig, wide, cells=STOCK):
    rig.write_config({"bar": {"width": 100 if wide else 52, "workspaces": cells}})
    rig.wait_probe(FIND % "return [w.wide, w.ids.length];", [wide, cells["shown"]])
    rig.ctl("workspace", 1)
    rig.wait_probe("Hyprland.focusedWorkspace?.id ?? null", 1)
    # whatever run the change of bar set off is over
    rig.wait_probe(FIND % "return !spark.running && rail.visible;", True)


def _route_keeps_to_the_sides(rig, wide):
    _bar(rig, wide)
    slanted = False
    for ws in (4, 2, 5, 1):
        r = _to_workspace(rig, ws)
        assert abs(r["h"] - r["side"]) < 0.6, ("the rail is not one hex side long", ws, r["h"], r["side"])
        slanted |= _keeps_to_the_sides(ws, r["pts"], r["side"], r["hexes"])
    # round the hexes, not straight up the plate beside them
    assert slanted, "every leg upright: the rail ran straight past the hexes"


def check_narrow_bar_rail_runs_round_the_hexes(rig):
    """A narrow bar: the rail is a hex side long and travels on their lines."""
    _route_keeps_to_the_sides(rig, False)


def check_wide_bar_rail_runs_round_the_hexes(rig):
    """A wide bar (two cells a row), the same."""
    _route_keeps_to_the_sides(rig, True)


def check_rail_into_and_out_of_the_special_drawer(rig):
    """Out of a special workspace the route starts among the special cells
    while their drawer shuts: it used to find no hexes there, and no way
    but straight across the plate."""
    try:
        for wide in (True, False):
            _bar(rig, wide, FIVE)
            _to_workspace(rig, 2)
            # (out of sysmon: its cell is the drawer's furthest from the
            # numbered ones, with no hex of theirs in reach)
            for name in ("scratch", "sysmon", "off"):
                r = _to_special(rig, name)
                _keeps_to_the_sides((wide, name), r["pts"], r["side"], r["hexes"])
    finally:
        rig.ctl("special", "off")
        rig.write_config({"bar": {"width": 52, "workspaces": STOCK}})


def check_every_way_between_two_cells(rig):
    """From each cell to each other, the drawer out, on a wide bar and a
    narrow one: all on the sides' lines, never back along itself. And with
    no way round (a rail from off the plate), still on those lines."""
    try:
        for wide in (True, False):
            _bar(rig, wide, FIVE)
            rig.ctl("special", "scratch")
            rig.wait_probe(FIND % "return w.inSpecial && w.drawer === 1 && !spark.running;", True)
            count = rig.probe(FIND % "return spark.hexes().length;")
            assert count >= 8, count
            for i in range(count):
                r = rig.probe(FIND % """
 const hs = spark.hexes(), a = railAt(hs[%d]), out = [];
 for (let j = 0; j < hs.length; j++) {
  if (j === %d) continue;
  const b = railAt(hs[j]);
  spark.travel(a[0], a[1], a[2], b[0], b[1], b[2]); run.stop();
  out.push([j, spark.pts.map(p => [p.x, p.y])]);
 }
 return {routes: out, hexes: hs.map(p => [p.x, p.y]), side: w.hexSide};""" % (i, i))
                assert len(r["routes"]) == count - 1, r
                for j, pts in r["routes"]:
                    _keeps_to_the_sides((wide, i, j), pts, r["side"], r["hexes"])
            # from nowhere near a hex: above and to the left, far below, and
            # far below in the rail's own column
            r = rig.probe(FIND % """
 const hs = spark.hexes(), b = railAt(hs[3]), s = w.hexSide, out = [];
 for (const a of [[-300, -200], [b[0] + 400, 3000], [b[0], 3000]]) {
  spark.travel(a[0], a[1], a[1] + s, b[0], b[1], b[2]); run.stop();
  out.push(spark.pts.map(p => [p.x, p.y]));
 }
 return {routes: out, side: s};""")
            for pts in r["routes"]:
                _keeps_to_the_sides((wide, "no way round"), pts, r["side"])
            rig.ctl("special", "off")
            rig.wait_probe(FIND % "return w.specialName === '' && !spark.running;", True)
    finally:
        rig.ctl("special", "off")
        rig.write_config({"bar": {"width": 52, "workspaces": STOCK}})


def check_spark_keeps_its_length(rig):
    """What is drawn of the line, held at places along a long way: one side
    long at each, whatever legs it lies over."""
    _bar(rig, True)
    got = rig.probe(FIND % """
 const hs = spark.hexes(), a = railAt(hs[0]), b = railAt(hs[hs.length - 1]), out = [];
 spark.travel(a[0], a[1], a[2], b[0], b[1], b[2]); run.pause();
 for (const p of [0, 0.1, 0.33, 0.5, 0.77, 1]) {
  spark.headP = p;
  let sum = 0, n = 0;
  const k = spark.children;
  for (let i = 0; i < k.length; i++) if (k[i].s0 !== undefined && k[i].visible) { sum += k[i].s1 - k[i].s0; n++; }
  out.push([sum, n]);
 }
 run.stop();
 return {drawn: out, side: w.hexSide, legs: spark.lens.length};""")
    assert got["legs"] >= 6, got
    for drawn, legs in got["drawn"]:
        assert legs >= 1 and abs(drawn - got["side"]) < 0.6, got
    rig.write_config({"bar": {"width": 52, "workspaces": STOCK}})
    rig.wait_probe(FIND % "return w.wide;", False)


def check_the_special_drawer_slides_out_in_one_go(rig):
    """The special cells' drawer comes out as it goes in, one slide: it
    used to stop on a detent three fifths of the way."""
    slow = 5
    try:
        _bar(rig, False, FIVE)
        rig.write_config({"appearance": {"animationSpeed": slow}})
        rig.wait_probe("Config.appearance.animationSpeed", slow)
        rig.probe(FIND % "root.made = []; const seen = root.made; w.drawerChanged.connect(() => seen.push([Date.now(), w.drawer])); return true;")
        rig.ctl("special", "scratch")
        rig.wait_probe(FIND % "return w.drawer;", 1, 10)
        steps = [s for s in rig.probe("root.made")]
        assert len(steps) > 8, steps
        took = steps[-1][0] - steps[0][0]
        mid = [t for t, at in steps if 0.55 <= at <= 0.65]
        dwelt = (max(mid) - min(mid)) if mid else 0
        # (on the detent for a fifth of its stroke)
        assert dwelt < took * 0.12, "it rests on the way: %d of %d ms" % (dwelt, took)
    finally:
        rig.ctl("special", "off")
        rig.write_config({"appearance": {"animationSpeed": 1}, "bar": {"width": 52, "workspaces": STOCK}})
        rig.probe("(root.made = [], true)")
