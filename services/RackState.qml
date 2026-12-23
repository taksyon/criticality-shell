// services/RackState.qml
pragma Singleton

import QtQuick
import Quickshell
import Criticality

// What the apparatus rack remembers ($XDG_STATE_HOME/criticality/apps.json):
// how its keys are shown (a grid of keys or a list of rows), the order they
// stand in, and how often and how lately each was started (for the MOST
// USED and LAST USED orders).
Singleton {
    id: root

    readonly property var views: ["grid", "list"]
    // the orders, as the rack's drop-down offers them
    readonly property var sorts: [
        {
            key: "rack",
            name: "RACK ORDER"
        },
        {
            key: "az",
            name: "A TO Z"
        },
        {
            key: "za",
            name: "Z TO A"
        },
        {
            key: "used",
            name: "MOST USED"
        },
        {
            key: "recent",
            name: "LAST USED"
        }
    ]

    property string view: "list"
    property string sort: "rack"
    // {key: times started}, {key: when last started, ms}
    property var counts: ({})
    property var last: ({})

    // "", or what a refused change says: apps.json can't be read
    readonly property string refusal: store.refusal
    readonly property string sortName: sorts.find(s => s.key === sort)?.name ?? ""
    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality"

    // Each change looks at the file first (an outside change is taken, and
    // the change made on it). While apps.json can't be read it is refused
    // (false, nothing changed; services/StateFile.qml says so).
    function setView(v: string): bool {
        if (!views.includes(v) || !store.canChange())
            return false;
        if (view !== v) {
            view = v;
            save();
        }
        return true;
    }

    function setSort(s: string): bool {
        if (!sorts.some(x => x.key === s) || !store.canChange())
            return false;
        if (sort !== s) {
            sort = s;
            save();
        }
        return true;
    }

    // the next order round
    function cycleSort(): void {
        const i = sorts.findIndex(s => s.key === sort);
        setSort(sorts[(i + 1) % sorts.length].key);
    }

    // an app was started
    function used(key: string): void {
        if (!store.canChange())
            return;
        const c = Object.assign({}, counts);
        c[key] = (c[key] ?? 0) + 1;
        counts = c;
        const l = Object.assign({}, last);
        l[key] = Date.now();
        last = l;
        save();
    }

    function save(): void {
        store.save({
            view: view,
            sort: sort,
            counts: counts,
            last: last
        });
    }

    // what the file holds: at the start, and as it is changed elsewhere
    function takeFile(json: var): void {
        const numbers = o => {
            const out = {};
            if (o && typeof o === "object")
                for (const k in o)
                    if (typeof o[k] === "number")
                        out[k] = o[k];
            return out;
        };
        if (root.views.includes(json?.view))
            root.view = json.view;
        if (root.sorts.some(s => s.key === json?.sort))
            root.sort = json.sort;
        root.counts = numbers(json?.counts);
        root.last = numbers(json?.last);
    }

    StateFile {
        id: store

        name: "apps.json"
        tag: "apps"
        onTaken: value => root.takeFile(value)
    }
}
