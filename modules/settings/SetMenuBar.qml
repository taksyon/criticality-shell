// modules/settings/SetMenuBar.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// The menu bar: a row of SetMenus, opened by a click (or Alt and the
// arrows once one is open).
T.MenuBar {
    id: root

    implicitWidth: contentItem.implicitWidth
    implicitHeight: Tokens.t(26)

    // the menus that are open go
    function dismissAll(): void {
        for (let i = 0; i < count; i++)
            menuAt(i)?.dismiss();
    }

    delegate: T.MenuBarItem {
        id: item

        implicitWidth: name.implicitWidth + Tokens.t(12) * 2
        implicitHeight: Tokens.t(26)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        // (the template leaves the last one highlighted after Escape)
        readonly property bool lit: highlighted && (menu?.visible ?? false)
        onLitChanged: if (lit)
            Sounds.play("tick")

        contentItem: Txt {
            id: name

            text: item.text
            label: true
            color: item.lit ? Colours.crust : item.hovered ? Colours.bright : Colours.text
            font.pixelSize: Tokens.font.tiny
            font.letterSpacing: 1.4
            horizontalAlignment: Text.AlignHCenter
        }
        background: Rectangle {
            color: item.lit ? Colours.coolant : item.hovered ? Colours.surface0 : "transparent"

            FocusRing {
                on: item.visualFocus
                anchors.margins: 1
            }
        }
    }

    contentItem: Row {
        spacing: 0

        Repeater {
            model: root.contentModel
        }
    }
    background: Rectangle {
        color: Colours.crust

        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Colours.edge
        }
    }
}
