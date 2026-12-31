// modules/bar/Clock.qml
import QtQuick
import Quickshell
import Criticality
import qs.config
import qs.services
import qs.components

// The shift clock, stacked to fit the bar: 7-segment hours over minutes in
// the accent, seconds in the hazard colour, lit behind a dark display
// window, then the date as engraved legends. Hover for the calendar. On a
// wide bar (`wide` from the bar) it lies on its side: HH:MM on one line,
// seconds beside, and the date as one legend ("FRI 18 DEC"); a click opens
// the calendar there, as on the bar's other wide entries. Along the top or
// bottom of the screen (`horizontal`) it is short: HH:MM and the seconds
// on one line behind their glass, the date as one legend under it, and the
// digits as tall as the bar leaves room for over the date (dropped when
// the bar is short of length, the digits keeping their size); hover opens
// the calendar as on the usual bar.
Item {
    id: root

    required property Item popouts
    readonly property string popoutName: "clock"
    readonly property bool shown: true
    // set by the bar when it is out of length: the date goes (the popout
    // has it); looseHeight is the height with it, whichever way tight is
    property bool tight: false
    property bool wide: false
    // the calendar opens on a click, not on hover (from the bar)
    property bool clicks: wide
    property bool horizontal: false
    // the bar's size across its edge: its own bar's, since a screen can
    // have a bar of a size of its own (the bar hands it over)
    property int across: Tokens.bar.widthOf(horizontal)
    readonly property int inner: across - Tokens.s(6) * 2
    readonly property bool dated: Config.bar.clock.showDate && !tight
    // lying along the bar: the digits' height, from the plate's, less the
    // date's line under them (with the date shown at all: dropped for want
    // of length, the digits stay as they are)
    readonly property real rowDigits: Math.max(Tokens.s(12), root.inner - Tokens.s(3) * 2 - Tokens.s(3) * 2 - (Config.bar.clock.showDate ? rowDate.implicitHeight + column.rowSpacing : 0))
    // (lying along the bar its length with the date, as looseHeight is)
    readonly property real looseWidth: Math.max(glass.width, Config.bar.clock.showDate ? rowDate.implicitWidth : 0) + Tokens.s(8) * 2
    readonly property real looseHeight: glass.height + (Config.bar.clock.showDate ? (wide ? wideDate.implicitHeight : date.implicitHeight) + column.rowSpacing : 0) + Tokens.s(8) * 2

    implicitWidth: horizontal ? column.implicitWidth + Tokens.s(8) * 2 : root.inner
    implicitHeight: horizontal ? root.inner : column.implicitHeight + Tokens.s(8) * 2

    Plate {
        anchors.fill: parent
        ticks: true
    }

    // the glass over the date
    Grid {
        id: column

        x: root.horizontal ? Tokens.s(8) : (parent.width - width) / 2
        y: root.horizontal ? (parent.height - height) / 2 : Tokens.s(8)
        columns: 1
        rowSpacing: 2
        horizontalItemAlignment: Grid.AlignHCenter
        verticalItemAlignment: Grid.AlignVCenter

        // the digits, lit behind their own glass. They tick, so the glass
        // is drawn by a small window of its own (see Lift): a second going
        // by redraws that and not the screen
        SecondsReader {
            on: Config.bar.clock.showSeconds && root.visible && (root.QsWindow.window?.barReveal ?? 1) > 0 && !ShellState.sessionLocked
        }
        Lift {
            id: glass

            // (lying along the bar, as long as its line at full height: from
            // the measures below, as its own size would chase the glass's)
            width: root.horizontal ? rowHhmmFull.implicitWidth + (Config.bar.clock.showSeconds ? Tokens.s(3) + rowSecsFull.implicitWidth : 0) + (Config.bar.clock.twentyFourHour ? 0 : Tokens.s(3) + Tokens.s(24)) + Tokens.s(4) * 2 + 2 : root.inner - Tokens.s(5) * 2
            height: implicitHeight
            active: true
            face: Component {
                Display {
                    padX: root.horizontal ? Tokens.s(4) : 2
                    padY: root.horizontal ? Tokens.s(3) : Tokens.s(5)
                    cut: Tokens.s(3)

                    // lying along the bar: one line at the height there is
                    Row {
                        visible: root.horizontal
                        height: visible ? implicitHeight : 0
                        spacing: Tokens.s(3)

                        SevenSegment {
                            id: rowHhmm

                            height: root.rowDigits
                            width: implicitWidth
                            text: Alarms.lampTest ? "88:88" : Time.hours + ":" + Time.minutes
                            color: Colours.displayAccent
                            glow: Tokens.sf(7) * root.rowDigits / Tokens.s(27)
                        }
                        SevenSegment {
                            visible: Config.bar.clock.showSeconds
                            anchors.bottom: rowHhmm.bottom
                            height: Math.round(root.rowDigits * 0.6)
                            width: implicitWidth
                            text: Alarms.lampTest ? "88" : Time.seconds
                            color: Colours.displayHazard
                            glow: Tokens.sf(5) * root.rowDigits / Tokens.s(27)
                        }
                        FitTxt {
                            visible: !Config.bar.clock.twentyFourHour
                            anchors.bottom: rowHhmm.bottom
                            text: Time.amPm
                            label: true
                            color: Colours.displayHazard
                            room: Tokens.s(24)
                        }
                    }

                    // wide: one line, the digits scaled down to fit across
                    // (out of the glass's measure while hidden: it sizes to its children)
                    Row {
                        visible: root.wide && !root.horizontal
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
                        visible: !root.wide && !root.horizontal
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

        // lying along the bar: the date as one legend under the glass
        FitTxt {
            id: rowDate

            visible: root.dated && root.horizontal
            text: Time.format("ddd dd MMM").toUpperCase()
            label: true
            tracking: 1.5
            color: Colours.bright
            room: Tokens.s(120)
        }

        Column {
            id: wideDate

            visible: root.dated && root.wide
            spacing: column.rowSpacing

            Item {
                width: 1
                height: Tokens.s(4)
            }
            FitTxt {
                room: root.inner - Tokens.s(4) * 2
                anchors.horizontalCenter: parent.horizontalCenter
                text: Time.format("ddd dd MMM").toUpperCase()
                label: true
                tracking: 1.5
                color: Colours.bright
            }
        }

        Column {
            id: date

            visible: root.dated && !root.wide && !root.horizontal
            spacing: column.rowSpacing

            Item {
                width: 1
                height: Tokens.s(6)
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.inner - Tokens.s(6) * 2
                height: 1
                color: Colours.edge
            }
            Item {
                width: 1
                height: Tokens.s(4)
            }
            FitTxt {
                room: root.inner - Tokens.s(4) * 2
                anchors.horizontalCenter: parent.horizontalCenter
                text: Time.format("ddd").toUpperCase()
                label: true
                tracking: 1.5
            }
            FitTxt {
                room: root.inner - Tokens.s(4) * 2
                anchors.horizontalCenter: parent.horizontalCenter
                text: Time.format("dd")
                color: Colours.bright
                size: Tokens.font.body + 1
                weight: Font.Bold
            }
            FitTxt {
                room: root.inner - Tokens.s(4) * 2
                anchors.horizontalCenter: parent.horizontalCenter
                text: Time.format("MMM").toUpperCase()
                label: true
                tracking: 1.5
            }
        }
    }

    // the line's measures lying along the bar (never drawn)
    SevenSegment {
        id: rowHhmmFull

        visible: false
        height: root.rowDigits
        text: "88:88"
    }
    SevenSegment {
        id: rowSecsFull

        visible: false
        height: Math.round(root.rowDigits * 0.6)
        text: "88"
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
            root.popouts.hoverOpen(root.clicks ? "" : root.popoutName, root.clicks ? null : root)
    }
    TapHandler {
        enabled: root.clicks
        cursorShape: Qt.PointingHandCursor
        onTapped: if (root.popouts.current === root.popoutName)
            root.popouts.close(true)
        else
            root.popouts.openPinned(root.popoutName, root)
    }
}
