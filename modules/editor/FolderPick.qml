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

            Item {
                id: chip

                required property string modelData
                readonly property bool lit: modelData === Procedures.root

                objectName: "editorFolder-" + modelData
                width: Math.min(chips.width, name.implicitWidth + Tokens.t(16))
                height: name.implicitHeight + Tokens.t(8)

                CutBox {
                    anchors.fill: parent
                    tl: Tokens.t(4)
                    br: Tokens.t(4)
                    color: chip.lit ? Colours.alpha(Colours.coolant, 0.16) : hit.containsMouse ? Colours.surface1 : "transparent"
                    borderColor: chip.lit ? Colours.alpha(Colours.coolant, 0.7) : Colours.edge
                }
                Txt {
                    id: name

                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, chip.width - Tokens.t(12))
                    text: chip.modelData.slice(chip.modelData.lastIndexOf("/") + 1) || "/"
                    textFormat: Text.PlainText
                    elide: Text.ElideMiddle
                    font.pixelSize: Tokens.font.tiny
                    color: chip.lit ? Colours.coolant : Colours.displayText
                }
                MouseArea {
                    id: hit

                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: {
                        Sounds.play("tab");
                        Procedures.workIn(chip.modelData);
                    }
                }
                SetTip {
                    // (outside the zoom, as the menus: EditorPane)
                    scale: Zoom.factor("editor")
                    transformOrigin: Item.TopLeft
                    want: hit.containsMouse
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
