import QtQuick
import QtQuick.Layouts
import Quickshell.Hyprland
import qs.config
import qs.services
import qs.components

// ACTIVE LOAD: what's on the focused window.
Panel {
    id: root

    readonly property HyprlandToplevel w: Hypr.activeToplevel
    readonly property var ipc: w?.lastIpcObject ?? ({})

    title: "Active Load"
    tag: ipc.xwayland ? "XWAYLAND" : "WAYLAND"
    accent: Colours.coolant

    ColumnLayout {
        width: Tokens.s(320)
        spacing: Tokens.s(8)

        Txt {
            Layout.fillWidth: true
            text: String(root.ipc.class ?? "").toUpperCase()
            color: Colours.coolant
            font.pixelSize: Tokens.font.small
            font.weight: Font.Bold
            font.letterSpacing: Tokens.font.tracking
            elide: Text.ElideRight
        }
        Txt {
            Layout.fillWidth: true
            text: root.w?.title ?? ""
            color: Colours.bright
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
        }

        Divider {
            Layout.fillWidth: true
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 3
            columnSpacing: Tokens.s(10)
            rowSpacing: Tokens.s(6)

            Stat {
                label: "WORKSPACE"
                value: Hypr.isSpecial(root.w?.workspace) ? Hypr.trimSpecial(root.w.workspace.name) : (root.w?.workspace?.id ?? "—")
            }
            Stat {
                label: "PID"
                value: root.ipc.pid ?? "—"
            }
            Stat {
                label: "SIZE"
                value: root.ipc.size ? root.ipc.size[0] + "×" + root.ipc.size[1] : "—"
            }
            Stat {
                label: "MODE"
                value: root.ipc.fullscreen ? "FULLSCREEN" : root.ipc.floating ? "FLOATING" : "TILED"
            }
            Stat {
                label: "PINNED"
                value: root.ipc.pinned ? "YES" : "NO"
            }
            Stat {
                label: "GROUP"
                value: root.ipc.grouped?.length ? root.ipc.grouped.length : "—"
            }
        }
    }

    component Stat: Column {
        property string label
        property var value

        Layout.fillWidth: true
        spacing: 1

        Txt {
            text: parent.label
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny - 1
        }
        Txt {
            text: parent.value
            font.pixelSize: Tokens.font.small
        }
    }
}
