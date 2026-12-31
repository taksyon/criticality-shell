// services/FrameTools.qml
pragma Singleton

import QtQuick
import Quickshell
import qs.config

// How the tools in the frame show themselves (border.tools):
//
//   "slots"  a lit slot for each in the frame, shining softly at rest
//   "dark"   the same slots, unlit at rest: an edge wakes its slots while
//            the pointer is against it, and a slot lights by itself only
//            when what it opens wants looking at
//   "bay"    no slots: one service bay at mid-height of the tool edge,
//            marked by two seam ticks, which puts out a rail of labelled
//            keys with their readouts (modules/bay). Only a tool that
//            wants looking at shows in the frame, as a flag at its key's
//            place
//
// "dark" and "bay" keep the frame unlit while all is well (the dark
// cockpit rule), so nothing at the edge of the screen draws the eye from
// the window being worked in.
//
// Which tools, and in what order (border.toolsOrder, border.toolsHidden):
// the rail's keys in every way it shows, and with slots which of them
// has one. EDIT RAIL, a right click on the bay's rail, changes both
// through here.
Singleton {
    id: root

    // every tool there is, in the shell's own order
    readonly property var all: ["log", "assistant", "levels", "calc", "timer", "checklist"]
    // All of them in the order asked for: the names of border.toolsOrder
    // the shell knows, once each, then the rest in the shell's own order
    // (a tool gained since the list was written shows, last).
    readonly property var order: {
        const named = [];
        for (const k of Array.from(Config.border.toolsOrder))
            if (all.includes(k) && !named.includes(k))
                named.push(k);
        return named.concat(all.filter(k => !named.includes(k)));
    }
    readonly property var hidden: Array.from(Config.border.toolsHidden).filter(k => all.includes(k))
    // those in the frame, in order
    readonly property var shown: order.filter(k => !hidden.includes(k))

    function has(k: string): bool {
        return shown.includes(k);
    }

    // both keys at once: on the frame at once and into the file
    function put(order: var, hidden: var): void {
        Config.border.toolsOrder = order;
        Config.border.toolsHidden = hidden;
        ShellJson.putAll({
            "border.toolsOrder": order,
            "border.toolsHidden": hidden
        });
    }
    // a tool put in the frame or taken out of it
    function setShown(k: string, on: bool): void {
        if (!all.includes(k) || on === has(k))
            return;
        put(order, on ? hidden.filter(h => h !== k) : hidden.concat([k]));
    }
    // a tool a place up (-1) or down (1) among those shown
    function shift(k: string, by: int): void {
        const at = shown.indexOf(k), to = at + by;
        if (at < 0 || to < 0 || to >= shown.length)
            return;
        const list = Array.from(order);
        const a = list.indexOf(k), b = list.indexOf(shown[to]);
        list[a] = list[b];
        list[b] = k;
        put(list, hidden);
    }
    // the shell's own: all six, in its order
    function toDefaults(): void {
        put(Array.from(all), []);
    }
    readonly property bool asShipped: order.join() === all.join() && hidden.length === 0

    readonly property string mode: ["slots", "dark", "bay"].includes(Config.border.tools) ? Config.border.tools : "slots"
    // unlit at rest
    readonly property bool dark: mode !== "slots"
    readonly property bool bay: mode === "bay"
    // ms the pointer rests against an edge before it wakes, or the bay's
    // rail comes out
    readonly property int dwell: Math.max(0, Config.border.toolsDwell)
}
