// services/PickMode.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Criticality
import qs.config

// THE PICK MODE: point at anything the shell draws and read what it is
// called in the code, to name it by in a work order. While `on`, an
// outline follows the pointer over the shell's own surfaces (the frame
// window with the bar and every plate, and the windows of the shell's apps
// in this process), a press holds what it is on, and a card says its type,
// the file and line it is written at, its id, and the named things it lies
// in (modules/pick draws all of it). Nothing under the pointer is pressed
// or hovered meanwhile: the plugin's ItemNamer takes the pointer from every
// window but the picker's own.
//
//   crit-shell ipc call pick toggle | on | off
//   crit-shell ipc call pick at <x> <y> <window>   what is at a point
//   crit-shell ipc call pick held                  what is held
//
// Off, nothing of it is there: the namer, its filter and the windows of
// modules/pick are made as the mode comes on and go with it.
//
// What is picked is the topmost thing at the pointer that draws something
// itself (ItemNamer says how that is told). The things it lies in are the
// ones with a name of their own: a type from one of the shell's files, an
// id or an objectName. What only lays others out, unnamed, is passed over.
Singleton {
    id: root

    property bool on: false
    readonly property ItemNamer eye: watch.item
    // what the pointer is on, and where that is in its window
    readonly property Item under: eye?.under ?? null
    property var underSpot: null
    // what a press held, what is known of it and of the things it lies
    // in ([{ item, facts }], the nearest first), and its window's name
    property Item held: null
    property var facts: null
    property var chain: []
    property string windowName: ""
    property var heldSpot: null
    // what was stepped out of, the last first: the way back in
    property var inner: []
    // a line of the card under the pointer: its item is outlined
    property Item peeked: null
    // the picker's own windows, one a screen (modules/pick/PickPanes.qml):
    // the frame's focus grab lets a press on them be
    property var panes: []
    // the text just went to the clipboard (the card says so a moment)
    property bool copied: false

    function toggle(): void {
        on = !on;
    }

    onOnChanged: {
        if (on)
            return;
        held = null;
        peeked = null;
        inner = [];
        copied = false;
    }

    // where an item is: { rect, fills, screen, top }. `fills`: its window
    // covers its screen, so the place is the screen's too, and the mark is
    // drawn in the picker's own window; else in the item's, under `top`.
    function spot(item: Item): var {
        if (!item || !eye)
            return null;
        const f = eye.describe(item);
        return {
            rect: eye.placeOf(item),
            fills: f.fills === true,
            screen: f.screen ?? "",
            top: eye.topOf(item)
        };
    }
    function again(s: var, item: Item): var {
        if (!s || !item || !eye)
            return null;
        const r = eye.placeOf(item);
        const was = s.rect;
        return r.x === was.x && r.y === was.y && r.width === was.width && r.height === was.height ? s : Object.assign({}, s, {
            rect: r
        });
    }

    readonly property Item marked: peeked ?? under
    onMarkedChanged: underSpot = spot(marked)
    onHeldChanged: {
        heldSpot = spot(held);
        if (!held) {
            facts = null;
            chain = [];
            windowName = "";
            peeked = null;
            return;
        }
        facts = eye.describe(held);
        chain = eye.within(held).map(i => ({
                    item: i,
                    facts: eye.describe(i)
                }));
        windowName = eye.windowName(eye.windowOf(held));
        heldRoom = roomOf();
        copied = false;
    }

    // What the card keeps clear of: the plate or panel the thing held is
    // part of, so far as that can be told. The furthest out of the things
    // it lies in before one that takes up much of its window (a plate's
    // own item is as big as the screen).
    property rect heldRoom
    function roomOf(): rect {
        let room = eye.placeOf(held);
        const top = eye.topOf(held);
        const most = (top?.width ?? 0) * (top?.height ?? 0) * 0.4;
        for (const c of chain) {
            const r = c.item ? eye.placeOf(c.item) : Qt.rect(0, 0, 0, 0);
            if (r.width <= 0 || r.height <= 0)
                continue;
            if (r.width * r.height > most)
                break;
            room = r;
        }
        return room;
    }

    function hold(item: Item): void {
        inner = [];
        held = item;
    }
    // out to the i-th of the things it lies in (0: the nearest)
    function stepOut(i: int): void {
        const to = chain[i]?.item ?? null;
        if (!to || !held)
            return;
        inner = [held, ...chain.slice(0, i).map(c => c.item), ...inner];
        held = to;
    }
    // and back in, to what was stepped out of last
    function stepIn(): void {
        const back = inner.find(i => i);
        if (!back)
            return;
        const rest = inner.slice(inner.indexOf(back) + 1);
        held = back;
        inner = rest;
    }

    // A key pressed while the mode is on: Escape leaves, and with the
    // keyboard taken (tools.pickKeys) C copies, W hangs the order, Up or
    // Backspace steps out and Down back in. Says whether it was one of
    // them.
    function key(key: int): bool {
        if (key === Qt.Key_Escape)
            on = false;
        else if (key === Qt.Key_C)
            copy();
        else if (key === Qt.Key_W)
            order();
        else if (key === Qt.Key_Up || key === Qt.Key_Backspace)
            stepOut(0);
        else if (key === Qt.Key_Down)
            stepIn();
        else
            return false;
        return true;
    }

    // The sounds a thing is written to make (ItemNamer.sounds): its own,
    // or with none of its own those of the nearest thing it lies in that
    // has any, `of` then saying which (a key's legend makes none; the key
    // does). { names, of }
    function sounds(f: var, outer: var): var {
        if ((f?.sounds ?? []).length > 0)
            return {
                names: f.sounds,
                of: ""
            };
        const near = (outer ?? []).find(o => (o?.sounds ?? []).length > 0);
        return {
            names: near?.sounds ?? [],
            of: near ? near.type + (near.id ? " id " + near.id : "") : ""
        };
    }

    // a thing's line: `Key id reset (modules/x/X.qml:42)`
    function line(f: var): string {
        if (!f)
            return "";
        const where = f.file ? " (" + f.file + (f.line > 0 ? ":" + f.line : "") + ")" : "";
        return f.type + (f.id ? " id " + f.id : "") + where;
    }
    // all that is known of what is held, as plain text for a work order
    function text(): string {
        return described(facts, chain.map(c => c.facts), windowName);
    }
    function described(f: var, outer: var, win: string): string {
        if (!f)
            return "";
        const out = [[line(f), ...outer.map(line), win].filter(s => s !== "").join(" > ")];
        out.push("type: " + f.type + (f.typeFile ? " (" + f.typeFile + ")" : ""));
        if (f.id)
            out.push("id: " + f.id);
        if (f.objectName)
            out.push("objectName: " + f.objectName);
        if (f.text)
            out.push("says: \"" + f.text + "\"");
        const heard = sounds(f, outer);
        if (heard.names.length > 0)
            out.push("sounds: " + heard.names.join(", ") + (heard.of ? " (of " + heard.of + ")" : ""));
        out.push(`size: ${f.width} x ${f.height} at ${f.x}, ${f.y}` + (win ? " in " + win : ""));
        return out.join("\n");
    }

    function copy(): void {
        if (!facts)
            return;
        Quickshell.execDetached(["wl-copy", "--", text()]);
        Sounds.over("copy");
        copied = true;
        said.restart();
    }
    Timer {
        id: said

        interval: 1600
        onTriggered: root.copied = false
    }

    // A work order hung with all of it as its description, and the shift
    // log opened on it with its title to finish. The mode goes: the keys
    // are wanted there. Says what came of it.
    property string toFinish: ""
    function order(): string {
        if (!facts)
            return "nothing held";
        const no = ShiftLog.refused();
        if (no)
            return no;
        const where = facts.file ? " (" + facts.file.replace(/^.*\//, "") + (facts.line > 0 ? ":" + facts.line : "") + ")" : "";
        const title = facts.type + where + ":";
        const before = ShiftLog.orders.length;
        if (!ShiftLog.addOrder(title, "normal", text()))
            return "no work order hung";
        const made = ShiftLog.orders.length > before ? ShiftLog.orders[0] : null;
        on = false;
        if (made) {
            toFinish = made.id;
            ShiftLog.seek(made.id);
            Qt.callLater(root.finish);
        }
        return "work order hung: " + title;
    }
    // its card open to be written on, once the window's pane is there
    function finish(): void {
        if (toFinish === "" || !ShiftLog.pane)
            return;
        const o = ShiftLog.orders.find(x => x.id === toFinish);
        toFinish = "";
        if (o)
            ShiftLog.pane.beginFresh(o);
    }
    Connections {
        target: root.toFinish !== "" ? ShiftLog : null

        function onPaneChanged(): void {
            Qt.callLater(root.finish);
        }
    }

    LazyLoader {
        id: watch

        active: root.on

        ItemNamer {
            tree: Quickshell.shellDir
            watching: true
            onMoved: {
                root.underSpot = root.again(root.underSpot, root.marked);
                root.heldSpot = root.again(root.heldSpot, root.held);
            }
            // the left button holds what it is on; the right one lets go
            // of it, and with nothing held leaves the mode
            onPressed: (item, button) => {
                if (button === Qt.RightButton) {
                    if (root.held)
                        root.held = null;
                    else
                        root.on = false;
                } else if (button === Qt.LeftButton && item) {
                    root.hold(item);
                    Sounds.play("tick");
                }
            }
            // (a panel or window of the shell's had the keyboard)
            allKeys: Config.tools.pickKeys
            onKeyed: key => root.key(key)
        }
    }

    // what is at a point, with a namer of its own while the mode is off
    Component {
        id: once

        ItemNamer {
            tree: Quickshell.shellDir
        }
    }
    function at(x: real, y: real, window: string): string {
        const namer = eye ?? once.createObject(root);
        try {
            const win = namer.windowNamed(window || "ContentWindow", Hyprland.focusedMonitor?.name ?? "");
            if (!win)
                return "no window of the shell's is called " + (window || "ContentWindow");
            const item = namer.at(win, x, y);
            if (!item)
                return "nothing drawn there";
            return described(namer.describe(item), namer.within(item).map(i => namer.describe(i)), namer.windowName(win));
        } finally {
            if (namer !== eye)
                namer.destroy();
        }
    }

    IpcHandler {
        target: "pick"

        // the pick mode: an outline follows the pointer over the shell's
        // own surfaces, and a press says what the thing is called in the
        // code (Escape, a right press or this again leaves it)
        function toggle(): void {
            root.toggle();
        }
        function on(): void {
            root.on = true;
        }
        function off(): void {
            root.on = false;
        }
        // what is drawn at a point of a window of the shell's, as the
        // card would say it: its type, file and line, the things it lies
        // in, id and size. The window by its title ("SHIFT LOG"), or ""
        // for the frame (the bar and every plate), where a point is the
        // screen's: pick at 40 300 ""
        function at(x: int, y: int, window: string): string {
            return root.at(x, y, window);
        }
        // what the pick mode holds, as its card says it
        function held(): string {
            return root.facts ? root.text() : root.on ? "nothing held" : "the pick mode is off";
        }
    }

    // bind with hl.dsp.global("criticality:pick")
    GlobalShortcut {
        appid: "criticality"
        name: "pick"
        description: "The pick mode: what a thing on the screen is called in the code"
        onPressed: root.toggle()
    }
}
