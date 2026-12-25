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
// until its folder is trusted. A folder covers what is under it; folders
// are kept by their real paths, and "/" and the home folder are never kept.
Singleton {
    id: root

    // real paths of the trusted folders
    property var folders: []
    // folders NOT NOW put away, until the editor is opened again
    property var dismissed: ({})

    // the user held TRUST FOLDER on it
    function trust(folder: string): bool {
        const real = FolderTrust.realPath(folder);
        if (!FolderTrust.trustable(real) || !store.canChange())
            return false;
        if (!folders.includes(real)) {
            folders = folders.concat([real]);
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
            if (value && Array.isArray(value.folders))
                for (const f of value.folders)
                    if (typeof f === "string" && FolderTrust.trustable(f) && !out.includes(f))
                        out.push(f);
            root.folders = out;
        }
    }
}
