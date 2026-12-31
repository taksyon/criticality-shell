// modules/settings/SetToolButton.qml
import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A tool button: a small icon key for a toolbar. `checkable` ones stay lit.
T.ToolButton {
    id: root

    property string glyph: ""
    property color tone: Colours.coolant
    property string tip: ""
    // its glyph is a ✕ (it shuts, removes or dismisses), and the pointer
    // is on it: the ✕ glows red
    readonly property bool crossHot: glyph === "close" && hovered && enabled
    property int size: Tokens.ti(17)

    implicitWidth: Tokens.t(28)
    implicitHeight: Tokens.t(26)
    // (no tick as it is let go: that is for a cap that travels and comes
    // back up, components/Key.qml; this one only lights)
    onPressed: Sounds.play("key-down")
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    opacity: enabled ? 1 : 0.35

    background: Rectangle {
        color: root.down ? Colours.surface1 : root.checked ? Colours.surface0 : root.hovered ? Colours.surface0 : "transparent"
        border.width: 1
        border.color: root.checked ? root.tone : root.hovered || root.visualFocus ? Colours.edgeStrong : "transparent"

        FocusRing {
            on: root.visualFocus
        }
    }
    contentItem: Icon {
        id: sign

        text: root.glyph
        size: root.size
        fill: root.checked ? 1 : 0
        color: root.crossHot ? Colours.accent : root.checked || root.down ? root.tone : root.hovered ? Colours.text : Colours.label

        // a ✕ glows red under the pointer (CrossGlow)
        Loader {
            active: root.glyph === "close"
            sourceComponent: CrossGlow {
                // (`mark` in there is the glow's own: the glyph has another name)
                mark: sign
                on: root.crossHot
            }
        }
    }

    SetTip {
        want: root.tip !== "" && root.hovered && root.enabled && !root.down
        text: root.tip
    }
}
