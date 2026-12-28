// modules/popouts/NotifPanel.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components

// EVENTS: the notification lamp's glance. How many wait unread, whether
// popups are silenced, and the latest seven, newest first. The whole record
// is the event log: click the lamp (or a line here) and this goes away for
// it. CLEAR ALL takes every event off the record, the ones not shown here
// too (as the log's own key does). A two-finger swipe to the right on a line dismisses that one, as on
// the log's cards: the line follows the fingers and springs back if let go
// short.
Panel {
    id: root

    // open the event log in this panel's place
    signal openLog

    readonly property var latest: Notifs.list.slice(0, 7)
    property real now: Date.now()

    title: "Events"
    tag: Notifs.silenced ? "SILENCED" : Notifs.unread > 0 ? Notifs.unread + " UNREAD" : "NONE WAITING"
    accent: Notifs.alarm ? Colours.accent : Notifs.unread > 0 ? Colours.hazard : Colours.coolant

    function age(t: real): string {
        const s = Math.max(0, Math.floor((now - t) / 1000));
        if (s < 60)
            return "NOW";
        if (s < 3600)
            return Math.floor(s / 60) + " MIN";
        if (s < 86400)
            return Math.floor(s / 3600) + " H";
        return Math.floor(s / 86400) + " D";
    }

    Timer {
        running: true
        interval: 20000
        repeat: true
        onTriggered: root.now = Date.now()
    }

    ColumnLayout {
        // (wider when the hints need it: the text grows before the plates do)
        width: Math.max(Tokens.s(320), hints.implicitWidth)
        spacing: Tokens.s(4)

        Txt {
            visible: root.latest.length === 0
            Layout.fillWidth: true
            Layout.topMargin: Tokens.s(6)
            Layout.bottomMargin: Tokens.s(6)
            horizontalAlignment: Text.AlignHCenter
            text: "NO EVENTS ON RECORD"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }

        Repeater {
            model: root.latest

            Item {
                id: line

                required property QtObject modelData

                // how far a two-finger swipe has pushed it right
                property real travel: 0
                property bool swiping: false
                property bool gone: false

                // A horizontal two-finger scroll (natural scrolling: fingers
                // right is a positive delta). A third of the width dismisses.
                function swipe(w): void {
                    // (one swipe dismisses one: Notifs.swipeSpent)
                    if (Notifs.swipeIsSpent() || gone)
                        return;
                    const d = w.pixelDelta.x !== 0 ? w.pixelDelta.x : w.angleDelta.x / 8;
                    swiping = true;
                    settle.restart();
                    travel = Math.max(0, travel + d);
                    if (travel > width / 3) {
                        gone = true;
                        Notifs.swipeDone();
                        swiping = false;
                        travel = width;
                        Sounds.play("dismiss");
                        Notifs.dismiss(modelData);
                    }
                }

                Layout.fillWidth: true
                implicitHeight: row.implicitHeight
                clip: true

                Behavior on travel {
                    enabled: !line.swiping
                    Anim {
                        duration: Tokens.anim.normal
                    }
                }

                Timer {
                    id: settle

                    interval: 160
                    onTriggered: {
                        line.swiping = false;
                        if (!line.gone)
                            line.travel = 0;
                    }
                }

                ListRow {
                    id: row

                    width: parent.width
                    x: line.travel
                    opacity: 1 - 0.6 * Math.min(1, line.travel / Math.max(1, line.width))
                    icon: line.modelData.critical ? "error" : line.modelData.read ? "notifications" : "notifications_active"
                    text: line.modelData.summary || line.modelData.appName || "Notification"
                    detail: line.modelData.summary ? line.modelData.appName : ""
                    trailing: root.age(line.modelData.time)
                    active: !line.modelData.read
                    accent: line.modelData.critical ? Colours.accent : Colours.hazard
                    onClicked: root.openLog()
                }

                // sideways is a swipe; up and down are left alone. Over the
                // row and taking no buttons, so clicks reach the row; it
                // stays put while the row slides, so the pointer doesn't
                // drop off partway and end the swipe.
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.NoButton
                    cursorShape: undefined
                    onWheel: w => {
                        if (Math.abs(w.angleDelta.x) <= Math.abs(w.angleDelta.y)) {
                            w.accepted = false;
                            return;
                        }
                        line.swipe(w);
                    }
                }
            }
        }

        // every event off the record, in the log as here
        Key {
            visible: Notifs.history.count > 0
            Layout.fillWidth: true
            Layout.topMargin: Tokens.s(4)
            Layout.preferredHeight: Tokens.s(34)
            text: Notifs.history.count > root.latest.length ? `CLEAR ALL ${Notifs.history.count}` : "CLEAR ALL"
            fontSize: Tokens.font.tiny
            onClicked: Notifs.clear()
        }

        Divider {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.s(4)
        }

        RowLayout {
            id: hints

            Layout.fillWidth: true
            Layout.topMargin: 2
            // the least the two hints may be apart
            spacing: Tokens.s(16)

            Txt {
                Layout.fillWidth: true
                text: Notifs.history.count > root.latest.length ? `+${Notifs.history.count - root.latest.length} MORE IN THE LOG` : "SWIPE → TO DISMISS"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny - 1
                font.letterSpacing: 1
            }
            Txt {
                text: "RIGHT-CLICK: " + (Notifs.silenced ? "UNSILENCE" : "SILENCE")
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny - 1
                font.letterSpacing: 1
            }
        }
    }
}
