// modules/tools/Spans.js
// The sums of a cut, shared by the two trimmers' decks (SoundTrimDeck.qml,
// TrimEdit.qml). A file has a length in milliseconds, and `taken` is what
// CUT has taken out of it: [from, to] in the file's own time, in order,
// none touching. The handles, the marks and the readings are all in the
// time of what is left closed up over those; the player and the save go by
// the file's. A place in one time is put in the other here, and only here.
.pragma library

// spans in order, those that touch as one, and none under 1 ms
function joined(list) {
    const out = [];
    for (const c of list.filter(c => c[1] - c[0] >= 1).sort((a, b) => a[0] - b[0])) {
        const last = out[out.length - 1];
        if (last && c[0] <= last[1])
            last[1] = Math.max(last[1], c[1]);
        else
            out.push([c[0], c[1]]);
    }
    return out;
}

// how long they are together
function lengthOf(list) {
    return list.reduce((n, c) => n + c[1] - c[0], 0);
}

// `ms` of the file in the time closed up: what was taken out has no length
// there
function shown(taken, ms) {
    return taken.reduce((t, c) => t - Math.max(0, Math.min(ms, c[1]) - c[0]), ms);
}

// and the other way. A seam is two places in the file: the one after what
// was taken out there, or with `before` the one before it
function inFile(taken, ms, before) {
    let t = ms;
    for (const c of taken) {
        if (before ? t <= c[0] : t < c[0])
            break;
        t += c[1] - c[0];
    }
    return t;
}

// where two sides meet, in the time closed up
function seams(taken, total) {
    return taken.map(c => shown(taken, c[0])).filter(t => t > 0 && t < total);
}

// what of the marks is cut: inside the handles, in order, none touching
function within(cuts, inAt, outAt) {
    return joined(cuts.map(c => [Math.max(inAt, Math.min(c[0], c[1])), Math.min(outAt, Math.max(c[0], c[1]))]));
}

// the stretches of the file that stay: between the handles, less the spans
// marked and those taken out
function runs(taken, spans, inAt, outAt) {
    const out = [];
    const add = (a, b) => {
        let from = inFile(taken, a, false);
        const to = inFile(taken, b, true);
        for (const c of taken)
            if (c[0] > from && c[0] < to) {
                out.push([from, c[0]]);
                from = c[1];
            }
        if (to > from)
            out.push([from, to]);
    };
    let at = inAt;
    for (const c of spans) {
        if (c[0] > at)
            add(at, c[0]);
        at = c[1];
    }
    if (outAt > at)
        add(at, outAt);
    return out;
}

// The marked spans taken out as well: the `taken` after it.
function cut(taken, spans) {
    return joined(taken.concat(spans.map(c => [inFile(taken, c[0], false), inFile(taken, c[1], true)])));
}

// Another `taken` (`next`), the handles and marks staying where they are in
// the file: { inAt, outAt, cuts }. A handle at a seam goes to the outer side
// of what comes back there, so that one that was at an end is at that end
// again; what comes back is marked, as it was before it was cut. Less than
// `least` left between the handles (a cut done again over those moved
// since) puts them at the ends.
function carried(taken, next, inAt, outAt, cuts, fileLength, least) {
    const a = inFile(taken, inAt, true), b = inFile(taken, outAt, false);
    const marks = cuts.map(c => [inFile(taken, Math.min(c[0], c[1]), false), inFile(taken, Math.max(c[0], c[1]), true)]);
    for (const c of taken) {
        let from = c[0];
        for (const n of next)
            if (n[1] > from && n[0] < c[1]) {
                marks.push([from, n[0]]);
                from = n[1];
            }
        marks.push([from, c[1]]);
    }
    const now = {
        inAt: shown(next, a),
        outAt: shown(next, b),
        cuts: joined(marks.map(c => [shown(next, c[0]), shown(next, c[1])]))
    };
    if (now.outAt - now.inAt < least) {
        now.inAt = 0;
        now.outAt = fileLength - lengthOf(next);
    }
    return now;
}
