// modules/files/FilesLegend.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// The key legend (F1): every key FileActions' table has, by group, with
// the vim one beside the plain one when those are on. Over the panes of the
// file manager, and of the file picker with that window's own few.
Rectangle {
    id: root

    // FileActions
    required property var actions

    signal closed

    color: Colours.base
    border.width: 1
    border.color: Colours.coolant
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape || event.key === Qt.Key_F1 || event.text === "?" || event.key === Qt.Key_Q) {
            root.closed();
            event.accepted = true;
        } else if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
            legendFlick.contentY = Math.min(Math.max(0, legendFlick.contentHeight - legendFlick.height), legendFlick.contentY + Tokens.t(60));
            event.accepted = true;
        } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
            legendFlick.contentY = Math.max(0, legendFlick.contentY - Tokens.t(60));
            event.accepted = true;
        } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)
            event.accepted = true;
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
    }
    Txt {
        id: legendHead

        x: Tokens.t(16)
        y: Tokens.t(12)
        text: "KEYS" + (root.actions.vim ? " · VIM KEYS ON" : "") + " · ESC CLOSES"
        label: true
        color: Colours.coolant
        font.pixelSize: Tokens.font.small
    }
    Flickable {
        id: legendFlick

        x: Tokens.t(16)
        y: legendHead.y + legendHead.height + Tokens.t(10)
        width: parent.width - Tokens.t(32)
        height: parent.height - y - Tokens.t(12)
        clip: true
        contentHeight: legendFlow.height
        boundsBehavior: Flickable.StopAtBounds

        Coast {
            target: legendFlick
        }
        T.ScrollBar.vertical: T.ScrollBar {
            width: Tokens.t(10)
            visible: size < 1
            contentItem: Rectangle {
                implicitWidth: Tokens.t(6)
                color: Colours.edgeStrong
            }
        }
        Flow {
            id: legendFlow

            // the keys' column, wide enough for "Backspace · Alt+Up"
            // at any text size
            readonly property real keyW: Math.round(Tokens.font.tiny * 15)
            readonly property int columns: Math.max(1, Math.floor(legendFlick.width / (keyW + Tokens.font.small * 14)))
            readonly property real colW: Math.floor((legendFlick.width - Tokens.t(12)) / columns)

            width: legendFlick.width
            flow: Flow.LeftToRight

            Repeater {
                model: root.actions.legend

                Item {
                    id: lrow

                    required property var modelData
                    readonly property bool isHead: modelData.head !== undefined

                    width: isHead ? legendFlow.width : legendFlow.colW
                    height: isHead ? Tokens.t(30) : Math.max(Tokens.t(24), ltext.implicitHeight + Tokens.t(6))

                    Txt {
                        visible: lrow.isHead
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Tokens.t(4)
                        text: lrow.modelData.head ?? ""
                        label: true
                        font.pixelSize: Tokens.font.tiny
                        color: Colours.hazard
                    }
                    Txt {
                        id: lkey

                        visible: !lrow.isHead
                        width: legendFlow.keyW - Tokens.t(8)
                        anchors.verticalCenter: parent.verticalCenter
                        text: (lrow.modelData.vim ? lrow.modelData.vim + (lrow.modelData.key ? "   " : "") : "") + (lrow.modelData.key ?? "")
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.tiny
                        color: Colours.coolant
                        elide: Text.ElideRight
                    }
                    Txt {
                        id: ltext

                        visible: !lrow.isHead
                        x: legendFlow.keyW
                        width: parent.width - x - Tokens.t(8)
                        anchors.verticalCenter: parent.verticalCenter
                        text: lrow.modelData.text ?? ""
                        font.pixelSize: Tokens.font.small
                        color: Colours.text
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }
}
