// services/Checklist.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The checklist: a list of things to do or to try, each ticked off when it
// is done (modules/checklist shows it, on a plate out of the tool edge of
// the frame). Anybody can fill it: a line typed on the plate, or a script
// or the assistant over IPC, so that what is to be tried by hand after a
// change waits on the frame and not in a chat. An item may name a group,
// which is the heading it is listed under: the items of no group first,
// then the groups in the order their first items were added.
//
// An item can have a discrepancy written on it: what went wrong, or was
// not as it should be, when it was tried. It stays with the item, ticked
// or not, until it is taken off or the item is, and `checklist
// discrepancies` prints them all in full, which is how whoever put the
// items there (the assistant, mostly) learns what was found.
//
// Kept in $XDG_STATE_HOME/criticality/checklist.json and read again when
// another program changes it:
//
//   { "items": [ { "id": "k3fq", "text": "...", "group": "", "done": false,
//                  "created": 1798600000000, "discrepancy": "..." } ] }
//
// (`discrepancy` only on an item that has one. What else an item holds in
// the file, written by a later build or by hand, is kept as it is.)
//
//   crit-shell ipc call checklist toggle | open | close
//   crit-shell ipc call checklist add "text" "group"     ("" for no group)
//   crit-shell ipc call checklist list
//   crit-shell ipc call checklist tick | untick | remove <id or words>
//   crit-shell ipc call checklist clear | clearAll
//   crit-shell ipc call checklist discrepancy <id or words> "text"
//                                              ("" takes it off)
//   crit-shell ipc call checklist discrepancies
Singleton {
    id: root

    readonly property bool armed: true

    // { id, text, group ("" for none), done, created (epoch ms), and
    // discrepancy where one is written }, in the order they were added
    property var items: []
    property bool loaded: false
    readonly property int total: items.length
    readonly property int ticked: items.filter(i => i.done).length
    readonly property int left: total - ticked
    // how many have a discrepancy written on them
    readonly property int written: items.filter(i => (i.discrepancy ?? "") !== "").length
    // the items by id
    readonly property var byId: {
        const m = {};
        for (const i of items)
            m[i.id] = i;
        return m;
    }
    // The items by group, as they are listed: those of no group first
    // (under a heading they would read as that group's), then the groups
    // in the order first seen.
    readonly property var grouped: {
        const order = [], held = {};
        for (const i of items) {
            if (!held[i.group]) {
                held[i.group] = [];
                if (i.group === "")
                    order.unshift(i.group);
                else
                    order.push(i.group);
            }
            held[i.group].push(i);
        }
        return order.map(g => ({
                    group: g,
                    items: held[g]
                }));
    }
    // the lines of the list as it is shown: an item's id, or "#" and the
    // group's name for a heading (an id has no "#" in it)
    readonly property var rows: {
        const out = [];
        for (const g of grouped) {
            if (g.group !== "")
                out.push("#" + g.group);
            for (const i of g.items)
                out.push(i.id);
        }
        return out;
    }

    // the longest an item and a group's name may be: more is cut
    readonly property int longest: 2000
    readonly property int longestGroup: 80

    // The changes below are made in checklist.json: while it can't be read
    // each is refused and nothing changes (services/StateFile.qml), and
    // `refusal` says why.
    readonly property string refusal: store.refusal

    // one line, with no space at its ends
    // (`text` is whatever a file held there: a missing one is "", which
    // a string parameter would have made "undefined")
    function tidy(text: var, most: int): string {
        return String(text ?? "").replace(/\s+/g, " ").trim().slice(0, most);
    }

    // four letters and digits no other item has
    function newId(): string {
        for (; ; ) {
            const id = Math.random().toString(36).slice(2, 6);
            if (id.length === 4 && !byId[id])
                return id;
        }
    }

    // a new item at the end of its group; its id, or "" for none made
    function add(text: string, group: string): string {
        const t = tidy(text, longest);
        if (t === "" || !store.canChange())
            return "";
        const item = {
            id: newId(),
            text: t,
            group: tidy(group, longestGroup),
            done: false,
            created: Date.now()
        };
        items = [...items, item];
        save();
        return item.id;
    }

    // The item named by its id, or else by words only one item holds
    // (whatever their case): { item, error }, one of them null or "".
    function find(which: string): var {
        const w = tidy(which, longest).toLowerCase();
        if (w === "")
            return {
                item: null,
                error: "which item? give its id, or words only it holds"
            };
        let hits = items.filter(i => i.id === w);
        if (hits.length === 0)
            hits = items.filter(i => i.text.toLowerCase() === w);
        if (hits.length === 0)
            hits = items.filter(i => i.text.toLowerCase().includes(w));
        if (hits.length === 1)
            return {
                item: hits[0],
                error: ""
            };
        return {
            item: null,
            error: hits.length === 0 ? "no item holds that" : hits.length + " items hold that: say more, or give an id\n" + hits.map(i => root.line(i)).join("\n")
        };
    }

    // tick the item of that id, or take the tick off; false for no change
    function setDone(id: string, done: bool): bool {
        const at = items.findIndex(i => i.id === id);
        if (at < 0 || items[at].done === done || !store.canChange())
            return false;
        // (the file may have been read again inside canChange())
        if (!byId[id])
            return false;
        items = items.map(i => i.id === id ? Object.assign({}, i, {
                done: done
            }) : i);
        save();
        return true;
    }

    function remove(id: string): bool {
        if (!byId[id] || !store.canChange() || !byId[id])
            return false;
        items = items.filter(i => i.id !== id);
        save();
        return true;
    }

    // Write a discrepancy on the item of that id, in place of the one it
    // had; "" takes it off. False for no change.
    function setDiscrepancy(id: string, text: string): bool {
        const said = tidy(text, longest);
        if (!byId[id] || (byId[id].discrepancy ?? "") === said || !store.canChange())
            return false;
        // (the file may have been read again inside canChange())
        if (!byId[id])
            return false;
        items = items.map(i => {
            if (i.id !== id)
                return i;
            const next = Object.assign({}, i);
            if (said === "")
                delete next.discrepancy;
            else
                next.discrepancy = said;
            return next;
        });
        save();
        return true;
    }

    // take the ticked items off (or every one); how many went
    function clear(all = false): int {
        if (!items.some(i => all || i.done) || !store.canChange())
            return 0;
        const kept = all ? [] : items.filter(i => !i.done);
        const gone = items.length - kept.length;
        items = kept;
        save();
        return gone;
    }

    // an item as `list` writes it, its discrepancy on a line of its own
    // under it
    function line(i: var): string {
        return i.id + "  " + (i.done ? "[x]" : "[ ]") + "  " + (i.group !== "" ? i.group + ": " : "") + i.text + ((i.discrepancy ?? "") !== "" ? "\n      discrepancy: " + i.discrepancy : "");
    }

    // tick or untick the one item `which` names, and say what was done
    function marked(which: string, done: bool): string {
        const found = find(which);
        if (!found.item)
            return found.error;
        if (found.item.done === done)
            return (done ? "ticked already: " : "not ticked: ") + found.item.text;
        return setDone(found.item.id, done) ? (done ? "ticked: " : "unticked: ") + found.item.text : refusal !== "" ? refusal : "not changed";
    }

    function save(): void {
        store.save({
            items: items
        });
    }

    // What a file holds, made fit to show: items with no text are left
    // out, and one with no id of its own (written by hand, or the same id
    // twice) is given one. What an item holds that this build has no name
    // for stays on it, and is written back with it.
    function apply(value: var): void {
        const out = [], seen = {};
        for (const raw of Array.isArray(value?.items) ? value.items : []) {
            const text = tidy(raw?.text, longest);
            if (text === "")
                continue;
            let id = typeof raw.id === "string" ? raw.id.trim().toLowerCase() : "";
            while (!/^[a-z0-9]{1,16}$/.test(id) || seen[id])
                id = Math.random().toString(36).slice(2, 6);
            seen[id] = true;
            const item = Object.assign({}, raw, {
                id: id,
                text: text,
                group: tidy(raw.group, longestGroup),
                done: raw.done === true,
                created: Number(raw.created) || 0
            });
            // (none is no key at all, as in an item from before there were any)
            const said = tidy(raw.discrepancy, longest);
            if (said === "")
                delete item.discrepancy;
            else
                item.discrepancy = said;
            out.push(item);
        }
        items = out;
    }

    StateFile {
        id: store

        name: "checklist.json"
        tag: "checklist"
        indent: 1
        newline: true
        shape: "object"
        onTaken: value => {
            root.apply(value);
            root.loaded = true;
        }
    }

    // ---- IPC --------------------------------------------------------------

    IpcHandler {
        target: "checklist"

        // the checklist's plate
        function toggle(): void {
            ShellState.checklistRequested(true);
        }
        function open(): void {
            ShellState.checklistRequested(false);
        }
        function close(): void {
            ShellState.checklistCloseRequested();
        }
        // put an item on the list and print its id; under a heading if
        // `group` names one, "" for none: add "the bar's menu opens"
        // "After the rebuild". (A text that starts with two dashes wants
        // a bare pair of them written straight after `call`.)
        function add(text: string, group: string): string {
            const id = root.add(text, group);
            return id !== "" ? id : root.refusal !== "" ? root.refusal : "nothing to add: give it a text";
        }
        // the items, a line each: its id, [x] ticked or [ ] not, its
        // group and its text; under one with a discrepancy written on
        // it, that
        function list(): string {
            if (root.refusal !== "")
                return root.refusal;
            return root.total === 0 ? "nothing on the list" : root.grouped.map(g => g.items.map(i => root.line(i)).join("\n")).join("\n");
        }
        // tick an item off, named by its id or by words only it holds
        function tick(which: string): string {
            return root.marked(which, true);
        }
        // take the tick off one again
        function untick(which: string): string {
            return root.marked(which, false);
        }
        // take one item off the list, ticked or not
        function remove(which: string): string {
            const found = root.find(which);
            if (!found.item)
                return found.error;
            return root.remove(found.item.id) ? "removed: " + found.item.text : root.refusal !== "" ? root.refusal : "not removed";
        }
        // write a discrepancy on an item (what went wrong when it was
        // tried), named as for tick; "" for `text` takes it off
        function discrepancy(which: string, text: string): string {
            const found = root.find(which);
            if (!found.item)
                return found.error;
            const said = root.tidy(text, root.longest);
            if ((found.item.discrepancy ?? "") === said)
                return said === "" ? "none written: " + found.item.text : "written already: " + found.item.text;
            return root.setDiscrepancy(found.item.id, said) ? (said === "" ? "discrepancy taken off: " : "discrepancy written: ") + found.item.text : root.refusal !== "" ? root.refusal : "not changed";
        }
        // every item with a discrepancy written on it, in full: its id,
        // [x] or [ ], its group and its text, and the discrepancy under it
        function discrepancies(): string {
            if (root.refusal !== "")
                return root.refusal;
            return root.written === 0 ? "no discrepancies written" : root.grouped.map(g => g.items.filter(i => (i.discrepancy ?? "") !== "").map(i => root.line(i))).filter(l => l.length > 0).map(l => l.join("\n")).join("\n");
        }
        // take every ticked item off the list
        function clear(): string {
            const gone = root.clear(false);
            return gone > 0 ? gone + " ticked taken off, " + root.total + " left" : root.refusal !== "" ? root.refusal : "nothing ticked";
        }
        // empty the list, ticked or not
        function clearAll(): string {
            const gone = root.clear(true);
            return gone > 0 ? gone + " taken off" : root.refusal !== "" ? root.refusal : "nothing on the list";
        }
    }
}
