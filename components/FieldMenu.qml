// components/FieldMenu.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import qs.config
import qs.services

// The menu on a text field, for a right click in it (or the menu key, or
// Shift+F10): cut, copy, paste, select all. Every field with a VimField has
// one, which that brings along; a field without (a password's) has one of
// its own put inside it, with `Keys.forwardTo: [thatId]`. A right click in
// the box round a field reaches it through TextReach.
//
// The field keeps the keyboard while the menu is up: a menu that took it
// (SetMenu) would let go of the selection it is there to copy, and end a
// renaming that is over once its field is left. So the field's keys come
// through here first (keyed): the arrows and Enter work the menu, Escape
// puts it away, and any other key does too and is typed as ever.
MouseArea {
    id: root

    objectName: "fieldMenu"

    property Item field: parent
    // the field's window's px (Tokens.s or Tokens.t)
    property var px: n => Tokens.s(n)
    // how the field pastes, where that is more than words put in (the
    // assistant's box takes pictures and files)
    property var paster: () => field.paste()
    readonly property bool up: popup.active && (popup.item?.visible ?? false)
    // what TextReach finds a field's menu by
    readonly property FieldMenu fieldMenu: root

    // The menu is coming up. A plate that goes away once the pointer has
    // left it stays for this: the menu can lie past its edge.
    signal opening
    // a row was taken, and what it does is done
    signal acted

    readonly property bool hides: (field.echoMode ?? TextInput.Normal) !== TextInput.Normal
    readonly property bool chosen: field.selectionStart !== field.selectionEnd
    readonly property var rows: [
        {
            text: "Cut",
            glyph: "content_cut",
            keys: "Ctrl+X",
            can: chosen && !hides && !field.readOnly,
            run: () => field.cut()
        },
        {
            text: "Copy",
            glyph: "content_copy",
            keys: "Ctrl+C",
            can: chosen && !hides,
            run: () => field.copy()
        },
        {
            text: "Paste",
            glyph: "content_paste",
            keys: "Ctrl+V",
            can: !field.readOnly,
            run: () => paster()
        },
        {
            text: "Select all",
            glyph: "select_all",
            keys: "Ctrl+A",
            can: field.length > 0,
            run: () => field.selectAll()
        }
    ]
    // the row the pointer or the arrows are on
    property int current: -1

    // Up at x, y of the field. The cursor goes there, but for a click on
    // what is selected, which is what the menu is wanted for.
    function open(x: real, y: real): void {
        const p = field.positionAt(Math.max(0, Math.min(field.width, x)), Math.max(0, Math.min(field.height - 1, y)));
        field.forceActiveFocus(Qt.MouseFocusReason);
        if (!chosen || p < field.selectionStart || p > field.selectionEnd) {
            field.deselect();
            field.cursorPosition = p;
        }
        show(x, y);
    }
    function show(x: real, y: real): void {
        if (!field.enabled)
            return;
        current = -1;
        opening();
        popup.active = true;
        const at = field.mapToItem(null, x, y);
        popup.item.at = Qt.point(at.x, at.y);
        popup.item.open();
        Sounds.play("tick");
    }
    function close(): void {
        popup.item?.close();
    }
    function step(by: int): void {
        let i = current < 0 && by < 0 ? 0 : current;
        for (let n = 0; n < rows.length; n++) {
            i = (i + by + rows.length) % rows.length;
            if (rows[i].can) {
                current = i;
                return;
            }
        }
    }
    function take(i: int): void {
        const row = rows[i];
        if (!row?.can)
            return;
        close();
        Sounds.play("key-down", 0.7);
        row.run();
        acted();
    }
    // a key of the field's, before the field has it; true when it was for
    // the menu
    function keyed(event: var): bool {
        const k = event.key;
        if (!up) {
            if (k !== Qt.Key_Menu && !(k === Qt.Key_F10 && event.modifiers === Qt.ShiftModifier))
                return false;
            const r = field.cursorRectangle;
            show(r.x, r.y + r.height);
            step(1);
            return true;
        }
        if (k === Qt.Key_Escape || k === Qt.Key_Menu)
            close();
        else if (k === Qt.Key_Down)
            step(1);
        else if (k === Qt.Key_Up)
            step(-1);
        else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            // (a held key's repeats take nothing)
            if (!event.isAutoRepeat)
                current >= 0 ? take(current) : close();
        } else {
            // (a modifier or a function key does nothing in a field)
            if (![Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta].includes(k) && !(k >= Qt.Key_F1 && k <= Qt.Key_F35))
                close();
            return false;
        }
        return true;
    }

    // (the field itself, or its VimField, which fills it)
    anchors.fill: parent
    acceptedButtons: Qt.RightButton
    enabled: field.enabled
    // (a MouseArea always sets a cursor: the text's, not an arrow)
    cursorShape: enabled ? Qt.IBeamCursor : undefined
    onClicked: mouse => open(mouse.x, mouse.y)
    Keys.onPressed: event => event.accepted = root.keyed(event)

    // the field is left, or out of sight: so is its menu
    Connections {
        target: root.field

        function onFocusChanged(): void {
            if (!root.field.focus)
                root.close();
        }
        function onVisibleChanged(): void {
            if (!root.field.visible)
                root.close();
        }
    }

    Loader {
        id: popup

        active: false
        sourceComponent: T.Popup {
            id: menu

            property point at
            readonly property real edge: root.px(4)
            // The frame's window takes the pointer only over what it names
            // (ContentWindow's mask): it is told where the menu is.
            readonly property var host: root.QsWindow.window
            readonly property rect box: visible ? Qt.rect(x, y, width, height) : Qt.rect(0, 0, 0, 0)

            objectName: "fieldMenuPlate"
            parent: root.T.Overlay.overlay
            // (up from the pointer, or to its left, where there is no room)
            x: Math.round(Math.max(edge, at.x + width + edge > (parent?.width ?? 0) ? at.x - width : at.x))
            y: Math.round(Math.max(edge, at.y + height + edge > (parent?.height ?? 0) ? at.y - height : at.y))
            focus: false
            modal: false
            closePolicy: T.Popup.CloseOnPressOutside
            padding: 1
            topPadding: root.px(4)
            bottomPadding: root.px(4)
            implicitWidth: root.px(210)
            implicitHeight: list.implicitHeight + topPadding + bottomPadding

            onBoxChanged: if (host?.menuBox !== undefined)
                host.menuBox = box
            Component.onDestruction: if (visible && host?.menuBox !== undefined)
                host.menuBox = Qt.rect(0, 0, 0, 0)

            background: Rectangle {
                color: Colours.surfaceContainerHigh
                border.width: 1
                border.color: Colours.edgeStrong
            }
            contentItem: Column {
                id: list

                Repeater {
                    model: root.rows.length

                    Rectangle {
                        id: row

                        required property int index
                        readonly property var its: root.rows[index]
                        readonly property bool lit: root.current === index && its.can

                        objectName: "fieldMenuRow"
                        width: list.width
                        height: root.px(28)
                        color: lit ? Colours.coolant : "transparent"

                        Icon {
                            x: root.px(8)
                            anchors.verticalCenter: parent.verticalCenter
                            opacity: row.its.can ? 1 : 0.4
                            text: row.its.glyph
                            size: Math.round(root.px(15))
                            color: row.lit ? Colours.crust : Colours.label
                        }
                        Txt {
                            x: root.px(30)
                            anchors.verticalCenter: parent.verticalCenter
                            opacity: row.its.can ? 1 : 0.4
                            text: row.its.text
                            color: row.lit ? Colours.crust : Colours.text
                            font.pixelSize: Tokens.font.small
                        }
                        Txt {
                            anchors.right: parent.right
                            anchors.rightMargin: root.px(10)
                            anchors.verticalCenter: parent.verticalCenter
                            opacity: row.its.can ? 1 : 0.4
                            text: row.its.keys
                            color: row.lit ? Colours.crust : Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onEntered: root.current = row.index
                            onExited: if (root.current === row.index)
                                root.current = -1
                            onClicked: root.take(row.index)
                        }
                    }
                }
            }
        }
    }
}
