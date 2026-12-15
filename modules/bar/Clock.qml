import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components

// The shift clock, stacked to fit the bar: 7-segment hours over minutes in
// the accent, seconds in the hazard colour, lit behind a dark display
// window, then the date as engraved legends. Hover for the calendar.
Item {
    id: root

    required property Item popouts
    readonly property string popoutName: "clock"
    readonly property bool shown: true

    implicitWidth: Tokens.bar.inner
    implicitHeight: column.implicitHeight + 16

    Plate {
        anchors.fill: parent
        ticks: true
    }

    Column {
        id: column

        anchors.horizontalCenter: parent.horizontalCenter
        y: 8
        spacing: 2

        // the digits, lit behind their own glass
        Display {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Tokens.bar.inner - 10
            padX: 2
            padY: 5
            cut: 3

            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 2

                SevenSegment {
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 27
                    width: implicitWidth
                    text: Alarms.lampTest ? "88" : Time.hours
                    color: Colours.displayAccent
                    glow: 7
                }
                SevenSegment {
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 27
                    width: implicitWidth
                    text: Alarms.lampTest ? "88" : Time.minutes
                    color: Colours.displayAccent
                    glow: 7
                }
                SevenSegment {
                    visible: Config.bar.clock.showSeconds
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 16
                    width: implicitWidth
                    text: Alarms.lampTest ? "88" : Time.seconds
                    color: Colours.displayHazard
                    glow: 5
                }
                Txt {
                    visible: !Config.bar.clock.twentyFourHour
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Time.amPm
                    label: true
                    color: Colours.displayHazard
                    font.pixelSize: Tokens.font.tiny
                }
            }
        }

        Item {
            visible: Config.bar.clock.showDate
            width: 1
            height: 6
        }
        Rectangle {
            visible: Config.bar.clock.showDate
            anchors.horizontalCenter: parent.horizontalCenter
            width: Tokens.bar.inner - 12
            height: 1
            color: Colours.edge
        }
        Item {
            visible: Config.bar.clock.showDate
            width: 1
            height: 4
        }
        Txt {
            visible: Config.bar.clock.showDate
            anchors.horizontalCenter: parent.horizontalCenter
            text: Time.format("ddd").toUpperCase()
            label: true
            font.pixelSize: Tokens.font.tiny
            font.letterSpacing: 1.5
        }
        Txt {
            visible: Config.bar.clock.showDate
            anchors.horizontalCenter: parent.horizontalCenter
            text: Time.format("dd")
            color: Colours.bright
            font.pixelSize: Tokens.font.body + 1
            font.weight: Font.Bold
        }
        Txt {
            visible: Config.bar.clock.showDate
            anchors.horizontalCenter: parent.horizontalCenter
            text: Time.format("MMM").toUpperCase()
            label: true
            font.pixelSize: Tokens.font.tiny
            font.letterSpacing: 1.5
        }
    }

    HoverHandler {
        onHoveredChanged: if (hovered)
            root.popouts.hoverOpen(root.popoutName, root)
    }
}
