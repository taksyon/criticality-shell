// components/Tear.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// A display coming on with its scan out of step: for a few frames a band
// or two of `target` is drawn a few px to one side (a tear), with a thin
// line of colour along the cut, and then it holds clean. Nothing dims: it
// is for where PowerOn's drop-out is too much. hit() is one such frame,
// for a lock. Put it beside `target` under the same parent, after it.
Item {
    id: root

    property Item target
    property color tone: Colours.accent
    property color crossTone: Colours.coolant
    // how many frames a run lasts (a frame is 33 ms)
    property int frames: 4
    // the most a band is pushed aside, in px
    property real shove: Tokens.s(4)
    // how much of the target is on show, down from its top, in px: a band
    // is torn only where it can be seen. Under 0, all of it.
    property real seen: -1

    // What is drawn this frame, in whole pixels of the screen (rows and
    // columns from `grid`'s corner), so that a band left where it belongs
    // is drawn exactly as the target draws it: the target in bands from
    // its top to its bottom, [{row, rows, dx}], and the lines of colour,
    // [{col, row, cols, cross}].
    property var bands: []
    property var lines: []
    // The target's corner is seldom on a pixel of the screen: the grid
    // starts at the pixel that holds it, `ox` and `oy` px up and left of
    // it, and is `cols` wide.
    property real ox: 0
    property real oy: 0
    property int cols: 1
    // frames still to come, and how many runs there have been
    property int ahead: 0
    property int runs: 0
    readonly property bool active: ahead > 0
    readonly property real dpr: QsWindow.window?.devicePixelRatio ?? 1

    function restart(): void {
        run(frames);
    }
    function hit(): void {
        run(1);
    }
    function run(count: int): void {
        if (!target || target.width <= 0 || target.height <= 0 || Tokens.anim.speed <= 0)
            return;
        runs += 1;
        ahead = count;
        roll();
        ticker.restart();
    }
    function clear(): void {
        ticker.stop();
        ahead = 0;
        bands = [];
        lines = [];
    }
    function roll(): void {
        const at = target.mapToItem(null, 0, 0);
        ox = at.x - Math.floor(at.x * dpr + 0.001) / dpr;
        oy = at.y - Math.floor(at.y * dpr + 0.001) / dpr;
        cols = Math.max(1, Math.ceil((target.width + ox) * dpr - 0.001));
        const all = Math.max(1, Math.ceil((target.height + oy) * dpr - 0.001));
        // the rows a band may be torn in
        const open = seen < 0 ? all : Math.min(all, Math.floor((seen + oy) * dpr));
        // one torn band, now and then two
        const cuts = [];
        const count = Math.random() < 0.4 ? 2 : 1;
        for (let i = 0; i < count; i++) {
            const rows = Math.max(1, Math.round(Tokens.s(3 + Math.random() * 9) * dpr));
            if (rows > open)
                continue;
            const row = Math.floor(Math.random() * (open - rows + 1));
            const dx = (Math.random() < 0.5 ? -1 : 1) * Math.max(1, Math.round(shove * (0.4 + 0.6 * Math.random()) * dpr));
            if (cuts.every(c => row >= c.row + c.rows || row + rows <= c.row))
                cuts.push({
                    row: row,
                    rows: rows,
                    dx: dx
                });
        }
        // nowhere to tear this frame: the target is left to draw itself
        if (cuts.length === 0) {
            bands = [];
            lines = [];
            return;
        }
        cuts.sort((a, b) => a.row - b.row);
        const list = [];
        let next = 0;
        for (const c of cuts) {
            if (c.row > next)
                list.push({
                    row: next,
                    rows: c.row - next,
                    dx: 0
                });
            list.push(c);
            next = c.row + c.rows;
        }
        if (next < all)
            list.push({
                row: next,
                rows: all - next,
                dx: 0
            });
        bands = list;
        // a line of colour along a cut, part of the way across
        const marks = [];
        for (const c of cuts) {
            if (Math.random() < 0.7) {
                const len = Math.round(cols * (0.12 + 0.3 * Math.random()));
                marks.push({
                    col: Math.round(Math.random() * (cols - len)),
                    row: Math.random() < 0.5 ? c.row : c.row + c.rows - 1,
                    cols: len,
                    cross: Math.random() < 0.4
                });
            }
        }
        lines = marks;
    }

    anchors.fill: target
    visible: active

    Timer {
        id: ticker

        interval: 33
        repeat: true
        onTriggered: {
            root.ahead -= 1;
            if (root.ahead > 0)
                root.roll();
            else
                root.clear();
        }
    }

    // the target, drawn here in its bands while it is hidden itself
    Repeater {
        model: root.bands

        ShaderEffectSource {
            required property var modelData

            x: modelData.dx / root.dpr - root.ox
            y: modelData.row / root.dpr - root.oy
            width: root.cols / root.dpr
            height: modelData.rows / root.dpr
            sourceItem: root.target
            sourceRect: Qt.rect(-root.ox, modelData.row / root.dpr - root.oy, root.cols / root.dpr, modelData.rows / root.dpr)
            textureSize: Qt.size(root.cols, modelData.rows)
            hideSource: true
            live: true
            smooth: false
        }
    }
    Repeater {
        model: root.lines

        Rectangle {
            required property var modelData

            x: modelData.col / root.dpr - root.ox
            y: modelData.row / root.dpr - root.oy
            width: modelData.cols / root.dpr
            height: 1 / root.dpr
            color: Colours.alpha(modelData.cross ? root.crossTone : root.tone, 0.5)
        }
    }
}
