// services/Zoom.qml
pragma Singleton

import QtQuick
import Quickshell
import qs.config

// The zoom of each app window, as a browser zooms a page: a factor the
// window's whole content is laid out at and drawn by (components/AppWindow.qml
// does the drawing), changed with Ctrl and plus, minus or 0 in the window,
// and kept by window in
// $XDG_STATE_HOME/criticality/zoom.json ({"settings": 1.25}) across
// restarts. A window is known by its app's key; a
// window with no app by its title (the tool rack's) or a name of its own
// (the file picker's, whose title is numbered). A touchpad pinch is none
// of this: it only magnifies the picture (components/PinchLens.qml), and is
// not kept.
Singleton {
    id: root

    // the factors that are not 1, by window
    property var factors: ({})
    // how many windows and plates a pinch magnifies now, and how many of
    // them are plates of the frame
    property int lenses: 0
    property int framed: 0
    // some window is zoomed: text in the shell's windows is drawn from
    // outlines while one is (components/Txt.qml), as type drawn for the
    // screen's pixels goes soft when it is magnified
    readonly property bool any: lenses > 0 || Object.keys(factors).length > 0
    // the pinches of the parts that zoom by themselves, in whatever window
    // each is (components/OwnPinch.qml puts itself here)
    property var ownPinches: []
    // the windows open now, by key: for the rig, which has no other way
    // into a window of its own
    property var open: ({})

    // the bounds, and the stops Ctrl and plus or minus go along (a
    // browser's)
    readonly property real least: 0.5
    readonly property real most: 3
    readonly property list<real> stops: [0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3]

    // How text is drawn where `item` is: for the screen's pixels, or from
    // outlines in a zoomed app window, where type for the pixels would be
    // magnified soft (both are set the same width, so no line breaks anew).
    // Every text item an app window can hold takes its renderType from here
    // (`renderType: Zoom.renderType(id)`), so that a selection drawn over
    // text (the assistant's) matches the text it covers. `any` first: while
    // no window is zoomed, no item looks up its window. An app window is
    // known by its `appZoom`: other windows have a `zoom` of their own (the
    // lens's, the map's, the cheat sheet's). A plate is only a part of
    // its window, so what is on one goes by the plate's own lens; and the
    // editor, zoomed where it is a guest (EditorSeat), by one of its own.
    function renderType(item: Item): int {
        if (!any || !item)
            return Text.NativeRendering;
        const w = item.QsWindow.window;
        const larger = (w?.appZoom ?? 1) !== 1 || (w?.appZoom !== undefined && w.magnified === true) || framedLens(item)?.on === true;
        return larger ? Text.CurveRendering : Text.NativeRendering;
    }
    // The lens of the plate `item` is on (the plate's stage names it,
    // `framedLens`), or null. Only looked for while one is magnified: it
    // is a walk up through all the item is in.
    function framedLens(item: var): var {
        if (framed > 0)
            for (let p = item; p; p = p.parent)
                if (p.framedLens !== undefined)
                    return p.framedLens;
        return null;
    }
    // The colour of a TextEdit's text, wherever its renderType is from here
    // (`color: Zoom.ink(id, ...)`). A TextEdit keeps the letters it has
    // drawn when only its render type changes, and a pinch, which lays
    // nothing out again, changes nothing else: they were magnified as a
    // picture until something was typed. A colour of its own makes it draw
    // all of them again, so text from outlines has one, a hair (nothing a
    // screen can show) less than solid. A TextInput and a Text draw theirs
    // again by themselves.
    function ink(edit: Item, colour: color): color {
        return edit.renderType === TextEdit.NativeRendering ? colour : Qt.rgba(colour.r, colour.g, colour.b, colour.a * 0.9999);
    }
    // How large the picture of an item C++ paints (line numbers, a
    // terminal) is where `item` is (`textureSize: Zoom.texture(id)`): as
    // large as it is seen, or it would be magnified as it is. Nothing asked
    // (its own size) while no window is zoomed. A pinch goes by a few steps
    // of it, each painted once and drawn a little smaller, and a large item
    // stops at some megapixels: a terminal paints all of itself each time.
    function texture(item: Item): size {
        const w = any && item ? item.QsWindow.window : null;
        const power = (w?.appZoom === undefined ? 1 : w.lens?.power ?? 1) * (framedLens(item)?.power ?? 1);
        const larger = (w?.appZoom ?? 1) * ([1, 1.5, 2, 3, 4].find(s => s >= power) ?? 5);
        const width = item?.width ?? 0, height = item?.height ?? 0;
        if (larger === 1 || width < 1 || height < 1)
            return Qt.size(0, 0);
        const drawn = Math.min(larger, Math.max(1, Math.sqrt(6e6 / (width * height))));
        return Qt.size(Math.round(width * drawn), Math.round(height * drawn));
    }
    // A pinch at `at`, in the window `win`, is over a part with a pinch of
    // its own: the window leaves it alone. (Asked once, as a pinch begins.)
    function pinchTaken(win: var, at: point): bool {
        return ownPinches.some(p => p.covers(win, at));
    }
    function factor(key: string): real {
        return factors[key] ?? 1;
    }
    // A factor for the window, held to the bounds and to a whole percent.
    // Near 1 is 1 (where the type is the screen's own again).
    function set(key: string, z: real): void {
        if (key === "" || !Number.isFinite(z))
            return;
        let f = Math.round(Math.max(least, Math.min(most, z)) * 100) / 100;
        if (Math.abs(f - 1) < 0.03)
            f = 1;
        if (f === factor(key))
            return;
        const all = Object.assign({}, factors);
        if (f === 1)
            delete all[key];
        else
            all[key] = f;
        factors = all;
        // (the file is the core's to write: an app's change comes back
        // from there, the same)
        if (Role.app) {
            asked = key;
            askLater.restart();
        } else if (store.canWrite())
            store.save(factors);
    }
    // the next stop in (dir 1) or out (-1) from where the window is
    function step(key: string, dir: int): void {
        const z = factor(key);
        const next = dir > 0 ? stops.find(s => s > z + 0.005) : stops.slice().reverse().find(s => s < z - 0.005);
        set(key, next ?? z);
    }
    function enter(key: string, win: QtObject): void {
        const all = Object.assign({}, open);
        all[key] = win;
        open = all;
    }
    function leave(key: string, win: QtObject): void {
        if (open[key] !== win)
            return;
        const all = Object.assign({}, open);
        delete all[key];
        open = all;
    }

    // what the file holds, kept to factors in the bounds
    function takeFile(json: var): void {
        const out = {};
        if (json && typeof json === "object")
            for (const k in json) {
                const f = Number(json[k]);
                if (Number.isFinite(f) && f >= least && f <= most && f !== 1)
                    out[k] = Math.round(f * 100) / 100;
            }
        factors = out;
    }

    // an app process's change handed to the core, once it rests
    property string asked: ""
    Timer {
        id: askLater

        interval: 400
        onTriggered: CoreLink.tell("zoom", {
            factor: root.factor(root.asked)
        })
    }

    StateFile {
        id: store

        name: "zoom.json"
        tag: "zoom"
        // Ctrl held on plus saves on every stop: written once it rests
        delay: 400
        onTaken: value => root.takeFile(value)
    }
}
