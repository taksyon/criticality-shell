// modules/files/FilesStorage.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// The disks, under the places while the terminal is docked (the room
// beside it is otherwise bare): each mounted filesystem with how full it
// is and what is free, the fullest first, the one the pane the keys are in
// is on outlined. A click opens the spent fuel pool window on it (what
// fills it). The mounts are Storage's (df), read as it shows, every half
// a minute while it does and as a file job ends.
Rectangle {
    id: root

    // the pane the keys are in (its folder, and its way of writing a size,
    // as its foot says what is free)
    property var pane: null
    readonly property string here: !pane ? "" : pane.inTrash ? Files.home : pane.path
    // a file job is running (one ending may have changed what is free)
    property bool busy: false
    readonly property string hereMount: Storage.mountOf(here)

    color: Colours.display
    border.color: Colours.displayEdge
    border.width: 1

    onBusyChanged: if (!busy && visible)
        Storage.refreshMounts()

    Timer {
        interval: 30000
        repeat: true
        running: root.visible
        triggeredOnStart: true
        onTriggered: Storage.refreshMounts()
    }

    Txt {
        id: head

        x: Tokens.t(10)
        y: Tokens.t(8)
        label: true
        font.pixelSize: Tokens.font.tiny
        color: Colours.displayLabel
        text: "STORAGE"
    }

    ListView {
        id: list

        Coast {
            target: list
        }

        x: 1
        y: head.y + head.implicitHeight + Tokens.t(6)
        width: parent.width - 2
        height: parent.height - y - 1
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        // by count, each row reading its mount: df read again (every
        // half minute) changes the figures without the list being made
        // afresh and jumping back to its top
        model: Storage.mounts.length
        T.ScrollBar.vertical: T.ScrollBar {
            width: Tokens.t(6)
            visible: size < 1
            contentItem: Rectangle {
                color: Colours.edgeStrong
            }
        }

        delegate: Item {
            id: disk

            required property int index
            readonly property var mount: Storage.mounts[index] ?? {
                target: "",
                size: 0,
                used: 0,
                avail: 0,
                pcent: 0
            }
            readonly property bool high: mount.pcent >= Config.alarms.diskPercent
            readonly property bool isHere: mount.target === root.hereMount
            readonly property color tone: high ? Colours.hazard : Colours.coolant

            objectName: "storageDisk"
            width: ListView.view.width
            height: Tokens.t(50)

            Rectangle {
                anchors.fill: parent
                anchors.margins: Tokens.t(3)
                color: diskMouse.containsMouse ? Colours.alpha(Colours.coolant, 0.08) : "transparent"
                border.width: disk.isHere ? 1 : 0
                border.color: Colours.alpha(Colours.coolant, 0.6)
            }
            Txt {
                x: Tokens.t(10)
                y: Tokens.t(8)
                width: pcent.x - x - Tokens.t(6)
                elide: Text.ElideMiddle
                font.pixelSize: Tokens.font.small
                color: disk.isHere ? Colours.coolant : Colours.displayText
                text: disk.mount.target
            }
            Txt {
                id: pcent

                anchors.right: parent.right
                anchors.rightMargin: Tokens.t(10)
                y: Tokens.t(8)
                font.pixelSize: Tokens.font.small
                color: disk.high ? Colours.hazard : Colours.displayText
                text: disk.mount.pcent + "%"
            }
            // how full
            Rectangle {
                id: gauge

                x: Tokens.t(10)
                y: Tokens.t(28)
                width: parent.width - Tokens.t(20)
                height: Tokens.t(3)
                color: Colours.alpha(disk.tone, 0.2)

                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, disk.mount.pcent / 100))
                    height: parent.height
                    color: disk.tone
                }
            }
            Txt {
                x: Tokens.t(10)
                y: gauge.y + gauge.height + Tokens.t(3)
                width: parent.width - Tokens.t(20)
                elide: Text.ElideRight
                label: true
                font.pixelSize: Tokens.font.tiny
                color: Colours.displayLabel
                text: root.pane ? root.pane.size(disk.mount.avail * 1024) + " free of " + root.pane.size(disk.mount.size * 1024) : ""
            }
            MouseArea {
                id: diskMouse

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Storage.show(disk.mount.target)
            }
        }
    }
}
