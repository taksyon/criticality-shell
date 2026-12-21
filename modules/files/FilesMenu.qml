// modules/files/FilesMenu.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.modules.settings

// The file manager's menu: on a right click, a long press, the Menu key or
// Shift+F10 (m with vim keys), on a file, a folder, several picked, the
// folder's own background, something in the trash or a place. Its rows are
// FileActions' for that context, each with the key that does the same.
//
// It is a SetMenu (the settings window's), with rows tall enough for a
// finger. It keeps inside the window, goes on Escape, a press elsewhere or
// a row taken, and hands the keys back to the pane it was opened from.
SetMenu {
    id: menu

    required property var actions
    // the context it was last opened for
    property var ctx: null
    property var made: []

    rowHeight: Tokens.t(32)
    glyphs: true
    implicitWidth: Tokens.t(330)
    modal: false
    focus: true
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside

    component Sub: SetMenu {
        property string glyph: ""

        rowHeight: Tokens.t(32)
        glyphs: true
        implicitWidth: Tokens.t(260)
    }
    Component {
        id: actComp

        MenuAct {}
    }
    Component {
        id: sepComp

        SetMenuSeparator {}
    }
    Component {
        id: subComp

        Sub {}
    }

    function fill(m: var, list: var, c: var): void {
        for (const e of list) {
            if (e === "-") {
                const s = sepComp.createObject(m.contentItem);
                made.push(s);
                m.addItem(s);
            } else if (e.items) {
                const sub = subComp.createObject(m, {
                    title: e.title,
                    upMenu: m,
                    glyph: e.glyph ?? ""
                });
                made.push(sub);
                fill(sub, e.items, c);
                m.addMenu(sub);
            } else {
                const on = e.checked ? !!e.checked(c) : false;
                const a = actComp.createObject(m, {
                    text: actions.label(e, c),
                    keys: actions.keysOf(e),
                    glyph: e.glyph ?? "",
                    tone: e.tone === "hazard" ? Colours.hazard : e.tone === "accent" ? Colours.accent : undefined,
                    enabled: actions.usable(e, c),
                    checkable: !!e.checked,
                    checked: on,
                    act: e,
                    ctx: c
                });
                made.push(a);
                m.addAction(a);
            }
        }
    }
    // opened at (x, y) of `item`. `touch`: under a finger still down, so
    // set a little off it and deaf to that finger's release; `keyboard`: the
    // first row lit, ready for Enter.
    function openFor(c: var, item: Item, x: real, y: real, touch: bool, keyboard: bool): void {
        openList(actions.menuFor(c), c, item, x, y, touch, keyboard);
    }
    // rows of its own ({ text, glyph, run(c) }), for the pane's history
    function openItems(list: var, pane: var, item: Item, x: real, y: real): void {
        openList(list, {
            pane: pane,
            kind: "list"
        }, item, x, y, false, false);
    }
    function openList(list: var, c: var, item: Item, x: real, y: real, touch: bool, keyboard: bool): void {
        if (visible)
            dismiss();
        while (count > 0)
            removeItem(itemAt(0));
        for (const o of made)
            o.destroy();
        made = [];
        ctx = c;
        fill(menu, list, c);
        if (count === 0)
            return;
        armed = !touch;
        currentIndex = -1;
        popup(item, x + (touch ? Tokens.t(14) : 0), y + (touch ? Tokens.t(14) : 0));
        if (keyboard)
            step(1);
        Sounds.play("tick");
    }
    onClosed: ctx?.pane?.focusView()
}
