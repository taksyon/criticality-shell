import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.services
import qs.components

// The focused window's app, written up the bar like a panel legend in teal
// capitals, reading bottom to top. Only the name: a title can be any length.
// The entry takes the bar's free length (Bar.qml) and the legend sits centred
// in it, so a longer name never moves anything else. Hover the legend for
// the title and details.
//
// With the bar too short for even a stub of the name (a small screen, or
// one scaled well up), the legend gives way to a mark across the bar, an
// ellipsis and a chevron towards the panel that has the name in full.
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
        // one of the shell's own windows (the settings): every Quickshell
        // window has the one class, so it goes by its title
        if (appClass === "org.quickshell" && window?.title)
            return window.title.toUpperCase();
        const entry = DesktopEntries.heuristicLookup(appClass);
        return (entry?.name || appClass.split(".").pop()).toUpperCase();
    }
    readonly property bool empty: !window
    // px at ui 1, as the bar's width is
    readonly property int maxLength: Tokens.s(Config.bar.activeWindow.maxLength)
    // the room the name has, and the least worth writing a cut name in
    readonly property real room: height - Tokens.s(12) * 2
    readonly property real minLength: Tokens.s(56)
    readonly property bool compact: !empty && name.implicitWidth > room && room < minLength
    // "NO LOAD" is written whole or not at all
    readonly property bool idleFits: room >= idle.implicitWidth

    // as long as the text, but never more than maxLength or the room there is
    readonly property real textLength: Math.max(0, Math.min(maxLength, room, empty ? idle.implicitWidth : name.implicitWidth))

    implicitWidth: Tokens.bar.inner
    implicitHeight: Tokens.s(40)

    // the pointer crossing the empty bar round the legend closes hover popouts
    HoverHandler {
        onHoveredChanged: if (hovered && !legendHover.hovered)
            root.popouts.hoverOpen("", null)
    }

    Item {
        id: legend

        anchors.centerIn: parent
        // with no length at all, not even the mark: it would lie over the
        // plates either side
        visible: !root.compact || root.height >= mark.height
        width: root.compact ? mark.width : Math.max(name.height, Tokens.s(10))
        height: root.compact ? mark.height + Tokens.s(4) : root.textLength + Tokens.s(10)

        Behavior on height {
            Anim {}
        }

        HoverHandler {
            id: legendHover

            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen(root.empty ? "" : root.popoutName, legend)
        }

        Txt {
            id: name

            visible: !root.empty && !root.compact
            // a horizontal legend turned a quarter left, reading upwards
            transform: [
                Rotation {
                    angle: -90
                },
                Translate {
                    y: name.width
                }
            ]
            width: root.textLength
            elide: Text.ElideRight
            text: root.appName
            color: Colours.coolant
            font.pixelSize: Tokens.font.small
            font.weight: Font.Bold
            font.letterSpacing: Tokens.font.tracking
        }

        Txt {
            id: idle

            visible: root.empty && root.idleFits
            x: (name.height - height) / 2
            transform: [
                Rotation {
                    angle: -90
                },
                Translate {
                    y: idle.width
                }
            ]
            text: "NO LOAD"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }

        // no room for the name: "… ›", across the bar
        Row {
            id: mark

            visible: root.compact
            anchors.centerIn: parent
            spacing: -2

            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: "…"
                color: Colours.coolant
                font.pixelSize: Tokens.font.body
                font.weight: Font.Bold
            }
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: "chevron_right"
                size: 16
                color: Colours.coolant
            }
        }

        // a coolant rule marks where the legend starts, at its foot; wider
        // than the letters are tall, so it can't be read as an I
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            visible: !root.compact && (!root.empty || root.idleFits)
            width: Tokens.s(22)
            height: 2
            color: root.empty ? Colours.surface2 : Colours.coolant
        }
    }
}
