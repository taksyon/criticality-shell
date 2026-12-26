// modules/journal/JournalPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// THE SEQUENCE OF EVENTS: the journal, live (services/Journal), a line a
// row: its time, its unit, its priority as the colour of the band down
// its left, and its message, always as plain text.
//   - The filters: text (in the message or the unit's name), a unit from
//     those seen (or a click on a row's unit), and the priority gauge,
//     whose cells light up to the least urgent priority shown.
//   - HOLD stops the rows moving (the lines read meanwhile wait, counted,
//     and go in on FOLLOW); Space does the same with the list in hand,
//     End goes back to the newest line. Scrolled up, the list stays where
//     it is while lines come in.
//   crit-shell ipc call journal toggle | open | close
Item {
    id: pane

    Component.onCompleted: Journal.pane = pane
    Component.onDestruction: {
        if (Journal.pane === pane)
            Journal.pane = null;
    }

    readonly property JournalModel lines: Journal.lines
    readonly property var names: ["EMERG", "ALERT", "CRIT", "ERR", "WARN", "NOTICE", "INFO", "DEBUG"]

    // what comes back with the window after a restart (AppWindow.shows)
    // (the unit and the priority are its service's: ShellApps)
    function leaves(): var {
        return {
            query: search.text
        };
    }
    function takes(c: var): void {
        search.text = String(c.query ?? "");
    }

    function tone(p: int): color {
        return p <= 2 ? Colours.accent : p === 3 ? Colours.peach : p === 4 ? Colours.hazard : p === 5 ? Colours.ion : p === 6 ? Colours.coolant : Colours.engraving;
    }
    function hold(on: bool): void {
        Sounds.play("tick");
        lines.paused = on;
        if (!on)
            list.pin();
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: e => {
            if (e.key === Qt.Key_Space) {
                pane.hold(!pane.lines.paused);
                e.accepted = true;
            } else if (e.key === Qt.Key_End) {
                list.pin();
                e.accepted = true;
            }
        }

        // ---- header ------------------------------------------------------
        Item {
            id: header

            x: Tokens.t(20)
            y: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            height: Tokens.t(44)

            Rectangle {
                width: Tokens.t(4)
                height: parent.height
                color: Journal.error ? Colours.accent : pane.lines.paused ? Colours.hazard : Journal.following ? Colours.coolant : Colours.engraving
            }
            Column {
                x: Tokens.t(14)
                width: parent.width - x - holdKey.width - Tokens.t(16)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(3)

                Txt {
                    text: "SEQUENCE OF EVENTS"
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    width: parent.width
                    elide: Text.ElideRight
                    text: Journal.error || [pane.lines.count + " SHOWN", pane.lines.total + " HELD" + (pane.lines.dropped > 0 ? " (OLDEST DROPPED)" : ""), pane.lines.paused ? "ON HOLD, " + pane.lines.held + " WAITING" : Journal.following ? "FOLLOWING" : "STOPPED"].join("  ·  ")
                    label: true
                    color: Journal.error ? Colours.accent : pane.lines.paused ? Colours.hazard : Colours.coolant
                    font.pixelSize: Tokens.font.tiny
                }
            }
            Key {
                id: holdKey

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.t(110)
                height: Tokens.t(36)
                text: pane.lines.paused ? "FOLLOW" : "HOLD"
                led: true
                lit: pane.lines.paused
                lamp: Colours.hazard
                onClicked: pane.hold(!pane.lines.paused)
            }
        }

        // ---- filters -----------------------------------------------------
        Flow {
            id: filters

            x: Tokens.t(20)
            anchors.top: header.bottom
            anchors.topMargin: Tokens.t(14)
            width: parent.width - Tokens.t(40)
            spacing: Tokens.t(10)

            SetField {
                id: search

                width: Math.max(Tokens.t(220), filters.width - unitBox.width - gauge.width - Tokens.t(20))
                scratch: true
                hint: "Narrow by text in the message or unit"
                onTextChanged: pane.lines.text = text.trim()
            }
            SetCombo {
                id: unitBox

                width: Tokens.t(240)
                options: [
                    {
                        v: "",
                        l: "EVERY UNIT"
                    }
                ].concat(pane.lines.units.map(u => ({
                            v: u,
                            l: u
                        })))
                value: pane.lines.unit
                onPicked: v => pane.lines.unit = v
            }
            // the priorities, most urgent first: lit up to the least
            // urgent one shown
            Row {
                id: gauge

                height: Tokens.t(26)
                spacing: Tokens.t(2)

                Repeater {
                    model: 8

                    Item {
                        id: cell

                        required property int index
                        readonly property bool lit: index <= pane.lines.priority

                        width: Tokens.t(58)
                        height: gauge.height

                        CutBox {
                            anchors.fill: parent
                            tl: cell.index === 0 ? Tokens.t(5) : 0
                            br: cell.index === 7 ? Tokens.t(5) : 0
                            color: cell.lit ? Colours.alpha(pane.tone(cell.index), 0.22) : Colours.base
                            borderColor: cellMouse.containsMouse ? Colours.edgeStrong : cell.lit ? pane.tone(cell.index) : Colours.edge
                        }
                        Txt {
                            anchors.centerIn: parent
                            text: pane.names[cell.index]
                            label: true
                            color: cell.lit ? pane.tone(cell.index) : Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                        MouseArea {
                            id: cellMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Sounds.play("tick");
                                pane.lines.priority = cell.index;
                            }
                        }
                    }
                }
            }
        }

        // ---- the lines ---------------------------------------------------
        Rectangle {
            id: screen

            x: Tokens.t(20)
            anchors.top: filters.bottom
            anchors.topMargin: Tokens.t(12)
            width: parent.width - Tokens.t(40)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Tokens.t(16)
            color: Colours.display
            border.color: Colours.displayEdge
            border.width: 1

            ListView {
                id: list

                objectName: "journalLines"
                // at the newest line: lines coming in keep it there
                property bool pinned: true
                // (the list moved by the pin itself, not by you)
                property bool pinning: false

                function pin(): void {
                    pinning = true;
                    positionViewAtEnd();
                    pinning = false;
                    pinned = true;
                }

                anchors.fill: parent
                anchors.margins: 1
                clip: true
                model: pane.lines
                boundsBehavior: Flickable.StopAtBounds
                onContentYChanged: if (!pinning)
                    pinned = contentY + height >= contentHeight + originY - Tokens.t(8)
                onCountChanged: if (pinned && !pane.lines.paused)
                    Qt.callLater(pin)
                T.ScrollBar.vertical: T.ScrollBar {
                    width: Tokens.t(6)
                    contentItem: Rectangle {
                        color: Colours.edgeStrong
                    }
                }

                Coast {
                    target: list
                }

                delegate: Item {
                    id: row

                    required property int index
                    required property string time
                    required property string date
                    required property string unit
                    required property int priority
                    required property string message
                    required property string pid

                    width: ListView.view.width
                    height: Math.max(Tokens.t(22), body.implicitHeight + Tokens.t(6))

                    Rectangle {
                        anchors.fill: parent
                        visible: rowMouse.containsMouse
                        color: Colours.displayGrid
                    }
                    // the priority, as a band down the left
                    Rectangle {
                        x: Tokens.t(4)
                        y: Tokens.t(3)
                        width: Tokens.t(4)
                        height: parent.height - Tokens.t(6)
                        color: pane.tone(row.priority)
                    }
                    Txt {
                        id: when

                        x: Tokens.t(16)
                        y: Tokens.t(3)
                        height: Tokens.t(16)
                        text: row.time
                        color: Colours.displayLabel
                        font.pixelSize: Tokens.font.small
                    }
                    Txt {
                        id: unitName

                        x: when.x + Tokens.t(84)
                        y: Tokens.t(3)
                        width: Tokens.t(190)
                        height: Tokens.t(16)
                        text: row.unit
                        elide: Text.ElideRight
                        color: unitMouse.containsMouse ? Colours.bright : pane.lines.unit === row.unit ? Colours.ion : Colours.displayCoolant
                        font.pixelSize: Tokens.font.small

                        MouseArea {
                            id: unitMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Sounds.play("tick");
                                pane.lines.unit = pane.lines.unit === row.unit ? "" : row.unit;
                            }
                        }
                    }
                    Txt {
                        id: body

                        x: unitName.x + unitName.width + Tokens.t(12)
                        y: Tokens.t(3)
                        width: parent.width - x - Tokens.t(14)
                        text: row.message
                        wrapMode: Text.WrapAnywhere
                        maximumLineCount: 6
                        elide: Text.ElideRight
                        verticalAlignment: Text.AlignTop
                        color: row.priority <= 3 ? Colours.bright : row.priority === 7 ? Colours.displayLabel : Colours.displayText
                        font.pixelSize: Tokens.font.small
                    }
                    MouseArea {
                        id: rowMouse

                        anchors.fill: body
                        hoverEnabled: true
                        acceptedButtons: Qt.RightButton
                        // a right click copies the line whole
                        onClicked: {
                            Quickshell.clipboardText = pane.lines.lineAt(row.index);
                            Sounds.play("tick");
                        }
                    }
                }
            }
            Txt {
                anchors.centerIn: parent
                visible: list.count === 0
                text: Journal.error || (pane.lines.total > 0 ? "NO LINE PASSES THE FILTERS" : Journal.following ? "WAITING FOR THE JOURNAL…" : "THE FOLLOW IS STOPPED")
                label: true
                color: Journal.error ? Colours.accent : Colours.label
            }
            // back to the newest line, when scrolled away from it
            SetButton {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: Tokens.t(12)
                visible: !list.pinned && list.count > 0
                glyph: "vertical_align_bottom"
                text: "NEWEST"
                onClicked: list.pin()
            }
        }
    }

    Connections {
        target: pane.lines

        function onFilterChanged(): void {
            list.pin();
        }
    }
}
