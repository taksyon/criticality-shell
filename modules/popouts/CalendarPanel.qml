// modules/popouts/CalendarPanel.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.chrono

// SHIFT CALENDAR: the full shift clock on top (as on the SDDM console),
// then a month grid. Scroll, swipe two fingers across it (SwipeStep) or
// use the arrows to change month; click the month name to come back to
// today. Days with something logged are marked;
// the key in the header (or a click on a day) opens the calendar's window.
Panel {
    id: root

    // (the rig finds it by this)
    objectName: "clockCal"
    property int monthOffset: 0
    onMonthOffsetChanged: Sounds.play("tick")
    // (by the day: Time.now would redo the month and its marks every second)
    readonly property date today: Agenda.today
    readonly property date shown: new Date(today.getFullYear(), today.getMonth() + monthOffset, 1)
    // Monday-first grid
    readonly property int lead: (shown.getDay() + 6) % 7
    readonly property int days: new Date(shown.getFullYear(), shown.getMonth() + 1, 0).getDate()
    readonly property var marks: Agenda.counts(shown.getFullYear(), shown.getMonth())
    // days with notes in the shift log
    readonly property var logMarks: ShiftLog.counts(shown.getFullYear(), shown.getMonth())

    title: "Shift Calendar"
    tag: "WEEK " + isoWeek(today)
    accent: Colours.hazard
    action: Config.calendar.enabled ? "open_in_full" : ""
    onActionRequested: Agenda.show(Agenda.todayKey)

    function isoWeek(d: date): int {
        const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
        const day = t.getUTCDay() || 7;
        t.setUTCDate(t.getUTCDate() + 4 - day);
        const y0 = new Date(Date.UTC(t.getUTCFullYear(), 0, 1));
        return Math.ceil(((t - y0) / 86400000 + 1) / 7);
    }

    SecondsReader {
        on: root.visible && Idle.watched
    }

    ColumnLayout {
        id: column

        width: Tokens.s(300)
        spacing: Tokens.s(10)

        // HH:MM ss, accent and hazard, behind glass
        Display {
            Layout.alignment: Qt.AlignHCenter
            padX: Tokens.s(14)
            padY: Tokens.s(9)

            Row {
                spacing: Tokens.s(6)

                SevenSegment {
                    height: Tokens.s(52)
                    width: implicitWidth
                    text: Time.hours + ":" + Time.minutes
                    color: Colours.displayAccent
                    glow: Tokens.sf(10)
                }
                SevenSegment {
                    anchors.bottom: parent.bottom
                    height: Tokens.s(28)
                    width: implicitWidth
                    text: Time.seconds
                    color: Colours.displayHazard
                    glow: Tokens.sf(6)
                }
            }
        }
        Txt {
            Layout.alignment: Qt.AlignHCenter
            text: Time.format("ddd  dd  MMM  yyyy").toUpperCase()
            color: Colours.text
            font.pixelSize: Tokens.font.body
            font.letterSpacing: Tokens.font.trackingWide
        }

        Divider {
            Layout.fillWidth: true
        }

        RowLayout {
            id: monthHead

            Layout.fillWidth: true

            Arrow {
                icon: "chevron_left"
                tip: "The month before"
                onClicked: root.monthOffset--
            }
            Txt {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: Qt.formatDate(root.shown, "MMMM yyyy").toUpperCase()
                color: root.monthOffset === 0 ? Colours.bright : Colours.hazard
                font.pixelSize: Tokens.font.small
                font.weight: Font.Bold
                font.letterSpacing: Tokens.font.tracking

                MouseArea {
                    anchors.fill: parent
                    cursorShape: root.monthOffset !== 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.monthOffset = 0
                }
            }
            Arrow {
                icon: "chevron_right"
                tip: "The next month"
                onClicked: root.monthOffset++
            }
        }

        GridLayout {
            id: monthGrid

            // (the rig finds the days by it)
            objectName: "clockMonth"
            Layout.fillWidth: true
            columns: 7
            columnSpacing: 2
            rowSpacing: 2

            Repeater {
                model: ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]

                Txt {
                    required property string modelData
                    required property int index

                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData
                    label: true
                    color: index >= 5 ? Colours.accentDim : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: 1
                }
            }

            Repeater {
                model: 42

                Item {
                    id: cell

                    required property int index
                    readonly property int day: index - root.lead + 1
                    readonly property bool inMonth: day >= 1 && day <= root.days
                    readonly property bool isToday: inMonth && root.monthOffset === 0 && day === root.today.getDate()
                    readonly property bool weekend: index % 7 >= 5

                    Layout.fillWidth: true
                    implicitHeight: Tokens.s(28)
                    visible: index < Math.ceil((root.lead + root.days) / 7) * 7

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 1
                        color: cell.isToday ? Colours.lampFill(Colours.accent) : "transparent"
                        border.color: cell.isToday ? Colours.accent : "transparent"
                        border.width: 1
                    }
                    Txt {
                        anchors.centerIn: parent
                        text: cell.inMonth ? cell.day : ""
                        color: cell.isToday ? Colours.bright : cell.weekend ? Colours.overlay1 : Colours.text
                        font.pixelSize: Tokens.font.small + 1
                        font.weight: cell.isToday ? Font.Bold : Font.Medium
                    }
                    Rectangle {
                        visible: cell.inMonth && (root.marks[cell.day] ?? 0) > 0
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: parent.height - Tokens.s(5)
                        width: Tokens.s(12)
                        height: 2
                        color: cell.isToday ? Colours.bright : Colours.hazard
                    }
                    // a dot in the corner: the shift log has notes that day
                    Rectangle {
                        visible: cell.inMonth && (root.logMarks[cell.day] ?? 0) > 0
                        x: parent.width - width - Tokens.s(4)
                        y: Tokens.s(4)
                        width: Tokens.s(4)
                        height: width
                        color: cell.isToday ? Colours.bright : Colours.coolant
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 1
                        visible: dayMouse.containsMouse && !cell.isToday
                        color: Colours.alpha(Colours.hazard, 0.08)
                        border.color: Colours.alpha(Colours.hazard, 0.6)
                        border.width: 1
                    }
                    MouseArea {
                        id: dayMouse

                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: cell.inMonth
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: m => {
                            Sounds.play("key-down", 0.7);
                            const k = Agenda.key(new Date(root.shown.getFullYear(), root.shown.getMonth(), cell.day));
                            // the log for a day with notes and no entries, or on a right click; the calendar otherwise
                            if (m.button === Qt.RightButton || !Config.calendar.enabled || ((root.logMarks[cell.day] ?? 0) > 0 && (root.marks[cell.day] ?? 0) === 0))
                                ShiftLog.show(k, "log");
                            else
                                Agenda.show(k);
                        }
                    }
                }
            }
        }

        // world clocks and wake alarms
        ClockExtras {
            Layout.fillWidth: true
        }
    }

    WheelHandler {
        id: monthWheel

        property real owed: 0

        onWheel: e => root.monthOffset -= Scroll.notches(monthWheel, e, false)
    }
    // two fingers across the month: the next, or the one before
    SwipeStep {
        objectName: "clockSwipe"
        y: monthHead.y
        width: column.width
        height: monthGrid.y + monthGrid.height - y
        onStepped: by => root.monthOffset += by
    }

    component Arrow: Item {
        id: arrow

        property string icon
        property string tip
        signal clicked

        implicitWidth: Tokens.s(26)
        implicitHeight: Tokens.s(24)

        Rectangle {
            anchors.fill: parent
            color: arrowMouse.containsMouse ? Colours.plateRaised : "transparent"
            border.color: arrowMouse.containsMouse ? Colours.edgeStrong : "transparent"
        }
        Icon {
            anchors.centerIn: parent
            text: arrow.icon
            color: Colours.label
        }
        MouseArea {
            id: arrowMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: arrow.clicked()

            SetTip {
                want: arrowMouse.containsMouse && !arrowMouse.pressed
                text: arrow.tip
            }
        }
    }
}
