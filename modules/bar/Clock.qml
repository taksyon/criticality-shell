// modules/bar/Clock.qml
import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components

// The shift clock, stacked to fit the bar: 7-segment hours over minutes in
// the accent, seconds in the hazard colour, lit behind a dark display
// window, then the date as engraved legends. Hover for the calendar. On a
// wide bar (`wide` from the bar) it lies on its side: HH:MM on one line,
// seconds beside, and the date as one legend ("FRI 18 DEC"); a click opens
// the calendar there, as on the bar's other wide entries.
Item {
    id: root

    required property Item popouts
    readonly property string popoutName: "clock"
    readonly property bool shown: true
    // set by the bar when it is out of length: the date goes (the popout
    // has it); looseHeight is the height with it, whichever way tight is
    property bool tight: false
    property bool wide: false
    readonly property bool dated: Config.bar.clock.showDate && !tight
    readonly property real looseHeight: glass.height + (Config.bar.clock.showDate ? (wide ? wideDate.implicitHeight : date.implicitHeight) + column.spacing : 0) + Tokens.s(8) * 2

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

        // the digits, lit behind their own glass. They tick, so the glass
        // is drawn by a small window of its own (see Lift): a second going
        // by redraws that and not the screen
        Lift {
            id: glass

            anchors.horizontalCenter: parent.horizontalCenter
            width: Tokens.bar.inner - Tokens.s(5) * 2
            height: implicitHeight
            active: true
            face: Component {
                Display {
                    padX: 2
                    padY: Tokens.s(5)
                    cut: Tokens.s(3)

                    // wide: one line, the digits scaled down to fit across
                    // (out of the glass's measure while hidden: it sizes to its children)
                    Row {
                        visible: root.wide
                        height: visible ? implicitHeight : 0
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Tokens.s(3)
                        readonly property real room: glass.width - 2 * 2
                        // the line at full height, then fitted
                        readonly property real natural: hhmmFull.implicitWidth + (secs.visible ? secsFull.implicitWidth + spacing : 0) + (Config.bar.clock.twentyFourHour ? 0 : Tokens.s(24) + spacing)
                        readonly property real fit: Math.min(1, room / Math.max(1, natural))

                        SevenSegment {
                            id: hhmm

                            height: Math.round(Tokens.s(27) * parent.fit)
                            width: implicitWidth
                            text: Alarms.lampTest ? "88:88" : Time.hours + ":" + Time.minutes
                            color: Colours.displayAccent
                            glow: Tokens.sf(7) * parent.fit
                        }
                        SevenSegment {
                            id: secs

                            visible: Config.bar.clock.showSeconds
                            anchors.bottom: hhmm.bottom
                            height: Math.round(Tokens.s(16) * parent.fit)
                            width: implicitWidth
                            text: Alarms.lampTest ? "88" : Time.seconds
                            color: Colours.displayHazard
                            glow: Tokens.sf(5) * parent.fit
                        }
                        FitTxt {
                            visible: !Config.bar.clock.twentyFourHour
                            anchors.bottom: hhmm.bottom
                            text: Time.amPm
                            label: true
                            color: Colours.displayHazard
                            room: Tokens.s(24)
                        }
                    }
                    Column {
                        visible: !root.wide
                        height: visible ? implicitHeight : 0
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
                            room: glass.width - 2 * 2
                        }
                    }
                }
            }
        }

        Column {
            id: wideDate

            visible: root.dated && root.wide
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: column.spacing

            Item {
                width: 1
                height: Tokens.s(4)
            }
            FitTxt {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Time.format("ddd dd MMM").toUpperCase()
                label: true
                tracking: 1.5
                color: Colours.bright
            }
        }

        Column {
            id: date

            visible: root.dated && !root.wide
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

    // the wide line's measures at full height (never drawn)
    SevenSegment {
        id: hhmmFull

        visible: false
        height: Tokens.s(27)
        text: "88:88"
    }
    SevenSegment {
        id: secsFull

        visible: false
        height: Tokens.s(16)
        text: "88"
    }

    HoverHandler {
        onHoveredChanged: if (hovered)
            root.popouts.hoverOpen(root.wide ? "" : root.popoutName, root.wide ? null : root)
    }
    TapHandler {
        enabled: root.wide
        cursorShape: Qt.PointingHandCursor
        onTapped: if (root.popouts.current === root.popoutName)
            root.popouts.close(true)
        else
            root.popouts.openPinned(root.popoutName, root)
    }
}
