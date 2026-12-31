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
SlotDrawer {
    id: root

    key: "chrono"
    tool: "timer"
    sound: "chrono"
    accent: Colours.hazard
    icon: onTimer ? "hourglass_top" : "timer"
    available: Config.timer.enabled
    slotted: Config.timer.handle
    slotLamp: Chrono.ringing ? Colours.accent : Colours.hazard
    slotLit: isOpen || Chrono.running || Chrono.swRunning
    slotFlashing: Chrono.ringing
    onSlotClicked: {
        if (Chrono.ringing && isOpen)
            Chrono.quiet();
        else
            ShellState.chronoRequested(true, Chrono.ringing ? "timer" : "");
    }
    // a hand on the plate stops the bell
    onTouched: Chrono.quiet()
    onStowed: entry = ""

    readonly property real keyWidth: Tokens.s(52)
    readonly property real keyHeight: Tokens.s(34)
    readonly property real keyGap: Tokens.s(6)
    bodyWidth: keyWidth * 4 + keyGap * 3 + gap * 2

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

    // out, or away again, with that one of the two up ("" the one it was
    // left at)
    function show(m: string): void {
        if (available && m)
            mode = m;
        open();
    }
    function turn(m: string): void {
        if (isOpen && (!m || m === mode))
            close(true);
        else
            show(m);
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

    // the two flash rates of a timer that has gone off
    property bool flash: true

    Timer {
        running: Chrono.ringing && root.reveal > 0
        interval: 260
        repeat: true
        onRunningChanged: root.flash = true
        onTriggered: root.flash = !root.flash
    }

    header: [
        Txt {
            x: Tokens.s(12)
            anchors.verticalCenter: parent.verticalCenter
            text: root.onTimer ? "TIMER" : "STOPWATCH"
            color: Colours.text
            font.pixelSize: Tokens.font.body
            font.letterSpacing: Tokens.font.trackingWide
        },
        // the selector: one latching key each
        Key {
            id: swKey

            anchors.right: root.lockKey.left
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
        },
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
    ]

    body: [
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
        },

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
        },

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
    ]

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
