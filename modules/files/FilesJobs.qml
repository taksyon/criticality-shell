// modules/files/FilesJobs.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The file manager's jobs that ended (the JOBS key), newest first, each
// with the items it could not do and why. Over the panes; Escape closes it.
Rectangle {
    id: root

    // a pane, for its way of writing a path
    required property var fmt

    signal closed

    color: Colours.base
    border.width: 1
    border.color: Colours.coolant
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape || event.key === Qt.Key_Q)
            root.closed();
        event.accepted = true;
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
    }
    Txt {
        id: jobsHead

        x: Tokens.t(16)
        y: Tokens.t(14)
        text: "JOBS · NEWEST FIRST · ESC CLOSES"
        label: true
        color: Colours.coolant
        font.pixelSize: Tokens.font.small
    }
    SetButton {
        anchors.right: parent.right
        anchors.rightMargin: Tokens.t(16)
        y: Tokens.t(8)
        text: "CLEAR"
        onClicked: {
            Files.ops.clearLog();
            root.closed();
        }
    }
    ListView {
        id: jobsList

        objectName: "jobsList"
        x: Tokens.t(16)
        y: jobsHead.y + jobsHead.height + Tokens.t(14)
        width: parent.width - Tokens.t(32)
        height: parent.height - y - Tokens.t(12)
        clip: true
        model: Files.ops.log
        spacing: Tokens.t(8)
        boundsBehavior: Flickable.StopAtBounds

        Coast {
            target: jobsList
        }
        T.ScrollBar.vertical: T.ScrollBar {
            width: Tokens.t(10)
            visible: size < 1
            contentItem: Rectangle {
                implicitWidth: Tokens.t(6)
                color: Colours.edgeStrong
            }
        }
        delegate: Column {
            id: jrow

            required property var modelData
            readonly property bool bad: modelData.failures.length > 0

            width: ListView.view.width - Tokens.t(12)
            spacing: Tokens.t(2)

            Txt {
                width: parent.width
                text: Qt.formatTime(jrow.modelData.at, "hh:mm:ss") + "  " + jrow.modelData.words + (jrow.modelData.cancelled ? " · cancelled" : jrow.bad ? " · " + jrow.modelData.failures.length + " failed" : " · done")
                color: jrow.bad ? Colours.accent : jrow.modelData.cancelled ? Colours.hazard : Colours.text
                font.pixelSize: Tokens.font.small
                elide: Text.ElideMiddle
            }
            Repeater {
                model: jrow.modelData.failures.slice(0, 40)

                Txt {
                    required property var modelData

                    x: Tokens.t(16)
                    width: jrow.width - x
                    text: root.fmt.shortDir(modelData.path) + "  ·  " + modelData.error
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                    wrapMode: Text.WrapAnywhere
                }
            }
            Txt {
                visible: jrow.modelData.failures.length > 40
                x: Tokens.t(16)
                text: "and " + (jrow.modelData.failures.length - 40) + " more"
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }
        }
    }
}
