// services/FilePicker.qml
pragma Singleton

import QtQuick
import Quickshell
import Criticality

// THE FILE PICKER: which file to open, or where to save one. Whatever in
// the shell wants a path asks here, and the picker's window
// (modules/picker/PickerWindow.qml, on the file manager's own parts)
// comes up for it:
//
//   FilePicker.ask({
//       caller: "darkroom",         // its last folder is kept by this
//       owner: root,                // gone, the request goes with it
//       mode: "save",               // "open" | "many" | "folder" | "save"
//       title: "Save the shot",
//       name: "shot.png", ending: "png",
//       start: "~/Pictures"
//   }, answer => {
//       if (answer.ok)
//           write(answer.path, answer.replace);
//   });
//
// The function is called once, and only once: with what was picked, or
// with `ok` false when it was cancelled, its window closed, the same asker
// asked again, or cancel(ticket) was called. An `owner` that is gone is not
// called (what it was made of is gone too), but `answered` says so all
// the same. ask() never answers before it has returned.
//
// The files opened for a caller are listed among the places the next time
// it asks for one to open, its own and nobody else's (PickerRecents.qml).
// What an app opens in other ways it says itself:
//
//   FilePicker.opened("reader", path);
//
// Where it opens: `folder` if given (or that of `path`, a whole path to
// start from), else the folder the caller last took something from, else
// `start`, else the home directory. `kinds` is short for one filter
// (["png", "jpg"]: endings, patterns or MIME types), `filters` the list of
// them; "Any file" is added below unless `strict`.
Singleton {
    id: root

    // the requests out, oldest first: a window each (modules/picker, made in shell.qml)
    property var requests: []
    readonly property bool open: requests.length > 0
    property int lastTicket: 0

    // the latest trash jobs made from a picker (PickerTrash.qml): its own to
    // speak for, not the file manager's
    property var trashJobs: []

    // a request ended: { ok, path, paths, replace, filter, choices }
    signal answered(int ticket, var answer)

    readonly property var titles: ({
            open: "Open a file",
            many: "Open files",
            folder: "Pick a folder",
            save: "Save as"
        })
    readonly property var accepts: ({
            open: "OPEN",
            many: "OPEN",
            folder: "PICK",
            save: "SAVE"
        })

    function expand(p: string): string {
        p = (p ?? "").replace(/^file:\/\/(?=\/)/, "").trim();
        if (p === "~" || p.startsWith("~/"))
            p = Files.home + p.slice(1);
        return p.length > 1 ? p.replace(/\/+$/, "") || "/" : p;
    }
    // a path under home as ~/…, for a setting (shell.json goes between
    // machines, whose homes may differ)
    function tilde(p: string): string {
        return p === Files.home ? "~" : p.startsWith(Files.home + "/") ? "~" + p.slice(Files.home.length) : p;
    }
    // an ending ("png", ".png") as a pattern; a pattern or a type as it is
    function pattern(kind: string): string {
        return /[*?\/\[]/.test(kind) ? kind : "*." + kind.replace(/^\./, "");
    }

    function ask(what: var, done: var): int {
        const mode = ["open", "many", "folder", "save"].includes(what.mode) ? what.mode : "open";
        const caller = what.caller ?? "";
        const whole = expand(what.path ?? "");
        const given = expand(what.folder ?? "") || (whole.startsWith("/") ? Files.dirOf(whole) : "");
        const start = expand(what.start ?? "");
        const filters = (what.filters ?? (what.kinds ? [
                    {
                        name: what.kindsName ?? "",
                        kinds: what.kinds
                    }
                ] : [])).map(f => {
            const kinds = (f.kinds ?? []).map(pattern);
            return {
                name: f.name || kinds.join(" "),
                kinds: kinds,
                // (the asker's own word for it, handed back as it was)
                tag: f.tag ?? null
            };
        });
        if (filters.length > 0 && !what.strict && !filters.some(f => f.kinds.includes("*")))
            filters.push({
                name: "Any file",
                kinds: ["*"],
                tag: null
            });
        const name = what.name ?? (mode === "save" && whole !== "" ? Files.base(whole) : "");
        // one question at a time from one asker: a second key press is
        // the first one's window anew, not two of them
        const owner = what.owner ?? null;
        const before = what.several ? [] : requests.filter(r => r.caller === caller && r.owner === owner);
        const others = requests.filter(r => !before.includes(r)).map(r => r.number);
        let number = 1;
        while (others.includes(number))
            number++;
        const request = maker.createObject(root, {
            ticket: ++lastTicket,
            number: number,
            caller: caller,
            mode: mode,
            title: what.title || titles[mode],
            accept: what.accept || accepts[mode],
            about: what.about ?? "",
            folder: [given, lastFolder(caller), start].find(p => p.startsWith("/")) ?? Files.home,
            cursor: whole.startsWith("/") && !what.folder ? whole : "",
            name: name,
            // (a double one whole: "logs.tar.gz" ends in tar.gz)
            ending: (what.ending ?? name.match(/[^.]\.((?:tar\.)?[^.]+)$/)?.[1] ?? "").replace(/^\./, ""),
            forced: !!what.forced,
            many: mode === "many" || !!what.many,
            filters: filters,
            filter: Math.max(0, Math.min(filters.length - 1, what.filter ?? 0)),
            choices: what.choices ?? [],
            owned: !!owner,
            owner: owner
        });
        request.answered.connect(answer => finish(request, answer, done));
        Files.readPlaces();
        requests = requests.concat([request]);
        for (const r of before)
            r.cancel();
        Logger.debug("picker", mode + " asked by " + (caller || "?") + " (" + request.ticket + ")");
        return request.ticket;
    }
    function cancel(ticket: int): void {
        requests.find(r => r.ticket === ticket)?.cancel();
    }

    function finish(request: var, answer: var, done: var): void {
        const alone = request.owned && !request.owner;
        // (the first of them on top)
        if (answer.ok && ["open", "many"].includes(request.mode))
            keepOpened(request.caller, answer.paths);
        if (answer.ok && request.caller !== "")
            keepFolder(request.caller, request.mode === "folder" && request.many === false ? answer.path : Files.dirOf(answer.path));
        requests = requests.filter(r => r !== request);
        if (done && !alone)
            try {
                done(answer);
            } catch (e) {
                Logger.warn("picker", "the answer to " + (request.caller || "?") + " was not taken: " + e);
            }
        answered(request.ticket, answer);
        // (its window lets go of it first)
        request.destroy(1000);
    }

    Component {
        id: maker

        FilePick {}
    }

    // ---- what is remembered ------------------------------------------------
    // $XDG_STATE_HOME/criticality/picker.json: the last folder of each
    // caller (the latest forty), and how the list was shown and how big
    // the window was, for them all.
    property var folders: []
    property var view: ({})

    function lastFolder(caller: string): string {
        return caller === "" ? "" : folders.find(f => f.caller === caller)?.path ?? "";
    }
    function keepFolder(caller: string, path: string): void {
        if (!path.startsWith("/") || lastFolder(caller) === path)
            return;
        folders = [
            {
                caller: caller,
                path: path
            }
        ].concat(folders.filter(f => f.caller !== caller)).slice(0, 40);
        save();
    }
    function keepView(what: var): void {
        const v = Object.assign({}, view, what);
        if (JSON.stringify(v) === JSON.stringify(view))
            return;
        view = v;
        save();
    }

    // $XDG_STATE_HOME/criticality/recent-files.json: the files last opened
    // for each caller, the newest first. A file that is gone keeps its
    // place (it may be on a drive that is out) and is not shown.
    readonly property int recentKept: 20
    // [{ caller, files }], the latest forty callers
    property var recents: []

    // (applications that do not say who they are share one list)
    function recentOf(caller: string): string {
        return caller === "" ? "portal:" : caller;
    }
    function recentFiles(caller: string): var {
        return Files.recentMost > 0 ? recents.find(r => r.caller === recentOf(caller))?.files ?? [] : [];
    }
    function keepRecent(caller: string, files: var): void {
        const c = recentOf(caller);
        const now = recents.find(r => r.caller === c)?.files ?? [];
        if (JSON.stringify(files) === JSON.stringify(now))
            return;
        recents = (files.length > 0 ? [
                {
                    caller: c,
                    files: files
                }
            ] : []).concat(recents.filter(r => r.caller !== c)).slice(0, 40);
        if (recentStore.canWrite())
            recentStore.save({
                recents: recents
            });
    }
    // `caller` has opened this file (files.recent at 0 keeps none)
    function opened(caller: string, path: string): void {
        if (path.startsWith("/"))
            keepOpened(caller, [path]);
    }
    // (thousands may be taken at once: one change for them all)
    function keepOpened(caller: string, paths: var): void {
        const first = paths.slice(0, recentKept);
        const now = recents.find(r => r.caller === recentOf(caller))?.files ?? [];
        keepRecent(caller, Files.recentMost > 0 ? first.concat(now.filter(p => !first.includes(p))).slice(0, recentKept) : []);
    }
    // one file off a caller's list, or with "" all of them
    function forget(caller: string, path: string): void {
        keepRecent(caller, path === "" ? [] : (recents.find(r => r.caller === recentOf(caller))?.files ?? []).filter(p => p !== path));
    }
    StateFile {
        id: recentStore

        name: "recent-files.json"
        tag: "picker"
        follow: false
        delay: 500
        onTaken: value => root.recents = (Array.isArray(value?.recents) ? value.recents : []).filter(r => typeof r?.caller === "string" && Array.isArray(r.files)).slice(0, 40).map(r => ({
                        caller: r.caller,
                        files: r.files.filter(p => typeof p === "string" && p.startsWith("/")).slice(0, root.recentKept)
                    }))
    }

    // (by the way, not a change anyone asked for: a file that can't be
    // read is left alone without a word)
    function save(): void {
        if (store.canWrite())
            store.save({
                folders: folders,
                view: view
            });
    }
    StateFile {
        id: store

        name: "picker.json"
        tag: "picker"
        follow: false
        delay: 500
        onTaken: value => {
            root.folders = Array.isArray(value?.folders) ? value.folders.filter(f => typeof f?.caller === "string" && typeof f?.path === "string") : [];
            root.view = value?.view && typeof value.view === "object" ? value.view : {};
        }
    }
}
