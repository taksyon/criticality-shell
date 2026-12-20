// modules/fuelmap/FuelMapWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.config
import qs.services
import qs.components

// FUEL MAP: the workspaces zoomed out to a line of cards on the focused
// screen, as the bar's fuel cells are a line of them. The screen draws
// back into the card of the workspace it shows, among the others; under
// each card the programs on that workspace, each in its own colour (the
// same on every card, and on the windows drawn in the card at their
// places). The four-finger swipe up draws it out of the screen as the
// fingers go up (and back into it as they come down), and the same
// fingers run along the line (services/FuelMap): the card they are on
// grows and the one they leave shrinks back, and the line leans into the
// card picked. Letting go zooms into that card, which goes to that
// workspace, or, brought back down first, into the one you were on.
// Opened by hand: the arrows, a click or a tap pick and go, Enter goes,
// Escape or a click off the cards zooms back into the workspace you were
// on.
PanelWindow {
    id: root

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property real monW: Math.max(1, monitor ? monitor.width / (monitor.scale || 1) : width)
    readonly property real monH: Math.max(1, monitor ? monitor.height / (monitor.scale || 1) : height)
    readonly property bool turned: (monitor?.lastIpcObject?.transform ?? 0) % 2 === 1
    // the card: the screen in small
    readonly property real cardW: Tokens.s(340)
    readonly property real cardH: Math.round(cardW * (turned ? monW / monH : monH / monW))
    readonly property real pitch: cardW + Tokens.s(44)

    // the workspaces on the line: 1 up to the last there is, and at least
    // as many as the bar shows at a time
    readonly property int here: Hypr.focusedWorkspace?.id ?? 1
    readonly property int count: {
        let most = Math.max(1, Config.bar.workspaces.shown, here);
        for (const ws of Hyprland.workspaces.values)
            if (ws.id > 0)
                most = Math.max(most, ws.id);
        return most;
    }

    // every window, by workspace id: {cls, name, title, x, y, w, h,
    // floating, top} with the place as shares of its screen, and the
    // toplevel for its picture
    property var windows: ({})
    property bool loaded: false

    // where along the line it is, in cards from the first (0 is
    // workspace 1); it runs freely under the fingers, and settles on a
    // card to go there
    property real at: 0
    // the card it opened on, which the fingers run on from
    property real start: 0
    readonly property int picked: Math.max(0, Math.min(count - 1, Math.round(at)))
    // where the line is drawn: at the card picked, leaning a little the way
    // the fingers go on, and gliding to the next as it is picked
    property real view: picked + (at - picked) * 0.35
    property bool placed: false
    Behavior on view {
        enabled: root.placed

        NumberAnimation {
            duration: 160 * Tokens.anim.speed
            easing.type: Easing.OutCubic
        }
    }
    // opened by the fingers: the zoom is theirs until they let go
    property bool fingered: false
    // brought most of the way back down, letting go changes nothing: the
    // line leans back onto the card you are on as they come down, so it
    // is that card it would go back into (`aimed`)
    property real lean: FuelMap.steered && fingered ? Math.max(0, Math.min(1, (FuelMap.rise - 0.35) / 0.3)) : 1
    Behavior on lean {
        enabled: root.placed

        NumberAnimation {
            duration: 160 * Tokens.anim.speed
            easing.type: Easing.OutCubic
        }
    }
    readonly property real drawn: start + (view - start) * lean
    readonly property int aimed: lean >= 0.5 ? picked : Math.round(start)
    // the line at that card: 0 the screen itself, 1 zoomed out to the line
    property real zoom: 0
    property bool leaving: false

    function pick(i: int): void {
        if (!leaving)
            at = Math.max(0, Math.min(count - 1, i));
    }
    function go(i: int): void {
        if (leaving)
            return;
        leaving = true;
        const to = Math.max(0, Math.min(count - 1, Math.round(i)));
        settle.to = to;
        land.restart();
        if (to + 1 !== here)
            Hypr.focusWorkspace(to + 1);
    }
    function back(): void {
        go(here - 1);
    }

    // the programs' colours: each its own, the same everywhere
    readonly property list<color> tones: [Colours.teal, Colours.yellow, Colours.blue, Colours.green, Colours.peach, Colours.mauve, Colours.sky, Colours.pink, Colours.rosewater, Colours.sapphire]
    function toneOf(cls: string): color {
        let h = 0;
        for (let i = 0; i < cls.length; i++)
            h = (h * 31 + cls.charCodeAt(i)) >>> 0;
        return tones[h % tones.length];
    }
    function nameOf(cls: string, title: string): string {
        if (cls === "org.quickshell" && title)
            return title.toUpperCase();
        const entry = DesktopEntries.heuristicLookup(cls);
        return (entry?.name || cls.split(".").pop() || "WINDOW").toUpperCase();
    }

    function take(text: string): void {
        let list = [];
        try {
            list = JSON.parse(text);
        } catch (e) {
            Logger.warn("fuelmap", `can't read hyprctl clients: ${e}`);
        }
        const mons = {};
        for (const m of Hyprland.monitors.values)
            mons[m.id] = m;
        const tops = Hyprland.toplevels.values;
        const out = {};
        for (const c of list) {
            const id = c.workspace?.id ?? 0;
            if (id <= 0 || c.mapped === false || c.hidden)
                continue;
            const m = mons[c.monitor];
            const mw = m ? m.width / (m.scale || 1) : monW;
            const mh = m ? m.height / (m.scale || 1) : monH;
            const cls = c.class || c.initialClass || "";
            (out[id] = out[id] ?? []).push({
                cls: cls,
                name: nameOf(cls, c.title || ""),
                title: c.title || "",
                x: ((c.at?.[0] ?? 0) - (m?.x ?? 0)) / mw,
                y: ((c.at?.[1] ?? 0) - (m?.y ?? 0)) / mh,
                w: (c.size?.[0] ?? 0) / mw,
                h: (c.size?.[1] ?? 0) / mh,
                floating: !!c.floating,
                top: tops.find(t => "0x" + t.address === c.address || t.address === c.address) ?? null
            });
        }
        windows = out;
        loaded = true;
    }

    Process {
        running: true
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            onStreamFinished: root.take(text)
        }
        onExited: code => {
            if (code !== 0 && !root.loaded)
                root.take("[]");
        }
    }

    // out of the screen and into the line, at once (or, for a swipe let go
    // before this was here, into the card it picked)
    Component.onCompleted: {
        start = here - 1;
        at = start + (FuelMap.steered || FuelMap.landing ? FuelMap.drift : 0);
        fingered = FuelMap.steered;
        if (fingered)
            zoom = FuelMap.rise;
        else
            zoomOut.start();
        if (FuelMap.landing)
            go(picked);
        placed = true;
    }

    NumberAnimation {
        id: zoomOut

        target: root
        property: "zoom"
        to: 1
        duration: 320 * Tokens.anim.speed
        easing.type: Easing.OutCubic
    }
    // onto the card picked, then into it
    SequentialAnimation {
        id: land

        NumberAnimation {
            id: settle

            target: root
            property: "at"
            duration: 160 * Tokens.anim.speed
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: root
            property: "zoom"
            to: 0
            duration: 300 * Tokens.anim.speed
            easing.type: Easing.InOutCubic
        }
        ScriptAction {
            script: FuelMap.close()
        }
    }

    // the fingers run along the line, from the card it opened on
    Connections {
        target: FuelMap

        function onDriftChanged(): void {
            if (FuelMap.steered)
                root.pick(root.start + FuelMap.drift);
        }
        function onRiseChanged(): void {
            if (FuelMap.steered && root.fingered && !root.leaving)
                root.zoom = FuelMap.rise;
        }
        function onLanded(back: bool): void {
            if (back) {
                root.back();
                return;
            }
            root.pick(root.start + FuelMap.drift);
            root.go(root.picked);
        }
    }

    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "criticality-fuelmap"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    Rectangle {
        anchors.fill: parent
        color: Colours.background
        opacity: 0.9 * root.zoom
    }

    // a click off the cards goes back
    MouseArea {
        anchors.fill: parent
        onClicked: root.back()
        onWheel: wheel => {
            const d = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : -wheel.angleDelta.x;
            if (d !== 0)
                root.pick(root.picked + (d < 0 ? 1 : -1));
        }
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape)
                root.back();
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)
                root.go(root.picked);
            else if (event.key === Qt.Key_Right || event.key === Qt.Key_L || event.key === Qt.Key_Tab)
                root.pick(root.picked + 1);
            else if (event.key === Qt.Key_Left || event.key === Qt.Key_H || event.key === Qt.Key_Backtab)
                root.pick(root.picked - 1);
            else if (event.key === Qt.Key_Home)
                root.pick(0);
            else if (event.key === Qt.Key_End)
                root.pick(root.count - 1);
            else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9)
                root.go(event.key - Qt.Key_1);
            else
                return;
            event.accepted = true;
        }
    }

    // FUEL MAP ........................ 3 OF 6
    Txt {
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.height / 2 - root.cardH / 2 - Tokens.s(70)
        opacity: root.zoom
        text: "FUEL MAP   ·   " + String(root.aimed + 1).padStart(2, "0") + " OF " + String(root.count).padStart(2, "0")
        label: true
        color: Colours.text
        font.pixelSize: Tokens.font.body
        font.letterSpacing: Tokens.font.trackingWide
    }

    // the line of cards: the one at `at` in the middle of the screen, and
    // the whole of it drawn up round there until that card is the screen
    Item {
        id: line

        readonly property real full: root.width / root.cardW
        readonly property real scaleNow: full + (1 - full) * root.zoom

        width: root.width
        height: root.height
        transform: Scale {
            origin.x: root.width / 2
            origin.y: root.height / 2
            xScale: line.scaleNow
            yScale: line.scaleNow
        }

        Repeater {
            model: root.count

            Item {
                id: slot

                required property int index
                readonly property int ws: index + 1
                readonly property var wins: root.windows[ws] ?? []
                readonly property bool chosen: index === root.aimed
                readonly property bool current: ws === root.here
                // the programs on it, each once, the most windows first
                readonly property var progs: {
                    const by = {};
                    for (const w of wins) {
                        const p = by[w.cls] ?? (by[w.cls] = {
                                cls: w.cls,
                                name: w.name,
                                title: w.title,
                                n: 0
                            });
                        p.n++;
                    }
                    return Object.values(by).sort((a, b) => b.n - a.n || a.name.localeCompare(b.name));
                }

                // the card picked stands a little larger than the rest, and
                // the rest a little smaller, out on the line (none of it as
                // it zooms into the screen)
                property real grow: chosen ? 1 : 0
                Behavior on grow {
                    NumberAnimation {
                        duration: 200 * Tokens.anim.speed
                        easing.type: Easing.OutCubic
                    }
                }

                x: root.width / 2 + (index - root.drawn) * root.pitch - root.cardW / 2
                y: root.height / 2 - root.cardH / 2
                width: root.cardW
                height: root.cardH
                z: grow
                scale: 1 + (0.12 * grow - 0.08 * (1 - grow)) * root.zoom
                // far off along the line, nothing to draw
                visible: Math.abs(index - root.drawn) * root.pitch * line.scaleNow < root.width + root.pitch

                // the card: the screen in small, the windows at their places
                Rectangle {
                    id: face

                    anchors.fill: parent
                    // coming out of the screen, and going into it
                    opacity: root.zoom
                    color: Colours.alpha(Colours.surface0, 0.92 + 0.08 * (1 - root.zoom))
                    border.width: Math.max(1, Tokens.s(slot.chosen ? 2 : 1))
                    border.color: slot.chosen ? Colours.accent : Colours.edgeStrong
                    clip: true

                    Repeater {
                        model: slot.wins

                        Rectangle {
                            id: win

                            required property var modelData
                            readonly property color tone: root.toneOf(modelData.cls)

                            x: modelData.x * face.width
                            y: modelData.y * face.height
                            width: Math.max(2, modelData.w * face.width)
                            height: Math.max(2, modelData.h * face.height)
                            z: modelData.floating ? 1 : 0
                            color: Colours.alpha(tone, 0.16)
                            clip: true

                            // the window itself: live on the card in hand
                            // and the one you are on, a still on the rest
                            ScreencopyView {
                                id: shot

                                anchors.centerIn: parent
                                captureSource: win.modelData.top?.wayland ?? null
                                live: slot.chosen || slot.current
                                paintCursor: false
                                constraintSize: Qt.size(win.width, win.height)
                            }

                            // its name in its colour, on a strip at the foot
                            // (in the middle while there is no picture)
                            Rectangle {
                                readonly property bool low: shot.hasContent
                                anchors.left: parent.left
                                anchors.right: parent.right
                                y: low ? parent.height - height : (parent.height - height) / 2
                                height: tag.implicitHeight + Tokens.s(4)
                                visible: win.height > Tokens.s(16)
                                color: low ? Colours.alpha(Colours.crust, 0.85) : "transparent"

                                Txt {
                                    id: tag

                                    anchors.centerIn: parent
                                    width: parent.width - Tokens.s(8)
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    text: win.modelData.name
                                    label: true
                                    color: win.tone
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }

                            Rectangle {
                                anchors.fill: parent
                                color: "transparent"
                                border.width: 1
                                border.color: Colours.alpha(win.tone, 0.8)
                            }
                        }
                    }

                    Txt {
                        anchors.centerIn: parent
                        visible: root.loaded && slot.wins.length === 0
                        text: "EMPTY"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.small
                    }
                }

                // the number, in the card's top corner, and where you are
                Rectangle {
                    x: Tokens.s(6)
                    y: Tokens.s(6)
                    width: number.implicitWidth + Tokens.s(12)
                    height: number.implicitHeight + Tokens.s(4)
                    opacity: root.zoom
                    color: slot.chosen ? Colours.accent : Colours.frame
                    border.width: 1
                    border.color: slot.chosen ? Colours.accent : Colours.edgeStrong

                    Txt {
                        id: number

                        anchors.centerIn: parent
                        text: String(slot.ws).padStart(2, "0") + (slot.current ? "  ON LINE" : "")
                        label: true
                        color: slot.chosen ? Colours.frame : slot.current ? Colours.coolant : Colours.text
                        font.pixelSize: Tokens.font.tiny
                        font.weight: Font.Bold
                    }
                }

                // a click or a tap on the card goes there
                MouseArea {
                    anchors.fill: parent
                    enabled: !root.leaving
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true
                    onEntered: if (!FuelMap.steered)
                        root.pick(slot.index)
                    onClicked: root.go(slot.index)
                }

                // what is there: each program in its colour, how many of
                // its windows, and the title where it has just the one
                Column {
                    y: parent.height + Tokens.s(12)
                    width: parent.width
                    spacing: Tokens.s(5)
                    opacity: root.zoom

                    Repeater {
                        model: slot.progs.slice(0, 5)

                        Row {
                            id: prog

                            required property var modelData
                            readonly property color tone: root.toneOf(modelData.cls)

                            width: parent.width
                            spacing: Tokens.s(8)

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Tokens.s(3)
                                height: progName.implicitHeight
                                color: prog.tone
                            }
                            Txt {
                                id: progName

                                anchors.verticalCenter: parent.verticalCenter
                                text: prog.modelData.name + (prog.modelData.n > 1 ? " ×" + prog.modelData.n : "")
                                color: prog.tone
                                font.pixelSize: Tokens.font.small
                                font.weight: Font.Bold
                                font.letterSpacing: Tokens.font.tracking
                            }
                            Txt {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.max(0, prog.width - progName.implicitWidth - Tokens.s(19))
                                visible: prog.modelData.n === 1 && prog.modelData.title.toUpperCase() !== prog.modelData.name
                                elide: Text.ElideRight
                                text: prog.modelData.title
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                            }
                        }
                    }
                    Txt {
                        visible: slot.progs.length > 5
                        text: "+ " + (slot.progs.length - 5) + " MORE"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }
        }
    }
}
