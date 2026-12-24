// modules/chrono/ClockExtras.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components

// The lower half of the clock panel: the world clocks (clock.zones, from
// services/WorldClocks.qml) and the wake alarms (services/WakeAlarms.qml).
// An alarm's lamp turns it on and off, its time and days set it, the cross
// takes it away; NEW adds one at the time on the setter beside it.
// While one rings, STOP and SNOOZE stand at the top.
ColumnLayout {
    id: root

    // counted in the world clocks' watchers only while it can be seen, so
    // nothing asks `date` with the panel away
    readonly property bool watching: visible && WorldClocks.zones.length > 0
    property bool counted: false
    onWatchingChanged: count()
    Component.onCompleted: count()
    Component.onDestruction: if (counted)
        WorldClocks.watchers--
    function count(): void {
        if (watching !== counted) {
            WorldClocks.watchers += watching ? 1 : -1;
            counted = watching;
        }
    }

    // the setter for a new alarm, in minutes from midnight
    property int newAt: 7 * 60
    readonly property var worlds: WorldClocks.rows(Time.now.getTime())

    spacing: Tokens.s(6)

    function hhmm(min: int): string {
        const m = ((min % 1440) + 1440) % 1440;
        return String(Math.floor(m / 60)).padStart(2, "0") + ":" + String(m % 60).padStart(2, "0");
    }

    // ---- world clocks ---------------------------------------------------

    Divider {
        Layout.fillWidth: true
        visible: root.worlds.length > 0
    }
    Repeater {
        model: root.worlds

        RowLayout {
            required property var modelData

            Layout.fillWidth: true
            spacing: Tokens.s(8)

            Txt {
                Layout.fillWidth: true
                text: modelData.label.toUpperCase()
                label: true
                elide: Text.ElideRight
                color: Colours.label
                font.pixelSize: Tokens.font.small
                font.letterSpacing: Tokens.font.tracking
            }
            Txt {
                text: modelData.known ? modelData.relative + (modelData.days > 0 ? "  +1D" : modelData.days < 0 ? "  -1D" : "") : ""
                color: modelData.days !== 0 ? Colours.hazard : Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
            Txt {
                text: modelData.time
                color: Colours.displayAccent
                font.pixelSize: Tokens.font.body
                font.weight: Font.Bold
                font.family: Tokens.font.mono
            }
        }
    }

    // ---- wake alarms ----------------------------------------------------

    Divider {
        Layout.fillWidth: true
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.s(6)

        Txt {
            Layout.fillWidth: true
            text: "WAKE ALARMS"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
            font.letterSpacing: Tokens.font.trackingWide
        }
        // the setter: wheel or click the halves
        Txt {
            text: root.hhmm(root.newAt)
            color: Colours.bright
            font.pixelSize: Tokens.font.body
            font.weight: Font.Bold

            MouseArea {
                id: newDial

                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                // left half hours, right half minutes; right click goes back
                onClicked: e => {
                    const back = e.button === Qt.RightButton ? -1 : 1;
                    root.newAt += back * (e.x < width / 2 ? 60 : 5);
                    root.newAt = ((root.newAt % 1440) + 1440) % 1440;
                    Sounds.play("tick");
                }
                property real owed: 0

                onWheel: e => {
                    const n = Scroll.notches(newDial, e, false);
                    if (n === 0)
                        return;
                    const step = (e.x < width / 2 ? 60 : 5) * n;
                    root.newAt = ((root.newAt + step) % 1440 + 1440) % 1440;
                    Sounds.play("tick");
                }
            }
        }
        Key {
            text: "NEW"
            implicitWidth: Tokens.s(48)
            implicitHeight: Tokens.s(24)
            onClicked: WakeAlarms.add(root.hhmm(root.newAt), [0, 1, 2, 3, 4], "Wake")
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: WakeAlarms.ringing !== null
        spacing: Tokens.s(6)

        Key {
            Layout.fillWidth: true
            text: "STOP"
            lamp: Colours.hazard
            led: true
            lit: true
            implicitHeight: Tokens.s(28)
            onClicked: WakeAlarms.quiet()
        }
        Key {
            Layout.fillWidth: true
            text: "SNOOZE 9"
            implicitHeight: Tokens.s(28)
            onClicked: WakeAlarms.snooze()
        }
    }

    Txt {
        visible: WakeAlarms.alarms.length === 0
        text: "None set"
        color: Colours.engraving
        font.pixelSize: Tokens.font.small
    }

    Repeater {
        model: WakeAlarms.alarms

        RowLayout {
            id: row

            required property var modelData

            Layout.fillWidth: true
            spacing: Tokens.s(6)

            function minutes(): int {
                const hm = modelData.time.split(":").map(Number);
                return hm[0] * 60 + hm[1];
            }

            Rectangle {
                implicitWidth: Tokens.s(12)
                implicitHeight: Tokens.s(12)
                radius: width / 2
                color: row.modelData.enabled ? Colours.accent : "transparent"
                border.color: row.modelData.enabled ? Colours.bright : Colours.edgeStrong
                border.width: 1

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -Tokens.s(4)
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const on = !row.modelData.enabled;
                        Sounds.play(on ? "lever-on" : "lever-off");
                        WakeAlarms.update(row.modelData.id, {
                            enabled: on
                        });
                    }
                }
            }
            Txt {
                text: row.modelData.time
                color: row.modelData.enabled ? Colours.bright : Colours.engraving
                font.pixelSize: Tokens.font.body
                font.weight: Font.Bold

                MouseArea {
                    id: rowDial

                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: e => {
                        Sounds.play("tick");
                        const step = (e.button === Qt.RightButton ? -1 : 1) * (e.x < width / 2 ? 60 : 5);
                        WakeAlarms.update(row.modelData.id, {
                            time: root.hhmm(row.minutes() + step)
                        });
                    }
                    property real owed: 0

                    onWheel: e => {
                        const n = Scroll.notches(rowDial, e, false);
                        if (n !== 0)
                            WakeAlarms.update(row.modelData.id, {
                                time: root.hhmm(row.minutes() + (e.x < width / 2 ? 60 : 5) * n)
                            });
                    }
                }
            }
            // the week: click a day in or out
            Row {
                spacing: 1

                Repeater {
                    model: 7

                    Rectangle {
                        id: day

                        required property int index
                        readonly property bool on: row.modelData.days.length === 0 || row.modelData.days.includes(index)

                        // the letter's own size, at any font scale
                        width: Math.max(Tokens.s(14), Math.ceil(dayLetter.implicitWidth) + Tokens.s(5))
                        height: Math.max(Tokens.s(16), Math.ceil(dayLetter.implicitHeight) + 2)
                        color: on ? Colours.lampFill(Colours.accent) : "transparent"
                        border.color: on ? Colours.accent : Colours.edgeStrong
                        border.width: 1

                        Txt {
                            id: dayLetter

                            anchors.centerIn: parent
                            text: "MTWTFSS"[day.index]
                            color: day.on ? Colours.bright : Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                let d = row.modelData.days.length === 0 ? [0, 1, 2, 3, 4, 5, 6] : row.modelData.days.slice();
                                d = day.on ? d.filter(x => x !== day.index) : [...d, day.index].sort();
                                // none at all would never ring: back to every day
                                WakeAlarms.update(row.modelData.id, {
                                    days: d.length === 7 ? [] : d.length === 0 ? [] : d
                                });
                                Sounds.play("tick");
                            }
                        }
                    }
                }
            }
            Txt {
                Layout.fillWidth: true
                text: row.modelData.label
                elide: Text.ElideRight
                color: Colours.text
                font.pixelSize: Tokens.font.small
            }
            Icon {
                text: "close"
                color: closeMouse.containsMouse ? Colours.hazard : Colours.engraving

                MouseArea {
                    id: closeMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Sounds.play("dismiss");
                        WakeAlarms.remove(row.modelData.id);
                    }
                }
            }
        }
    }
}
