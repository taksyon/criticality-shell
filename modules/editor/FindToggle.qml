// modules/editor/FindToggle.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// A way to look (Aa, .*, \b) beside a box to search with: lit while it is
// on. The find bar's and the search panel's.
ChipKey {
    id: toggle

    property string tip

    implicitWidth: Math.max(Tokens.t(30), word.implicitWidth + Tokens.t(12))
    implicitHeight: Tokens.t(26)
    box.tl: Tokens.t(4)
    box.br: Tokens.t(4)
    word.font.pixelSize: Tokens.font.small
    word.font.weight: Font.Bold
    cursorShape: Qt.ArrowCursor

    SetTip {
        // (outside the zoom, as the menus: EditorPane)
        scale: Zoom.factor("editor")
        transformOrigin: Item.TopLeft
        want: toggle.tip !== "" && toggle.hovered
        text: toggle.tip
    }
}
