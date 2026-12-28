// modules/dashboard/OverviewPage.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Criticality
import qs.config
import qs.services
import qs.components

// DASHBOARD: the shift at a glance. Shift clock and operator, the month,
// the core, what's on the audio feed, and conditions outside. The core and
// weather panels open their full pages; the month's key (or a click on a
// day) opens the calendar's window (modules/planner) on that day, and its
// days are marked where something is logged.
Item {
    id: root

    property bool live: false
    // down and showing this page: the core turns only then
    property bool onScreen: false
    readonly property string user: (Quickshell.env("USER") ?? "").toUpperCase()

    signal openPage(int tab)

    // the media panel's counter: Players keeps it going only while shown
    onLiveChanged: Players.glanced = live
    Component.onCompleted: Players.glanced = live
    Component.onDestruction: Players.glanced = false
    SecondsReader {
        on: root.live
    }

    implicitHeight: column.implicitHeight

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
        spacing: Tokens.s(8)

        // ---- row 1: shift, calendar, core --------------------------------
        Row {
            id: row1

            spacing: Tokens.s(8)
            height: Math.max(shift.implicitHeight, cal.implicitHeight, core.implicitHeight)

            Panel {
                id: shift

                width: Tokens.s(290)
                height: parent.height
                title: "Shift"
                tag: "ON DUTY"
                accent: Colours.accent

                Column {
                    width: parent.width
                    spacing: Tokens.s(10)

                    Display {
                        padX: Tokens.s(12)
                        padY: Tokens.s(9)

                        Row {
                            spacing: Tokens.s(8)

                            SevenSegment {
                                height: Tokens.s(54)
                                width: implicitWidth
                                text: Time.hours + ":" + Time.minutes
                                color: Colours.displayAccent
                                glow: Tokens.s(11)
                            }
                            SevenSegment {
                                anchors.bottom: parent.bottom
                                height: Tokens.s(26)
                                width: implicitWidth
                                text: Time.seconds
                                color: Colours.displayHazard
                                glow: Tokens.s(6)
                            }
                        }
                    }
                    // (a long day and month close up to fit the plate)
                    FitTxt {
                        room: parent.width
                        text: Time.format("dddd  dd  MMMM  yyyy")
                        label: true
                        color: Colours.text
                        tracking: 2.6
                    }
                    Divider {
                        width: parent.width
                    }
                    Grid {
                        columns: 2
                        columnSpacing: Tokens.s(26)
                        rowSpacing: Tokens.s(8)

                        Field {
                            name: "OPERATOR"
                            value: root.user
                            colour: Colours.coolant
                        }
                        Field {
                            name: "STATION"
                            value: Plant.hostName.toUpperCase()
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

                // (the rig finds it by this)
                objectName: "dashCal"
                // (by the day: Time.now would redo the grid every second)
                readonly property date today: Agenda.today
                readonly property date first: new Date(today.getFullYear(), today.getMonth(), 1)
                // Monday-first grid
                readonly property int lead: (first.getDay() + 6) % 7
                readonly property int days: new Date(today.getFullYear(), today.getMonth() + 1, 0).getDate()
                // entries on each day of the month, and the next one due
                readonly property var marks: Agenda.counts(Agenda.today.getFullYear(), Agenda.today.getMonth())
                readonly property var next: Agenda.upcoming[0] ?? null

                width: Tokens.s(270)
                height: parent.height
                title: Qt.formatDate(today, "MMMM")
                tag: String(today.getFullYear())
                accent: Colours.hazard
                action: Config.calendar.enabled ? "open_in_full" : ""
                onActionRequested: Agenda.show(Agenda.todayKey)

                Grid {
                    id: calGrid

                    // (the rig finds the days by it)
                    objectName: "dashMonth"
                    columns: 7
                    columnSpacing: 2
                    rowSpacing: 2

                    Repeater {
                        model: ["M", "T", "W", "T", "F", "S", "S"]

                        Txt {
                            required property string modelData
                            required property int index

                            width: Tokens.s(32)
                            height: Tokens.s(16)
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

                            width: Tokens.s(32)
                            height: Tokens.s(20)
                            visible: index < Math.ceil((cal.lead + cal.days) / 7) * 7

                            CutBox {
                                anchors.fill: parent
                                visible: cell.isToday
                                tr: Tokens.s(5)
                                bl: Tokens.s(5)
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
                                y: parent.height - Tokens.s(3)
                                width: Tokens.s(10)
                                height: 2
                                color: cell.isToday ? Colours.bright : Colours.hazard
                            }
                            // the day a click would open the calendar on
                            CutBox {
                                anchors.fill: parent
                                visible: dayMouse.containsMouse && !cell.isToday
                                tr: Tokens.s(5)
                                bl: Tokens.s(5)
                                color: Colours.alpha(Colours.hazard, 0.08)
                                borderColor: Colours.alpha(Colours.hazard, 0.6)
                            }
                            MouseArea {
                                id: dayMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: cell.inMonth && Config.calendar.enabled
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play("key-down", 0.7);
                                    Agenda.show(Agenda.key(new Date(cal.today.getFullYear(), cal.today.getMonth(), cell.day)));
                                }
                            }
                        }
                    }
                }
                // the next entry due
                Txt {
                    visible: !!cal.next
                    y: calGrid.height + Tokens.s(8)
                    width: Math.min(Tokens.s(238), parent.width)
                    elide: Text.ElideRight
                    text: cal.next ? "▸ " + (Agenda.key(cal.next.date) === Agenda.todayKey ? "TODAY" : Qt.formatDate(cal.next.date, "ddd d").toUpperCase()) + (cal.next.entry.time ? " " + Agenda.showTime(cal.next.entry.time) : "") + "  " + cal.next.entry.title : ""
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                }
            }

            Panel {
                id: core

                width: root.width - shift.width - cal.width - row1.spacing * 2
                height: parent.height
                title: "Core"
                tag: Plant.regimeName
                accent: Plant.regimeColour

                Row {
                    id: coreRow

                    width: parent.width
                    spacing: Tokens.s(14)

                    OverviewCore {
                        id: coreView

                        // Some thirty steps a second, in a small window of
                        // its own (see OverviewCore), and only while it is to
                        // be seen: this page up on a dashboard that is down,
                        // the screens on and the session open. Anywhere else
                        // nothing runs for it. Its own key: the bar's
                        // (appearance.animateCore) can be off and this one
                        // still turn.
                        turning: root.onScreen && Config.dashboard.spinCore && Tokens.anim.speed > 0
                        width: Tokens.s(108)
                        height: Tokens.s(108)
                        activity: Plant.activity
                        scram: Plant.overTemp
                    }

                    Column {
                        width: coreRow.width - coreView.width - coreRow.spacing
                        spacing: Tokens.s(6)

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
                                width: Tokens.s(12)
                                height: 1
                            }
                            Txt {
                                text: Plant.keff.toFixed(3)
                                fades: false
                                color: Plant.regimeColour
                                font.pixelSize: Tokens.font.px(26)
                                font.weight: Font.Bold
                            }
                        }
                        RodBar {
                            width: parent.width
                            height: Tokens.s(6)
                            cells: 18
                            // (no fade a cell, nor of the figure above: at
                            // each sample that is a run of full-rate frames
                            // over the whole window, and as it starts Qt
                            // draws every other window of the shell again,
                            // the wallpaper with them)
                            animate: false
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

                // (not filling the body: its height is its children's, and
                // one that fills it would hold it at the tallest it has been)
                MouseArea {
                    width: coreRow.width
                    height: coreRow.height
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openPage(2)
                }
            }
        }

        // ---- row 2: media, weather ---------------------------------------
        Row {
            id: row2

            spacing: Tokens.s(8)
            height: Math.max(media.implicitHeight, wx.implicitHeight)

            Panel {
                id: media

                readonly property var player: Players.active

                width: Tokens.s(560)
                height: parent.height
                title: "Audio Feed"
                tag: player ? String(player.identity).toUpperCase() : "NO SOURCE"
                accent: Colours.coolant

                Row {
                    id: feedRow

                    width: parent.width
                    spacing: Tokens.s(14)

                    ArtWindow {
                        id: feedArt

                        width: Tokens.s(96)
                        height: Tokens.s(96)
                        cut: Tokens.s(10)
                        source: Players.artSource(media.player?.trackArtUrl)
                    }

                    Column {
                        width: feedRow.width - feedArt.width - feedRow.spacing
                        spacing: Tokens.s(6)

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
                            spacing: Tokens.s(10)

                            RodBar {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Tokens.s(300)
                                height: Tokens.s(6)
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
                            spacing: Tokens.s(6)

                            Key {
                                width: Tokens.s(40)
                                height: Tokens.s(34)
                                icon: "skip_previous"
                                tip: "Previous track"
                                enabled: !!media.player?.canGoPrevious
                                onClicked: {
                                    Sounds.play("tape-seek");
                                    media.player.previous();
                                }
                            }
                            Key {
                                width: Tokens.s(56)
                                height: Tokens.s(34)
                                icon: Players.playing ? "pause" : "play_arrow"
                                tip: Players.playing ? "Pause" : "Play"
                                lit: Players.playing
                                lamp: Colours.coolant
                                enabled: !!media.player?.canTogglePlaying
                                onClicked: {
                                    Sounds.play(media.player.isPlaying ? "tape-stop" : "tape-play");
                                    media.player.togglePlaying();
                                }
                            }
                            Key {
                                width: Tokens.s(40)
                                height: Tokens.s(34)
                                icon: "skip_next"
                                tip: "Next track"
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

                width: root.width - media.width - row2.spacing
                height: parent.height
                title: "Outside"
                tag: Weather.place ? Weather.place.toUpperCase() : "—"
                accent: Colours.ion

                Item {
                    id: wxBody

                    width: parent.width
                    height: Tokens.s(96)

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
                        anchors.leftMargin: Tokens.s(14)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.s(4)

                        Display {
                            padX: Tokens.s(8)
                            padY: Tokens.s(6)

                            SevenSegment {
                                height: Tokens.s(38)
                                width: implicitWidth
                                text: wx.now ? Math.round(wx.now.temp) + "°" : ""
                                color: Colours.displayCoolant
                                glow: Tokens.s(8)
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
                    width: wxBody.width
                    height: wxBody.height
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openPage(3)
                }
            }
        }
    }
}
