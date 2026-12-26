// components/AppFonts.qml
import QtQuick
import Quickshell

// The fonts an app process loads (shell.qml loads the core's): the symbols
// Hack has no glyph for, the mathematics and the icons, from where the
// package points. With none said, fontconfig finds them. `maths: false`
// for an app that sets none.
Scope {
    id: root

    property bool maths: true

    component Face: FontLoader {
        required property string at
        readonly property string path: Quickshell.env(at) ?? ""

        source: path ? "file://" + path : ""
        onStatusChanged: if (status === FontLoader.Error)
            console.warn("Couldn't load the font of", at + ":", path)
    }

    Face {
        at: "CRITICALITY_SYMBOL_FONT"
    }
    Face {
        at: root.maths ? "CRITICALITY_MATH_FONT" : ""
    }
    Face {
        at: "CRITICALITY_ICON_FONT"
    }
}
