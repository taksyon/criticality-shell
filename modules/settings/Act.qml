// modules/settings/Act.qml
import QtQuick.Templates as T

// A row of a SetMenu: what it does, the key that does the same (shown,
// never live: the window's own keys have them), and its icon. One that
// shows a state (the editor's tree out, format on save) is checkable, its
// tick bound to that state again after a click, as an Action flips its own.
T.Action {
    property string keys: ""
    property string glyph: ""
    // undefined for the usual ink
    property var tone: undefined
}
