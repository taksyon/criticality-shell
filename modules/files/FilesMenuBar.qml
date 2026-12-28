// modules/files/FilesMenuBar.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.modules.settings

// The file manager's menu bar, as the editor's: it slides out to the right
// of the header's menu key (FilesPane.qml). Its menus are rows of
// FileActions' table, made afresh as each one opens, for what the keys act
// on in the pane they go to (or that pane's folder): a row that does nothing
// there is greyed out rather than left out, so each menu keeps its shape.
SetMenuBar {
    id: bar

    required property var actions
    // the pane the menus act on
    required property var pane
    // a row was taken, or the menus were let go
    signal taken

    background: null

    // one of its menus is down
    readonly property bool open: Array.from({
        length: count
    }, (x, i) => menuAt(i)).some(m => m?.visible ?? false)

    // the rows of `m` afresh, for what is picked now
    function fill(m: var): void {
        while (m.count > 0)
            m.removeItem(m.itemAt(0));
        for (const o of m.made)
            o.destroy();
        m.made = [];
        const p = bar.pane;
        if (!p)
            return;
        // what the keys act on (what is picked, or the row under the
        // cursor), as the header's keys and the shortcuts each row shows;
        // and the folder itself, for a row only for it (View, Go, New...)
        const picked = bar.actions.context(p, false);
        const folder = bar.actions.context(p, true);
        let line = false;
        let rowsIn = 0;
        for (const id of m.ids) {
            if (id === "-") {
                line = rowsIn > 0;
                continue;
            }
            const e = bar.actions.byId(id);
            if (!e)
                continue;
            const fits = c => e.where.length === 0 || e.where.includes(c.kind);
            const c = fits(picked) || !fits(folder) ? picked : folder;
            // (one the table hides here, the bookmark key for a
            // folder already marked, say, stays out)
            if (e.shown && !e.shown(c))
                continue;
            if (line) {
                const s = sepComp.createObject(m.contentItem);
                m.made.push(s);
                m.addItem(s);
                line = false;
            }
            // (a row of the context menu's New or Sort by submenu
            // says so here, where there is no submenu to say it)
            const label = bar.actions.label(e, c);
            const a = actComp.createObject(m, {
                text: e.sub === "New" || (e.sub === "Sort by" && id !== "sortReversed") ? e.sub + " " + label.toLowerCase() : label,
                keys: bar.actions.keysOf(e),
                glyph: e.glyph ?? "",
                tone: e.tone === "hazard" ? Colours.hazard : e.tone === "accent" ? Colours.accent : undefined,
                enabled: fits(c) && bar.actions.usable(e, c),
                checkable: !!e.checked,
                checked: e.checked ? !!e.checked(c) : false,
                act: e,
                ctx: c
            });
            a.triggered.connect(bar.taken);
            m.made.push(a);
            m.addAction(a);
            rowsIn++;
        }
    }
    // one menu has gone: the keys go back to the pane, at once, as the
    // right-click menu's do (a row's action runs later, MenuAct.qml, so a
    // field it focuses keeps the keys; and a menu the bar goes on to
    // takes them back as it opens)
    function closed(): void {
        for (let i = 0; i < count; i++)
            if (menuAt(i)?.visible)
                return;
        pane?.focusView();
    }

    Component {
        id: actComp

        MenuAct {}
    }
    Component {
        id: sepComp

        SetMenuSeparator {}
    }

    SetMenu {
        // action ids, with "-" for a line between groups
        property var ids: ["newFile", "newFolder", "-", "open", "openWith", "edit", "terminal", "-", "rename", "compress", "extract", "extractOver", "-", "restore", "trash", "delete", "emptyTrash", "-", "mark", "props", "-", "close"]
        property var made: []

        title: "File"
        glyphs: true
        implicitWidth: Tokens.t(300)
        onAboutToShow: bar.fill(this)
        onClosed: bar.closed()
    }
    SetMenu {
        // action ids, with "-" for a line between groups
        property var ids: ["undo", "-", "cut", "copy", "paste", "copyPath", "-", "copyOver", "moveOver", "-", "selectAll", "invert", "-", "places", "settings"]
        property var made: []

        title: "Edit"
        glyphs: true
        implicitWidth: Tokens.t(300)
        onAboutToShow: bar.fill(this)
        onClosed: bar.closed()
    }
    SetMenu {
        // action ids, with "-" for a line between groups
        property var ids: ["grid", "hidden", "foldersFirst", "-", "sortName", "sortSize", "sortTime", "sortType", "sortReversed", "-", "dock", "refresh"]
        property var made: []

        title: "View"
        glyphs: true
        implicitWidth: Tokens.t(300)
        onAboutToShow: bar.fill(this)
        onClosed: bar.closed()
    }
    SetMenu {
        // action ids, with "-" for a line between groups
        property var ids: ["back", "forward", "parent", "-", "path", "otherSide", "otherPane", "-", "find", "findNext", "findPrev", "findTree", "findInside"]
        property var made: []

        title: "Go"
        glyphs: true
        implicitWidth: Tokens.t(300)
        onAboutToShow: bar.fill(this)
        onClosed: bar.closed()
    }
    SetMenu {
        // action ids, with "-" for a line between groups
        property var ids: ["legend"]
        property var made: []

        title: "Help"
        glyphs: true
        implicitWidth: Tokens.t(300)
        onAboutToShow: bar.fill(this)
        onClosed: bar.closed()
    }
}
