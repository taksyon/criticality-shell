// services/EditorTrust.qml
pragma Singleton

import QtQuick
import Quickshell
import Criticality

// The trust gate for the editor's language servers and formatters: the
// folders the user held TRUST FOLDER on, kept in editortrust.json and handed
// to FolderTrust, where the language pool and the formatter ask before they
// start anything. A server or a formatter runs the folder's own code (a
// build script, a toolchain file, a plugin its settings name), so a tree
// unpacked from somewhere else and opened only to be read runs nothing
// until its folder is trusted. A folder covers what is under it, now and
// later; folders are kept by their real paths, inodes and birth times, and the catch-alls
// ("/", home, the folders home is in, one anyone may write to) never.
Singleton {
    id: root

    // the trusted folders, [{path (real), inode, born}]: a folder made
    // later in the place of one trusted is another folder and asks again
    // (the birth time tells it: a folder made again is often given the
    // same inode)
    property var folders: []
    // folders NOT NOW put away, until the editor is opened again
    property var dismissed: ({})

    // the user held TRUST FOLDER on it
    function trust(folder: string): bool {
        const real = FolderTrust.realPath(folder);
        const inode = FolderTrust.inodeOf(real);
        const born = FolderTrust.bornOf(real);
        if (inode === "" || born === "" || !FolderTrust.trustable(real) || !store.canChange())
            return false;
        if (!folders.some(f => f.path === real && f.inode === inode && f.born === born)) {
            // (one of that name trusted before is another folder now)
            folders = folders.filter(f => f.path !== real).concat([
                {
                    path: real,
                    inode: inode,
                    born: born
                }
            ]);
            store.save({
                folders: folders
            });
        }
        return true;
    }
    function notNow(folder: string): void {
        const d = Object.assign({}, dismissed);
        d[folder] = true;
        dismissed = d;
    }
    function opened(): void {
        dismissed = ({});
    }

    Binding {
        target: FolderTrust
        property: "folders"
        value: root.folders
    }

    StateFile {
        id: store

        name: "editortrust.json"
        tag: "editortrust"
        onTaken: value => {
            const out = [];
            // (a bare path or one with no inode or birth time is dropped;
            // one whose folder is gone is kept, and covers nothing until it
            // is back)
            if (value && Array.isArray(value.folders))
                for (const f of value.folders)
                    if (f && typeof f.path === "string" && typeof f.inode === "string" && /^[1-9][0-9]*$/.test(f.inode) && typeof f.born === "string" && /^[0-9]+$/.test(f.born) && FolderTrust.trustable(f.path) && !out.some(o => o.path === f.path && o.inode === f.inode && o.born === f.born))
                        out.push({
                            path: f.path,
                            inode: f.inode,
                            born: f.born
                        });
            root.folders = out;
        }
    }
}
