// modules/popouts/AlarmPanel.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components

// ANNUNCIATOR: the alarm board (services/Alarms.qml). A window per alarm,
// backlit like the real ones: dark with an engraved legend when normal,
// flashing when it trips (the first out fast, the rest slowly), steady once
// acknowledged, an outline once its cause has cleared, dark again on RESET.
// Point at a window to read what it means on the display under the board.
// Click one that is lit (flashing, steady or cleared) and a report tray
// slides out to the right with the whole of what it has to say: every
// journal message, every failed unit. Click it again to push the tray back.
// HISTORY opens the alarm history (modules/annunciator): every trip, ACK,
// clear and RESET on record, with the journal and the shell's log beside.
// The panel stows as it opens (ContentWindow), locked or not.
Item {
    id: root

    // the popout drawer's lock: the key is on the panel inside
    property alias lockable: main.lockable
    property alias locked: main.locked
    signal lockRequested(bool on)

    // the window whose report is out, and the one the tray last held (it
    // keeps its page while it slides back)
    property QtObject selected: null
    property QtObject reported: null
    property bool reporting: false
    onSelectedChanged: {
        if (selected)
            reported = selected;
        // (one report for another: the tray stays where it is)
        if (selected && reporting)
            Sounds.play("tick");
        else
            Sounds.move(selected ? "tray-out" : "tray-in");
        reporting = selected !== null;
    }
    // how far the tray is out past the panel's edge, for Popouts (as the
    // core monitor's)
    property real shown: selected ? fold.width : 0
    readonly property rect overhang: Qt.rect(trayLeft ? -shown : main.width, tray.y, shown, tray.height)
    // the tray goes out of the left edge instead (from Popouts: a panel off
    // a horizontal bar's right half)
    property bool trayLeft: false
    // the drawer's plate past the panel: Popouts' gap, which it passes in
    property real rim: Math.max(Tokens.s(12), Tokens.border.thickness + Tokens.s(4))
    // the widest it may be to stay clear of the bar's pocket (Popouts'
    // panelRoom), 0 for any width: the board draws in as far as it can
    property real room: 0

    Behavior on shown {
        Anim {
            duration: Tokens.anim.normal
        }
    }

    implicitWidth: main.implicitWidth
    implicitHeight: main.implicitHeight

    function pick(tile: QtObject): void {
        if (!tile || tile.stage === 0 || !tile.inService)
            return;
        selected = selected === tile ? null : tile;
    }

    // a window that has been reset has nothing left to report
    Connections {
        target: root.selected
        ignoreUnknownSignals: true

        function onStageChanged(): void {
            if (root.selected?.stage === 0)
                root.selected = null;
        }
    }

    // the window pointed at, else the first out, else whatever stands
    property QtObject pointed: null
    readonly property QtObject shownTile: pointed ?? Alarms.tiles.find(t => t.stage === 1) ?? Alarms.tiles.find(t => t.stage === 2) ?? Alarms.tiles.find(t => t.stage === 3) ?? null

    // the two flash rates: Alarms', timed to the horn
    readonly property bool fast: Alarms.fast
    readonly property bool slow: Alarms.slow

    // A window is as wide as the longest line engraved on any of them
    // needs. Short of `room` they are narrower, down to that line in
    // slightly smaller letters: only the legends that no longer fit are
    // drawn in, closer first and then smaller (`engrave`).
    readonly property real tilePad: Tokens.s(3) * 2 + 2
    readonly property real tileFull: Math.max(Tokens.s(112), Math.ceil(legendProbe.width) + tilePad)
    readonly property real tileLeast: Math.min(tileFull, Math.ceil(smallProbe.width) + tilePad)
    readonly property real tileWidth: {
        const n = Alarms.board.length;
        if (room <= 0 || n === 0)
            return tileFull;
        return Math.max(tileLeast, Math.min(tileFull, Math.floor((room - main.padding * 2 - Tokens.s(5) * (n - 1)) / n)));
    }
    readonly property int smallLegend: Math.round(Tokens.font.tiny * 0.9)

    // the letters of a legend on a window this wide: their size, and the
    // space between them
    function engrave(legend: string): var {
        const n = legend.split("\n").reduce((a, l) => Math.max(a, l.length), 0);
        const each = legendProbe.width / Math.max(1, legendProbe.text.length);
        const spare = n === 0 ? 0 : (tileWidth - tilePad) / n - each;
        if (spare >= 0)
            return {
                size: Tokens.font.tiny,
                spacing: 0.4
            };
        if (spare >= -0.4)
            return {
                size: Tokens.font.tiny,
                spacing: 0.4 + spare
            };
        return {
            size: smallLegend,
            spacing: 0
        };
    }

    TextMetrics {
        id: legendProbe

        font.family: Tokens.font.mono
        font.pixelSize: Tokens.font.tiny
        font.weight: Font.Bold
        font.letterSpacing: 0.4
        text: Alarms.tiles.reduce((a, t) => t.legend.split("\n").reduce((b, l) => l.length > b.length ? l : b, a), "")
    }

    TextMetrics {
        id: smallProbe

        font.family: Tokens.font.mono
        font.pixelSize: root.smallLegend
        font.weight: Font.Bold
        text: legendProbe.text
    }

    component Window: Item {
        id: window

        // null: a spare, blank
        required property var modelData
        readonly property QtObject tile: modelData
        readonly property color tone: tile?.warn ? Colours.hazard : Colours.accent
        readonly property int stage: tile?.stage ?? 0
        readonly property bool lit: !!tile && (Alarms.lampTest || stage === 3 || (stage === 1 && root.fast) || (stage === 2 && root.slow))

        width: root.tileWidth
        height: Tokens.s(50)
        opacity: tile?.inService ? 1 : 0.38

        CutBox {
            anchors.fill: parent
            tl: Tokens.s(4)
            br: Tokens.s(4)
            color: window.lit ? window.tone : Colours.crust
            borderColor: window.lit || window.stage === 4 ? window.tone : hover.containsMouse ? Colours.edgeStrong : Colours.edge
        }
        // its report is out: a mark on the side the tray leaves by
        Rectangle {
            visible: !!window.tile && root.selected === window.tile
            x: root.trayLeft ? -Tokens.s(3) : parent.width - width + Tokens.s(3)
            anchors.verticalCenter: parent.verticalCenter
            width: 2
            height: parent.height - Tokens.s(12)
            color: Colours.coolant
        }
        // the lamp behind the window: brighter in the middle
        Rectangle {
            visible: window.lit
            anchors.fill: parent
            anchors.margins: 1
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: Qt.rgba(1, 1, 1, 0.16)
                }
                GradientStop {
                    position: 0.5
                    color: "transparent"
                }
                GradientStop {
                    position: 1
                    color: Qt.rgba(0, 0, 0, 0.22)
                }
            }
        }
        Text {
            readonly property var letters: root.engrave(text)

            anchors.fill: parent
            anchors.margins: Tokens.s(3)
            text: window.tile?.legend ?? ""
            // (a legend can come over IPC: `alarms trip`. Letters only)
            textFormat: Text.PlainText
            color: window.lit ? Colours.crust : window.stage === 4 ? window.tone : Colours.engraving
            font.family: Tokens.font.mono
            font.pixelSize: letters.size
            font.weight: Font.Bold
            font.letterSpacing: letters.spacing
            lineHeight: 1.1
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            renderType: Text.NativeRendering
        }
        MouseArea {
            id: hover

            anchors.fill: parent
            enabled: !!window.tile
            hoverEnabled: true
            cursorShape: window.stage > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.pick(window.tile)
            onContainsMouseChanged: {
                if (containsMouse)
                    root.pointed = window.tile;
                else if (root.pointed === window.tile)
                    root.pointed = null;
            }
        }
    }

    Binding {
        target: Alarms
        property: "lampTest"
        value: true
        when: testKey.pressed
    }

    // The report tray: a plate of its own that ejects from the panel's right
    // edge, as the core monitor's fuel channels do (see CoreMonitor).
    Item {
        id: tray

        readonly property real rim: root.rim

        x: root.trayLeft ? -width : main.width
        y: Math.max(0, main.height - height - Tokens.s(6))
        width: fold.width
        height: fold.height
        clip: true
        visible: root.shown > 0

        MachinedPlate {
            id: fold

            readonly property QtObject t: root.reported
            readonly property color tone: !t ? Colours.label : t.warn ? Colours.hazard : Colours.accent
            readonly property var lines: !t ? [] : t.pages.length > 0 ? t.pages : t.say ? [t.say] : []

            // (never past the stop: a rebound would show a gap)
            x: root.trayLeft ? Math.max(0, width - root.shown) : Math.min(0, root.shown - width)
            edge: root.trayLeft ? "right" : "left"
            gusset: Tokens.s(10)
            cutStart: Tokens.s(14)
            cutEnd: Tokens.s(8)
            along: Math.max(Tokens.s(200), main.height - gusset * 2 - Tokens.s(40))
            out: Tokens.s(360) + tray.rim
            accent: tone

            Column {
                id: page

                x: root.trayLeft ? Tokens.s(16) : Tokens.s(18) + tray.rim
                y: fold.gusset + Tokens.s(14)
                width: fold.width - Tokens.s(34) - tray.rim
                spacing: Tokens.s(8)

                Txt {
                    width: parent.width
                    text: fold.t?.legend.replace("\n", " ") ?? ""
                    color: fold.tone
                    font.pixelSize: Tokens.font.small
                    font.weight: Font.Bold
                    font.letterSpacing: 1
                    elide: Text.ElideRight
                }
                Txt {
                    width: parent.width
                    text: {
                        const t = fold.t;
                        if (!t)
                            return "";
                        const state = ["NORMAL", "ALARM · FIRST OUT", "ALARM", "ACKNOWLEDGED", "CLEARED · RESET"][t.stage];
                        return state + (t.since > 0 ? "  ·  SINCE " + Qt.formatDateTime(new Date(t.since), "d MMM hh:mm") : "");
                    }
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: 0.6
                    elide: Text.ElideRight
                }
                Txt {
                    width: parent.width
                    text: fold.t?.what ?? ""
                    color: Colours.text
                    font.pixelSize: Tokens.font.small
                    wrapMode: Text.Wrap
                }
                // where the window has somewhere to look: the units window
                // on the failed unit, the spent fuel pool on the full mount
                Txt {
                    visible: !!fold.t?.open && fold.lines.length > 0 && fold.t?.key !== "vpn"
                    text: fold.t?.key === "volume" ? "SURVEY POOL ›" : "OPEN UNITS ›"
                    color: openHit.containsMouse ? Colours.coolant : Colours.lit(fold.tone)
                    font.pixelSize: Tokens.font.tiny
                    font.weight: Font.Bold
                    font.letterSpacing: 1

                    MouseArea {
                        id: openHit

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Sounds.play("tick");
                            fold.t.open(fold.lines[0]);
                        }
                    }
                }

                // the report: every line of it, behind glass; the wheel
                // runs through a long one
                Display {
                    width: parent.width
                    height: fold.height - fold.gusset * 2 - Tokens.s(28) - y
                    padX: Tokens.s(10)
                    padY: Tokens.s(8)

                    Flickable {
                        id: scroll

                        width: parent.width
                        height: parent.height
                        contentHeight: report.height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        Column {
                            id: report

                            width: scroll.width
                            spacing: Tokens.s(8)

                            Txt {
                                visible: fold.lines.length === 0
                                width: parent.width
                                text: fold.t?.stage === 4 ? "The cause has cleared. RESET puts the window out." : "Nothing more to report."
                                color: Colours.displayLabel
                                font.pixelSize: Tokens.font.tiny
                                wrapMode: Text.Wrap
                            }
                            Repeater {
                                model: fold.lines

                                Row {
                                    id: entry

                                    required property string modelData
                                    required property int index

                                    width: report.width
                                    spacing: Tokens.s(8)

                                    Txt {
                                        id: number

                                        text: String(entry.index + 1).padStart(2, "0")
                                        color: Colours.lit(fold.tone)
                                        font.pixelSize: Tokens.font.tiny
                                        font.weight: Font.Bold
                                    }
                                    Txt {
                                        width: parent.width - number.width - parent.spacing
                                        text: entry.modelData
                                        textFormat: Text.PlainText
                                        color: lineHit.containsMouse ? Colours.coolant : Colours.displayText
                                        font.pixelSize: Tokens.font.tiny
                                        wrapMode: Text.Wrap
                                        verticalAlignment: Text.AlignTop

                                        // a line names what failed or filled:
                                        // click to open it (units, the pool)
                                        MouseArea {
                                            id: lineHit

                                            anchors.fill: parent
                                            enabled: !!fold.t?.open
                                            hoverEnabled: enabled
                                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: {
                                                Sounds.play("tick");
                                                fold.t.open(entry.modelData);
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Coast {
                            target: scroll
                        }
                    }
                }
            }
        }
    }

    Panel {
        id: main

        onLockRequested: on => root.lockRequested(on)

        title: "Annunciator"
        tag: Alarms.unacked > 0 ? Alarms.unacked + " UNACKNOWLEDGED" : Alarms.standing > 0 ? Alarms.standing + " STANDING" : Alarms.cleared > 0 ? Alarms.cleared + " TO RESET" : "ALL CLEAR"
        accent: Alarms.unacked > 0 ? (Alarms.severe ? Colours.accent : Colours.hazard) : Alarms.standing > 0 ? Colours.hazard : Colours.uranium

        ColumnLayout {
            spacing: Tokens.s(10)

            // a column to a system (Alarms.board), its name engraved over it
            Row {
                spacing: Tokens.s(5)

                Repeater {
                    model: Alarms.board

                    Column {
                        id: bank

                        required property var modelData

                        spacing: Tokens.s(5)

                        Txt {
                            width: root.tileWidth
                            text: bank.modelData.title
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                            horizontalAlignment: Text.AlignHCenter
                        }
                        Repeater {
                            model: bank.modelData.tiles

                            Window {}
                        }
                    }
                }
            }

            // what the window pointed at (or the first out) is saying
            Display {
                Layout.fillWidth: true
                implicitHeight: Math.max(Tokens.s(46), reading.implicitHeight + padY * 2)
                padX: Tokens.s(10)
                padY: Tokens.s(6)

                Column {
                    id: reading

                    width: parent.width
                    spacing: Tokens.s(3)

                    Txt {
                        readonly property QtObject t: root.shownTile
                        readonly property color tone: !t ? Colours.displayUranium : t.warn ? Colours.displayHazard : Colours.displayAccent

                        width: parent.width
                        text: {
                            if (Alarms.lampTest)
                                return "LAMP TEST";
                            if (!Config.alarms.enabled)
                                return "ANNUNCIATOR OUT OF SERVICE";
                            if (!t)
                                return "ALL WINDOWS CLEAR";
                            const state = !t.inService ? "NOT FITTED" : ["NORMAL", "ALARM · FIRST OUT", "ALARM", "ACKNOWLEDGED", "CLEARED · RESET"][t.stage];
                            return t.legend.replace("\n", " ") + "  ·  " + state;
                        }
                        color: Alarms.lampTest ? Colours.displayText : t && (t.stage === 0 || !t.inService) ? Colours.displayText : tone
                        font.pixelSize: Tokens.font.small
                        font.weight: Font.Bold
                        font.letterSpacing: 1
                        elide: Text.ElideRight
                    }
                    Txt {
                        readonly property QtObject t: root.shownTile

                        width: parent.width
                        text: {
                            if (Alarms.lampTest)
                                return "Every window and bar lamp should be lit";
                            if (!t)
                                return "Point at a window to read it";
                            return t.say && t.stage > 0 ? `${t.what}: ${t.say}` : t.what;
                        }
                        color: Colours.displayLabel
                        font.pixelSize: Tokens.font.tiny
                        elide: Text.ElideRight
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.s(6)

                Key {
                    Layout.fillWidth: true
                    text: "ACK"
                    led: true
                    lit: Alarms.unacked > 0
                    lamp: Alarms.severe ? Colours.accent : Colours.hazard
                    onClicked: Alarms.ack()
                }
                Key {
                    Layout.fillWidth: true
                    text: "RESET"
                    led: true
                    lit: Alarms.cleared > 0
                    lamp: Colours.coolant
                    onClicked: Alarms.reset()
                }
                Key {
                    id: testKey

                    Layout.fillWidth: true
                    text: "TEST"
                    led: true
                    lit: Alarms.lampTest
                    lamp: Colours.uranium
                }
                // the record of the board's turns, and the logs behind
                // them, in a window of their own
                Key {
                    Layout.fillWidth: true
                    text: "HISTORY"
                    led: true
                    lit: ShellState.alarmHistoryOpen
                    lamp: Colours.coolant
                    onClicked: ShellApps.find("alarms").toggle()
                }
            }
        }
    }
}
