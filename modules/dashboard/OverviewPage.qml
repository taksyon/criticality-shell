pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Criticality
import qs.config
import qs.services
import qs.components

// DASHBOARD: the shift at a glance. Shift clock and operator, the month,
// the core, what's on the audio feed, and conditions outside. The core and
// weather panels open their full pages; the month's key (or a click on a
// day) brings the full calendar out of it (modules/planner), and its days
// are marked where something is logged.
Item {
    id: root

    property bool live: false
    readonly property string user: (Quickshell.env("USER") ?? "").toUpperCase()

    // the full calendar grows out of this
    readonly property alias calendarPanel: cal

    signal openPage(int tab)

    implicitHeight: column.implicitHeight

    FileView {
        id: hostFile

        path: "/etc/hostname"
        printErrors: false
    }

    component Field: Column {
        property string name
        property string value
        property color colour: Colours.text

        spacing: 2

        Txt {
            text: parent.name
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            text: parent.value
            color: parent.colour
            font.pixelSize: Tokens.font.body
            font.weight: Font.Bold
        }
    }

    Column {
        id: column

        width: parent.width
        spacing: 8

        // ---- row 1: shift, calendar, core --------------------------------
        Row {
            id: row1

            spacing: 8
            height: Math.max(shift.implicitHeight, cal.implicitHeight, core.implicitHeight)

            Panel {
                id: shift

                width: 290
                height: parent.height
                title: "Shift"
                tag: "ON DUTY"
                accent: Colours.accent

                Column {
                    width: 262
                    spacing: 10

                    Display {
                        padX: 12
                        padY: 9

                        Row {
                            spacing: 8

                            SevenSegment {
                                height: 54
                                width: implicitWidth
                                text: Time.hours + ":" + Time.minutes
                                color: Colours.displayAccent
                                glow: 11
                            }
                            SevenSegment {
                                anchors.bottom: parent.bottom
                                height: 26
                                width: implicitWidth
                                text: Time.seconds
                                color: Colours.displayHazard
                                glow: 6
                            }
                        }
                    }
                    Txt {
                        text: Time.format("dddd  dd  MMMM  yyyy")
                        label: true
                        color: Colours.text
                        font.letterSpacing: 2.6
                    }
                    Divider {
                        width: parent.width
                    }
                    Grid {
                        columns: 2
                        columnSpacing: 26
                        rowSpacing: 8

                        Field {
                            name: "OPERATOR"
                            value: root.user
                            colour: Colours.coolant
                        }
                        Field {
                            name: "STATION"
                            value: hostFile.text().trim().toUpperCase()
                        }
                        Field {
                            name: "ON LINE"
                            value: Time.duration(Plant.monitor.uptime)
                        }
                        Field {
                            name: "PROCESSES"
                            value: String(Plant.monitor.processes)
                        }
                    }
                }
            }

            Panel {
                id: cal

                readonly property date today: Time.now
                readonly property date first: new Date(today.getFullYear(), today.getMonth(), 1)
                // Monday-first grid
                readonly property int lead: (first.getDay() + 6) % 7
                readonly property int days: new Date(today.getFullYear(), today.getMonth() + 1, 0).getDate()
                // entries on each day of the month, and the next one due
                readonly property var marks: Agenda.counts(Agenda.today.getFullYear(), Agenda.today.getMonth())
                readonly property var next: Agenda.upcoming[0] ?? null

                width: 270
                height: parent.height
                title: Qt.formatDate(today, "MMMM")
                tag: String(today.getFullYear())
                accent: Colours.hazard
                action: Config.calendar.enabled ? "open_in_full" : ""
                onActionRequested: ShellState.calendarRequested(false, Agenda.todayKey)

                Grid {
                    id: calGrid

                    columns: 7
                    columnSpacing: 2
                    rowSpacing: 2

                    Repeater {
                        model: ["M", "T", "W", "T", "F", "S", "S"]

                        Txt {
                            required property string modelData
                            required property int index

                            width: 32
                            height: 16
                            horizontalAlignment: Text.AlignHCenter
                            text: modelData
                            label: true
                            color: index >= 5 ? Colours.hazard : Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                    }

                    Repeater {
                        model: 42

                        Item {
                            id: cell

                            required property int index
                            readonly property int day: index - cal.lead + 1
                            readonly property bool inMonth: day >= 1 && day <= cal.days
                            readonly property bool isToday: inMonth && day === cal.today.getDate()

                            width: 32
                            height: 20
                            visible: index < Math.ceil((cal.lead + cal.days) / 7) * 7

                            CutBox {
                                anchors.fill: parent
                                visible: cell.isToday
                                tr: 5
                                bl: 5
                                color: Colours.lampFill(Colours.accent)
                                borderColor: Colours.accent
                            }
                            Txt {
                                anchors.centerIn: parent
                                visible: cell.inMonth
                                text: cell.day
                                color: cell.isToday ? Colours.bright : (cell.index % 7 >= 5 ? Colours.subtext0 : Colours.text)
                                font.pixelSize: Tokens.font.small
                                font.weight: cell.isToday ? Font.Bold : Font.Medium
                            }
                            // something is logged on it
                            Rectangle {
                                visible: cell.inMonth && (cal.marks[cell.day] ?? 0) > 0
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: parent.height - 3
                                width: 10
                                height: 2
                                color: cell.isToday ? Colours.bright : Colours.hazard
                            }
                            // the day a click would open the calendar on
                            CutBox {
                                anchors.fill: parent
                                visible: dayMouse.containsMouse && !cell.isToday
                                tr: 5
                                bl: 5
                                color: Colours.alpha(Colours.hazard, 0.08)
                                borderColor: Colours.alpha(Colours.hazard, 0.6)
                            }
                            MouseArea {
                                id: dayMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: cell.inMonth && Config.calendar.enabled
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ShellState.calendarRequested(false, Agenda.key(new Date(cal.today.getFullYear(), cal.today.getMonth(), cell.day)))
                            }
                        }
                    }
                }
                // the next entry due
                Txt {
                    visible: !!cal.next
                    y: calGrid.height + 8
                    width: 238
                    elide: Text.ElideRight
                    text: cal.next ? "▸ " + (Agenda.key(cal.next.date) === Agenda.todayKey ? "TODAY" : Qt.formatDate(cal.next.date, "ddd d").toUpperCase()) + (cal.next.entry.time ? " " + Agenda.showTime(cal.next.entry.time) : "") + "  " + cal.next.entry.title : ""
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                }
            }

            Panel {
                id: core

                width: 324
                height: parent.height
                title: "Core"
                tag: Plant.regimeName
                accent: Plant.regimeColour

                Row {
                    width: 296
                    spacing: 14

                    CoreView {
                        fluid: true
                        width: 108
                        height: 108
                        activity: Plant.activity
                        scram: Plant.overTemp
                    }

                    Column {
                        width: 174
                        spacing: 6

                        Row {
                            spacing: 2

                            Txt {
                                text: "k"
                                color: Colours.label
                                font.pixelSize: Tokens.font.px(20)
                                font.italic: true
                            }
                            Txt {
                                anchors.bottom: parent.bottom
                                text: "eff"
                                color: Colours.label
                                font.pixelSize: Tokens.font.px(11)
                            }
                            Item {
                                width: 12
                                height: 1
                            }
                            Txt {
                                text: Plant.keff.toFixed(3)
                                color: Plant.regimeColour
                                font.pixelSize: Tokens.font.px(26)
                                font.weight: Font.Bold
                            }
                        }
                        RodBar {
                            width: parent.width
                            height: 6
                            cells: 18
                            value: Plant.power
                            colour: Plant.regimeColour
                        }
                        Field {
                            name: "THERMAL · OUTLET"
                            value: Math.round(Plant.power * 100) + " %  ·  " + (Plant.hasTemperature ? Math.round(Plant.temperature) + " °C" : "—")
                        }
                        Field {
                            name: "PRIMARY PRESS."
                            value: Math.round(Plant.pressure * 100) + " %"
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openPage(2)
                }
            }
        }

        // ---- row 2: media, weather ---------------------------------------
        Row {
            spacing: 8
            height: Math.max(media.implicitHeight, wx.implicitHeight)

            Panel {
                id: media

                readonly property var player: Players.active

                width: 560
                height: parent.height
                title: "Audio Feed"
                tag: player ? String(player.identity).toUpperCase() : "NO SOURCE"
                accent: Colours.coolant

                Row {
                    width: 532
                    spacing: 14

                    ArtWindow {
                        width: 96
                        height: 96
                        cut: 10
                        source: media.player?.trackArtUrl ?? ""
                    }

                    Column {
                        width: 532 - 96 - 14
                        spacing: 6

                        Txt {
                            width: parent.width
                            elide: Text.ElideRight
                            text: media.player ? (media.player.trackTitle || "UNTITLED") : "NO FEED"
                            color: media.player ? Colours.bright : Colours.engraving
                            font.pixelSize: Tokens.font.px(16)
                            font.weight: Font.Bold

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.openPage(1)
                            }
                        }
                        Txt {
                            width: parent.width
                            elide: Text.ElideRight
                            text: media.player?.trackArtist ?? ""
                            color: Colours.coolant
                            font.pixelSize: Tokens.font.body
                        }
                        Row {
                            spacing: 10

                            RodBar {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 300
                                height: 6
                                cells: 40
                                value: Players.progress
                                colour: Colours.hazard
                                interactive: Players.seekable
                                onMoved: v => Players.seekTo(v)
                            }
                            Txt {
                                text: Players.positionText + " / " + Players.lengthText
                                label: true
                                font.pixelSize: Tokens.font.tiny
                            }
                        }
                        Row {
                            spacing: 6

                            Key {
                                width: 40
                                height: 34
                                icon: "skip_previous"
                                enabled: !!media.player?.canGoPrevious
                                onClicked: {
                                    Sounds.play("tape-seek");
                                    media.player.previous();
                                }
                            }
                            Key {
                                width: 56
                                height: 34
                                icon: Players.playing ? "pause" : "play_arrow"
                                lit: Players.playing
                                lamp: Colours.coolant
                                enabled: !!media.player?.canTogglePlaying
                                onClicked: {
                                    Sounds.play(media.player.isPlaying ? "tape-stop" : "tape-play");
                                    media.player.togglePlaying();
                                }
                            }
                            Key {
                                width: 40
                                height: 34
                                icon: "skip_next"
                                enabled: !!media.player?.canGoNext
                                onClicked: {
                                    Sounds.play("tape-seek");
                                    media.player.next();
                                }
                            }
                        }
                    }
                }
            }

            Panel {
                id: wx

                readonly property var now: Weather.current
                readonly property var desc: now ? Weather.describe(now.code, now.isDay) : null

                width: 332
                height: parent.height
                title: "Outside"
                tag: Weather.place ? Weather.place.toUpperCase() : "—"
                accent: Colours.ion

                Item {
                    width: 304
                    height: 96

                    Icon {
                        id: wxIcon

                        visible: !!wx.desc
                        anchors.verticalCenter: parent.verticalCenter
                        text: wx.desc?.icon ?? ""
                        size: 52
                        color: Colours.hazard
                    }
                    Column {
                        visible: !!wx.now
                        anchors.left: wxIcon.right
                        anchors.leftMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        Display {
                            padX: 8
                            padY: 6

                            SevenSegment {
                                height: 38
                                width: implicitWidth
                                text: wx.now ? Math.round(wx.now.temp) + "°" : ""
                                color: Colours.displayCoolant
                                glow: 8
                            }
                        }
                        Txt {
                            text: wx.desc?.text ?? ""
                            label: true
                            color: Colours.text
                        }
                        Txt {
                            readonly property var today: Weather.daily[0]
                            text: today ? "H " + Math.round(today.max) + "°   L " + Math.round(today.min) + "°" : ""
                            label: true
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    Txt {
                        visible: !wx.now
                        anchors.centerIn: parent
                        text: Weather.loading ? "ACQUIRING…" : Weather.error || "NO DATA"
                        label: true
                        color: Weather.error ? Colours.hazard : Colours.engraving
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openPage(3)
                }
            }
        }
    }
}
