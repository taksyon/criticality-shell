// modules/files/MenuAct.qml
import QtQuick
import QtQuick.Templates as T

// One row of the file manager's menu (FilesMenu.qml): an Action that
// carries the key it is written with, its icon and what it does. It never
// has a `shortcut`: one would be live for as long as the menu is.
T.Action {
    // the key shown at the right ("" for none)
    property string keys: ""
    property string glyph: ""
    // undefined for the usual ink
    property var tone: undefined
    // the row of FileActions' table, and the context it runs on
    property var act: null
    property var ctx: null

    // after the menu has gone and the pane has its keys back
    onTriggered: Qt.callLater(() => {
        if (act && ctx)
            act.run(ctx);
    })
}
