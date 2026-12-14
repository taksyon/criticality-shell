import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.services
import qs.components

// The focused window's app, written down the bar like a panel legend in
// teal capitals. Only the name: a title can be any length and would push the
// rest of the bar off the screen. Hover for the title and details.
Item {
    id: root

    required property HyprlandMonitor monitor
    required property Item popouts
    readonly property string popoutName: "window"
    readonly property bool shown: Hypr.available

    readonly property HyprlandToplevel window: Hypr.activeToplevel
    readonly property string appClass: String(window?.lastIpcObject?.class ?? "")
    // the desktop entry's name ("Visual Studio Code"), else the class with
    // any reverse-DNS prefix dropped (org.gnome.Nautilus -> Nautilus)
    readonly property string appName: {
        if (!appClass)
            return "";
        const entry = DesktopEntries.heuristicLookup(appClass);
        return (entry?.name || appClass.split(".").pop()).toUpperCase();
    }
    readonly property bool empty: !window
    readonly property int maxLength: Config.bar.activeWindow.maxLength

    implicitWidth: Tokens.bar.inner
    implicitHeight: (empty ? idle.implicitWidth : Math.min(maxLength, name.implicitWidth)) + 14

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
        width: name.height
        height: Math.min(root.maxLength, name.implicitWidth)

        Txt {
            id: name

            visible: !root.empty
            // rotate a horizontal legend a quarter turn, reading top to bottom
            transform: [
                Rotation {
                    angle: 90
                },
                Translate {
                    x: name.height
                }
            ]
            width: Math.min(implicitWidth, root.maxLength)
            elide: Text.ElideRight
            text: root.appName
            color: Colours.coolant
            font.pixelSize: Tokens.font.small
            font.weight: Font.Bold
            font.letterSpacing: Tokens.font.tracking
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
