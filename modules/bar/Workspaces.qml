// modules/bar/Workspaces.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Criticality
import qs.config
import qs.services
import qs.components

// Workspaces as fuel assemblies: a column of hex cells on a plate.
//   active    red hex, glowing, bright number
//   occupied  teal hex, with a pip per window
//   empty     dim outline
//   urgent    flashing amber
// A red rail on the plate's edge runs to the active cell, its leading end
// moving first and the trailing end following (Caelestia's stretch). It
// moves like a signal on a bad line, not a part: it steps in blocks, drops
// out, throws coolant-teal echoes beside itself, and stutters as it locks
// on.
// Special workspaces get cells of their own under the rest, yellow, blue
// and green by turns, with one spare (+) to open a new one. While one is
// open the rail runs down to it, and its glitches take the cell's colour.
// With bar.workspaces.tuckSpecials they stay in a drawer under the numbered
// cells, which slides out while a special workspace is open and back in
// when you leave it.
// Up the side of the screen the rail is one side of a hex long and stands
// beside the active cell's left side, parallel to it. A switch sends the
// rail itself, like current on a circuit board, from the old cell round the
// outside of the hexes between and into its place by the new one: every
// leg of its way is parallel to a side of the hexes, and it keeps its
// length all the way. On a wide bar (bar.width, `wide` from the bar) the
// cells grow with it and sit two to a row, an odd last one centred under
// the pair.
// Along the top or bottom of the screen (`horizontal`, bar.side) the cells
// run in one row, shrunk to the bar's height, with the special ones after
// them; the rail lies along the bar's outer edge of the row (above the
// cells on a top bar, below on a bottom one) and makes the same stepped,
// glitchy stretch along it. The specials' drawer slides out to the right.
Item {
    id: root

    // (for the rig: check_bar_rail.py)
    objectName: "barWorkspaces"

    required property HyprlandMonitor monitor
    required property Item popouts
    readonly property string popoutName: ""
    readonly property bool shown: Hypr.available

    readonly property int activeId: monitor?.activeWorkspace?.id ?? 1
    readonly property int shownCount: Math.max(1, Config.bar.workspaces.shown)
    readonly property HyprlandWorkspace special: Hypr.specialWorkspaceFor(monitor)
    readonly property string specialName: special ? Hypr.trimSpecial(special.name) : ""
    readonly property list<color> specialTones: Hypr.specialTones

    // The special workspaces with windows, the open one, and a spare: the
    // same set and order as a swipe that cycles them (see the README).
    // Entries: { name, ws (null for the spare), spare }
    readonly property var specials: Hypr.specialsFor(specialName, special)
    readonly property int specialIndex: specials.findIndex(e => e.name === root.specialName)
    // the rail sits on the open special workspace, when it has a cell
    readonly property bool inSpecial: !!special && specialIndex >= 0
    readonly property color railTone: inSpecial ? specialTones[specialIndex % specialTones.length] : Colours.accent

    readonly property list<int> ids: {
        if (Config.bar.workspaces.showEmpty) {
            const start = Math.floor((Math.max(1, activeId) - 1) / shownCount) * shownCount;
            return Array.from({ length: shownCount }, (_, i) => start + i + 1);
        }
        const perMon = Config.bar.workspaces.perMonitor;
        const list = Hypr.workspaces.values
            .filter(w => w.id > 0 && (!perMon || w.monitor === root.monitor) && (w.toplevels.values.length > 0 || w.id === root.activeId))
            .map(w => w.id)
            .sort((a, b) => a - b);
        if (!list.includes(activeId) && activeId > 0)
            list.push(activeId);
        return list.slice(0, Math.max(shownCount, list.indexOf(activeId) + 1));
    }

    property bool wide: false
    // lying along the top or bottom of the screen, and which
    property bool horizontal: false
    property string side: "left"
    readonly property int cellGap: wide ? Tokens.s(5) : 1
    // two abreast, clear of the rail at the plate's edge and between them
    // capped like the lamps, so a very wide bar leaves the SCRAM room
    readonly property int cellSize: horizontal ? Math.max(Tokens.s(18), Tokens.bar.innerOf(root.horizontal) - Tokens.s(8)) : wide ? Math.max(Tokens.s(34), Math.min(Tokens.s(52), Math.floor((Tokens.bar.innerOf(root.horizontal) - Tokens.s(6) * 2 - cellGap) / 2))) : Tokens.s(34)
    readonly property int perRow: wide ? 2 : 1
    // a hex's side, which is its corner radius (the cells' HexCell draws
    // at hexSize 0.92): the rail's length up the side of the screen
    readonly property real hexSide: cellSize / 2 * 0.92
    // the track the rail and its travel keep to, every hex's outline
    // pushed out a little: under half the gap between two tips
    readonly property real trackR: hexSide + Math.max(1.5, Math.min(Tokens.s(3), (cellSize + cellGap - 2 * hexSide) / 2))
    // where the rail stands across, beside a cell at x: centred on the
    // track's left side, which is parallel to the hex's
    function railX(x: real): real {
        return Math.round(x + cellSize / 2 - trackR * Math.cos(Math.PI / 6) - 1);
    }
    readonly property real gridWidth: perRow * cellSize + (perRow - 1) * cellGap
    // a horizontal row of n cells, end to end
    function rowLength(n: int): real {
        return n > 0 ? n * cellSize + (n - 1) * cellGap : 0;
    }
    // horizontal: where the row stands across the plate, clear of the rail
    // on the outer edge
    readonly property real rowY: side === "bottom" ? Tokens.s(2) : Tokens.bar.innerOf(root.horizontal) - cellSize - Tokens.s(2)
    function gridHeight(n: int): real {
        const rows = Math.ceil(n / perRow);
        return rows > 0 ? rows * cellSize + (rows - 1) * cellGap : 0;
    }
    function cellX(i: int, n: int): real {
        if (horizontal)
            return i * (cellSize + cellGap);
        if (perRow === 1)
            return 0;
        if (i === n - 1 && n % 2 === 1)
            return (cellSize + cellGap) / 2;
        return (i % 2) * (cellSize + cellGap);
    }
    function cellY(i: int): real {
        if (horizontal)
            return 0;
        return Math.floor(i / perRow) * (cellSize + cellGap);
    }
    readonly property int activeIndex: ids.indexOf(activeId)

    // the special cells' drawer: 0 in, 1 out
    readonly property bool drawerWanted: specials.length > 0 && (!Config.bar.workspaces.tuckSpecials || !!special)
    property real drawer: 0
    // the drawer's full height: the hairline, then the cells
    // (lying along the bar, its length out to the right)
    readonly property real liveDrawerHeight: (horizontal ? specialColumn.width : specialColumn.height) + Tokens.s(11)
    // ...held while the drawer slides in: leaving a special workspace can
    // change the cells at the same moment (an empty one is forgotten, the
    // spare comes back), and the drawer would jump mid-slide
    property real drawerHeight: liveDrawerHeight

    onLiveDrawerHeightChanged: if (drawerWanted || drawer <= 0)
        drawerHeight = liveDrawerHeight
    onDrawerWantedChanged: {
        if (drawerWanted)
            drawerHeight = liveDrawerHeight;
        driveDrawer();
    }
    onDrawerChanged: if (drawer <= 0)
        drawerHeight = liveDrawerHeight
    Component.onCompleted: if (!drawerAnim.running)
        drawer = drawerWanted ? 1 : 0

    // Out: a drawer's stroke, catching on its detent and hitting the stop.
    // Back in: a plain slide that eases to rest, with no knock. The stroke
    // is set here as the drawer starts. As bindings on a Behavior's
    // animation it was read before it had caught up with drawerWanted, so
    // each way played the other's stroke: the detent on the way in.
    function driveDrawer(): void {
        const to = drawerWanted ? 1 : 0;
        const stroke = drawerWanted ? Tokens.anim.actuate : Tokens.anim.normal + 60 * Tokens.anim.speed;
        drawerAnim.stop();
        drawerAnim.from = drawer;
        drawerAnim.to = to;
        drawerAnim.duration = Math.max(60, stroke * Math.abs(to - drawer));
        drawerAnim.easing.bezierCurve = drawerWanted ? Tokens.anim.actuator : Tokens.anim.slide;
        drawerAnim.start();
    }

    NumberAnimation {
        id: drawerAnim

        target: root
        property: "drawer"
        easing.type: Easing.BezierSpline
    }

    // the numbered cells, eased when their count changes
    // (lying along the bar, along it: the row's length)
    property real baseHeight: (horizontal ? column.width : column.height) + Tokens.s(6) + Tokens.s(4)

    Behavior on baseHeight {
        Anim {}
    }

    implicitWidth: horizontal ? baseHeight + drawerHeight * drawer : Tokens.bar.innerOf(root.horizontal)
    implicitHeight: horizontal ? Tokens.bar.innerOf(root.horizontal) : baseHeight + drawerHeight * drawer

    // (lying along the bar the plate's red tab stands at its left end: across
    // the top it would run beside the rail)
    Plate {
        anchors.fill: parent
        accent: root.horizontal ? "transparent" : Colours.accent
    }
    Rectangle {
        visible: root.horizontal
        x: 1
        y: 1
        width: 2
        height: parent.height - Tokens.s(5) - 2
        color: Colours.accent
    }

    // the indicator rail
    Rectangle {
        id: rail

        property real railTop: 0
        property real railBottom: 0
        // where the special cell sits with the drawer out, so the rail
        // heads there while the drawer is still opening
        // (lying along the bar, "top" and "bottom" are its left and right
        // ends, and x is across the bar: the rail is the same either way)
        // (up the side, a hex's side long and centred on the cell)
        readonly property real midOff: Math.round((root.cellSize - root.hexSide) / 2)
        readonly property real targetTop: root.horizontal ? (root.inSpecial ? drawerBox.x + Tokens.s(11) + root.cellX(root.specialIndex, root.specials.length) + Tokens.s(4) : column.x + root.cellX(root.activeIndex, root.ids.length) + Tokens.s(4)) : root.inSpecial ? drawerBox.y + Tokens.s(11) + root.cellY(root.specialIndex) + midOff : column.y + root.cellY(root.activeIndex) + midOff
        // up the side, beside the active cell's left side
        readonly property real targetX: root.horizontal ? (root.side === "bottom" ? column.y + root.cellSize + Tokens.s(2) - 2 : column.y - Tokens.s(2)) : root.railX(column.x + (root.inSpecial ? root.cellX(root.specialIndex, root.specials.length) : root.cellX(root.activeIndex, root.ids.length)))

        // the rail is drawn on a coarse grid, so it jumps rather than glides
        // (counted from where it's going, so it comes to rest on the cell
        // whatever the cells' pitch)
        readonly property real step: Tokens.s(5)
        readonly property real shownTop: targetTop + Math.round((railTop - targetTop) / step) * step
        // (up the side it never stretches: its length is the hex's side)
        readonly property real shownBottom: root.horizontal ? Math.max(shownTop + 2, targetTop + Math.round((railBottom - targetTop) / step) * step) : railBottom
        readonly property bool moving: topAnim.running || bottomAnim.running
        // re-rolled every few frames while moving; drives every glitch
        property real noise: 0
        property real noise2: 0

        visible: (root.inSpecial || (root.activeIndex >= 0 && !root.special)) && !spark.running
        // where it was last placed: a switch moves x and the top a frame
        // apart, and the rail mustn't show at the new x and the old height
        // (lying along the bar it runs along x, at a height that stays)
        x: root.horizontal ? shownTop : fromX
        y: root.horizontal ? targetX : shownTop
        width: root.horizontal ? shownBottom - shownTop : 2
        height: root.horizontal ? 2 : shownBottom - shownTop
        // takes its colour from where it's going: the jump is part of the
        // glitch
        color: root.railTone
        // drops out now and then on the way, and stutters on arrival
        property real flicker: 1
        opacity: (moving && noise > 0.82 ? 0.15 : 1) * flicker

        onMovingChanged: if (!moving)
            lockOn.restart()

        Timer {
            interval: 40
            repeat: true
            running: rail.moving || spark.running
            onTriggered: {
                rail.noise = Math.random();
                rail.noise2 = Math.random();
            }
        }

        // locking on: a short stutter once it arrives
        SequentialAnimation {
            id: lockOn

            PropertyAction { target: rail; property: "flicker"; value: 0.2 }
            PauseAnimation { duration: 35 }
            PropertyAction { target: rail; property: "flicker"; value: 1 }
            PauseAnimation { duration: 45 }
            PropertyAction { target: rail; property: "flicker"; value: 0.45 }
            PauseAnimation { duration: 30 }
            PropertyAction { target: rail; property: "flicker"; value: 1 }
        }

        property bool placed: false

        function move(): void {
            if (root.activeIndex < 0 && !root.inSpecial)
                return;
            // derived here, not in a binding: a binding on targetTop may not have
            // re-evaluated yet when targetTop's change handler runs
            const targetBottom = root.horizontal ? targetTop + root.cellSize - Tokens.s(4) * 2 : targetTop + root.hexSide;
            if (!placed) {
                // first placement: no slide in from the top of the plate
                topAnim.stop();
                bottomAnim.stop();
                railTop = targetTop;
                railBottom = targetBottom;
                fromX = targetX;
                placed = true;
                return;
            }
            if (!root.horizontal) {
                // already there: a re-layout that lands on the same cell
                // must not fire the spark again
                if (targetX === fromX && Math.abs(targetTop - railTop) < 0.5)
                    return;
                // the rail goes straight there; the spark is the motion
                topAnim.stop();
                bottomAnim.stop();
                spark.travel(fromX, railTop, railBottom, targetX, targetTop, targetBottom);
                railTop = targetTop;
                railBottom = targetBottom;
                fromX = targetX;
                return;
            }
            const down = targetTop > railTop;
            // the end in the direction of travel leads (brisk: a switch
            // is over in the time the workspace itself takes to change)
            topAnim.duration = down ? Tokens.anim.normal * 1.5 : Tokens.anim.normal;
            bottomAnim.duration = down ? Tokens.anim.normal : Tokens.anim.normal * 1.5;
            topAnim.to = targetTop;
            bottomAnim.to = targetBottom;
            topAnim.restart();
            bottomAnim.restart();
        }

        // where the rail last stood across, for the spark's start
        property real fromX: 0

        // up the side a switch along a row moves only x, and one across
        // rows moves both: taken once, when both have settled
        onTargetTopChanged: !root.horizontal ? Qt.callLater(rail.move) : move()
        onTargetXChanged: if (!root.horizontal)
            Qt.callLater(rail.move)
        Component.onCompleted: move()

        // A scale change can leave the top where it was (the first cell)
        // and still change the cell's length. The cells jump, so the rail
        // does too: placed afresh once the change has reached everything.
        function replace(): void {
            placed = false;
            move();
        }

        Connections {
            target: root

            function onCellSizeChanged(): void {
                Qt.callLater(rail.replace);
            }
        }

        Anim {
            id: topAnim

            target: rail
            property: "railTop"
        }
        Anim {
            id: bottomAnim

            target: rail
            property: "railBottom"
        }
    }

    // Up the side: the switch as the rail itself, run like current along a
    // circuit board. The old rail sets off from one end, round the outside
    // of the hexes between along their sides, and into the new rail's spot
    // from its near end. It keeps its length, a hex's side, all the way, and
    // every leg it runs is parallel to one of the hexes' sides, so it lands
    // as exactly the rail. Nothing here is made visible or animated outside
    // a switch.
    Item {
        id: spark

        // the route's corners, root's coordinates; the first leg is the old
        // rail and the last the new one
        property var pts: []
        property var lens: []
        property real total: 1
        // the old rail's length and the new one's, at the two ends
        property real firstLen: 0
        property real lastLen: 0
        // the leading end's way from the old rail to the far end of the
        // new, 0 to 1; the trailing end is the rail's length behind it
        property real headP: 0
        readonly property real headD: firstLen + (total - firstLen) * headP
        readonly property real tailD: Math.max(0, headD - (firstLen + (lastLen - firstLen) * headP))
        readonly property bool running: run.running

        anchors.fill: parent
        visible: running
        // a route out of the drawer as it shuts stays on the plate
        clip: true

        // every hex on the plate, root's coordinates: the numbered cells
        // and, with the drawer out, the special ones where they come to rest
        // (out at all: a route that leaves a special workspace starts among
        // them while the drawer has yet to shut, and with no hexes round it
        // would find no way and cut straight across the plate)
        function hexes(): var {
            const cs = root.cellSize;
            const out = [];
            for (let i = 0; i < root.ids.length; i++)
                out.push(Qt.point(column.x + root.cellX(i, root.ids.length) + cs / 2, column.y + root.cellY(i) + cs / 2));
            if (root.drawerWanted || root.drawer > 0)
                for (let i = 0; i < root.specials.length; i++)
                    out.push(Qt.point(column.x + root.cellX(i, root.specials.length) + cs / 2, drawerBox.y + Tokens.s(11) + root.cellY(i) + cs / 2));
            return out;
        }

        // is a..b parallel to a side of the (pointy-topped) hexes: upright,
        // or 30 degrees off level either way?
        function parallel(a: point, b: point): bool {
            const dx = b.x - a.x, dy = b.y - a.y;
            if (Math.hypot(dx, dy) < 0.5)
                return true;
            const deg = ((Math.atan2(dy, dx) * 180 / Math.PI) % 180 + 180) % 180;
            return [30, 90, 150].some(d => Math.abs(deg - d) < 1.5);
        }

        // The route keeps to a track drawn just outside every hex: each
        // cell's outline pushed out a little, joined to its neighbours'
        // where two tracks come close. The shortest way along that from
        // either end of the old rail to either end of the new, so the line
        // runs round the cells in hexagon lines and never through one; the
        // rails themselves lie on their cells' tracks, along the left side.
        function travel(x0: real, top0: real, bottom0: real, x1: real, top1: real, bottom1: real): void {
            const cs = root.cellSize;
            const R = root.trackR;
            const keep = root.hexSide * 0.9;
            const across = R * Math.cos(Math.PI / 6);
            // the rail is 2 px wide from its x: the route runs down its middle
            const oldEnds = [Qt.point(x0 + 1, top0), Qt.point(x0 + 1, bottom0)];
            const newEnds = [Qt.point(x1 + 1, top1), Qt.point(x1 + 1, bottom1)];
            // the cells it leaves and lands on stand where the rail says they
            // do, whatever the list makes of them mid-change
            const ends = [Qt.point(x0 + 1 + across, (top0 + bottom0) / 2), Qt.point(x1 + 1 + across, (top1 + bottom1) / 2)];
            const centres = hexes().filter(h => !ends.some(c => Math.hypot(h.x - c.x, h.y - c.y) < cs * 0.6));
            centres.push(ends[0]);
            const sameCell = Math.hypot(ends[0].x - ends[1].x, ends[0].y - ends[1].y) < 1;
            if (!sameCell)
                centres.push(ends[1]);
            const ownOld = centres.length - (sameCell ? 1 : 2);
            const ownNew = centres.length - 1;

            const nodes = [];
            const links = [];
            const join = (i, j, cost = 1) => {
                const d = cost * Math.hypot(nodes[i].x - nodes[j].x, nodes[i].y - nodes[j].y);
                links[i].push([j, d]);
                links[j].push([i, d]);
            };
            const add = pt => {
                nodes.push(pt);
                links.push([]);
                return nodes.length - 1;
            };
            // does a..b pass inside a hex (but for `own`)?
            const blocked = (a, b, own) => {
                const dx = b.x - a.x, dy = b.y - a.y;
                const len2 = dx * dx + dy * dy;
                for (let k = 0; k < centres.length; k++) {
                    if (k === own)
                        continue;
                    const c = centres[k];
                    const t = len2 > 0 ? Math.max(0, Math.min(1, ((c.x - a.x) * dx + (c.y - a.y) * dy) / len2)) : 0;
                    if (Math.hypot(a.x + dx * t - c.x, a.y + dy * t - c.y) < keep)
                        return true;
                }
                return false;
            };

            // 0, 1: the old rail's top and bottom; 2, 3: the new rail's
            for (const e of oldEnds.concat(newEnds))
                add(e);
            const owner = [-1, -1, -1, -1];
            const first = [];
            for (let k = 0; k < centres.length; k++) {
                const c = centres[k];
                first.push(nodes.length);
                // top, then clockwise; 4 and 5 are the left side
                for (let i = 0; i < 6; i++) {
                    const ang = (-90 + 60 * i) * Math.PI / 180;
                    add(Qt.point(c.x + R * Math.cos(ang), c.y + R * Math.sin(ang)));
                    owner.push(k);
                }
                for (let i = 0; i < 6; i++) {
                    const u = first[k] + i, v = first[k] + (i + 1) % 6;
                    if (!blocked(nodes[u], nodes[v], k))
                        join(u, v);
                }
            }
            // A rail lies on its cell's track, up the left side: its top
            // runs on up to that side's top corner and its bottom down to
            // the bottom one, in line with it.
            join(0, first[ownOld] + 5);
            join(1, first[ownOld] + 4);
            join(2, first[ownNew] + 5);
            join(3, first[ownNew] + 4);
            // Bridges where two cells' tracks come close, then the cheapest
            // way through. A long bridge costs several times its length, so
            // the route keeps to the hexes' lines and takes one only where
            // nothing else crosses (the gap down to the special cells). A
            // bridge on the slant of no side is run as two legs that are:
            // one up or down, one on a side's slant. Neither leg may set off
            // along its own cell's track: the line would come up that side
            // and go back down it (or down the rail that stands there).
            const n = nodes.length;
            const along = (c, M) => {
                const C = nodes[c];
                const bx = M.x - C.x, by = M.y - C.y;
                const lb = Math.hypot(bx, by);
                if (lb < 0.5)
                    return false;
                for (const o of [1, 5]) {
                    const N = nodes[first[owner[c]] + (c - first[owner[c]] + o) % 6];
                    const ax = N.x - C.x, ay = N.y - C.y;
                    if ((ax * bx + ay * by) / (Math.hypot(ax, ay) * lb) > 0.99)
                        return true;
                }
                return false;
            };
            for (let i = 4; i < n; i++) {
                for (let j = i + 1; j < n; j++) {
                    if (owner[i] === owner[j])
                        continue;
                    const A = nodes[i], B = nodes[j];
                    const d = Math.hypot(A.x - B.x, A.y - B.y);
                    if (d >= cs * 2)
                        continue;
                    const cost = d < R * 0.8 ? 1 : 5;
                    if (parallel(A, B)) {
                        if (!blocked(A, B, -1))
                            join(i, j, cost);
                        continue;
                    }
                    if (d >= cs)
                        continue;
                    const dx = B.x - A.x, dy = B.y - A.y;
                    const h = Math.abs(dx) / Math.cos(Math.PI / 6) / 2;
                    const bends = [Qt.point(B.x, A.y + h), Qt.point(B.x, A.y - h), Qt.point(A.x, B.y - h), Qt.point(A.x, B.y + h)];
                    for (const M of bends) {
                        if (!parallel(A, M) || !parallel(M, B) || along(i, M) || along(j, M) || blocked(A, M, -1) || blocked(M, B, -1))
                            continue;
                        const m = add(M);
                        owner.push(-2);
                        join(i, m, cost);
                        join(m, j, cost);
                        break;
                    }
                }
            }

            // shortest way through, from either end of the old rail to the
            // nearer end of the new
            const dist = nodes.map(() => Infinity);
            const prev = nodes.map(() => -1);
            const done = nodes.map(() => false);
            dist[0] = dist[1] = 0;
            let reached = -1;
            for (;;) {
                let u = -1;
                for (let i = 0; i < nodes.length; i++)
                    if (!done[i] && dist[i] < Infinity && (u < 0 || dist[i] < dist[u]))
                        u = i;
                if (u < 0)
                    break;
                if (u === 2 || u === 3) {
                    reached = u;
                    break;
                }
                done[u] = true;
                for (const [v, d] of links[u]) {
                    if (dist[u] + d < dist[v]) {
                        dist[v] = dist[u] + d;
                        prev[v] = u;
                    }
                }
            }
            let p = [];
            if (reached >= 0) {
                for (let n = reached; n >= 0; n = prev[n])
                    p.unshift(nodes[n]);
                // set off along the whole old rail, and run the whole new one
                p.unshift(p[0] === nodes[0] ? nodes[1] : nodes[0]);
                p.push(reached === 2 ? nodes[3] : nodes[2]);
            } else {
                // No way round (cells on the move, a rail off the plate):
                // straight there, but still on the sides' lines. On out of
                // the old rail's far end, up or down past the new rail, and
                // one slant across into its end; down one column, straight on.
                const down = newEnds[0].y >= oldEnds[0].y;
                const from = oldEnds[down ? 1 : 0];
                const to = newEnds[down ? 1 : 0];
                const rise = Math.abs(to.x - from.x) * Math.tan(Math.PI / 6);
                p = [oldEnds[down ? 0 : 1], from];
                if (rise < 0.5)
                    p.push(newEnds[down ? 0 : 1], to);
                else
                    p.push(Qt.point(from.x, to.y + (down ? rise : -rise)), to, newEnds[down ? 0 : 1]);
            }

            const l = [];
            let t = 0;
            for (let i = 1; i < p.length; i++) {
                const d = Math.hypot(p[i].x - p[i - 1].x, p[i].y - p[i - 1].y);
                l.push(d);
                t += d;
            }
            if (t < 1)
                return;
            run.stop();
            // emptied first: the two are read together, and never out of step
            lens = [];
            pts = p;
            lens = l;
            total = t;
            firstLen = l[0];
            lastLen = l[l.length - 1];
            headP = 0;
            // a longer way round takes a little longer, within reason.
            // Brisk: to the next cell it has landed in about a third of a
            // second, across the plate in about six tenths.
            headRun.duration = Tokens.anim.normal * 1.3 * Math.max(1, Math.min(1.8, t / (cs * 2.5)));
            // (into a drawer still coming out: no sooner than the drawer
            // is there, or the line would land on a cell on the move)
            if (root.drawerWanted && drawerAnim.running)
                headRun.duration = Math.max(headRun.duration, drawerAnim.duration);
            run.start();
        }
        // a place at a distance along the route
        function at(d: real): point {
            let left = d;
            for (let i = 0; i < lens.length; i++) {
                if (left <= lens[i] || i === lens.length - 1) {
                    const f = lens[i] > 0 ? Math.max(0, Math.min(1, left / lens[i])) : 1;
                    const a = pts[i], b = pts[i + 1];
                    return Qt.point(a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f);
                }
                left -= lens[i];
            }
            return Qt.point(0, 0);
        }

        SequentialAnimation {
            id: run

            NumberAnimation {
                id: headRun

                target: spark
                property: "headP"
                from: 0
                to: 1
                easing.type: Easing.InOutQuad
            }
            ScriptAction { script: lockOn.restart() }
        }

        // the line, from its trailing end to its leading one: the rail's
        // colour and width, so it lands as the rail and hands over to it
        Repeater {
            model: spark.running ? spark.lens.length : 0

            Rectangle {
                id: leg

                required property int index

                readonly property point a: spark.pts[index]
                readonly property point b: spark.pts[index + 1]
                readonly property real len: spark.lens[index]
                readonly property real before: spark.lens.slice(0, index).reduce((x, y) => x + y, 0)
                readonly property real s0: Math.max(0, Math.min(len, spark.tailD - before))
                readonly property real s1: Math.max(0, Math.min(len, spark.headD - before))
                readonly property real ux: len > 0 ? (b.x - a.x) / len : 0
                readonly property real uy: len > 0 ? (b.y - a.y) / len : 0

                visible: s1 > s0
                x: a.x + ux * s0
                y: a.y + uy * s0 - 1
                // a pixel over at a corner, so the legs meet
                width: s1 - s0 + (s1 >= len && index < spark.lens.length - 1 ? 1 : 0)
                height: 2
                antialiasing: true
                transform: Rotation {
                    origin.x: 0
                    origin.y: 1
                    angle: Math.atan2(leg.uy, leg.ux) * 180 / Math.PI
                }
                color: root.railTone
                // drops out now and then on the way, like the rail
                opacity: spark.headP < 1 && rail.noise > 0.85 ? 0.3 : 1
            }
        }
        // the leading end: a bright block with a teal echo, stepping on the
        // rail's grid
        Rectangle {
            readonly property point p: spark.at(spark.headD)

            x: Math.round(p.x / 2) * 2 - 2
            y: Math.round(p.y / 2) * 2 - 2
            width: 6
            height: 6
            color: Colours.bright
            opacity: spark.headP < 1 ? 1 : 0
        }
        Rectangle {
            readonly property point p: spark.at(Math.max(spark.tailD, spark.headD - Tokens.s(10)))

            x: p.x - 1
            y: p.y - 1
            width: 4
            height: 4
            color: Colours.alpha(Colours.coolant, 0.75)
            opacity: spark.headP < 1 ? 1 : 0
        }
    }

    // the rail's glitches: a displaced teal echo of it, and a stray block
    // of signal left somewhere along the path
    // (lying along the bar, the same turned: along x, beside it in y)
    Rectangle {
        readonly property real off: rail.noise2 > 0.5 ? 2 : -2
        readonly property real along: rail.shownTop + Math.round((rail.noise - 0.5) * 4) * rail.step
        readonly property real length: Math.max(2, (root.horizontal ? rail.width : rail.height) * (0.35 + rail.noise2 * 0.5))

        visible: rail.visible && rail.moving && rail.noise > 0.3
        x: root.horizontal ? along : rail.x + off
        y: root.horizontal ? rail.y + off : along
        width: root.horizontal ? length : 2
        height: root.horizontal ? 2 : length
        color: Colours.alpha(root.inSpecial ? Qt.lighter(root.railTone, 1.35) : Colours.coolant, 0.75)
    }
    Rectangle {
        readonly property real off: rail.noise > 0.6 ? 2 : 0
        readonly property real thick: rail.noise > 0.6 ? 6 : 2
        readonly property real along: Math.round((rail.shownTop + (rail.noise - 0.5) * 3 * root.cellSize) / rail.step) * rail.step

        visible: rail.visible && rail.moving && rail.noise2 < 0.45
        x: root.horizontal ? along : rail.x - off
        y: root.horizontal ? rail.y - off : along
        width: root.horizontal ? rail.step : thick
        height: root.horizontal ? thick : rail.step
        color: Colours.alpha(root.railTone, 0.6)
    }

    // laid out by hand (cellX/cellY): a Grid can't centre an odd last cell
    // (lying along the bar: one row, from the plate's left end)
    Item {
        id: column

        x: root.horizontal ? Tokens.s(6) : (parent.width - width) / 2
        y: root.horizontal ? root.rowY : Tokens.s(6)
        width: root.horizontal ? root.rowLength(root.ids.length) : root.gridWidth
        height: root.horizontal ? root.cellSize : root.gridHeight(root.ids.length)

                Repeater {
                    model: root.ids

                    Cell {
                        required property int modelData
                        required property int index

                        x: root.cellX(index, root.ids.length)
                        y: root.cellY(index)

                        wsId: modelData
                        ws: Hypr.workspaceById(modelData)
                        active: modelData === root.activeId && !root.special
                    }
                }
            }

            // the drawer: what's out of it shows, the rest is still inside the
            // plate above
            // (lying along the bar it comes out to the right of the row)
            Item {
                id: drawerBox

                x: root.horizontal ? column.x + column.width : 0
                y: root.horizontal ? 0 : column.y + column.height
                width: root.horizontal ? root.drawerHeight * root.drawer : parent.width
                height: root.horizontal ? parent.height : root.drawerHeight * root.drawer
                clip: true
                visible: root.drawer > 0

                Item {
                    // the drawer's contents, pulled out from under the numbered cells
                    x: root.horizontal ? -root.drawerHeight * (1 - root.drawer) : 0
                    y: root.horizontal ? 0 : -root.drawerHeight * (1 - root.drawer)
                    width: root.horizontal ? root.drawerHeight : parent.width
                    height: root.horizontal ? parent.height : root.drawerHeight

                    // a hairline between the numbered cells and the special ones
                    Rectangle {
                        x: root.horizontal ? Tokens.s(5) : (parent.width - width) / 2
                        y: root.horizontal ? column.y + Tokens.s(5) : Tokens.s(5)
                        width: root.horizontal ? 1 : root.cellSize - Tokens.s(5) * 2
                        height: root.horizontal ? root.cellSize - Tokens.s(5) * 2 : 1
                        color: Colours.edgeStrong
                    }

                    Item {
                        id: specialColumn

                        x: root.horizontal ? Tokens.s(11) : (parent.width - width) / 2
                        y: root.horizontal ? column.y : Tokens.s(11)
                        width: root.horizontal ? root.rowLength(root.specials.length) : root.gridWidth
                        height: root.horizontal ? root.cellSize : root.gridHeight(root.specials.length)

                Repeater {
                    model: root.specials

                    Cell {
                        required property var modelData
                        required property int index

                        x: root.cellX(index, root.specials.length)
                        y: root.cellY(index)
                        ws: modelData.ws
                        wsId: -99
                        isSpecial: true
                        spare: modelData.spare
                        specialName: modelData.name
                        // the spare is grey until it's opened and becomes a workspace
                        specialTone: modelData.spare ? Colours.overlay1 : root.specialTones[index % root.specialTones.length]
                        active: modelData.name === root.specialName
                    }
                }
            }
        }
    }

    // a wheel over the cells, or over the bar's corner beside them (Bar)
    function wheel(w: var): void {
        wheeled.turn(w);
    }

    MouseArea {
        id: wheeled

        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        cursorShape: undefined
        onWheel: w => turn(w)

        // A wheel notch is one workspace. A touchpad sends a stream of
        // small deltas (and its glide after you lift off), which used to
        // run through a dozen; there one swipe is one workspace: it steps
        // once the swipe has gone far enough, then waits for it to end.
        // Qt gives a touchpad's deltas as angle = 12 x pixels; a wheel's
        // as 120 a notch (with pixels at 8:1). Compared without signs:
        // natural scrolling can flip one delta and not the other.
        property real swipe: 0
        property bool stepped: false
        property real notches: 0

        function turn(w: var): void {
            if (!Config.bar.scroll.workspaces || w.angleDelta.y === 0)
                return;
            const angle = Math.abs(w.angleDelta.y);
            const pixels = Math.abs(w.pixelDelta.y);
            // a 12:1 stream is a touchpad; 8:1, or no pixels, a wheel;
            // anything else, a wheel only if it comes in whole notches
            const touchpad = pixels > 0 && (Math.abs(angle - pixels * 12) < 1 || (Math.abs(angle - pixels * 8) >= 1 && angle % 120 !== 0));
            let dir;
            if (touchpad) {
                swipeEnd.restart();
                if (stepped)
                    return;
                swipe += w.angleDelta.y;
                // about 40 px of finger travel
                if (Math.abs(swipe) < 480)
                    return;
                dir = swipe > 0 ? -1 : 1;
                stepped = true;
            } else {
                // a high-resolution wheel sends notches in parts
                notches += w.angleDelta.y;
                if (Math.abs(notches) < 120)
                    return;
                dir = notches > 0 ? -1 : 1;
                notches = 0;
            }
            // with a special workspace open, through the specials instead
            // (down the list is next), the way the 3-finger swipe walks them
            if (root.inSpecial) {
                const n = root.specials.length;
                if (n > 1)
                    Hypr.toggleSpecial(root.specials[(root.specialIndex + dir + n) % n].name);
                return;
            }
            const sel = Config.bar.workspaces.showEmpty ? "r" : "e";
            Hypr.focusWorkspace(`${sel}${dir < 0 ? "-" : "+"}1`);
        }

        // no deltas for a moment: the swipe (and its glide) is over
        Timer {
            id: swipeEnd

            interval: 220
            onTriggered: {
                parent.swipe = 0;
                parent.stepped = false;
            }
        }
    }

    HoverHandler {
        onHoveredChanged: if (hovered && !root.wide)
            root.popouts.hoverOpen("", null)
    }

    component Cell: Item {
        id: cell

        property int wsId
        property HyprlandWorkspace ws
        property bool active
        property bool isSpecial: false
        property bool spare: false
        property string specialName
        property color specialTone: Colours.hazard

        readonly property int windows: ws?.toplevels?.values.length ?? 0
        readonly property bool occupied: windows > 0
        readonly property bool urgent: Hypr.callsFrom(ws)
        readonly property bool elsewhere: !Config.bar.workspaces.perMonitor && !!ws?.monitor && ws.monitor !== root.monitor
        readonly property color tone: isSpecial ? specialTone : urgent ? Colours.hazard : active ? Colours.accent : occupied ? (elsewhere ? Colours.overlay1 : Colours.coolant) : Colours.surface2
        property bool flash: true

        width: root.cellSize
        height: root.cellSize

        Timer {
            running: cell.urgent
            repeat: true
            interval: 520
            onTriggered: cell.flash = !cell.flash
            onRunningChanged: cell.flash = true
        }

        // an urgent cell flashes in a small window of its own (see Lift)
        Lift {
            anchors.fill: parent
            active: cell.urgent
            pad: Tokens.s(4)
            face: Component {
                Item {
                    HexCell {
                        anchors.fill: parent
                        hexSize: 0.92
                        color: cell.active ? Colours.alpha(cell.tone, 0.18) : cell.occupied ? Colours.alpha(cell.tone, 0.10) : "transparent"
                        borderColor: cell.urgent && !cell.flash ? Colours.surface2 : cell.spare ? Colours.alpha(cell.tone, 0.4) : cell.tone
                        borderWidth: cell.active ? 1.6 : 1.1
                        glow: cell.active ? Tokens.sf(7) : 0
                        glowStrength: 0.9
                        opacity: cell.elsewhere && !cell.active ? 0.6 : 1

                        Behavior on borderWidth {
                            Anim { duration: Tokens.anim.fast }
                        }
                    }

                    Txt {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: cell.occupied && Config.bar.workspaces.windowPips ? -Math.round(2 * root.cellSize / Tokens.s(34)) : 0
                        // special: the name's first two letters (SP, SY, S1), or + on the spare
                        text: cell.spare ? "+" : cell.isSpecial ? cell.specialName.slice(0, 2).toUpperCase() : cell.wsId
                        color: cell.active ? Colours.bright : cell.spare ? Colours.alpha(cell.tone, 0.6) : cell.isSpecial ? cell.tone : cell.occupied ? Colours.sky : Colours.engraving
                        font.pixelSize: Math.round((Tokens.font.small + 1) * root.cellSize / Tokens.s(34))
                        font.weight: Font.Bold
                    }

                    // a pip per window, like fuel pins
                    Row {
                        visible: cell.occupied && Config.bar.workspaces.windowPips
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: Math.round(Tokens.s(8) * root.cellSize / Tokens.s(34))
                        spacing: 2

                        Repeater {
                            model: Math.min(3, cell.windows)

                            Rectangle {
                                width: Tokens.s(3)
                                height: 2
                                color: cell.isSpecial ? cell.tone : cell.active ? Colours.accent : Colours.coolant
                            }
                        }
                    }
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                // open (or switch to) it; clicked while open, it closes
                if (cell.isSpecial)
                    Hypr.toggleSpecial(cell.specialName);
                else {
                    // a way out of a special workspace: a click on any
                    // ordinary one puts the special away first
                    if (root.special)
                        Hypr.toggleSpecial(Hypr.trimSpecial(root.special.name));
                    if (!cell.active)
                        Hypr.focusWorkspace(cell.wsId);
                }
            }
        }
    }
}
