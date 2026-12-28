// modules/picker/PickerRecents.qml
import QtQuick
import Quickshell
import qs.services
import qs.modules.files

// The files last opened for whoever asks the picker, as its places list them
// (FilePicker.recentFiles keeps them): of the kinds listed, and the ones
// that are there. Each is looked for off the GUI thread and by itself, so
// one on a mount that has stopped answering keeps only itself off the list.
Scope {
    id: root

    required property FilePick request
    required property FilePane pane

    // the caller's, there or not (a picker that has answered is on its way
    // out, and follows them no more)
    property var kept: []
    // the paths found to be there, and the tickets out: { ticket: path }
    property var there: ({})
    property var tickets: ({})
    // the kinds listed have changed
    property int kinds: 0

    // [{ name, path }], the newest first. (A list of its own, changed only
    // when it differs: the places are drawn anew with it, and what it hangs
    // on changes for every file on its way to the trash.)
    property var list: []
    onRowsChanged: if (JSON.stringify(rows) !== JSON.stringify(list))
        list = rows
    readonly property var rows: {
        kinds;
        const seen = kept.filter(p => there[p] && !Files.isLeaving(p) && pane.model.takes(Files.base(p), false)).slice(0, Files.recentMost);
        return seen.map(p => {
            const name = Files.base(p);
            // (two of one name: the folder it is in, too)
            const twin = seen.some(q => q !== p && Files.base(q) === name);
            return {
                name: twin ? name + " · " + Files.base(Files.dirOf(p)) : name,
                path: p
            };
        });
    }

    function look(): void {
        const t = {};
        for (const p of kept)
            t[Files.ops.missing([p])] = p;
        tickets = t;
    }
    function read(): void {
        if (request.settled || !["open", "many"].includes(request.mode))
            return;
        kept = FilePicker.recentFiles(request.caller);
        look();
    }
    Component.onCompleted: read()
    Connections {
        target: FilePicker

        function onRecentsChanged(): void {
            root.read();
        }
    }

    Connections {
        target: Files.ops

        function onMissed(ticket: int, gone: var): void {
            const p = root.tickets[ticket];
            if (p === undefined)
                return;
            delete root.tickets[ticket];
            if (!!root.there[p] === (gone.length === 0))
                return;
            root.there = Object.assign({}, root.there, {
                [p]: gone.length === 0
            });
        }
    }
    // (to the trash from here, or back)
    Connections {
        target: Files

        function onFinished(words: string, cmd: var, code: int): void {
            root.look();
        }
    }
    Connections {
        target: root.pane.model

        function onOptionsChanged(): void {
            root.kinds++;
        }
    }
}
