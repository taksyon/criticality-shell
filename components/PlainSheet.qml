// components/PlainSheet.qml
import QtQuick
import QtQuick.Effects
import qs.config
import qs.services

// The plain look's panel: a rounded sheet with a hairline and a soft
// shadow, standing clear of the frame. The shadow reaches past it by
// LookSet's `skirt`, which is to be left free round it. A see-through sheet
// has none: it would show through and darken it, and Hyprland would blur
// what lies under the shadow too, in a halo round the sheet.
Item {
    RectangularShadow {
        visible: Colours.panelOpacity >= 1
        anchors.fill: parent
        radius: Look.sheetRadius
        blur: Tokens.s(24)
        offset: Qt.vector2d(0, Tokens.s(4))
        color: Colours.alpha(Colours.shadow, Colours.isLight ? 0.22 : 0.5)
    }
    Rectangle {
        objectName: "plainSheet"
        anchors.fill: parent
        radius: Look.sheetRadius
        color: Look.sheet
        border.width: 1
        border.color: Look.sheetEdge
    }
}
