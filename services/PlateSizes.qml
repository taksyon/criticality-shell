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
//
// And where along its own edge of the frame a plate was dragged to (its
// `placing`, modules/drawers/PlateMover.qml), beside the size: "x" along
// the top or the bottom, "y" down a side, each a part of the free run
// there (0 its start .. 1 its end), so it holds on another screen, at
// another UI scale and for a plate of another size. None kept: the plate
// stays where it puts itself. A plate reads it through place().
Singleton {
    id: root

    // {key: {w: units, h: units, x: part, y: part}}
    property var sizes: ({})

    // the plate whose edge is held now, or which is held to be moved (a
    // key, "" none): a plate that goes when the pointer leaves it stays
    // out while it is dragged, the pointer outside it or not
    property string held: ""
    // the plate with the pointer on one of its size grips (a key, "" none).
    // The grips hang on the plate's item, over its hitbox and not in it,
    // so the plate's own hover says the pointer has left while it rests on
    // one: a plate that goes when the pointer leaves counts this as being
    // on it still
    property string gripped: ""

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

    // the operator put it somewhere along "x" or "y"
    function placed(key: string, axis: string): bool {
        return typeof sizes[key]?.[axis] === "number";
    }

    // where the plate stands along `axis`: where it was dragged to between
    // `from` and `to` (the ends of its run), in whole px, else `home`
    function place(key: string, axis: string, from: real, to: real, home: real): real {
        const part = sizes[key]?.[axis];
        return typeof part === "number" ? Math.round(from + part * (to - from)) : home;
    }

    // how far from the end of its edge a dragged plate stops, `free` px of
    // that edge being bare beside it: where the frame's cut corner ends
    // and its gusset can meet a straight edge, or half of `free` where
    // that is less; `least` in any case
    function endGap(free: real, least: real): real {
        return Math.max(least, Math.min(Tokens.border.rounding, free / 2));
    }

    // it was put at `part` of its run along "x" or "y"
    function put(key: string, axis: string, part: real): bool {
        if ((axis !== "x" && axis !== "y") || !Number.isFinite(part) || !store.canChange())
            return false;
        // (finer than a px on any screen)
        const to = Math.round(Math.max(0, Math.min(1, part)) * 100000) / 100000;
        if (sizes[key]?.[axis] === to)
            return true;
        const all = Object.assign({}, sizes);
        all[key] = Object.assign({}, all[key] ?? {});
        all[key][axis] = to;
        sizes = all;
        store.save(sizes);
        return true;
    }

    // back to the plate's default along "w", "h", "x" or "y" ("" its whole
    // size, not its place)
    function reset(key: string, axis: string): bool {
        if (!sizes[key] || (axis !== "" && sizes[key][axis] === undefined) || !store.canChange())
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
    // have (1e999 in a file is Infinity here) and places on the run
    function takeFile(json: var): void {
        const out = {};
        if (json && typeof json === "object")
            for (const k in json) {
                const one = {};
                for (const a of ["w", "h"])
                    if (Number.isFinite(json[k]?.[a]) && json[k][a] > 0 && json[k][a] < 100000)
                        one[a] = json[k][a];
                for (const a of ["x", "y"])
                    if (Number.isFinite(json[k]?.[a]) && json[k][a] >= 0 && json[k][a] <= 1)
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
