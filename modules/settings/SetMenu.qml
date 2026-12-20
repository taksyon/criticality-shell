// modules/settings/SetMenu.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A menu: for the menu bar, and for a context menu (popup()). Its entries
// are Actions, SetMenu submenus and SetMenuSeparators; a checkable Action
// shows a tick, and an Action's shortcut is written at the right.
T.Menu {
    id: root

    implicitWidth: Tokens.t(250)
    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
    padding: 1
    topPadding: Tokens.t(4)
    bottomPadding: Tokens.t(4)
    margins: Tokens.t(4)
    overlap: 1

    delegate: T.MenuItem {
        id: item

        implicitWidth: Tokens.t(250)
        implicitHeight: Tokens.t(25)
        leftPadding: Tokens.t(28)
        rightPadding: Tokens.t(10)
        hoverEnabled: true
        opacity: enabled ? 1 : 0.4

        indicator: Icon {
            x: Tokens.t(7)
            y: Math.round((item.height - height) / 2)
            visible: item.checkable && item.checked
            text: "check"
            size: Tokens.ti(14)
            color: item.highlighted ? Colours.crust : Colours.coolant
        }
        arrow: Icon {
            x: item.width - width - Tokens.t(6)
            y: Math.round((item.height - height) / 2)
            visible: !!item.subMenu
            text: "chevron_right"
            size: Tokens.ti(15)
            color: item.highlighted ? Colours.crust : Colours.label
        }
        contentItem: Item {
            Txt {
                anchors.left: parent.left
                anchors.right: keys.left
                anchors.rightMargin: Tokens.t(8)
                anchors.verticalCenter: parent.verticalCenter
                text: item.text
                color: item.highlighted ? Colours.crust : Colours.text
                font.pixelSize: Tokens.font.small
                elide: Text.ElideRight
            }
            Txt {
                id: keys

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: item.action?.shortcut ? String(item.action.shortcut) : ""
                color: item.highlighted ? Colours.crust : Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
        }
        background: Rectangle {
            x: 1
            width: item.width - 2
            color: item.highlighted ? Colours.coolant : "transparent"
        }
    }

    contentItem: ListView {
        implicitHeight: contentHeight
        model: root.contentModel
        interactive: false
        clip: true
        currentIndex: root.currentIndex
    }
    background: Rectangle {
        implicitWidth: Tokens.t(250)
        color: Colours.surfaceContainerHigh
        border.width: 1
        border.color: Colours.edgeStrong
    }
}
