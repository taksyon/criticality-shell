// modules/settings/SetButton.qml
import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A push button: a cut-corner key with a legend, and an icon if it has one.
T.Button {
    id: root

    property string glyph: ""
    property color tone: Colours.coolant
    property string tip: ""
    // its glyph is a ✕ (it shuts, removes or dismisses), and the pointer
    // is on it: the ✕ glows red
    readonly property bool crossHot: glyph === "close" && hovered && enabled

    implicitHeight: Tokens.t(26)
    implicitWidth: Math.max(Tokens.t(64), face.implicitWidth + Tokens.t(11) * 2)
    // (no tick as it is let go: that is for a cap that travels and comes
    // back up, components/Key.qml; this one only lights)
    onPressed: Sounds.play("key-down")
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    opacity: enabled ? 1 : 0.4

    background: CutBox {
        tl: Tokens.t(5)
        br: Tokens.t(5)
        color: root.down ? Colours.surface1 : root.hovered ? Colours.surface0 : Colours.base
        borderColor: root.down || root.visualFocus ? root.tone : root.hovered ? Colours.edgeStrong : Colours.edge

        FocusRing {
            on: root.visualFocus
        }
    }
    contentItem: Item {
        Row {
            id: face

            anchors.centerIn: parent
            spacing: Tokens.t(6)

            Icon {
                id: sign

                visible: root.glyph !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: root.glyph
                size: Tokens.ti(15)
                color: root.crossHot ? Colours.accent : root.tone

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
            Txt {
                // (an icon alone sits in the middle)
                visible: root.text !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: root.text
                label: true
                color: root.down ? Colours.bright : Colours.text
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: 1.2
            }
        }
    }

    SetTip {
        want: root.tip !== "" && root.hovered && root.enabled && !root.down
        text: root.tip
    }
}
