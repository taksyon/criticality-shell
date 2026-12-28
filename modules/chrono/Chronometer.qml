// modules/chrono/Chronometer.qml
pragma ComponentBehavior: Bound

import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components

// The chronometer: a timer and a stopwatch on a plate driven out of the
// right side of the frame, from a lit slot below the calculator's. They run
// in services/Chrono.qml whether the plate is out or not; the slot glows
// while one runs and flashes when the timer goes off.
//
//   TIMER       the preset keys start it at once (timer.presets, minutes);
//               or key a time in on the keypad as on a microwave (5 0 0
//               is 5:00, 1 3 0 0 0 is 1:30:00) and START. +1M adds a
//               minute, running or not, and snoozes it once it has gone
//               off. RESET puts it back to what it was set to.
//   STOPWATCH   START and STOP, LAP while it runs, RESET while it doesn't;
//               the laps are listed, the latest on top, each with its
//               split (the lap alone) and the total at the lap; with two
//               or more, the fastest lap's number is green and the
//               slowest's red.
//
// Keys: digits key a time in, Enter or Space start and stop, L laps, R or
// Delete resets, + adds a minute, Tab turns to the other one, Backspace
// rubs a digit out, Escape clears what is keyed in, then puts it away. Any
// key or click stops the bell. The lock key in the header keeps the plate
// out, as on the calculator.
Item {
    id: root

    required property real thickness
    // laid out for the right frame and shown mirrored in the left one (a
    // bar on the right): the window flips this whole item, and what is
    // read on the plate is flipped back
    property bool mirrored: false

    property bool isOpen: false
    readonly property alias hitbox: clipper
    readonly property alias handle: handle
    readonly property alias tag: tag
    property bool locked: false
    property bool engaged: true
    readonly property bool wantsKeyboard: isOpen && (!locked || engaged)
    // border.tools "dark": the pointer is against this edge of the frame
    // (the window says), which wakes the slot
    property bool edgeAwake: false
    // where its slot is (the window puts it under the calculator's)
    property real handleY: height / 2
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    readonly property real frameEdge: width - thickness
    // In the top frame instead (along a bottom bar): its slot lies along
    // the top frame at `slotX`, and the plate comes down out of it.
    property bool atTop: false
    property real slotX: thickness

    readonly property real keyWidth: Tokens.s(52)
    readonly property real keyHeight: Tokens.s(34)
    readonly property real keyGap: Tokens.s(6)
    readonly property real bodyWidth: keyWidth * 4 + keyGap * 3 + gap * 2
    readonly property real bodyHeight: content.implicitHeight + gap * 2
    // by itself, level with its slot; dragged along the frame, where the
    // operator left it (the frame's mover, through its `placing`; kept in
    // PlateSizes, the side's place and the top's apart); either way as far
    // as the frame allows (a dragged one clear of its cut corners)
    readonly property real homeY: Math.max(thickness + Tokens.s(8), Math.min(height - thickness - Tokens.s(8) - bodyHeight - gusset * 2, handle.y + handle.height / 2 - bodyHeight / 2 - gusset))
    readonly property real endGap: PlateSizes.endGap(height - thickness * 2 - bodyHeight - gusset * 2, Tokens.s(8))
    readonly property real leastY: Math.min(homeY, thickness + endGap)
    readonly property real mostY: Math.max(homeY, height - thickness - endGap - bodyHeight - gusset * 2)
    readonly property real plateY: PlateSizes.place("chrono", "y", leastY, mostY, homeY)
    // across, out of the top: under its slot, or where it was left (its
    // body against the left frame at the least)
    readonly property real leastX: thickness - gusset
    readonly property real mostX: Math.max(leastX, width - thickness - Math.max(Tokens.s(8), Tokens.border.rounding) - bodyWidth - gusset * 2)
    readonly property real homeX: Math.min(width - thickness - Tokens.s(8) - bodyWidth - gusset * 2, handle.x + handle.width / 2 - bodyWidth / 2 - gusset)
    readonly property real wantX: PlateSizes.place("chrono", "x", leastX, mostX, homeX)
    readonly property real plateX: inCorner ? thickness - 1 : wantX
    // pushed into the top-left corner: joined to the left frame as well
    // (MachinedPlate's corner), braced into it below
    readonly property bool inCorner: atTop && wantX < thickness + Tokens.s(40)
    readonly property var placing: atTop ? {
        axis: "x",
        edge: "top",
        // (in the corner its body is against the left frame, however near
        // to it that was asked for)
        at: inCorner ? leastX : wantX,
        from: leastX,
        to: mostX,
        home: homeX < thickness + Tokens.s(40) ? leastX : homeX,
        corner: inCorner,
        press: () => grabbed()
    } : {
        axis: "y",
        edge: "right",
        at: plateY,
        from: leastY,
        to: mostY,
        home: homeY,
        press: () => grabbed()
    }
    readonly property real brace: inCorner ? gusset : 0

    property real reveal: 0

    // "timer" or "stopwatch"
    property string mode: "timer"
    readonly property bool onTimer: mode === "timer"
    // digits keyed in for the timer, as a microwave takes them
    property string entry: ""
    readonly property real entryMs: {
        const d = entry.padStart(6, "0");
        return ((Number(d.slice(0, 2)) * 60 + Number(d.slice(2, 4))) * 60 + Number(d.slice(4, 6))) * 1000;
    }
    // the entry as the display shows it while it is keyed in
    readonly property string entryText: {
        const d = entry.padStart(entry.length > 4 ? 6 : 4, "0");
        return d.length > 4 ? Number(d.slice(0, 2)) + ":" + d.slice(2, 4) + ":" + d.slice(4) : d.slice(0, 2) + ":" + d.slice(2);
    }

    // the plate counts itself as watching while it is out, so the
    // display ticks
    onIsOpenChanged: Chrono.watchers += isOpen ? 1 : -1
    Component.onDestruction: if (isOpen)
        Chrono.watchers--

    function open(m: string): void {
        if (!Config.timer.enabled)
            return;
        if (m)
            mode = m;
        isOpen = true;
        Stacking.raise("chrono");
        engage();
    }
    function close(force = false): void {
        if (locked && !force) {
            engaged = false;
            return;
        }
        locked = false;
        isOpen = false;
        entry = "";
    }
    function toggle(m: string): void {
        if (isOpen && (!m || m === mode))
            close(true);
        else
            open(m);
    }
    function engage(): void {
        engaged = true;
        keys.forceActiveFocus();
    }

    // taken hold of to be moved: as a press on its plate
    function grabbed(): void {
        Chrono.quiet();
        engage();
    }

    // ---- the keys ----------------------------------------------------------

    function digit(d: string): void {
        Chrono.quiet();
        if (Chrono.running || entry.length >= 6 || (entry === "" && d === "0"))
            return;
        entry += d;
    }
    function rubOut(): void {
        entry = entry.slice(0, -1);
    }
    // START / PAUSE (or STOP, while it rings)
    function startStop(): void {
        if (!onTimer) {
            Chrono.swToggle();
            return;
        }
        if (entry !== "" && !Chrono.running) {
            if (entryMs > 0)
                Chrono.set(entryMs);
            entry = "";
        }
        Chrono.toggle();
    }
    function resetKey(): void {
        if (onTimer) {
            entry = "";
            Chrono.reset();
        } else if (Chrono.swRunning) {
            Chrono.lap();
            Sounds.play("lap");
        } else {
            Chrono.swReset();
        }
    }
    function preset(minutes: int): void {
        entry = "";
        Chrono.set(minutes * 60000);
        Chrono.start();
    }
    function plusMinute(): void {
        entry = "";
        Chrono.add(60000);
    }

    Drive {
        target: root
        sound: "chrono"
        open: root.isOpen
        stroke: Tokens.anim.osdStroke
        soundOut: "panel-out"
        soundIn: "panel-in"
        kick: kick
        axis: root.atTop ? "y" : "x"
        outward: root.atTop ? 1 : -1
    }

    // the two flash rates of a timer that has gone off
    property bool flash: true

    Timer {
        running: Chrono.ringing && root.reveal > 0
        interval: 260
        repeat: true
        onRunningChanged: root.flash = true
        onTriggered: root.flash = !root.flash
    }

    Item {
        id: clipper

        x: root.atTop ? root.plateX : root.frameEdge + 1 - width
        y: root.atTop ? root.thickness - 1 : root.plateY
        // (a corner plate's window reaches a pixel into the left frame, over
        // its hairline: the frame leaves the line out where a window crosses it)
        width: root.atTop ? root.bodyWidth + root.gusset * (root.inCorner ? 1 : 2) + (root.inCorner ? 1 : 0) : (root.bodyWidth + 2) * root.reveal
        height: root.atTop ? (root.bodyHeight + root.brace + 2) * root.reveal : root.bodyHeight + root.gusset * 2
        clip: true
        visible: root.reveal > 0

        Item {
            id: drawer

            x: root.atTop ? (root.inCorner ? 1 : 0) : root.frameEdge - root.bodyWidth * root.reveal - clipper.x
            y: root.atTop ? 1 - root.bodyHeight * (1 - Math.min(1, root.reveal)) : 0
            width: root.atTop ? parent.width - x : root.bodyWidth
            height: root.atTop ? root.bodyHeight + root.brace : parent.height

            transform: Translate {
                id: kick
            }

            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                x: root.atTop ? 0 : root.frameEdge - clipper.x - drawer.x - kick.x
                y: root.atTop ? -drawer.y - kick.y : 0
                width: root.atTop ? parent.width : 1
                height: root.atTop ? 1 : parent.height
                color: Colours.frame
            }

            // the left frame's hairline, where a corner plate joins it
            Rectangle {
                visible: root.inCorner && Colours.panelOpacity >= 1
                x: -1
                width: 1.5
                height: parent.height
                color: Colours.frame
            }

            MachinedPlate {
                edge: root.atTop ? "top" : "right"
                corner: root.inCorner
                along: root.atTop ? root.bodyWidth : root.bodyHeight
                out: root.atTop ? root.bodyHeight : root.bodyWidth
                gusset: root.gusset
                cutStart: Tokens.s(18)
                cutEnd: Tokens.s(10)
                notchAt: 0.7
                accent: Colours.hazard
            }

            // a click on the plate stops the bell, and gives a locked
            // plate the keyboard back
            MouseArea {
                anchors.fill: parent
                onPressed: {
                    Chrono.quiet();
                    root.engage();
                }
            }

            Column {
                id: content

                // (the window lays this module out mirrored, for the left
                // frame: what is read stays the right way round)
                transform: Scale {
                    origin.x: content.width / 2
                    xScale: root.mirrored ? -1 : 1
                }

                x: root.atTop ? (root.inCorner ? 0 : root.gusset) + root.gap : root.gap
                y: root.atTop ? root.gap : root.gusset + root.gap
                width: root.bodyWidth - root.gap * 2
                spacing: Tokens.s(10)

                // ---- the header: which, and the lock
                Item {
                    width: parent.width
                    height: Tokens.s(22)

                    Rectangle {
                        width: Tokens.s(3)
                        height: parent.height
                        color: Colours.hazard
                    }
                    Txt {
                        x: Tokens.s(12)
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.onTimer ? "TIMER" : "STOPWATCH"
                        color: Colours.text
                        font.pixelSize: Tokens.font.body
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Key {
                        id: lockKey

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -1
                        width: Tokens.s(22)
                        height: Tokens.s(22)
                        cut: Tokens.s(4)
                        latch: true
                        lit: root.locked
                        icon: root.locked ? "lock" : "lock_open"
                        tip: root.locked ? "Let it go away again" : "Keep it out"
                        iconSize: 12
                        onClicked: {
                            root.locked = !root.locked;
                            root.engage();
                        }
                    }
                    // the selector: one latching key each
                    Key {
                        id: swKey

                        anchors.right: lockKey.left
                        anchors.rightMargin: Tokens.s(6)
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -1
                        width: Tokens.s(30)
                        height: Tokens.s(22)
                        cut: Tokens.s(4)
                        latch: true
                        lit: !root.onTimer
                        lamp: Colours.coolant
                        icon: "timer"
                        tip: "Stopwatch"
                        iconSize: 13
                        onClicked: {
                            root.mode = "stopwatch";
                            root.engage();
                        }
                    }
                    Key {
                        anchors.right: swKey.left
                        anchors.rightMargin: Tokens.s(4)
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -1
                        width: Tokens.s(30)
                        height: Tokens.s(22)
                        cut: Tokens.s(4)
                        latch: true
                        lit: root.onTimer
                        lamp: Colours.hazard
                        icon: "hourglass_top"
                        tip: "Timer"
                        iconSize: 13
                        onClicked: {
                            root.mode = "timer";
                            root.engage();
                        }
                    }
                }

                // ---- the display
                Display {
                    width: parent.width
                    implicitHeight: Tokens.s(84)
                    padX: Tokens.s(10)
                    padY: Tokens.s(6)

                    Txt {
                        width: parent.width
                        text: {
                            if (!root.onTimer)
                                return Chrono.swRunning ? "RUNNING" + (Chrono.laps.length > 0 ? "  ·  LAP " + (Chrono.laps.length + 1) : "") : Chrono.elapsed > 0 ? "STOPPED" : "READY";
                            if (Chrono.ringing)
                                return "TIME UP";
                            if (root.entry !== "")
                                return "KEYED IN  ·  START TO RUN";
                            if (Chrono.running)
                                return "RUNNING  ·  ENDS " + Qt.formatTime(new Date(Chrono.endsAt), "hh:mm:ss");
                            return (Chrono.paused ? "PAUSED" : "SET") + "  ·  " + Chrono.format(Chrono.setMs, false);
                        }
                        color: Chrono.ringing && root.onTimer ? Colours.displayAccent : Colours.displayLabel
                        font.pixelSize: Tokens.font.tiny
                        font.letterSpacing: 0.8
                        elide: Text.ElideRight
                    }
                    SevenSegment {
                        anchors.right: parent.right
                        y: Tokens.s(18)
                        height: Tokens.s(40)
                        width: Math.min(implicitWidth, parent.width)
                        text: root.onTimer ? (root.entry !== "" ? root.entryText : Chrono.format(Chrono.remaining, false)) : Chrono.format(Chrono.elapsed, true)
                        color: {
                            if (!root.onTimer)
                                return Chrono.swRunning ? Colours.displayCoolant : Colours.displayText;
                            if (Chrono.ringing)
                                return root.flash ? Colours.displayAccent : Colours.alpha(Colours.displayAccent, 0.25);
                            if (root.entry !== "")
                                return Colours.displayText;
                            return Chrono.running ? Colours.displayHazard : Colours.displayText;
                        }
                        glow: Tokens.sf(7)
                    }
                    // how much of the time is left: a bar along the foot
                    Rectangle {
                        visible: root.onTimer
                        y: parent.height - height
                        width: parent.width
                        height: Tokens.s(3)
                        color: Colours.displayGrid

                        Rectangle {
                            width: parent.width * (root.entry !== "" ? 1 : Math.max(0, Math.min(1, Chrono.remaining / Math.max(1, Chrono.setMs))))
                            height: parent.height
                            color: Chrono.ringing ? Colours.displayAccent : Chrono.running ? Colours.displayHazard : Colours.displayLabel
                        }
                    }
                    // the last lap, on the stopwatch
                    Txt {
                        visible: !root.onTimer && Chrono.laps.length > 0
                        y: parent.height - height
                        text: Chrono.laps.length > 0 ? "LAST " + Chrono.format(Chrono.laps[0].split, true) : ""
                        color: Colours.displayLabel
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                // ---- the timer's keys
                Column {
                    id: timerKeys

                    visible: root.onTimer
                    width: parent.width
                    spacing: root.keyGap

                    Row {
                        spacing: root.keyGap

                        Repeater {
                            model: Array.from(Config.timer.presets).slice(0, 4)

                            Key {
                                required property int modelData

                                width: root.keyWidth
                                height: root.keyHeight
                                text: modelData >= 60 && modelData % 60 === 0 ? modelData / 60 + "H" : modelData + "M"
                                fontSize: Tokens.font.small
                                led: true
                                lit: Chrono.running && Math.round(Chrono.setMs / 60000) === modelData
                                lamp: Colours.hazard
                                onClicked: {
                                    root.preset(modelData);
                                    root.engage();
                                }
                            }
                        }
                    }
                    Repeater {
                        model: [["7", "8", "9", "⌫"], ["4", "5", "6", "+1M"], ["1", "2", "3", "RESET"], ["0", "00", "START"]]

                        Row {
                            id: keyRow

                            required property var modelData

                            spacing: root.keyGap

                            Repeater {
                                model: keyRow.modelData

                                Key {
                                    required property string modelData
                                    readonly property bool isStart: modelData === "START"
                                    readonly property bool isDigit: /^\d+$/.test(modelData)

                                    width: isStart ? root.keyWidth * 2 + root.keyGap : root.keyWidth
                                    height: root.keyHeight
                                    text: isStart ? (Chrono.ringing ? "STOP" : Chrono.running ? "PAUSE" : Chrono.paused && root.entry === "" ? "RESUME" : "START") : modelData
                                    fontSize: modelData.length > 2 ? Tokens.font.tiny : Tokens.font.body
                                    enabled: !(isDigit && Chrono.running)
                                    lit: isStart && (Chrono.running || Chrono.ringing)
                                    lamp: Chrono.ringing ? Colours.accent : Colours.hazard
                                    led: isStart
                                    onClicked: {
                                        if (isStart) {
                                            root.startStop();
                                        } else if (modelData === "⌫") {
                                            root.rubOut();
                                        } else if (modelData === "+1M") {
                                            root.plusMinute();
                                        } else if (modelData === "RESET") {
                                            root.resetKey();
                                        } else {
                                            for (const d of modelData)
                                                root.digit(d);
                                        }
                                        root.engage();
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- the stopwatch's laps, and its keys
                Column {
                    visible: !root.onTimer
                    width: parent.width
                    spacing: root.keyGap

                    Display {
                        width: parent.width
                        // as tall as the timer's keys above its own row
                        implicitHeight: timerKeys.implicitHeight - root.keyHeight - root.keyGap
                        padX: Tokens.s(10)
                        padY: Tokens.s(6)

                        Txt {
                            visible: Chrono.laps.length === 0
                            width: parent.width
                            text: "LAP KEEPS A SPLIT WHILE IT RUNS"
                            color: Colours.displayLabel
                            font.pixelSize: Tokens.font.tiny
                            wrapMode: Text.Wrap
                        }
                        // what the columns are, and what the colours say
                        Item {
                            id: lapHead

                            visible: Chrono.laps.length > 0
                            width: parent.width
                            height: Tokens.s(18)

                            Txt {
                                text: "LAP"
                                color: Colours.displayLabel
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: Tokens.s(1)
                            }
                            Txt {
                                anchors.right: parent.right
                                anchors.rightMargin: Tokens.s(12) + lapHeadTotal.width
                                text: "SPLIT"
                                color: Colours.displayLabel
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: Tokens.s(1)
                            }
                            Txt {
                                id: lapHeadTotal

                                anchors.right: parent.right
                                // as wide as the totals under it
                                width: Math.max(implicitWidth, lapList.totalWidth)
                                horizontalAlignment: Text.AlignRight
                                text: "TOTAL"
                                color: Colours.displayLabel
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: Tokens.s(1)
                            }
                        }
                        Row {
                            id: lapKey

                            visible: Chrono.laps.length > 1
                            anchors.bottom: parent.bottom
                            spacing: Tokens.s(12)

                            Txt {
                                text: "■ FASTEST"
                                color: Colours.displayUranium
                                font.pixelSize: Tokens.font.tiny
                            }
                            Txt {
                                text: "■ SLOWEST"
                                color: Colours.displayAccent
                                font.pixelSize: Tokens.font.tiny
                            }
                        }
                        ListView {
                            id: lapList

                            y: lapHead.visible ? lapHead.height : 0
                            width: parent.width
                            height: parent.height - y - (lapKey.visible ? lapKey.height + Tokens.s(4) : 0)
                            clip: true
                            // the widest of the totals, for the heading over them
                            property real totalWidth: 0
                            model: Chrono.laps
                            boundsBehavior: Flickable.StopAtBounds
                            // the fastest and slowest of them, marked
                            readonly property real best: Chrono.laps.length > 1 ? Math.min(...Chrono.laps.map(l => l.split)) : -1
                            readonly property real worst: Chrono.laps.length > 1 ? Math.max(...Chrono.laps.map(l => l.split)) : -1

                            delegate: Item {
                                id: lapRow

                                required property var modelData

                                width: lapList.width
                                height: Tokens.s(18)

                                Txt {
                                    text: "LAP " + String(lapRow.modelData.n).padStart(2, "0")
                                    color: lapRow.modelData.split === lapList.best ? Colours.displayUranium : lapRow.modelData.split === lapList.worst ? Colours.displayAccent : Colours.displayLabel
                                    font.pixelSize: Tokens.font.tiny
                                }
                                Txt {
                                    anchors.right: total.left
                                    anchors.rightMargin: Tokens.s(12)
                                    text: Chrono.format(lapRow.modelData.split, true)
                                    color: Colours.displayText
                                    font.pixelSize: Tokens.font.tiny
                                }
                                Txt {
                                    id: total

                                    onImplicitWidthChanged: lapList.totalWidth = Math.max(lapList.totalWidth, implicitWidth)
                                    anchors.right: parent.right
                                    text: Chrono.format(lapRow.modelData.at, true)
                                    color: Colours.displayLabel
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }

                            Coast {
                                target: lapList
                            }
                        }
                    }
                    Row {
                        spacing: root.keyGap

                        Key {
                            width: root.keyWidth * 2 + root.keyGap
                            height: root.keyHeight
                            text: Chrono.swRunning ? "LAP" : "RESET"
                            fontSize: Tokens.font.tiny
                            enabled: Chrono.swRunning || Chrono.elapsed > 0
                            onClicked: {
                                root.resetKey();
                                root.engage();
                            }
                        }
                        Key {
                            width: root.keyWidth * 2 + root.keyGap
                            height: root.keyHeight
                            text: Chrono.swRunning ? "STOP" : Chrono.elapsed > 0 ? "RESUME" : "START"
                            fontSize: Tokens.font.tiny
                            led: true
                            lit: Chrono.swRunning
                            lamp: Colours.coolant
                            onClicked: {
                                root.startStop();
                                root.engage();
                            }
                        }
                    }
                }
            }
        }
    }

    // the slot in the right frame (or the top) that brings it out
    FrameSlot {
        id: handle

        x: root.atTop ? root.slotX : root.width - width
        y: root.atTop ? 0 : Math.min(root.handleY, root.height - root.thickness - height - Tokens.s(8))
        thickness: root.thickness
        across: root.atTop
        // (the service bay has its key instead: border.tools "bay")
        on: Config.timer.enabled && Config.timer.handle && root.thickness > 2 && !FrameTools.bay
        lamp: Chrono.ringing ? Colours.accent : Colours.hazard
        lit: root.isOpen || Chrono.running || Chrono.swRunning
        open: root.isOpen
        awake: root.edgeAwake
        flashing: Chrono.ringing
        onClicked: {
            if (Chrono.ringing && root.isOpen)
                Chrono.quiet();
            else
                ShellState.chronoRequested(true, Chrono.ringing ? "timer" : "");
        }
    }
    SlotTag {
        id: tag

        slot: handle
        icon: root.onTimer ? "hourglass_top" : "timer"
        accent: Colours.hazard
        suppressed: root.reveal > 0
        mirrored: root.mirrored
    }

    Item {
        id: keys

        focus: root.isOpen
        Keys.onPressed: event => {
            const ctrl = event.modifiers & Qt.ControlModifier;
            const k = event.key;
            if (Chrono.ringing && k !== Qt.Key_Escape) {
                // any key stops the bell first
                Chrono.quiet();
                event.accepted = true;
                return;
            }
            if (k === Qt.Key_Escape) {
                if (Chrono.ringing)
                    Chrono.quiet();
                else if (root.entry !== "")
                    root.entry = "";
                else
                    root.close();
            } else if (k === Qt.Key_Tab || k === Qt.Key_Backtab) {
                root.mode = root.onTimer ? "stopwatch" : "timer";
            } else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
                root.startStop();
            } else if (k === Qt.Key_L && !root.onTimer) {
                root.resetKey();
            } else if (k === Qt.Key_R || k === Qt.Key_Delete) {
                if (root.onTimer)
                    root.resetKey();
                else if (!Chrono.swRunning)
                    Chrono.swReset();
            } else if (k === Qt.Key_Backspace && root.onTimer) {
                root.rubOut();
            } else if (event.text === "+" && root.onTimer) {
                root.plusMinute();
            } else if (!ctrl && root.onTimer && /^[0-9]$/.test(event.text)) {
                root.digit(event.text);
            } else {
                return;
            }
            event.accepted = true;
        }
    }
}
