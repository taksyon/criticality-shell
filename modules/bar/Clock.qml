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
    // set by the bar when it is out of length: the date goes (the popout
    // has it); looseHeight is the height with it, whichever way tight is
    property bool tight: false
    readonly property bool dated: Config.bar.clock.showDate && !tight
    readonly property real looseHeight: glass.height + (Config.bar.clock.showDate ? date.implicitHeight + column.spacing : 0) + Tokens.s(8) * 2

    implicitWidth: Tokens.bar.inner
    implicitHeight: column.implicitHeight + Tokens.s(8) * 2

    Plate {
        anchors.fill: parent
        ticks: true
    }

    Column {
        id: column

        anchors.horizontalCenter: parent.horizontalCenter
        y: Tokens.s(8)
        spacing: 2

        // the digits, lit behind their own glass
        Display {
            id: glass

            anchors.horizontalCenter: parent.horizontalCenter
            width: Tokens.bar.inner - Tokens.s(5) * 2
            padX: 2
            padY: Tokens.s(5)
            cut: Tokens.s(3)

            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 2

                SevenSegment {
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: Tokens.s(27)
                    width: implicitWidth
                    text: Alarms.lampTest ? "88" : Time.hours
                    color: Colours.displayAccent
                    glow: Tokens.sf(7)
                }
                SevenSegment {
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: Tokens.s(27)
                    width: implicitWidth
                    text: Alarms.lampTest ? "88" : Time.minutes
                    color: Colours.displayAccent
                    glow: Tokens.sf(7)
                }
                SevenSegment {
                    visible: Config.bar.clock.showSeconds
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: Tokens.s(16)
                    width: implicitWidth
                    text: Alarms.lampTest ? "88" : Time.seconds
                    color: Colours.displayHazard
                    glow: Tokens.sf(5)
                }
                FitTxt {
                    visible: !Config.bar.clock.twentyFourHour
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Time.amPm
                    label: true
                    color: Colours.displayHazard
                    room: glass.width - glass.padX * 2
                }
            }
        }

        Column {
            id: date

            visible: root.dated
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: column.spacing

            Item {
                width: 1
                height: Tokens.s(6)
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Tokens.bar.inner - Tokens.s(6) * 2
                height: 1
                color: Colours.edge
            }
            Item {
                width: 1
                height: Tokens.s(4)
            }
            FitTxt {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Time.format("ddd").toUpperCase()
                label: true
                tracking: 1.5
            }
            FitTxt {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Time.format("dd")
                color: Colours.bright
                size: Tokens.font.body + 1
                weight: Font.Bold
            }
            FitTxt {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Time.format("MMM").toUpperCase()
                label: true
                tracking: 1.5
            }
        }
    }

    HoverHandler {
        onHoveredChanged: if (hovered)
            root.popouts.hoverOpen(root.popoutName, root)
    }
}
