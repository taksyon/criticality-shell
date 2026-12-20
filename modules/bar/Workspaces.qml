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
// On a wide bar (bar.width, `wide` from the bar) the cells grow with it and
// sit two to a row, an odd last one centred under the pair; the rail stands
// at the left of the active cell. A switch there sends a spark of current
// from the old cell to the new round the outside of the hexes between, as on
// a circuit board, and the rail lights where it lands.
Item {
    id: root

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
    readonly property int cellGap: wide ? Tokens.s(5) : 1
    // two abreast, clear of the rail at the plate's edge and between them
    // capped like the lamps, so a very wide bar leaves the SCRAM room
    readonly property int cellSize: wide ? Math.max(Tokens.s(34), Math.min(Tokens.s(52), Math.floor((Tokens.bar.inner - Tokens.s(6) * 2 - cellGap) / 2))) : Tokens.s(34)
    readonly property int perRow: wide ? 2 : 1
    readonly property real gridWidth: perRow * cellSize + (perRow - 1) * cellGap
    function gridHeight(n: int): real {
        const rows = Math.ceil(n / perRow);
        return rows > 0 ? rows * cellSize + (rows - 1) * cellGap : 0;
    }
    function cellX(i: int, n: int): real {
        if (perRow === 1)
            return 0;
        if (i === n - 1 && n % 2 === 1)
            return (cellSize + cellGap) / 2;
        return (i % 2) * (cellSize + cellGap);
    }
    function cellY(i: int): real {
        return Math.floor(i / perRow) * (cellSize + cellGap);
    }
    readonly property int activeIndex: ids.indexOf(activeId)

    // the special cells' drawer: 0 in, 1 out
    readonly property bool drawerWanted: specials.length > 0 && (!Config.bar.workspaces.tuckSpecials || !!special)
    property real drawer: 0
    // the drawer's full height: the hairline, then the cells
    readonly property real liveDrawerHeight: specialColumn.height + Tokens.s(11)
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
    property real baseHeight: column.height + Tokens.s(6) + Tokens.s(4)

    Behavior on baseHeight {
        Anim {}
    }

    implicitWidth: Tokens.bar.inner
    implicitHeight: baseHeight + drawerHeight * drawer

    Plate {
        anchors.fill: parent
        accent: Colours.accent
    }

    // the indicator rail
    Rectangle {
        id: rail

        property real railTop: 0
        property real railBottom: 0
        // where the special cell sits with the drawer out, so the rail
        // heads there while the drawer is still opening
        readonly property real targetTop: root.inSpecial ? drawerBox.y + Tokens.s(11) + root.cellY(root.specialIndex) + Tokens.s(4) : column.y + root.cellY(root.activeIndex) + Tokens.s(4)
        // on a wide bar, at the left of the active cell's column
        readonly property real targetX: !root.wide ? 2 : column.x - Tokens.s(4) + (root.inSpecial ? root.cellX(root.specialIndex, root.specials.length) : root.cellX(root.activeIndex, root.ids.length))

        // the rail is drawn on a coarse grid, so it jumps rather than glides
        // (counted from where it's going, so it comes to rest on the cell
        // whatever the cells' pitch)
        readonly property real step: Tokens.s(5)
        readonly property real shownTop: targetTop + Math.round((railTop - targetTop) / step) * step
        readonly property real shownBottom: Math.max(shownTop + 2, targetTop + Math.round((railBottom - targetTop) / step) * step)
        readonly property bool moving: topAnim.running || bottomAnim.running
        // re-rolled every few frames while moving; drives every glitch
        property real noise: 0
        property real noise2: 0

        visible: (root.inSpecial || (root.activeIndex >= 0 && !root.special)) && !spark.running
        x: targetX
        y: shownTop
        width: 2
        height: shownBottom - shownTop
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
            running: rail.moving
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
            const targetBottom = targetTop + root.cellSize - Tokens.s(4) * 2;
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
            if (root.wide) {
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
            // the end in the direction of travel leads
            topAnim.duration = down ? Tokens.anim.spatial * 1.6 : Tokens.anim.spatial;
            bottomAnim.duration = down ? Tokens.anim.spatial : Tokens.anim.spatial * 1.6;
            topAnim.to = targetTop;
            bottomAnim.to = targetBottom;
            topAnim.restart();
            bottomAnim.restart();
        }

        // where the rail last stood across, for the spark's start
        property real fromX: 0

        // on a wide bar a switch along a row moves only x, and one across
        // rows moves both: taken once, when both have settled
        onTargetTopChanged: root.wide ? Qt.callLater(rail.move) : move()
        onTargetXChanged: if (root.wide)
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

    // Wide bar: the switch as a pulse of current. From the side of the old
    // cell it runs round the outside of the hexes between, along their
    // edges, to the side of the new cell, where the rail lights. Hairline
    // traces lit up behind a bright head; nothing here is made visible or
    // animated outside a switch.
    Item {
        id: spark

        // the route's corners, root's coordinates
        property var pts: []
        property var lens: []
        property real total: 1
        property real progress: 0
        // the traces fade once the head has landed
        property real glow: 1
        readonly property bool running: run.running

        anchors.fill: parent
        visible: running
        // a route out of the drawer as it shuts stays on the plate
        clip: true

        // every hex on the plate, root's coordinates: the numbered cells
        // and, with the drawer out, the special ones where they come to rest
        function hexes(): var {
            const cs = root.cellSize;
            const out = [];
            for (let i = 0; i < root.ids.length; i++)
                out.push(Qt.point(column.x + root.cellX(i, root.ids.length) + cs / 2, column.y + root.cellY(i) + cs / 2));
            if (root.drawerWanted)
                for (let i = 0; i < root.specials.length; i++)
                    out.push(Qt.point(column.x + root.cellX(i, root.specials.length) + cs / 2, drawerBox.y + Tokens.s(11) + root.cellY(i) + cs / 2));
            return out;
        }

        // The route keeps to a track drawn just outside every hex: each
        // cell's outline pushed out a little, joined to its neighbours'
        // where two tracks come close. The shortest way along that from
        // the old rail to the new one, so the spark runs round the cells
        // in hexagon lines and never through one.
        function travel(x0: real, top0: real, bottom0: real, x1: real, top1: real, bottom1: real): void {
            const cs = root.cellSize;
            const pitch = cs + root.cellGap;
            const r = cs / 2 * 0.92;
            // the track's clearance: under half the gap between two tips
            const R = r + Math.max(1.5, Math.min(Tokens.s(3), (pitch - 2 * r) / 2));
            const keep = r * 0.9;
            const start = Qt.point(x0, (top0 + bottom0) / 2);
            const end = Qt.point(x1, (top1 + bottom1) / 2);
            // the cells it leaves and lands on stand where the rail says they
            // do, whatever the list makes of them mid-change
            const ends = [Qt.point(x0 + Tokens.s(4) + cs / 2, start.y), Qt.point(x1 + Tokens.s(4) + cs / 2, end.y)];
            const centres = hexes().filter(h => !ends.some(c => Math.hypot(h.x - c.x, h.y - c.y) < cs * 0.6));
            centres.push(ends[0]);
            if (Math.hypot(ends[0].x - ends[1].x, ends[0].y - ends[1].y) >= 1)
                centres.push(ends[1]);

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

            const from = add(start);
            const to = add(end);
            const owner = [-1, -1];
            for (let k = 0; k < centres.length; k++) {
                const c = centres[k];
                const first = nodes.length;
                // top, then clockwise; 4 and 5 are the left side
                for (let i = 0; i < 6; i++) {
                    const ang = (-90 + 60 * i) * Math.PI / 180;
                    add(Qt.point(c.x + R * Math.cos(ang), c.y + R * Math.sin(ang)));
                    owner.push(k);
                }
                for (let i = 0; i < 6; i++) {
                    const u = first + i, v = first + (i + 1) % 6;
                    if (!blocked(nodes[u], nodes[v], k))
                        join(u, v);
                }
                // the rail taps the middle of its cell's left side
                for (const [at, node] of [[start, from], [end, to]]) {
                    if (Math.abs(c.y - at.y) > 1 || Math.abs(c.x - cs / 2 - Tokens.s(4) - at.x) > 1)
                        continue;
                    const tap = add(Qt.point(c.x - R * Math.cos(Math.PI / 6), c.y));
                    owner.push(k);
                    join(tap, first + 4);
                    join(tap, first + 5);
                    join(node, tap);
                }
            }
            // Bridges where two cells' tracks come close, then the cheapest
            // way through. A long bridge costs several times its length, so
            // the route keeps to the hexes' lines and takes one only where
            // nothing else crosses (the gap down to the special cells).
            let dist = [];
            let prev = [];
            {
                for (let i = 2; i < nodes.length; i++) {
                    for (let j = i + 1; j < nodes.length; j++) {
                        if (owner[i] === owner[j])
                            continue;
                        const d = Math.hypot(nodes[i].x - nodes[j].x, nodes[i].y - nodes[j].y);
                        if (d < cs * 2 && !blocked(nodes[i], nodes[j], -1))
                            join(i, j, d < R * 0.8 ? 1 : 5);
                    }
                }

                // shortest way through
                dist = nodes.map(() => Infinity);
                prev = nodes.map(() => -1);
                const done = nodes.map(() => false);
                dist[from] = 0;
                for (;;) {
                    let u = -1;
                    for (let i = 0; i < nodes.length; i++)
                        if (!done[i] && dist[i] < Infinity && (u < 0 || dist[i] < dist[u]))
                            u = i;
                    if (u < 0 || u === to)
                        break;
                    done[u] = true;
                    for (const [v, d] of links[u]) {
                        if (dist[u] + d < dist[v]) {
                            dist[v] = dist[u] + d;
                            prev[v] = u;
                        }
                    }
                }
            }
            let p = [];
            if (dist[to] < Infinity) {
                for (let n = to; n >= 0; n = prev[n])
                    p.unshift(nodes[n]);
            } else {
                p = [start, end];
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
            // emptied first: the two are read together, and never out of step
            lens = [];
            pts = p;
            lens = l;
            total = t;
            // a longer way round takes a little longer, within reason
            dash.duration = Tokens.anim.spatial * Math.max(1.2, Math.min(2.2, t / (cs * 2.5)));
            run.restart();
        }
        // the head's place at a distance along the route
        function at(d: real): point {
            let left = d;
            for (let i = 0; i < lens.length; i++) {
                if (left <= lens[i] || i === lens.length - 1) {
                    const f = lens[i] > 0 ? Math.min(1, left / lens[i]) : 1;
                    const a = pts[i], b = pts[i + 1];
                    return Qt.point(a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f);
                }
                left -= lens[i];
            }
            return Qt.point(0, 0);
        }

        SequentialAnimation {
            id: run

            PropertyAction { target: spark; property: "glow"; value: 1 }
            NumberAnimation {
                id: dash

                target: spark
                property: "progress"
                from: 0
                to: 1
                duration: Tokens.anim.spatial * 1.4
                easing.type: Easing.InOutQuad
            }
            NumberAnimation {
                target: spark
                property: "glow"
                to: 0
                duration: Tokens.anim.fast
            }
            ScriptAction { script: lockOn.restart() }
        }

        // the traces, lit as far as the head has gone
        Repeater {
            model: spark.running ? spark.lens.length : 0

            Rectangle {
                required property int index

                readonly property point a: spark.pts[index]
                readonly property point b: spark.pts[index + 1]
                readonly property real before: spark.lens.slice(0, index).reduce((x, y) => x + y, 0)
                readonly property real lit: Math.max(0, Math.min(spark.lens[index], spark.progress * spark.total - before))

                visible: lit > 0
                x: a.x
                y: a.y - 1
                width: lit + 1
                height: 2
                antialiasing: true
                transform: Rotation {
                    origin.x: 0
                    origin.y: 1
                    angle: Math.atan2(b.y - a.y, b.x - a.x) * 180 / Math.PI
                }
                color: Colours.alpha(root.railTone, 0.55 * spark.glow)
            }
        }
        // the head: a bright block with a teal echo, stepping on the rail's grid
        Rectangle {
            readonly property point p: spark.at(spark.progress * spark.total)

            x: Math.round(p.x / 2) * 2 - 2
            y: Math.round(p.y / 2) * 2 - 2
            width: 6
            height: 6
            color: Colours.bright
            opacity: spark.progress < 1 ? 1 : 0
        }
        Rectangle {
            readonly property point p: spark.at(Math.max(0, spark.progress * spark.total - Tokens.s(10)))

            x: p.x - 1
            y: p.y - 1
            width: 4
            height: 4
            color: Colours.alpha(Colours.coolant, 0.75)
            opacity: spark.progress < 1 ? 1 : 0
        }
    }

    // the rail's glitches: a displaced teal echo of it, and a stray block
    // of signal left somewhere along the path
    Rectangle {
        visible: rail.visible && rail.moving && rail.noise > 0.3
        x: rail.x + (rail.noise2 > 0.5 ? 2 : -2)
        y: rail.shownTop + Math.round((rail.noise - 0.5) * 4) * rail.step
        width: 2
        height: Math.max(2, rail.height * (0.35 + rail.noise2 * 0.5))
        color: Colours.alpha(root.inSpecial ? Qt.lighter(root.railTone, 1.35) : Colours.coolant, 0.75)
    }
    Rectangle {
        visible: rail.visible && rail.moving && rail.noise2 < 0.45
        x: rail.x - (rail.noise > 0.6 ? 2 : 0)
        y: Math.round((rail.shownTop + (rail.noise - 0.5) * 3 * root.cellSize) / rail.step) * rail.step
        width: rail.noise > 0.6 ? 6 : 2
        height: rail.step
        color: Colours.alpha(root.railTone, 0.6)
    }

    // laid out by hand (cellX/cellY): a Grid can't centre an odd last cell
    Item {
        id: column

        y: Tokens.s(6)
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.gridWidth
        height: root.gridHeight(root.ids.length)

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
            Item {
                id: drawerBox

                y: column.y + column.height
                width: parent.width
                height: root.drawerHeight * root.drawer
                clip: true
                visible: root.drawer > 0

                Item {
                    // the drawer's contents, pulled out from under the numbered cells
                    y: -root.drawerHeight * (1 - root.drawer)
                    width: parent.width
                    height: root.drawerHeight

                    // a hairline between the numbered cells and the special ones
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: Tokens.s(5)
                        width: root.cellSize - Tokens.s(5) * 2
                        height: 1
                        color: Colours.edgeStrong
                    }

                    Item {
                        id: specialColumn

                        y: Tokens.s(11)
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: root.gridWidth
                        height: root.gridHeight(root.specials.length)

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

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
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

        onWheel: w => {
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
        readonly property bool urgent: !!ws?.urgent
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
