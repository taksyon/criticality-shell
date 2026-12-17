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

    implicitWidth: Tokens.s(250)
    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
    padding: 1
    topPadding: Tokens.s(4)
    bottomPadding: Tokens.s(4)
    margins: Tokens.s(4)
    overlap: 1

    delegate: T.MenuItem {
        id: item

        implicitWidth: Tokens.s(250)
        implicitHeight: Tokens.s(25)
        leftPadding: Tokens.s(28)
        rightPadding: Tokens.s(10)
        hoverEnabled: true
        opacity: enabled ? 1 : 0.4

        indicator: Icon {
            x: Tokens.s(7)
            y: Math.round((item.height - height) / 2)
            visible: item.checkable && item.checked
            text: "check"
            size: 14
            color: item.highlighted ? Colours.crust : Colours.coolant
        }
        arrow: Icon {
            x: item.width - width - Tokens.s(6)
            y: Math.round((item.height - height) / 2)
            visible: !!item.subMenu
            text: "chevron_right"
            size: 15
            color: item.highlighted ? Colours.crust : Colours.label
        }
        contentItem: Item {
            Txt {
                anchors.left: parent.left
                anchors.right: keys.left
                anchors.rightMargin: Tokens.s(8)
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
        implicitWidth: Tokens.s(250)
        color: Colours.surfaceContainerHigh
        border.width: 1
        border.color: Colours.edgeStrong
    }
}
