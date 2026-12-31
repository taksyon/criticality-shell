// components/Glyph.qml
import QtQuick
import qs.services

// A file's or a folder's icon, as the file manager's rows have it (modules/
// files/FilePane.qml) and the small picker's (DirPick.qml): the kind of file
// by its suffix (Files.glyph), a folder filled and in the hazard colour, with
// a link's mark over its corner and a broken link's own.
Item {
    id: gl

    required property bool isDir
    required property string suffix
    required property bool isLink
    required property bool isBroken
    required property bool isSpecial
    property real px: 16

    width: icon.width
    height: icon.height

    Icon {
        id: icon

        size: gl.px
        fill: gl.isDir ? 1 : 0
        text: gl.isBroken ? "link_off" : gl.isSpecial ? "settings_input_component" : Files.glyph(gl.suffix, gl.isDir, false)
        color: gl.isBroken ? Colours.accent : gl.isDir ? Colours.hazard : Colours.displayLabel
    }
    Icon {
        visible: gl.isLink && !gl.isBroken
        x: parent.width - width * 0.55
        y: parent.height - height * 0.6
        size: Math.round(gl.px * 0.6)
        text: "link"
        color: Colours.coolant
    }
}
