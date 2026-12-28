// apps/common/FilePicker.qml
pragma Singleton

import QtQuick
import Quickshell
import Criticality

// The file picker as an app process has it, in place of
// services/FilePicker.qml, and asked in the same way (its head says how):
// the core shows its own picker, which so has one memory of folders and one
// look, and sends back what was picked. The app holds only who asked.
//
// The function is called once here too, whatever becomes of the other end:
// cancelled with it where the core could not be told, and as this process
// ends (with the core: they go together). If this one ends first, the core
// cancels what it had out for it (services/AppProcess.qml).
Singleton {
    id: root

    // the requests out, oldest first: an app with one is not to end by
    // itself (CoreLink.busy)
    property var requests: []
    readonly property bool open: requests.length > 0
    property int lastTicket: 0

    // a request ended: { ok, path, paths, replace, filter, choices }
    signal answered(int ticket, var answer)

    function ask(what: var, done: var): int {
        const caller = what.caller ?? "";
        const owner = what.owner ?? null;
        // one question at a time from one asker, as the core's
        const before = what.several ? [] : requests.filter(r => r.caller === caller && r.owner === owner);
        const request = maker.createObject(root, {
            ticket: ++lastTicket,
            caller: caller,
            owned: !!owner,
            owner: owner
        });
        request.answered.connect(answer => finish(request, answer, done));
        requests = requests.concat([request]);
        // (the old one first: its window goes, and the new one is no second)
        for (const r of before)
            r.cancel();
        // (who asks can't be sent, and "the same asker" is told here)
        CoreLink.tell("pick", {
            ticket: request.ticket,
            what: Object.assign({}, what, {
                owner: null
            })
        });
        // (with nobody to tell: never answered before this has returned)
        if (!CoreLink.supervised || CoreLink.leaving)
            cancelLater(request.ticket);
        return request.ticket;
    }
    // a file opened here: the core keeps the lists
    function opened(caller: string, path: string): void {
        CoreLink.tell("opened", {
            caller: caller,
            path: path
        });
    }
    function cancel(ticket: int): void {
        requests.find(r => r.ticket === ticket)?.cancel();
    }
    // (a function of its own each time: callLater calls the same one once)
    function cancelLater(ticket: int): void {
        Qt.callLater(() => root.cancel(ticket));
    }

    function finish(request: var, answer: var, done: var): void {
        const alone = request.owned && !request.owner;
        requests = requests.filter(r => r !== request);
        // (nothing to the core where it was the one that answered)
        if (!request.told)
            CoreLink.tell("unpick", {
                ticket: request.ticket
            });
        if (done && !alone)
            try {
                done(answer);
            } catch (e) {
                Logger.warn("picker", "the answer to " + (request.caller || "?") + " was not taken: " + e);
            }
        answered(request.ticket, answer);
        request.destroy(1000);
    }

    Component {
        id: maker

        FilePick {
            // the core has answered it
            property bool told: false
        }
    }

    Connections {
        target: CoreLink

        function onPicked(ticket: int, answer: var): void {
            // (one cancelled here meanwhile is nobody's)
            const request = root.requests.find(r => r.ticket === ticket);
            if (!request)
                return;
            request.told = true;
            request.settle(answer);
        }
        function onRefused(what: string, data: var): void {
            if (what === "pick")
                root.cancelLater(data.ticket);
        }
        function onEnding(): void {
            for (const r of root.requests)
                r.cancel();
        }
    }
}
