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
//
// For a context menu (the file manager's, modules/files/FilesMenu.qml):
//   - rowHeight makes the rows finger-sized;
//   - an Action with a `keys` string shows that at the right instead of a
//     shortcut (a `shortcut` is live while the menu is: it would take Enter
//     from the row the keys are on), and one with a `glyph` gets its icon;
//   - a menu taller than the window scrolls;
//   - beside the arrows, j/k move, l opens a submenu and h leaves it, g/G go
//     to the ends, Enter takes the row, and a letter goes to the next row
//     that starts with it (and takes it when it is the only one); a held
//     key's repeats take no row;
//   - `armed: false` as it opens under a finger: the release that ends the
//     long press takes no row; the next press arms it.
T.Menu {
    id: root

    property real rowHeight: Tokens.t(25)
    property bool glyphs: false
    property bool armed: true
    // the menu this one is a submenu of
    property var upMenu: null
    // `scale` other than 1 (the editor's menus go with its zoom): the text
    // from outlines, which stay sharp (Zoom.framedLens)
    readonly property QtObject lens: QtObject {
        readonly property real power: root.scale
        readonly property bool on: power !== 1
    }
    // a row was taken (not one that only opens a submenu)
    signal taken
    // the most it may take of the window's height
    readonly property real room: (root.T.Overlay.overlay?.height ?? 0) > 0 ? (root.T.Overlay.overlay.height - 2 * margins) / scale : 100000

    implicitWidth: Tokens.t(250)
    implicitHeight: Math.min(room, contentItem.implicitHeight + topPadding + bottomPadding)
    padding: 1
    topPadding: Tokens.t(4)
    bottomPadding: Tokens.t(4)
    margins: Tokens.t(4)
    overlap: 1

    // ---- keys ---------------------------------------------------------------
    function rowOk(i: int): bool {
        const it = itemAt(i);
        return !!it && it.enabled && it.text !== undefined;
    }
    function step(by: int): void {
        let i = currentIndex;
        for (let n = 0; n < count; n++) {
            i = (i + by + count) % count;
            if (rowOk(i)) {
                currentIndex = i;
                return;
            }
        }
    }
    function take(i: int): void {
        const it = itemAt(i);
        if (!it || !it.enabled)
            return;
        if (it.subMenu) {
            currentIndex = i;
            it.subMenu.open();
            it.subMenu.step(1);
            return;
        }
        const a = it.action;
        Sounds.play("key-down", 0.7);
        // the whole chain of menus goes, then the action runs
        let top = root;
        while (top.upMenu)
            top = top.upMenu;
        top.dismiss();
        taken();
        if (a)
            a.trigger();
    }
    function typed(event: var): void {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return;
        const k = event.key;
        if (k === Qt.Key_J || k === Qt.Key_Down)
            step(1);
        else if (k === Qt.Key_K || k === Qt.Key_Up)
            step(-1);
        else if (k === Qt.Key_G) {
            currentIndex = (event.modifiers & Qt.ShiftModifier) ? count : -1;
            step((event.modifiers & Qt.ShiftModifier) ? -1 : 1);
        } else if (k === Qt.Key_Home || k === Qt.Key_End) {
            currentIndex = k === Qt.Key_End ? count : -1;
            step(k === Qt.Key_End ? -1 : 1);
        } else if (k === Qt.Key_L || k === Qt.Key_Right) {
            // (not taken otherwise: a menu bar moves to the next menu)
            if (!itemAt(currentIndex)?.subMenu)
                return;
            take(currentIndex);
        } else if (k === Qt.Key_H || k === Qt.Key_Left) {
            if (!upMenu)
                return;
            close();
        } else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
            // (a held key's repeats take nothing: the key that opened the
            // menu, held, must not run a row)
            if (currentIndex >= 0 && !event.isAutoRepeat)
                take(currentIndex);
        } else if (event.text.length === 1 && event.text > " ") {
            if (event.isAutoRepeat) {
                event.accepted = true;
                return;
            }
            const c = event.text.toLowerCase();
            const hits = [];
            for (let i = 0; i < count; i++)
                if (rowOk(i) && itemAt(i).text.toLowerCase().startsWith(c))
                    hits.push(i);
            if (hits.length === 1)
                take(hits[0]);
            else if (hits.length > 1)
                currentIndex = hits.find(i => i > currentIndex) ?? hits[0];
        } else
            return;
        event.accepted = true;
    }

    delegate: T.MenuItem {
        id: item

        implicitWidth: Tokens.t(250)
        implicitHeight: root.rowHeight
        leftPadding: Tokens.t(28)
        rightPadding: Tokens.t(10)
        hoverEnabled: true
        // (by the pointer; the keys go through take())
        onClicked: {
            Sounds.play("key-down", 0.7);
            if (!subMenu)
                root.taken();
        }
        opacity: enabled ? 1 : 0.4

        readonly property string glyphName: root.glyphs ? (item.action?.glyph ?? item.subMenu?.glyph ?? "") : ""
        readonly property color ink: item.highlighted ? Colours.crust : Colours.text

        indicator: Icon {
            x: Tokens.t(7)
            y: Math.round((item.height - height) / 2)
            visible: (item.checkable && item.checked) || item.glyphName !== ""
            text: item.checkable && item.checked ? "check" : item.glyphName
            size: Tokens.ti(14)
            color: item.highlighted ? Colours.crust : item.checkable && item.checked ? Colours.coolant : (item.action?.tone ?? Colours.label)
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
                color: item.ink
                font.pixelSize: Tokens.font.small
                elide: Text.ElideRight
            }
            Txt {
                id: keys

                anchors.right: parent.right
                anchors.rightMargin: item.subMenu ? Tokens.t(12) : 0
                anchors.verticalCenter: parent.verticalCenter
                text: item.action?.keys !== undefined ? item.action.keys : item.action?.shortcut ? String(item.action.shortcut) : ""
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
        id: rows

        readonly property QtObject framedLens: root.lens

        implicitHeight: contentHeight
        model: root.contentModel
        interactive: contentHeight > height + 1
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        currentIndex: root.currentIndex
        // the keys come here first (the menu's own handle only Escape after)
        focus: true
        keyNavigationEnabled: false
        Keys.onPressed: event => root.typed(event)

        Coast {
            target: rows
        }
        // Not armed: the finger that opened the menu may still be down. A
        // row takes only a press and its release, so that finger's release
        // can never take one; a new press arms the menu and goes on to the
        // row under it. (Nothing here waits on the opening finger itself:
        // its release goes to what it pressed.)
        MouseArea {
            parent: rows
            anchors.fill: parent
            z: 5
            enabled: !root.armed
            visible: enabled
            onPressed: mouse => {
                root.armed = true;
                mouse.accepted = false;
            }
        }
    }
    background: Rectangle {
        implicitWidth: Tokens.t(250)
        color: Colours.surfaceContainerHigh
        border.width: 1
        border.color: Colours.edgeStrong
    }
}
