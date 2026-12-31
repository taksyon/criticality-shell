// modules/bay/ServiceBay.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The service bay (border.tools "bay"): the tools that otherwise each have
// a lit slot in the right frame (event log, assistant, level gauges,
// calculator, timer, checklist) behind one stretch of it at mid-height, marked at
// rest by two seam ticks and nothing lit.
//
// Resting the pointer on that stretch (border.toolsDwell) puts out the
// rail: a plate of keys, one per tool, each with its legend and what the
// tool has to say (work orders open, time left, the volume, Claude busy,
// how much of the checklist is left). A
// key brings its tool's plate out, at that key's height, and the rail goes
// back in. The rail has a fixed place and a fixed order, so each key lines
// up with its own stretch of frame: a click on the frame there, without
// waiting for the rail, opens that tool at once. A click anywhere else on
// the tool edge shows the rail, held out until a click elsewhere, as does
// a finger on the edge (a tap, or a stroke either way: the window's touch
// zone, which has the touch, so no tool opens under it).
//
// On a touchpad the tool can be had in one stroke: the finger runs the
// pointer to the frame, the rail comes out, the finger goes on to a key,
// and lifted from there it opens it (border.toolsRelease; Touchpad says
// when the finger goes).
//
// What merely goes on (work orders open, a running timer) is read on the
// rail and lights nothing in the frame. A tool that wants looking at puts
// a flag out of the frame at its key's place: steady amber for Claude
// waiting for leave, steady orange for a reply of Claude's not yet read
// (its key reads NEW MESSAGE; the stripe on that flag's outer edge is
// cyan), flashing red for a timer ringing. A click
// on the flag opens the tool. One flag is
// out at a time, the most pressing; any other, and every one while some
// tool's plate is out, keeps to the frame as a lamp lit in it at the same
// place, so a flag never lies over what is being read.
//
// The LOG key is the shift log's (the logbook and the work orders, in a
// window of its own), not the event log's: it reads how many work orders
// hang, stands latched while that window is open, and has no flag (a
// critical notification flashes the bar's lamp). The event log still comes
// out of the frame from the bar's lamp, its shortcut and its IPC.
//
// Which tools have a key, and in what order, is border.toolsOrder and
// border.toolsHidden (services/FrameTools.qml). A right click on the rail,
// or on its stretch of frame, puts EDIT RAIL out beside it: every tool as
// a row (components/OrderRow.qml, as EDIT BAR's entries are), a click to
// take it off the rail or put it back, arrows to move it, and DEFAULTS.
// The rail follows at once and stays out, until a click elsewhere.
//
// Laid out for the right frame, as the other plates there: the window
// flips the whole item along a bar on the right (`mirrored` flips what is
// read on it back).
Item {
    id: root

    required property real thickness
    property bool mirrored: false
    // not over a fullscreen window, nor with the frame away (the window says)
    property bool suppressed: false
    // the tools whose plates are out, by key (the window says): their keys
    // stand latched, and their flags stay in
    property var opened: ({})

    // the tools on the rail, top to bottom: those the settings ask for
    // (FrameTools.shown), less any whose own setting has it off
    readonly property var tools: FrameTools.shown.filter(k => root.has(k))
    readonly property bool on: FrameTools.bay && !suppressed && thickness > 2 && tools.length > 0

    // the gauges put away (they have no closing request of their own)
    signal levelsAway

    // the rail is out
    property bool shown: false
    // and stays without the pointer on it (a click or a finger brought
    // it, or IPC), until a click elsewhere (the window's focus grab)
    property bool held: false
    // a finger is on the edge (the window's touch zone has it)
    property bool fingered: false
    // 0 in the frame .. 1 out
    property real reveal: shown && on ? 1 : 0

    // EDIT RAIL is out beside the rail
    property bool editing: false
    // 0 behind the rail .. 1 out
    property real editReveal: editing && shown && on ? 1 : 0
    // every tool, as the page lists them: those in the frame in their
    // order, then those left out
    readonly property var editRows: FrameTools.shown.concat(FrameTools.order.filter(k => !FrameTools.has(k)))

    readonly property alias hitbox: rail
    readonly property alias editbox: page
    readonly property alias flagbox: flagbox
    readonly property alias edge: edge
    readonly property alias replyTip: replyTip
    // the tool whose flag the pointer is on, "" for none
    property string flagHover: ""

    readonly property real keyH: Tokens.s(54)
    // (as wide as the longest legend needs, at any text size)
    readonly property real glyphX: Tokens.s(10)
    readonly property real wordsX: glyphX + Math.ceil(glyphWide.implicitWidth) + Tokens.s(8)
    readonly property real keyW: Math.max(Tokens.s(116), wordsX + Math.ceil(legendWide.implicitWidth) + Tokens.s(8))
    readonly property real keyGap: Tokens.s(6)
    readonly property real pad: Tokens.s(8)
    readonly property real gusset: Tokens.s(8)
    readonly property real flagOut: Tokens.s(30)
    readonly property real along: tools.length * keyH + Math.max(0, tools.length - 1) * keyGap + pad * 2
    readonly property real out: keyW + pad * 2
    readonly property real frameEdge: width - thickness
    // the rail's body: centred up the frame
    readonly property real bodyTop: Math.round(thickness + (height - thickness * 2) / 2 - along / 2)

    // the tool whose flag is out: one ringing or critical before one
    // waiting, before a reply to read, then by its place on the rail
    readonly property int flagAt: {
        if (covered || shown)
            return -1;
        for (const c of ["alarm", "wait", "new"]) {
            const at = tools.findIndex(k => root.condition(k) === c);
            if (at >= 0)
                return at;
        }
        return -1;
    }
    readonly property bool alarmed: tools.some(k => root.condition(k) === "alarm")
    // some tool's plate is out: flags keep to the frame
    readonly property bool covered: tools.some(k => !!root.opened[k])

    // (what the keys' width is measured on)
    Icon {
        id: glyphWide

        visible: false
        text: "forum"
        size: 20
    }
    Txt {
        id: legendWide

        visible: false
        label: true
        text: root.tools.map(k => root.legend(k)).join("\n")
        font.weight: Font.Bold
    }

    // (every legend, with the mark of one that is off: the page's width)
    Txt {
        id: legendAll

        visible: false
        text: FrameTools.all.map(k => root.legend(k) + " · OFF").join("\n")
    }

    Behavior on reveal {
        Anim {
            duration: Tokens.anim.fast
        }
    }
    Behavior on editReveal {
        enabled: root.visible
        Anim {
            duration: Tokens.anim.fast
        }
    }
    // the page slides out from behind a rail that stands, and back: a
    // short slide of its own (with the rail itself on the move, the
    // rail's stroke is the sound of both)
    onEditingChanged: {
        if (shown && reveal === 1)
            Sounds.move(editing ? Sounds.pick("bay-edit-out", "panel-out") : Sounds.pick("bay-edit-in", "panel-in"));
    }

    // put away by a key picked (pick()): the key has clicked and the
    // tool's own plate sounds as it comes out, so the rail going back in
    // under them says nothing
    property bool quiet: false
    // the stroke the rail last sounded: "out", "back", or "" for one it
    // made without a sound (for the rig to read: the sounds themselves
    // leave no trace)
    property string stroke: ""

    // the timer's readout ticks while the rail can be read; and the rail
    // sounds its stroke, out and back (bay-out and bay-in where the sounds
    // have them, cut to land where it does: a servo stroke, Tokens.anim
    // fast, there at 86 ms)
    onShownChanged: {
        Chrono.watchers += shown ? 1 : -1;
        if (!on)
            return;
        const out = Sounds.pick("bay-out", "slide"), back = Sounds.pick("bay-in", "slide");
        Sounds.stop(shown ? back : out);
        stroke = shown ? "out" : quiet ? "" : "back";
        if (stroke !== "")
            Sounds.move(shown ? out : back);
    }
    Component.onDestruction: {
        if (shown)
            Chrono.watchers--;
        if (reading)
            Touchpad.watchers--;
    }
    onOnChanged: if (!on)
        hide()

    function has(k: string): bool {
        switch (k) {
        case "log":
            return Config.notifications.handle && Notifs.serving;
        case "assistant":
            return Config.assistant.enabled && Config.assistant.handle;
        case "levels":
            return Config.osd.enabled;
        case "calc":
            return Config.calculator.enabled && Config.calculator.handle;
        case "timer":
            return Config.timer.enabled && Config.timer.handle;
        case "checklist":
            return true;
        }
        return false;
    }

    function legend(k: string): string {
        return ({
                log: "LOG",
                assistant: "ASSISTANT",
                levels: "LEVELS",
                calc: "CALC",
                timer: "TIMER",
                checklist: "CHECKLIST"
            })[k] ?? k;
    }

    function icon(k: string): string {
        switch (k) {
        case "log":
            return "menu_book";
        case "assistant":
            return "forum";
        case "levels":
            return Audio.volumeIcon(Audio.volume, Audio.muted);
        case "calc":
            return "calculate";
        case "timer":
            return Chrono.swRunning && !Chrono.running && !Chrono.ringing ? "timer" : "hourglass_top";
        case "checklist":
            return "checklist";
        }
        return "";
    }

    // what the tool has to say, or ""
    function readout(k: string): string {
        switch (k) {
        case "log":
            return ShiftLog.openCount > 0 ? ShiftLog.openCount + " OPEN" : "";
        case "assistant":
            return Assistant.asking ? "ASKING" : Assistant.unseen ? "NEW MESSAGE" : Assistant.busy ? "BUSY" : Assistant.agentsRunning > 0 ? "AGENTS " + Assistant.agentsRunning : Assistant.lingering ? "AT WORK" : "";
        case "levels":
            return Audio.muted ? "MUTE" : Math.round(Audio.volume * 100) + "%";
        case "timer":
            if (Chrono.ringing)
                return "TIME UP";
            if (Chrono.running || Chrono.paused)
                return Chrono.format(Chrono.remaining, false);
            if (Chrono.swRunning)
                return Chrono.format(Chrono.elapsed, false);
            return "";
        case "checklist":
            return Checklist.total === 0 ? "" : Checklist.left === 0 ? "ALL DONE" : Checklist.left + " LEFT";
        }
        return "";
    }

    // "" all is well; "run" going on; "new" a reply to read; "wait" wants
    // looking at; "alarm" now
    function condition(k: string): string {
        switch (k) {
        case "assistant":
            return Assistant.asking ? "wait" : Assistant.unseen ? "new" : Assistant.busy || Assistant.agentsRunning > 0 || Assistant.lingering ? "run" : "";
        case "timer":
            return Chrono.ringing ? "alarm" : Chrono.running || Chrono.swRunning ? "run" : "";
        }
        return "";
    }

    // and in words, for a pointer resting on its flag
    function told(k: string): string {
        switch (condition(k)) {
        case "wait":
            return Assistant.engineCalled(Assistant.channels.find(c => c.ask !== null)?.engine ?? "claude") + " asks something";
        case "new":
            return "A reply not yet read";
        case "alarm":
            return "The timer has run out";
        }
        return "";
    }

    function flagged(k: string): bool {
        const c = condition(k);
        return c === "wait" || c === "alarm" || c === "new";
    }

    // colour says condition only: the keys are otherwise all one metal
    // (a reply to read is the assistant's own orange)
    function tint(c: string): color {
        return c === "alarm" ? Colours.accent : c === "wait" ? Colours.hazard : c === "new" ? Colours.peach : c === "run" ? Colours.coolant : Colours.label;
    }
    // the stripe on a flag's outer edge: the condition's colour too, but
    // cyan on a reply to read, so that the flag is not all one orange
    function stripe(c: string): color {
        return c === "new" ? Colours.cyan : tint(c);
    }

    function zoneY(i: int): real {
        return bodyTop + pad + i * (keyH + keyGap);
    }

    // the key whose stretch of frame `y` is in
    function zoneAt(y: real): int {
        if (tools.length === 0)
            return -1;
        return Math.max(0, Math.min(tools.length - 1, Math.floor((y - bodyTop - pad + keyGap / 2) / (keyH + keyGap))));
    }

    // where a tool's plate comes out: level with its key
    function centreOf(k: string): real {
        const i = tools.indexOf(k);
        return i < 0 ? height / 2 : zoneY(i) + keyH / 2;
    }

    function show(hold = false): void {
        if (!on)
            return;
        shown = true;
        if (hold)
            held = true;
    }

    // EDIT RAIL out (with the rail, held) or, out already, back in
    function edit(): void {
        if (!on)
            return;
        if (shown && editing) {
            editing = false;
            return;
        }
        show(true);
        editing = true;
    }

    function hide(): void {
        shown = false;
        held = false;
        editing = false;
        dwell.stop();
        away.stop();
    }

    function toggle(): void {
        if (shown)
            hide();
        else
            show(true);
    }

    function pick(k: string): void {
        quiet = true;
        hide();
        quiet = false;
        switch (k) {
        case "log":
            // the shift log's window, on today's page
            if (ShiftLog.windowOpen)
                Windows.summon("shiftlog", true);
            else
                ShiftLog.show(ShiftLog.todayKey());
            break;
        case "assistant":
            // onto the tab asking, or with the reply to read
            ShellState.assistantRequested(true, Assistant.wanted);
            break;
        case "levels":
            if (opened.levels)
                levelsAway();
            else
                ShellState.osdRequested();
            break;
        case "calc":
            ShellState.calcRequested(true);
            break;
        case "timer":
            // as its slot does: a press with the bell going and the plate
            // out stops the bell
            if (Chrono.ringing && opened.timer)
                Chrono.quiet();
            else
                ShellState.chronoRequested(true, Chrono.ringing ? "timer" : "");
            break;
        case "checklist":
            ShellState.checklistRequested(true);
            break;
        }
    }

    // ---- a finger lifted from a touchpad (border.toolsRelease) ---------

    readonly property bool reading: shown && Config.border.toolsRelease
    onReadingChanged: Touchpad.watchers += reading ? 1 : -1

    // where the pointer was when the finger went down, or when the rail
    // was right out for a finger down already: null off the rail. A finger
    // that has not moved it since picks nothing: one lifted as the rail
    // comes out under it, or a tap, which clicks in any case.
    property var from: null
    function pointer(): var {
        if (railHover.hovered)
            return rail.mapToItem(root, railHover.point.position);
        return sense.containsMouse ? sense.mapToItem(root, sense.mouseX, sense.mouseY) : null;
    }
    onRevealChanged: if (reveal === 1)
        from = pointer()

    Connections {
        target: Touchpad
        enabled: root.reading

        function onTouched(): void {
            root.from = root.pointer();
        }
        function onLifted(alone: bool): void {
            const at = root.pointer(), from = root.from;
            if (!alone || !at || root.reveal < 1)
                return;
            if (from && Math.hypot(at.x - from.x, at.y - from.y) < Tokens.s(10))
                return;
            if (at.y < root.bodyTop || at.y >= root.bodyTop + root.along)
                return;
            Sounds.play("key-down");
            root.pick(root.tools[root.zoneAt(at.y)]);
        }
    }

    readonly property bool hot: sense.containsMouse || railHover.hovered || pageHover.hovered
    onHotChanged: {
        if (hot)
            away.stop();
        else if (shown && !held)
            away.restart();
    }

    // the pointer resting on the bay's stretch of frame
    Timer {
        id: dwell

        interval: FrameTools.dwell
        onTriggered: if (sense.containsMouse)
            root.show()
    }
    // gone from the rail
    Timer {
        id: away

        interval: 400
        onTriggered: if (!root.hot && !root.held)
            root.hide()
    }
    Timer {
        id: blink

        property bool phase: true

        running: root.on && root.alarmed
        interval: 500
        repeat: true
        onRunningChanged: phase = true
        onTriggered: phase = !phase
    }

    // The seam ticks: all there is to see at rest, in the frame's own line.
    Repeater {
        model: root.on ? 2 : 0

        Rectangle {
            required property int index

            x: root.frameEdge - Tokens.s(4)
            y: Math.round(index === 0 ? root.bodyTop - root.gusset : root.bodyTop + root.along + root.gusset) - (index === 0 ? 0 : 1)
            width: root.thickness + Tokens.s(4)
            height: 1
            color: Colours.edge
            opacity: 1 - root.reveal
        }
    }

    // The tool edge. A click on it anywhere shows the rail; on the bay's
    // stretch, the pointer resting does too, and a click opens the tool
    // whose key stands there.
    Item {
        id: edge

        readonly property real inset: Tokens.border.rounding + Tokens.s(24)

        x: root.width - width
        y: root.thickness + inset
        // zero-sized when off, so the input mask lets the edge through
        width: root.on ? Math.max(Tokens.s(4), root.thickness) : 0
        height: root.on ? Math.max(0, root.height - (root.thickness + inset) * 2) : 0

        TapHandler {
            onTapped: root.show(true)
        }

        MouseArea {
            id: sense

            y: root.bodyTop - edge.y
            width: parent.width
            height: root.along
            enabled: !root.fingered
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onContainsMouseChanged: {
                if (containsMouse && !root.shown)
                    dwell.restart();
                else if (!containsMouse)
                    dwell.stop();
            }
            onClicked: m => {
                if (m.button === Qt.RightButton) {
                    root.edit();
                    return;
                }
                const i = root.zoneAt(m.y + y + edge.y);
                if (i >= 0)
                    root.pick(root.tools[i]);
            }
        }
    }

    // the key the pointer is level with while it is still on the frame
    readonly property int levelWith: sense.containsMouse ? zoneAt(sense.mouseY + sense.y + edge.y) : -1

    // The rail.
    Item {
        id: rail

        x: root.frameEdge + 1 - width
        y: root.bodyTop - root.gusset
        width: (root.out + 1) * root.reveal
        height: root.along + root.gusset * 2
        clip: true
        visible: root.reveal > 0

        HoverHandler {
            id: railHover
        }

        Item {
            x: rail.width - root.out
            width: root.out
            height: parent.height

            MachinedPlate {
                edge: "right"
                along: root.along
                out: root.out
                gusset: root.gusset
                cutStart: Tokens.s(12)
                cutEnd: Tokens.s(8)
                accent: Colours.overlay0
            }

            Repeater {
                model: root.tools

                BayKey {
                    required property string modelData

                    x: root.pad
                    y: root.gusset + root.pad + index * (root.keyH + root.keyGap)
                    width: root.keyW
                    height: root.keyH
                    tool: modelData
                    level: root.levelWith === index
                }
            }
        }
    }

    // EDIT RAIL: out from behind the rail, towards the middle of the
    // screen, its rows travelling with the edge that opens.
    Item {
        id: page

        readonly property real wide: Math.max(Tokens.s(190), Math.ceil(legendAll.implicitWidth) + Tokens.s(92))
        readonly property real high: sheet.implicitHeight + root.pad * 2

        x: rail.x - width
        y: Math.round(Math.max(root.thickness + Tokens.s(8), Math.min(root.height - root.thickness - high - Tokens.s(8), root.bodyTop + root.along / 2 - high / 2)))
        // (no size when it is in, so the input mask lets the window through)
        width: Math.round(wide * root.editReveal)
        height: root.editReveal > 0 ? high : 0
        clip: true
        visible: root.editReveal > 0

        HoverHandler {
            id: pageHover
        }

        Item {
            width: page.wide
            height: page.high
            // read the right way round along a bar on the right
            transform: Scale {
                origin.x: page.wide / 2
                xScale: root.mirrored ? -1 : 1
            }

            CutBox {
                anchors.fill: parent
                tl: Tokens.s(8)
                bl: Tokens.s(8)
                color: Colours.surfaceContainer
                borderColor: Colours.overlay0
            }
            Column {
                id: sheet

                objectName: "bayEdit-page"
                x: root.pad
                y: root.pad
                width: parent.width - root.pad * 2
                spacing: Tokens.s(6)

                Txt {
                    text: "EDIT RAIL"
                    label: true
                    color: Colours.label
                }
                Rectangle {
                    width: parent.width
                    height: 1
                    color: Colours.edge
                }
                Column {
                    width: parent.width
                    spacing: 1

                    Repeater {
                        model: root.editRows

                        OrderRow {
                            required property string modelData
                            required property int index

                            objectName: "bayEdit-tool-" + modelData
                            width: parent.width
                            // (one its own setting has off gets no key,
                            // listed or not)
                            text: root.legend(modelData) + (root.has(modelData) ? "" : " · OFF")
                            on: FrameTools.has(modelData)
                            canUp: index > 0
                            canDown: index < FrameTools.shown.length - 1
                            upName: "bayEdit-up-" + modelData
                            downName: "bayEdit-down-" + modelData
                            upTip: "A place up the rail"
                            downTip: "A place down the rail"
                            onPicked: FrameTools.setShown(modelData, !on)
                            onShifted: by => FrameTools.shift(modelData, by)
                        }
                    }
                }
                ChipKey {
                    objectName: "bayEdit-defaults"
                    width: parent.width
                    text: "DEFAULTS"
                    enabled: !FrameTools.asShipped
                    opacity: enabled ? 1 : 0.4
                    onClicked: FrameTools.toDefaults()
                }
            }
        }
    }

    // A key: its symbol, its legend and what the tool has to say, with a
    // lamp strip along the top that says its condition.
    component BayKey: Item {
        id: key

        required property string tool
        required property int index
        // the pointer is level with it, out on the frame
        property bool level: false
        // the wheel's remainder (Scroll.notches keeps it here)
        property real owed: 0
        readonly property string cond: root.condition(tool)
        readonly property color lamp: root.tint(cond)
        readonly property string says: root.readout(tool)
        readonly property bool hovered: mouse.containsMouse || level
        // its plate is out: the key stands down, as a latching one does
        // (the LOG key's is the shift log's window)
        readonly property bool latched: tool === "log" ? ShiftLog.windowOpen : !!root.opened[tool]
        readonly property real skirt: Tokens.s(3)
        readonly property real cut: Tokens.s(6)
        // pressed to be picked (the right button is EDIT RAIL's, and
        // presses no key)
        readonly property bool down: mouse.pressed && (mouse.pressedButtons & Qt.LeftButton) !== 0

        CutBox {
            y: key.skirt
            width: parent.width
            height: parent.height - key.skirt
            tl: key.cut
            br: key.cut
            color: Colours.crust
            borderColor: Colours.edge
        }

        Item {
            width: parent.width
            height: parent.height - key.skirt
            y: key.down ? key.skirt : key.latched ? Math.round(key.skirt * 2 / 3) : 0

            Behavior on y {
                Anim {
                    duration: Tokens.anim.fast
                }
            }

            CutBox {
                anchors.fill: parent
                tl: key.cut
                br: key.cut
                color: key.down ? Colours.surface0 : Colours.plateRaised
                borderColor: key.cond === "wait" || key.cond === "alarm" || key.cond === "new" ? key.lamp : key.hovered || key.latched ? Colours.text : Colours.edge
            }

            // read the right way round along a bar on the right
            Item {
                anchors.fill: parent
                transform: Scale {
                    origin.x: key.width / 2
                    xScale: root.mirrored ? -1 : 1
                }

                Rectangle {
                    x: key.cut + Tokens.s(4)
                    y: Tokens.s(4)
                    width: parent.width - key.cut * 2 - Tokens.s(4) * 2
                    height: 2
                    // lit only when there is something to say, or the
                    // pointer is on the key
                    visible: key.cond !== "" || key.hovered || key.latched
                    color: key.cond !== "" ? key.lamp : Colours.text
                    opacity: key.cond === "alarm" && !blink.phase ? 0.25 : 1
                }

                Icon {
                    id: glyph

                    x: root.glyphX
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: 2
                    text: root.icon(key.tool)
                    size: 20
                    color: key.cond !== "" ? key.lamp : key.hovered ? Colours.bright : Colours.text
                }

                Column {
                    x: root.wordsX
                    width: parent.width - x - Tokens.s(6)
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: 2
                    spacing: 1

                    Txt {
                        objectName: "bayLegend"
                        width: parent.width
                        elide: Text.ElideRight
                        label: true
                        text: root.legend(key.tool)
                        color: key.hovered ? Colours.bright : Colours.label
                        font.weight: Font.Bold
                    }
                    // (shrunk a little, not cut short, when it is long:
                    // NEW MESSAGE)
                    Txt {
                        width: parent.width
                        elide: Text.ElideRight
                        visible: text.length > 0
                        text: key.says
                        color: key.cond !== "" ? key.lamp : Colours.text
                        font.pixelSize: Tokens.font.small
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: Math.round(Tokens.font.small * 0.7)
                    }
                }
            }
        }

        MouseArea {
            id: mouse

            // each key has the rail round it too, to the frame and halfway
            // to the next: nowhere on the rail is on none
            anchors.fill: parent
            anchors.leftMargin: -root.pad
            anchors.rightMargin: -root.pad
            anchors.topMargin: key.index === 0 ? -root.pad : -root.keyGap / 2
            anchors.bottomMargin: key.index === root.tools.length - 1 ? -root.pad : -root.keyGap / 2
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onPressed: m => {
                if (m.button === Qt.LeftButton)
                    Sounds.play("key-down");
            }
            onReleased: m => {
                if (m.button === Qt.LeftButton)
                    Sounds.play("key-up");
            }
            onClicked: m => {
                if (m.button === Qt.RightButton)
                    root.edit();
                else
                    root.pick(key.tool);
            }
            // the wheel on LEVELS turns the volume; the rods stay in (the
            // window hushes the gauges while the rail is out)
            onWheel: w => {
                if (key.tool !== "levels") {
                    w.accepted = false;
                    return;
                }
                const n = Scroll.notches(key, w, false);
                for (let i = 0; i < Math.abs(n); i++)
                    n > 0 ? Audio.increment() : Audio.decrement();
            }
        }
    }

    // The flags: a tool that wants looking at, out of the frame at its
    // key's place while the rail is in.
    Repeater {
        model: root.tools

        Item {
            id: flag

            required property string modelData
            required property int index
            readonly property string cond: root.condition(modelData)
            readonly property bool up: root.on && root.flagAt === index
            readonly property real fg: Tokens.s(5)
            property real poke: up ? 1 : 0

            Behavior on poke {
                Anim {
                    duration: Tokens.anim.fast
                }
            }

            x: root.frameEdge + 1 - width
            y: root.zoneY(index)
            width: (root.flagOut + 1) * poke
            height: root.keyH
            clip: true
            visible: poke > 0

            Item {
                x: flag.width - root.flagOut
                width: root.flagOut
                height: parent.height

                MachinedPlate {
                    // (the rig reads its stripe by this)
                    objectName: "bayFlagPlate"
                    edge: "right"
                    along: root.keyH - flag.fg * 2
                    out: root.flagOut
                    gusset: flag.fg
                    cutStart: Tokens.s(6)
                    cutEnd: Tokens.s(6)
                    accent: root.stripe(flag.cond)
                }
                Icon {
                    id: flagSymbol

                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: -1
                    text: root.icon(flag.modelData)
                    size: 18
                    fill: 1
                    color: root.tint(flag.cond)
                    opacity: flag.cond === "alarm" && !blink.phase ? 0.2 : 1
                    transform: Scale {
                        origin.x: flagSymbol.width / 2
                        xScale: root.mirrored ? -1 : 1
                    }
                }
                MouseArea {
                    id: flagHit

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.pick(flag.modelData)

                    // (a reply to read has its own tip: the reply)
                    onContainsMouseChanged: {
                        if (containsMouse)
                            root.flagHover = flag.modelData;
                        else if (root.flagHover === flag.modelData)
                            root.flagHover = "";
                    }

                    SetTip {
                        want: flagHit.containsMouse && flag.cond !== "new"
                        text: root.told(flag.modelData)
                    }
                }
            }
        }
    }

    // and its lamp in the frame, which stays while another tool's plate is
    // out (a click on the frame there opens the tool, as it does anyway)
    Repeater {
        model: root.tools

        Rectangle {
            required property string modelData
            required property int index
            readonly property string cond: root.condition(modelData)

            visible: root.on && root.flagged(modelData) && !root.opened[modelData]
            x: root.frameEdge + (root.thickness - width) / 2
            y: root.zoneY(index) + Tokens.s(6)
            width: Math.min(Tokens.s(4), root.thickness - 2)
            height: root.keyH - Tokens.s(12)
            color: root.tint(cond)
            opacity: cond === "alarm" && !blink.phase ? 0.15 : 1
        }
    }

    // what the flag covers, for the input mask and the frame's openings
    Item {
        id: flagbox

        visible: root.on && root.flagAt >= 0
        x: root.frameEdge - root.flagOut
        y: visible ? root.zoneY(root.flagAt) : 0
        // zero-sized when off, so the input mask lets the window through
        width: visible ? root.flagOut + 1 : 0
        height: visible ? root.keyH : 0
    }

    // the reply itself, read beside its flag while the pointer rests there
    // (it stays new, and the flag out, until its tab is opened)
    ReplyTip {
        id: replyTip

        parent: flagbox
        want: root.flagHover !== "" && root.condition(root.flagHover) === "new" && flagbox.visible
        flipped: root.mirrored
        room: root.height
    }
}
