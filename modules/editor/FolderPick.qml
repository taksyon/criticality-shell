// modules/editor/FolderPick.qml
import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// Which folder of a workspace the search and git go by, over either of
// them: a chip for each, the one worked in lit. It follows the file shown;
// a click picks another until a file from elsewhere is shown.
Item {
    id: pick

    implicitHeight: visible ? chips.height + Tokens.t(9) : 0

    Flow {
        id: chips

        x: Tokens.t(8)
        y: Tokens.t(4)
        width: parent.width - Tokens.t(16)
        spacing: Tokens.t(4)

        Repeater {
            model: Procedures.folders

            ChipKey {
                id: chip

                required property string modelData

                objectName: "editorFolder-" + modelData
                width: Math.min(chips.width, word.implicitWidth + Tokens.t(16))
                height: word.implicitHeight + Tokens.t(8)
                text: modelData.slice(modelData.lastIndexOf("/") + 1) || "/"
                on: modelData === Procedures.root
                sound: "tab"
                box.tl: Tokens.t(4)
                box.br: Tokens.t(4)
                word.width: Math.min(word.implicitWidth, width - Tokens.t(12))
                word.elide: Text.ElideMiddle
                color: on ? Colours.alpha(Colours.coolant, 0.16) : hovered ? Colours.surface1 : "transparent"
                borderColor: on ? Colours.alpha(Colours.coolant, 0.7) : Colours.edge
                ink: on ? Colours.coolant : Colours.displayText
                cursorShape: Qt.ArrowCursor
                onClicked: Procedures.workIn(modelData)

                SetTip {
                    // (outside the zoom, as the menus: EditorPane)
                    scale: Zoom.factor("editor")
                    transformOrigin: Item.TopLeft
                    want: chip.hovered
                    text: Procedures.tilde(chip.modelData)
                }
            }
        }
    }
    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Colours.displayEdge
    }
}
