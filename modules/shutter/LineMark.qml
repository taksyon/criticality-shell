// modules/shutter/LineMark.qml
import QtQuick
import qs.config
import qs.services

// The sign on the darkroom's dashed and dotted line keys: a level line in
// three long dashes, or in small dots.
Item {
    id: root

    property color color: Colours.text
    property bool dotted: false

    readonly property int pieces: dotted ? 5 : 3
    readonly property int thick: Math.max(2, Tokens.s(2))
    // a dot is as long as the line is thick; the dashes take most of the
    // line, so as not to look like dots themselves
    readonly property int piece: dotted ? thick : Math.round(width * 0.27)

    // (for the rig, to find: two keys share the group)
    objectName: dotted ? "dottedMark" : "dashedMark"
    width: Tokens.s(22)
    height: thick

    Repeater {
        model: root.pieces

        Rectangle {
            required property int index

            x: Math.round(index * (root.width - root.piece) / (root.pieces - 1))
            width: root.piece
            height: root.thick
            // (two pixels rounded off are only two dim ones)
            radius: root.dotted && height > 2 ? height / 2 : 0
            color: root.color
        }
    }
}
