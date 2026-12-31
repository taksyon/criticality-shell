// modules/settings/SnapshotsPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// The settings window's Go back page: the copies of shell.json there are to
// go back to (services/SettingsSnapshots.qml), newest first, each by the
// time it was made and how many settings differ from now, with a key that
// asks for it. The window shows what going back will change before it does
// (`asked`); this only lists.
Item {
    id: root

    // the settings window's Store
    required property var store
    // go back to this copy: the window asks first
    signal asked(string name)

    readonly property bool locked: !!store.readOnly || !!store.broken
    readonly property var copies: SettingsSnapshots.list

    // (one taken away by hand since is not offered)
    Component.onCompleted: SettingsSnapshots.refresh()

    function when(at: real): string {
        const d = new Date(at);
        const today = new Date().toDateString() === d.toDateString();
        return (today ? "Today" : Qt.formatDate(d, "ddd d MMM yyyy")) + "  " + Qt.formatTime(d, "HH:mm:ss");
    }

    Column {
        id: head

        x: Tokens.t(18)
        y: Tokens.t(14)
        width: parent.width - x * 2
        spacing: Tokens.t(10)

        Txt {
            width: parent.width
            text: SettingsSnapshots.keep > 0 ? "shell.json as it stood before it was changed, here or by hand: the last " + SettingsSnapshots.keep + ", one a minute at the most. Going back writes the whole file as the copy has it, and keeps how it stands now as a copy first." : "No copies are made (Copies to go back to is 0, on the Settings page). The ones made before are still here."
            color: Colours.label
            font.pixelSize: Tokens.font.small
            wrapMode: Text.Wrap
            lineHeight: 1.15
        }
        Item {
            width: parent.width
            height: keepKey.height

            SetButton {
                id: keepKey

                objectName: "snapshotKeep"
                text: "Keep a copy now"
                glyph: "save"
                enabled: SettingsSnapshots.seen !== ""
                onClicked: SettingsSnapshots.keepNow("")
            }
            Txt {
                anchors.left: keepKey.right
                anchors.leftMargin: Tokens.t(12)
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: SettingsSnapshots.failed ? "A copy couldn't be written: see the log." : SettingsSnapshots.dir
                color: SettingsSnapshots.failed ? Colours.accent : Colours.engraving
                font.pixelSize: Tokens.font.tiny
                elide: Text.ElideMiddle
            }
        }
    }

    Txt {
        visible: root.copies.length === 0
        anchors.centerIn: view
        width: view.width - Tokens.t(40)
        horizontalAlignment: Text.AlignHCenter
        text: "No copies yet: the first is made at the next change."
        color: Colours.label
        font.pixelSize: Tokens.font.small
        wrapMode: Text.Wrap
    }

    ListView {
        id: view

        objectName: "snapshotList"
        x: Tokens.t(18)
        anchors.top: head.bottom
        anchors.topMargin: Tokens.t(12)
        anchors.bottom: parent.bottom
        width: parent.width - x * 2
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        spacing: Tokens.t(4)
        model: root.copies

        T.ScrollBar.vertical: SetScrollBar {}

        delegate: Rectangle {
            id: row

            required property var modelData
            required property int index
            // what going back to it would change, or null (gone)
            readonly property var differs: root.store.differsFrom(modelData.name)
            readonly property int count: differs?.length ?? 0

            objectName: "snapshotRow"
            width: view.width - Tokens.t(10)
            height: Math.max(Tokens.t(34), told.height + Tokens.t(10))
            color: over.hovered ? Colours.surface0 : "transparent"
            border.width: 1
            border.color: over.hovered ? Colours.edgeStrong : Colours.edge

            HoverHandler {
                id: over
            }

            Column {
                id: told

                x: Tokens.t(12)
                anchors.verticalCenter: parent.verticalCenter
                width: backKey.x - x - Tokens.t(10)

                Txt {
                    width: parent.width
                    text: root.when(row.modelData.at)
                    color: Colours.bright
                    font.pixelSize: Tokens.font.small
                    elide: Text.ElideRight
                }
                Txt {
                    objectName: "snapshotDiffers"
                    width: parent.width
                    text: row.differs === null ? "can't be read" : row.count === 0 ? "as it is now" : row.count === 1 ? "1 setting differs: " + row.differs[0].key : row.count + " settings differ"
                    color: row.differs === null ? Colours.accent : row.count === 0 ? Colours.engraving : Colours.hazard
                    font.pixelSize: Tokens.font.tiny
                    elide: Text.ElideRight
                }
            }
            SetButton {
                id: backKey

                objectName: "snapshotBack"
                anchors.right: parent.right
                anchors.rightMargin: Tokens.t(8)
                anchors.verticalCenter: parent.verticalCenter
                text: "Go back"
                glyph: "history"
                tone: Colours.hazard
                enabled: !root.locked && row.count > 0
                onClicked: root.asked(row.modelData.name)
            }
        }

        Coast {
            target: view
        }
    }
}
