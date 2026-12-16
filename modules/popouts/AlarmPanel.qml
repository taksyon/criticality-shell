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
Panel {
    id: root

    title: "Annunciator"
    tag: Alarms.unacked > 0 ? Alarms.unacked + " UNACKNOWLEDGED" : Alarms.standing > 0 ? Alarms.standing + " STANDING" : Alarms.cleared > 0 ? Alarms.cleared + " TO RESET" : "ALL CLEAR"
    accent: Alarms.unacked > 0 ? (Alarms.severe ? Colours.accent : Colours.hazard) : Alarms.standing > 0 ? Colours.hazard : Colours.uranium

    // the window pointed at, else the first out, else whatever stands
    property QtObject pointed: null
    readonly property QtObject shownTile: pointed ?? Alarms.tiles.find(t => t.stage === 1) ?? Alarms.tiles.find(t => t.stage === 2) ?? Alarms.tiles.find(t => t.stage === 3) ?? null

    // the two flash rates, shared so every window keeps step
    property bool fast: true
    property bool slow: true

    Timer {
        running: Alarms.unacked > 0
        interval: 170
        repeat: true
        property int n: 0
        onRunningChanged: {
            n = 0;
            root.fast = root.slow = true;
        }
        onTriggered: {
            n++;
            root.fast = n % 2 === 0;
            if (n % 3 === 0)
                root.slow = !root.slow;
        }
    }

    Binding {
        target: Alarms
        property: "lampTest"
        value: true
        when: testKey.pressed
    }

    ColumnLayout {
        spacing: 10

        Grid {
            columns: 4
            spacing: 5

            Repeater {
                model: Alarms.tiles

                Item {
                    id: window

                    required property QtObject modelData
                    readonly property QtObject tile: modelData
                    readonly property color tone: tile.warn ? Colours.hazard : Colours.accent
                    readonly property int stage: tile.stage
                    readonly property bool lit: Alarms.lampTest || stage === 3 || (stage === 1 && root.fast) || (stage === 2 && root.slow)

                    width: 112
                    height: 50
                    opacity: tile.inService ? 1 : 0.38

                    CutBox {
                        anchors.fill: parent
                        tl: 4
                        br: 4
                        color: window.lit ? window.tone : Colours.crust
                        borderColor: window.lit || window.stage === 4 ? window.tone : hover.containsMouse ? Colours.edgeStrong : Colours.edge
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
                        anchors.fill: parent
                        anchors.margins: 3
                        text: window.tile.legend
                        color: window.lit ? Colours.crust : window.stage === 4 ? window.tone : Colours.engraving
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.tiny
                        font.weight: Font.Bold
                        font.letterSpacing: 0.4
                        lineHeight: 1.1
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        renderType: Text.NativeRendering
                    }
                    MouseArea {
                        id: hover

                        anchors.fill: parent
                        hoverEnabled: true
                        onContainsMouseChanged: {
                            if (containsMouse)
                                root.pointed = window.tile;
                            else if (root.pointed === window.tile)
                                root.pointed = null;
                        }
                    }
                }
            }
            // blank windows fill out the last row, as on a real board
            Repeater {
                model: (4 - Alarms.tiles.length % 4) % 4

                CutBox {
                    width: 112
                    height: 50
                    tl: 4
                    br: 4
                    opacity: 0.38
                    color: Colours.crust
                    borderColor: Colours.edge
                }
            }
        }

        // what the window pointed at (or the first out) is saying
        Display {
            Layout.fillWidth: true
            implicitHeight: 46
            padX: 10
            padY: 6

            Column {
                width: parent.width
                spacing: 3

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
                        return t.detail && t.stage > 0 ? `${t.what}: ${t.detail}` : t.what;
                    }
                    color: Colours.displayLabel
                    font.pixelSize: Tokens.font.tiny
                    elide: Text.ElideRight
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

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
        }
    }
}
