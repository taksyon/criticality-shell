// modules/editor/SideTabs.qml
import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The square tabs at the head of the editor's left column: the file tree,
// the search across the folder's files, and git. The one shown is lit along
// its foot, as a file's tab is along its top.
Item {
    id: strip

    // [{ key, glyph, tip }], and the key of the one shown
    property var tabs: []
    property string shown: ""

    signal picked(string key)

    readonly property real cell: Math.max(Tokens.t(32), Tokens.ti(18) + Tokens.t(12))

    implicitHeight: cell + Tokens.t(6)

    Row {
        x: Tokens.t(4)
        y: Tokens.t(4)
        spacing: Tokens.t(4)

        Repeater {
            model: strip.tabs

            Item {
                id: tab

                required property var modelData
                readonly property bool lit: modelData.key === strip.shown

                objectName: "editorSide-" + modelData.key
                width: strip.cell
                height: strip.cell

                CutBox {
                    anchors.fill: parent
                    tl: Tokens.t(6)
                    color: tab.lit ? Colours.alpha(Colours.coolant, 0.16) : hit.containsMouse ? Colours.surface1 : Colours.surface0
                    borderColor: tab.lit ? Colours.alpha(Colours.coolant, 0.7) : Colours.edge
                }
                Rectangle {
                    visible: tab.lit
                    y: parent.height - height
                    width: parent.width
                    height: Tokens.t(2)
                    color: Colours.coolant
                }
                Icon {
                    anchors.centerIn: parent
                    text: tab.modelData.glyph
                    fill: tab.lit ? 1 : 0
                    size: Tokens.ti(18)
                    color: tab.lit ? Colours.coolant : hit.containsMouse ? Colours.bright : Colours.label
                }
                MouseArea {
                    id: hit

                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: {
                        Sounds.play("tab");
                        strip.picked(tab.modelData.key);
                    }
                }
                SetTip {
                    // (outside the zoom, as the menus: EditorPane)
                    scale: Zoom.factor("editor")
                    transformOrigin: Item.TopLeft
                    want: hit.containsMouse
                    text: tab.modelData.tip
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
