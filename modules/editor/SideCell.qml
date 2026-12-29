// modules/editor/SideCell.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// A square key of the editor's left column: one of the tabs at its head
// (SideTabs), the key beside them that folds the column away, and the one
// at the start of the files' tabs that brings it back.
Item {
    id: cell

    property string glyph
    property string tip
    // the tab shown: lit along its foot
    property bool lit: false

    signal clicked

    implicitWidth: Math.max(Tokens.t(32), Tokens.ti(18) + Tokens.t(12))
    implicitHeight: implicitWidth

    CutBox {
        anchors.fill: parent
        tl: Tokens.t(6)
        color: cell.lit ? Colours.alpha(Colours.coolant, 0.16) : hit.containsMouse ? Colours.surface1 : Colours.surface0
        borderColor: cell.lit ? Colours.alpha(Colours.coolant, 0.7) : Colours.edge
    }
    Rectangle {
        visible: cell.lit
        y: parent.height - height
        width: parent.width
        height: Tokens.t(2)
        color: Colours.coolant
    }
    Icon {
        anchors.centerIn: parent
        text: cell.glyph
        fill: cell.lit ? 1 : 0
        size: Tokens.ti(18)
        color: cell.lit ? Colours.coolant : hit.containsMouse ? Colours.bright : Colours.label
    }
    MouseArea {
        id: hit

        anchors.fill: parent
        hoverEnabled: true
        onClicked: cell.clicked()
    }
    SetTip {
        // (outside the zoom, as the menus: EditorPane)
        scale: Zoom.factor("editor")
        transformOrigin: Item.TopLeft
        want: hit.containsMouse
        text: cell.tip
    }
}
