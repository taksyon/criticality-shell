// modules/shiftlog/DayFeed.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The box under THE DAY AT A GLANCE on the shift log's LOG tab. Today, the
// system journal live (services/Journal's `tail`, the feed of the Sequence
// of events window, whose key is in its title bar): a line an entry, its
// newest at the foot and kept in view unless you scrolled up. On another
// day, which has no live journal, that day's orders and trips as lines.
Item {
    id: root

    // it is on show: the LOG tab is up
    property bool up: false
    // today's page: the journal
    property bool live: false
    // the day's events (ShiftLog.eventsOf)
    property var events: []
    // the shift log's window
    property AppWindow host: null

    signal picked(event: var)

    readonly property bool open: up && live
    // Seen: its window is up, on a workspace that shows, with the screens on
    // and nobody locked out (journalctl runs only then)
    readonly property bool seen: open && Idle.watched && (host?.backingWindowVisible ?? false) && Journal.onView(Hypr.shellToplevel(host.title))
    // what the day has besides the log's own entries, which are beside this
    readonly property var turns: up && !live ? events.filter(e => e.kind !== "entry") : []

    function tone(p: int): color {
        return p <= 2 ? Colours.displayAccent : p === 3 ? Colours.displayPeach : p === 4 ? Colours.displayHazard : p === 5 ? Colours.displayIon : p === 6 ? Colours.displayCoolant : Colours.displayLabel;
    }
    // (open first: the lines are taken over before a follow starts)
    onOpenChanged: Journal.tailOpen = open
    onSeenChanged: Journal.tailSeen = seen
    Component.onCompleted: {
        Journal.tailOpen = open;
        Journal.tailSeen = seen;
    }
    Component.onDestruction: {
        Journal.tailSeen = false;
        Journal.tailOpen = false;
    }

    Rectangle {
        anchors.fill: parent
        color: Colours.display
        border.color: Colours.displayEdge
        border.width: 1

        // ---- the title bar
        Item {
            id: bar

            readonly property color tone: !root.live ? Colours.displayHazard : Journal.error ? Colours.displayAccent : Colours.displayCoolant

            x: 1
            y: 1
            width: parent.width - 2
            height: Tokens.t(34)

            Rectangle {
                anchors.fill: parent
                color: Colours.alpha(bar.tone, 0.08)
            }
            Rectangle {
                width: Tokens.t(3)
                height: parent.height
                color: bar.tone
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: Colours.displayEdge
            }
            Txt {
                objectName: "feedTitle"
                x: Tokens.t(12)
                anchors.verticalCenter: parent.verticalCenter
                width: whole.x - x - Tokens.t(8)
                elide: Text.ElideRight
                text: !root.live ? "ORDERS AND TRIPS OF THE DAY" : "SYSTEM JOURNAL · " + (Journal.error ? "STOPPED" : lines.pinned ? "FOLLOWING" : "SCROLLED BACK")
                label: true
                color: bar.tone
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: Tokens.font.tracking
            }
            SetButton {
                id: whole

                objectName: "feedWhole"
                visible: root.live
                anchors.right: parent.right
                anchors.rightMargin: Tokens.t(4)
                anchors.verticalCenter: parent.verticalCenter
                text: "OPEN"
                glyph: "open_in_new"
                tip: "The whole journal, with its filters: Sequence of events"
                onClicked: Windows.summon("journal", false)
            }
        }

        // ---- today: the journal
        ListView {
            id: lines

            objectName: "feedLines"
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

            visible: root.live
            anchors.fill: parent
            anchors.margins: 1
            anchors.topMargin: bar.height + 1
            clip: true
            model: root.open ? Journal.tail : null
            boundsBehavior: Flickable.StopAtBounds
            onContentYChanged: if (!pinning)
                pinned = contentY + height >= contentHeight + originY - Tokens.t(8)
            onCountChanged: if (pinned)
                Qt.callLater(pin)
            onHeightChanged: if (pinned)
                Qt.callLater(pin)
            onModelChanged: pinned = true
            T.ScrollBar.vertical: T.ScrollBar {
                width: Tokens.t(6)
                contentItem: Rectangle {
                    color: Colours.edgeStrong
                }
            }

            Coast {
                target: lines
            }

            delegate: Item {
                id: line

                required property string time
                required property string unit
                required property int priority
                required property string message

                width: ListView.view.width
                height: Tokens.t(20)

                Rectangle {
                    x: Tokens.t(4)
                    y: Tokens.t(3)
                    width: Tokens.t(3)
                    height: parent.height - Tokens.t(6)
                    color: root.tone(line.priority)
                }
                Txt {
                    id: when

                    x: Tokens.t(14)
                    anchors.verticalCenter: parent.verticalCenter
                    text: line.time
                    color: Colours.displayLabel
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    id: from

                    x: when.x + when.implicitWidth + Tokens.t(10)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(Tokens.t(130), line.width * 0.26)
                    elide: Text.ElideRight
                    text: line.unit
                    color: Colours.displayCoolant
                    font.pixelSize: Tokens.font.tiny
                }
                // one line of it, plain (Txt's own): the whole is in the
                // window. (No more of it than can show is laid out.)
                Txt {
                    x: from.x + from.width + Tokens.t(10)
                    anchors.verticalCenter: parent.verticalCenter
                    width: line.width - x - Tokens.t(12)
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    text: line.message.slice(0, 300).replace(/\s+/g, " ")
                    color: line.priority <= 4 ? root.tone(line.priority) : line.priority === 7 ? Colours.displayLabel : Colours.displayText
                    font.pixelSize: Tokens.font.tiny
                }
            }
        }
        Txt {
            anchors.centerIn: lines
            visible: root.live && lines.count === 0
            width: Math.min(implicitWidth, lines.width - Tokens.t(20))
            elide: Text.ElideRight
            text: Journal.error || "WAITING FOR THE JOURNAL…"
            label: true
            color: Journal.error ? Colours.displayAccent : Colours.displayLabel
            font.pixelSize: Tokens.font.small
        }
        // back to the newest line, when scrolled away from it
        SetButton {
            objectName: "feedNewest"
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Tokens.t(10)
            visible: root.live && !lines.pinned && lines.count > 0
            glyph: "vertical_align_bottom"
            text: "NEWEST"
            onClicked: lines.pin()
        }

        // ---- another day: its orders and trips
        ListView {
            id: turned

            objectName: "feedTurns"
            visible: !root.live
            anchors.fill: lines
            clip: true
            model: root.turns
            boundsBehavior: Flickable.StopAtBounds
            T.ScrollBar.vertical: T.ScrollBar {
                width: Tokens.t(6)
                contentItem: Rectangle {
                    color: Colours.edgeStrong
                }
            }

            Coast {
                target: turned
            }

            delegate: Item {
                id: turn

                required property var modelData
                readonly property color tone: modelData.kind === "hung" ? Colours.displayCoolant : modelData.kind === "cleared" ? Colours.displayUranium : modelData.warn ? Colours.displayPeach : Colours.displayAccent

                objectName: "turn-" + modelData.kind + "-" + modelData.id
                width: ListView.view.width
                height: Tokens.t(24)

                Rectangle {
                    anchors.fill: parent
                    visible: turnMouse.containsMouse
                    color: Colours.displayGrid
                }
                Rectangle {
                    x: Tokens.t(4)
                    y: Tokens.t(4)
                    width: Tokens.t(3)
                    height: parent.height - Tokens.t(8)
                    color: turn.tone
                }
                Txt {
                    id: hour

                    x: Tokens.t(14)
                    anchors.verticalCenter: parent.verticalCenter
                    text: turn.modelData.at
                    color: Colours.displayLabel
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.small
                }
                Txt {
                    id: kind

                    x: hour.x + hour.implicitWidth + Tokens.t(10)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.t(72)
                    text: turn.modelData.kind.toUpperCase()
                    label: true
                    color: turn.tone
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    x: kind.x + kind.width + Tokens.t(10)
                    anchors.verticalCenter: parent.verticalCenter
                    width: turn.width - x - Tokens.t(12)
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    text: turn.modelData.says.slice(0, 300).replace(/\s+/g, " ")
                    color: Colours.displayText
                    font.pixelSize: Tokens.font.small
                }
                MouseArea {
                    id: turnMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.picked(turn.modelData)
                }
            }
        }
        Txt {
            anchors.centerIn: turned
            visible: !root.live && turned.count === 0
            text: "NO ORDER OR ALARM TURNED THIS DAY"
            label: true
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.small
        }
    }
}
