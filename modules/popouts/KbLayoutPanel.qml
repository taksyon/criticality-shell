// modules/popouts/KbLayoutPanel.qml
import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components

// KEYBOARD: the active layout. Switching is left to the compositor's
// binding (hyprctl switchxkblayout), which fires the event this reads.
Panel {
    title: "Keyboard"
    tag: "KBD"
    accent: Colours.label

    ColumnLayout {
        width: Tokens.s(220)
        spacing: Tokens.s(4)

        Txt {
            text: Hypr.kbLayout
            color: Colours.bright
            font.pixelSize: Tokens.font.huge
            font.weight: Font.Bold
            font.letterSpacing: Tokens.font.trackingWide
        }
        Txt {
            Layout.fillWidth: true
            text: Hypr.kbLayoutFull
            label: true
            wrapMode: Text.Wrap
        }
    }
}
