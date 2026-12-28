// modules/editor/TreeMenu.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.modules.settings

// The file tree's menu (FileTree.qml): a right click on a row, or on the
// empty part under them, or the Menu key. It is for what was picked in the
// tree as it opened (`paths`), or for the project folder where nothing is
// (`row` null). Each row is written with the key that does the same in the
// tree; one that can't act on what is picked is dimmed.
SetMenu {
    id: menu

    // the tree, and the editor it is in (EditorPane)
    required property Item tree
    required property Item pane
    // the tree's row it was opened on, as it was then, and all that is picked
    property var row: null
    property var paths: []
    readonly property bool one: row !== null && paths.length === 1
    readonly property bool some: paths.length > 0
    // a folder of the workspace: taken out of it, not renamed or deleted
    readonly property bool top: one && tree.isRoot(row.path)
    readonly property bool fixed: paths.some(p => tree.isRoot(p))
    // where a new file goes, and what is pasted: the folder, or the file's
    readonly property string folder: !row ? tree.root : row.dir ? row.path : Files.dirOf(row.path)

    // What a row does, kept until the menu has gone, which moves the keys:
    // done as the row is taken, a name's field would lose them again.
    property var then: null

    // (at a place in the tree: a row's own item can go while it is up)
    function show(r: var, list: var, x: real, y: real): void {
        row = r ? {
            path: r.path,
            dir: r.dir,
            open: r.open
        } : null;
        paths = list;
        then = null;
        popup(tree, x, y);
    }
    // done, and the keys back in the tree
    function act(what: var): void {
        then = () => {
            what();
            tree.focusView();
        };
    }
    function openAll(): void {
        if (one && row.dir)
            tree.toggleDir(row.path);
        else
            for (const p of paths)
                if (!tree.isDir(p))
                    tree.openFile(p);
    }
    function copyPaths(relative: bool): void {
        const list = some ? paths : [tree.root];
        tree.copyPaths(list, relative);
    }

    objectName: "editorTreeMenu"
    glyphs: true
    // (outside the editor's zoom, as its other menus: EditorPane's Menu)
    scale: Zoom.factor("editor")
    transformOrigin: T.Popup.TopLeft
    implicitWidth: Tokens.t(290)
    onClosed: Qt.callLater(() => {
        const what = menu.then;
        menu.then = null;
        if (what)
            what();
        else if (!menu.visible)
            menu.tree.focusView();
    })

    Act {
        text: menu.one && menu.row.dir ? (menu.row.open ? "Shut the folder" : "Open the folder") : menu.paths.length > 1 ? "Open the files" : "Open"
        keys: "Enter"
        glyph: menu.one && menu.row.dir ? "folder_open" : "file_open"
        enabled: menu.one || menu.paths.some(p => !menu.tree.isDir(p))
        // (a file opened has the keys in its text)
        onTriggered: {
            if (menu.one && menu.row.dir)
                menu.act(() => menu.openAll());
            else
                menu.then = () => menu.openAll();
        }
    }
    Act {
        text: "Open to the side"
        glyph: "vertical_split"
        enabled: menu.one && !menu.row.dir && !menu.pane.term
        onTriggered: menu.then = () => menu.pane.openBeside(menu.row.path)
    }
    Act {
        text: menu.top ? "Work in it: search, git, the vty" : "Make it the project folder"
        glyph: "drive_folder_upload"
        enabled: menu.one && menu.row.dir
        onTriggered: menu.act(() => Procedures.open(menu.row.path, -1, 0))
    }
    SetMenuSeparator {}
    Act {
        text: "New file"
        keys: "Ctrl+N"
        glyph: "note_add"
        onTriggered: menu.then = () => menu.tree.ask("newfile", [menu.folder])
    }
    Act {
        text: "New folder"
        keys: "Ctrl+Shift+N"
        glyph: "create_new_folder"
        onTriggered: menu.then = () => menu.tree.ask("mkdir", [menu.folder])
    }
    SetMenuSeparator {}
    Act {
        text: "Cut"
        keys: "Ctrl+X"
        glyph: "content_cut"
        enabled: menu.some && !menu.fixed
        onTriggered: menu.act(() => Files.copy(menu.paths, true))
    }
    Act {
        text: "Copy"
        keys: "Ctrl+C"
        glyph: "content_copy"
        enabled: menu.some
        onTriggered: menu.act(() => Files.copy(menu.paths, false))
    }
    Act {
        text: "Paste"
        keys: "Ctrl+V"
        glyph: "content_paste"
        enabled: Files.clip.paths.length > 0
        onTriggered: menu.act(() => Files.paste(menu.folder))
    }
    Act {
        text: menu.paths.length > 1 ? "Copy the paths" : "Copy the path"
        keys: "Ctrl+Shift+C"
        glyph: "link"
        onTriggered: menu.act(() => menu.copyPaths(false))
    }
    Act {
        text: menu.paths.length > 1 ? "Copy the relative paths" : "Copy the relative path"
        glyph: "add_link"
        enabled: menu.some
        onTriggered: menu.act(() => menu.copyPaths(true))
    }
    SetMenuSeparator {}
    Act {
        text: "Rename"
        keys: "F2"
        glyph: "edit"
        enabled: menu.one && !menu.top
        onTriggered: menu.then = () => menu.tree.ask("rename", menu.paths)
    }
    // (for a workspace's folder: out of the workspace, and no more)
    Act {
        text: menu.top ? "Take it out of the workspace" : "Move to the trash"
        keys: menu.top ? "" : "Delete"
        glyph: menu.top ? "folder_off" : "delete"
        enabled: menu.some && (menu.top || !menu.fixed)
        onTriggered: menu.act(menu.top ? () => Procedures.removeFolder(menu.row.path) : () => Files.trash(menu.paths))
    }
    Act {
        text: "Delete for good…"
        keys: "Shift+Delete"
        glyph: "delete_forever"
        tone: Colours.accent
        enabled: menu.some && !menu.fixed
        onTriggered: menu.then = () => menu.tree.ask("delete", menu.paths)
    }
    SetMenuSeparator {}
    Act {
        text: "Show in the file manager"
        glyph: "folder_managed"
        enabled: menu.paths.length < 2
        onTriggered: menu.act(() => menu.pane.showOutside(menu.one ? menu.row.path : menu.tree.root, !menu.one || menu.row.dir))
    }
    Act {
        text: "Open a terminal here"
        glyph: "terminal"
        enabled: menu.paths.length < 2
        onTriggered: menu.act(() => Files.terminal(menu.folder))
    }

    component Act: T.Action {
        property string keys: ""
        property string glyph: ""
        property var tone: undefined
    }
}
