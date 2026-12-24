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

    // What is drawn this frame: the target in bands from its top to its
    // bottom, [{y, h, dx}], most of them where they belong, and the lines
    // of colour, [{x, y, w, cross}].
    property var bands: []
    property var lines: []
    // frames still to come
    property int ahead: 0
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
    // to a whole pixel of the screen, so that a band where it belongs is
    // drawn exactly as the target draws it
    function snap(v: real): real {
        return Math.round(v * dpr) / dpr;
    }
    function roll(): void {
        const w = target.width, h = target.height;
        // one torn band, now and then two
        const cuts = [];
        const count = Math.random() < 0.4 ? 2 : 1;
        for (let i = 0; i < count; i++) {
            const tall = Math.max(1 / dpr, snap(Tokens.s(3 + Math.random() * 9)));
            const top = snap(Math.random() * Math.max(0, h - tall));
            const dx = (Math.random() < 0.5 ? -1 : 1) * Math.max(1 / dpr, snap(shove * (0.4 + 0.6 * Math.random())));
            if (cuts.every(c => top >= c.y + c.h || top + tall <= c.y))
                cuts.push({
                    y: top,
                    h: tall,
                    dx: dx
                });
        }
        cuts.sort((a, b) => a.y - b.y);
        const list = [];
        let at = 0;
        for (const c of cuts) {
            if (c.y > at)
                list.push({
                    y: at,
                    h: c.y - at,
                    dx: 0
                });
            list.push(c);
            at = c.y + c.h;
        }
        if (at < h)
            list.push({
                y: at,
                h: h - at,
                dx: 0
            });
        bands = list;
        // a line of colour along a cut, part of the way across
        const marks = [];
        for (const c of cuts) {
            if (Math.random() < 0.7) {
                const len = Math.round(w * (0.12 + 0.3 * Math.random()));
                marks.push({
                    x: Math.round(Math.random() * (w - len)),
                    y: Math.random() < 0.5 ? c.y : c.y + c.h - 1 / dpr,
                    w: len,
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

            x: modelData.dx
            y: modelData.y
            width: root.width
            height: modelData.h
            sourceItem: root.target
            sourceRect: Qt.rect(0, modelData.y, root.width, modelData.h)
            textureSize: Qt.size(Math.max(1, Math.round(root.width * root.dpr)), Math.max(1, Math.round(modelData.h * root.dpr)))
            hideSource: true
            live: true
            smooth: false
        }
    }
    Repeater {
        model: root.lines

        Rectangle {
            required property var modelData

            x: modelData.x
            y: modelData.y
            width: modelData.w
            height: 1 / root.dpr
            color: Colours.alpha(modelData.cross ? root.crossTone : root.tone, 0.5)
        }
    }
}
