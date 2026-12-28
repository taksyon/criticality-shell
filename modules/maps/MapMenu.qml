// modules/maps/MapMenu.qml
import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.modules.settings

// The map's menu, for the place under the right click (`place`: x its
// longitude, y its latitude).
SetMenu {
    id: menu

    required property var pane
    property point place: Qt.point(0, 0)

    component Act: T.Action {
        property string glyph: ""
        property string keys: ""
    }

    rowHeight: Tokens.t(28)
    glyphs: true
    implicitWidth: Tokens.t(250)
    focus: true
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside
    onClosed: pane.takeKeys()

    Act {
        text: "Mark here"
        glyph: "add_location"
        onTriggered: Maps.setMark(menu.place.y, menu.place.x, "")
    }
    Act {
        text: "Save this place"
        glyph: "bookmark_add"
        onTriggered: menu.pane.save(menu.place.y, menu.place.x, "")
    }
    Act {
        text: "Copy the coordinates"
        glyph: "content_copy"
        onTriggered: Maps.copy(menu.place.y, menu.place.x)
    }
    Act {
        text: "Open in the browser"
        glyph: "open_in_new"
        onTriggered: Maps.browse(menu.place.y, menu.place.x, menu.pane.map.zoom)
    }
    SetMenuSeparator {}
    Act {
        text: "Take the mark off"
        glyph: "location_off"
        keys: "Esc"
        enabled: Maps.mark !== null
        onTriggered: Maps.mark = null
    }
}
