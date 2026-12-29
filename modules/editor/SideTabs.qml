// modules/editor/SideTabs.qml
import QtQuick
import qs.config
import qs.services

// The square tabs at the head of the editor's left column: the file tree,
// the search across the folder's files, and git. The one shown is lit along
// its foot, as a file's tab is along its top. At the far end, a key that
// folds the column away.
Item {
    id: strip

    // [{ key, glyph, tip }], and the key of the one shown
    property var tabs: []
    property string shown: ""

    signal picked(string key)
    signal folded

    implicitHeight: fold.implicitHeight + Tokens.t(6)

    Row {
        x: Tokens.t(4)
        y: Tokens.t(4)
        spacing: Tokens.t(4)

        Repeater {
            model: strip.tabs

            SideCell {
                required property var modelData

                objectName: "editorSide-" + modelData.key
                glyph: modelData.glyph
                tip: modelData.tip
                lit: modelData.key === strip.shown
                onClicked: {
                    Sounds.play("tab");
                    strip.picked(modelData.key);
                }
            }
        }
    }
    SideCell {
        id: fold

        objectName: "editorSideFold"
        anchors.right: parent.right
        anchors.rightMargin: Tokens.t(4)
        y: Tokens.t(4)
        glyph: "left_panel_close"
        tip: "Fold the column away (Ctrl+B)"
        // (the column's own slide has the sound)
        onClicked: strip.folded()
    }
    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Colours.displayEdge
    }
}
