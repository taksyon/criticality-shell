import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.services
import qs.components

// The focused window, written down the bar like a panel legend: the app
// class in teal capitals, then the title. Hover for details.
Item {
    id: root

    required property HyprlandMonitor monitor
    required property Item popouts
    readonly property string popoutName: "window"
    readonly property bool shown: Hypr.available

    readonly property HyprlandToplevel window: Hypr.activeToplevel
    readonly property string appClass: String(window?.lastIpcObject?.class ?? "").toUpperCase()
    readonly property string title: window?.title ?? ""
    readonly property bool empty: !window
    readonly property int maxLength: Config.bar.activeWindow.maxLength

    implicitWidth: Tokens.bar.inner
    implicitHeight: (empty ? idle.implicitWidth : Math.min(maxLength, row.implicitWidth)) + 14

    Behavior on implicitHeight {
        Anim {}
    }

    // a short coolant tick marks the start of the legend
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 0
        width: 10
        height: 2
        color: root.empty ? Colours.surface2 : Colours.coolant
    }

    Item {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 10
        width: row.height
        height: Math.min(root.maxLength, row.implicitWidth)

        Row {
            id: row

            visible: !root.empty
            // rotate a horizontal row a quarter turn, reading top to bottom
            transform: [
                Rotation {
                    angle: 90
                },
                Translate {
                    x: row.height
                }
            ]
            spacing: 8

            Txt {
                id: cls

                visible: Config.bar.activeWindow.showClass && text.length > 0
                text: root.appClass
                color: Colours.coolant
                font.pixelSize: Tokens.font.small
                font.weight: Font.Bold
                font.letterSpacing: Tokens.font.tracking
            }
            Txt {
                text: root.title
                width: Math.min(implicitWidth, root.maxLength - (cls.visible ? cls.implicitWidth + row.spacing : 0))
                elide: Text.ElideRight
                color: Colours.text
                font.pixelSize: Tokens.font.small + 1
            }
        }

        Txt {
            id: idle

            visible: root.empty
            transform: [
                Rotation {
                    angle: 90
                },
                Translate {
                    x: idle.height
                }
            ]
            text: "NO LOAD"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
    }

    HoverHandler {
        onHoveredChanged: if (hovered)
            root.popouts.hoverOpen(root.empty ? "" : root.popoutName, root)
    }
}
