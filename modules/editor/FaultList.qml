// modules/editor/FaultList.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// The faults the language server finds in the file shown, in a list under
// the text (Ctrl+Shift+M, or Faults in the VIEW menu): errors, warnings and notes
// by line. A click goes to one; F8 and Shift+F8 step through them from the
// text.
Item {
    id: list

    property var buffer: null
    property bool shown: false
    readonly property var faults: buffer ? buffer.assist.diagnostics : []

    signal picked(var fault)
    signal shut

    implicitHeight: shown ? Tokens.t(190) : 0
    visible: height > 0
    clip: true

    onShownChanged: Sounds.move(shown ? Sounds.pick("faults-out", "tray-out") : Sounds.pick("faults-in", "tray-in"), 0.6)

    Behavior on implicitHeight {
        NumberAnimation {
            duration: Tokens.anim.normal
            easing.type: Easing.OutCubic
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Colours.display
        border.color: Colours.displayEdge
        border.width: 1
    }

    Item {
        id: head

        width: parent.width
        height: Math.max(Tokens.t(26), title.implicitHeight + Tokens.t(8))

        Txt {
            id: title

            x: Tokens.t(10)
            anchors.verticalCenter: parent.verticalCenter
            label: true
            font.pixelSize: Tokens.font.tiny
            color: Colours.displayLabel
            text: !list.buffer ? "FAULTS" : "FAULTS IN " + (list.buffer.name || "UNTITLED") + " · " + list.buffer.assist.errors + " ✕  " + list.buffer.assist.warnings + " ⚠"
        }
        Icon {
            anchors.right: parent.right
            anchors.rightMargin: Tokens.t(8)
            anchors.verticalCenter: parent.verticalCenter
            text: "close"
            size: Tokens.ti(14)
            color: shutHit.containsMouse ? Colours.accent : Colours.displayLabel

            MouseArea {
                id: shutHit

                anchors.fill: parent
                anchors.margins: -Tokens.t(4)
                hoverEnabled: true
                onClicked: list.shut()
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Colours.displayEdge
        }
    }

    ListView {
        id: view

        y: head.height
        x: 1
        width: parent.width - 2
        height: parent.height - y - 1
        clip: true
        model: list.faults
        boundsBehavior: Flickable.StopAtBounds
        T.ScrollBar.vertical: T.ScrollBar {
            visible: size < 1
            width: Tokens.t(6)
            contentItem: Rectangle {
                implicitWidth: Tokens.t(6)
                color: Colours.edgeStrong
            }
        }

        Coast {
            target: view
        }

        delegate: Item {
            id: row

            required property var modelData
            required property int index
            readonly property int sev: modelData.severity

            width: ListView.view.width
            height: Math.max(Tokens.t(24), message.implicitHeight + Tokens.t(6))

            Rectangle {
                anchors.fill: parent
                color: rowHit.containsMouse ? Colours.alpha(Colours.displayGrid, 1) : "transparent"
            }
            Icon {
                id: mark

                x: Tokens.t(10)
                anchors.verticalCenter: parent.verticalCenter
                text: row.sev === 1 ? "error" : row.sev === 2 ? "warning" : "info"
                fill: 1
                size: Tokens.ti(14)
                color: row.sev === 1 ? Colours.displayAccent : row.sev === 2 ? Colours.displayHazard : Colours.displayBlue
            }
            Txt {
                id: where

                anchors.left: mark.right
                anchors.leftMargin: Tokens.t(8)
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(implicitWidth, Tokens.t(64))
                text: (row.modelData.line + 1) + ":" + (row.modelData.column + 1)
                font.pixelSize: Tokens.font.small
                color: Colours.displayLabel
            }
            Txt {
                id: message

                anchors.left: where.right
                anchors.leftMargin: Tokens.t(8)
                anchors.right: source.left
                anchors.rightMargin: Tokens.t(8)
                anchors.verticalCenter: parent.verticalCenter
                text: row.modelData.message.split("\n")[0]
                elide: Text.ElideRight
                font.pixelSize: Tokens.font.small
                color: Colours.displayText
            }
            Txt {
                id: source

                anchors.right: parent.right
                anchors.rightMargin: Tokens.t(12)
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Tokens.t(160))
                elide: Text.ElideRight
                text: (row.modelData.source ?? "") + (row.modelData.code ? " " + row.modelData.code : "")
                font.pixelSize: Tokens.font.tiny
                color: Colours.displayLabel
            }
            MouseArea {
                id: rowHit

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Sounds.play("tick");
                    list.picked(row.modelData);
                }
            }
        }

        Txt {
            anchors.centerIn: parent
            visible: list.faults.length === 0
            label: true
            font.pixelSize: Tokens.font.tiny
            color: Colours.displayLabel
            text: !list.buffer ? "" : list.buffer.assist.connected ? "NO FAULTS" : "NO LANGUAGE SERVER FOR THIS FILE"
        }
    }
}
