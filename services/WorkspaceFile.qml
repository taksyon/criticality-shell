// services/WorkspaceFile.qml
import QtQuick
import Quickshell
import Quickshell.Io
import Criticality

// The editor's workspace files, NAME.procedure (services/Procedures): a
// small JSON object whose `folders` are the folders the workspace shows,
//
//     { "folders": ["reactor", "/srv/turbine", "~/notes"] }
//
// one inside the file's own folder written from there, so the two can be
// moved together. What is in it is data only: paths to list, never
// anything to run and no trust in any of them. Whatever else is in the
// file is kept as it is when the folders change.
Scope {
    id: root

    readonly property string ending: ".procedure"
    // more than anyone has: a file that lists thousands is not one to open
    readonly property int most: 64

    function names(path: string): bool {
        return path.endsWith(ending) && !path.endsWith("/" + ending);
    }
    // an entry as a whole path, ~, . and .. gone through; "" for none
    function place(entry: var, dir: string): string {
        if (typeof entry !== "string" || entry.trim() === "" || /[\x00-\x1f]/.test(entry))
            return "";
        const p = entry === "~" || entry.startsWith("~/") ? Quickshell.env("HOME") + entry.slice(1) : entry.startsWith("/") ? entry : dir + "/" + entry;
        const out = [];
        for (const part of p.split("/")) {
            if (part === "..")
                out.pop();
            else if (part !== "" && part !== ".")
                out.push(part);
        }
        return "/" + out.join("/");
    }
    // a folder as it is written in the file at `path`
    function entry(folder: string, path: string): string {
        const dir = path.slice(0, path.lastIndexOf("/")) || "/";
        const under = dir === "/" ? "/" : dir + "/";
        return folder === dir ? "." : folder.startsWith(under) ? folder.slice(under.length) : folder;
    }
    // one of `list` that `folder` is, is in, or holds: the tree shows each
    // place once
    function meets(folder: string, list: var): string {
        const within = (a, b) => a === b || b === "/" || a.startsWith(b + "/");
        return list.find(f => within(folder, f) || within(f, folder)) ?? "";
    }

    // { folders, left, data }: the folders as whole paths, those left out
    // (inside another), and the object read; or { error }
    function read(path: string): var {
        const info = CodeFiles.probe(path);
        if (!info.exists)
            return {
                error: "It isn't there"
            };
        if (info.dir || info.text !== true || info.size > 262144)
            return {
                error: "It is no workspace file"
            };
        file.wrong = "";
        file.path = path;
        file.reload();
        const text = file.text();
        if (file.wrong !== "")
            return {
                error: file.wrong
            };
        let data = null;
        try {
            data = JSON.parse(text);
        } catch (e) {
            return {
                error: "It isn't JSON: " + e.message
            };
        }
        if (data === null || typeof data !== "object" || Array.isArray(data) || !Array.isArray(data.folders))
            return {
                error: "It has no list of folders"
            };
        const dir = path.slice(0, path.lastIndexOf("/"));
        const folders = [], left = [];
        for (const e of data.folders.slice(0, most)) {
            const p = place(e, dir);
            if (p === "" || folders.includes(p))
                continue;
            if (meets(p, folders) !== "")
                left.push(p);
            else
                folders.push(p);
        }
        return {
            folders: folders,
            left: left,
            data: data
        };
    }
    // "" or why it could not be written
    function write(path: string, data: var): string {
        file.wrong = "";
        file.path = path;
        file.setText(JSON.stringify(data, null, 2) + "\n");
        return file.wrong;
    }

    FileView {
        id: file

        property string wrong: ""

        preload: false
        // done before the call returns, both ways
        blockAllReads: true
        blockWrites: true
        atomicWrites: true
        printErrors: false
        onLoadFailed: err => wrong = FileViewError.toString(err)
        onSaveFailed: err => wrong = FileViewError.toString(err)
    }
}
