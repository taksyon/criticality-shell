// services/PlateSizes.qml
pragma Singleton

import QtQuick
import Quickshell
import qs.config

// The sizes the operator gave the frame's plates by dragging their edges
// ($XDG_STATE_HOME/criticality/plates.json): per plate key, a width and a
// height of what it holds, either one or both. Kept in plate units (the
// lengths before Tokens.s), so a size follows the UI scale as the plate's
// own default does. A plate reads its size here through width()/height()
// with its default; the frame's grips (modules/drawers/PlateGrips.qml,
// through the plate's `sizing` in services/ShellPlates.qml) write it.
Singleton {
    id: root

    // {key: {w: units, h: units}}
    property var sizes: ({})

    // the plate whose edge is held now (a key, "" none): a plate that
    // goes when the pointer leaves it stays out while one of its edges is
    // dragged, the pointer outside it or not
    property string held: ""

    // "", or what a refused change says: plates.json can't be read
    readonly property string refusal: store.refusal

    // the plate's width in px: the one dragged, else `fallback` (px)
    function width(key: string, fallback: real): real {
        const n = sizes[key]?.w;
        return typeof n === "number" ? Tokens.sf(n) : fallback;
    }

    function height(key: string, fallback: real): real {
        const n = sizes[key]?.h;
        return typeof n === "number" ? Tokens.sf(n) : fallback;
    }

    // a size was given along "w" or "h", in px
    function set(key: string, axis: string, px: real): bool {
        if ((axis !== "w" && axis !== "h") || !store.canChange())
            return false;
        const units = Math.round(px / Tokens.sf(1));
        if (sizes[key]?.[axis] === units)
            return true;
        const all = Object.assign({}, sizes);
        all[key] = Object.assign({}, all[key] ?? {});
        all[key][axis] = units;
        sizes = all;
        store.save(sizes);
        return true;
    }

    // back to the plate's default along "w" or "h" ("" both)
    function reset(key: string, axis: string): bool {
        if (!sizes[key] || !store.canChange())
            return false;
        const all = Object.assign({}, sizes);
        const one = Object.assign({}, all[key]);
        for (const a of axis === "" ? ["w", "h"] : [axis])
            delete one[a];
        if (Object.keys(one).length > 0)
            all[key] = one;
        else
            delete all[key];
        sizes = all;
        store.save(sizes);
        return true;
    }

    // what the file holds, kept to sizes that are numbers a plate could
    // have (1e999 in a file is Infinity here)
    function takeFile(json: var): void {
        const out = {};
        if (json && typeof json === "object")
            for (const k in json) {
                const one = {};
                for (const a of ["w", "h"])
                    if (Number.isFinite(json[k]?.[a]) && json[k][a] > 0 && json[k][a] < 100000)
                        one[a] = json[k][a];
                if (Object.keys(one).length > 0)
                    out[k] = one;
            }
        root.sizes = out;
    }

    StateFile {
        id: store

        name: "plates.json"
        tag: "plates"
        // a drag saves on every step: written once it rests
        delay: 400
        onTaken: value => root.takeFile(value)
    }
}
