// modules/tools/TrimEdit.qml
import QtQuick
import Criticality
import qs.services
import "Spans.js" as Spans

// The edit under TRIM VIDEO's deck (TrimWindow.qml holds it): the clips in
// the order they come out, each with what is kept of it, its crop, speed
// and sound, and how the whole is to be saved. Every change is one step of
// UNDO, a drag or a run of the same key a single one. Nothing here touches
// a file: VideoTrim saves it.
//
// `state` is all of it and never changed in place, so a step is the state
// there was. A clip is {id, path, length, taken, inAt, outAt, cuts, crop,
// shape, speed, level, mute}: `length` the file's, in milliseconds; `taken`
// what CUT took out, and the handles and marks in the time closed up over
// it (Spans.js); `crop` {x, y, width, height} of the picture, 0 to 1, or
// null; `level` in dB, 0 its own.
Item {
    id: root

    readonly property var blank: ({
            clips: [],
            out: {
                shorter: 0,
                quality: "high",
                fit: false,
                megabytes: 25,
                exact: false
            }
        })
    property var state: blank
    readonly property var clips: state.clips
    readonly property var out: state.out
    // what each file is (VideoFacts), by path
    property var facts: ({})
    // the least that can be kept of a clip, and the level that is silence
    readonly property real least: 100
    readonly property real silence: -60
    readonly property var speeds: [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2, 4]

    // the steps back and forward, states each
    property var undos: []
    property var redos: []
    readonly property bool canUndo: undos.length > 0 && grip === null
    readonly property bool canRedo: redos.length > 0 && grip === null
    readonly property int mostSteps: 200
    readonly property int mostClips: 1000

    // files being read
    property var reading: []
    readonly property bool busy: reading.length > 0
    // why the last file asked for is not here ("" when it is, and once
    // something else is done)
    property string trouble: ""
    // (what a file just read does to the edit leaves that standing: it may
    // be of the one before it)
    property bool settling: false
    property int lastId: 0

    // the stretches that come out, in order, for the player: [{clip (its
    // index), path, from, to, speed, gain, at, length}], `at` and `length`
    // in milliseconds of what comes out
    readonly property var pieces: {
        const all = [];
        let at = 0;
        clips.forEach((c, i) => {
            for (const r of runsOf(c)) {
                const length = (r[1] - r[0]) / c.speed;
                all.push({
                    clip: i,
                    path: c.path,
                    from: r[0],
                    to: r[1],
                    speed: c.speed,
                    gain: gainOf(c),
                    at: at,
                    length: length
                });
                at += length;
            }
        });
        return all;
    }
    // how long all of it is
    readonly property real total: pieces.reduce((n, p) => n + p.length, 0)
    // as VideoExport takes the two
    readonly property var forSave: clips.map(c => ({
                path: c.path,
                facts: facts[c.path] ?? {},
                runs: runsOf(c),
                crop: c.crop,
                speed: c.speed,
                gain: gainOf(c)
            }))
    readonly property var forOut: ({
            shorter: out.shorter,
            quality: out.quality,
            megabytes: out.fit ? out.megabytes : 0,
            exact: out.exact
        })
    readonly property var plan: clips.length ? VideoTrim.plan(forSave, forOut) : null
    // there is something to save: anything but one whole clip as it is
    readonly property bool changed: clips.length > 1 || (clips.length === 1 && (touched(clips[0]) || out.shorter > 0 || out.quality !== "high" || out.fit))
    readonly property bool canSave: changed && plan !== null && plan.why === "" && !busy

    // a clip is new in the edit (its index): the deck goes to it
    signal added(int index)
    // the edit is another one, or a step of it was undone
    signal turned

    // ---- a clip read ------------------------------------------------------
    function lengthOf(c: var): real {
        return c.length - Spans.lengthOf(c.taken);
    }
    function spansOf(c: var): var {
        return Spans.within(c.cuts, c.inAt, c.outAt);
    }
    function runsOf(c: var): var {
        return Spans.runs(c.taken, spansOf(c), c.inAt, c.outAt);
    }
    // milliseconds of it that come out, at its own speed
    function keptOf(c: var): real {
        return c.outAt - c.inAt - Spans.lengthOf(spansOf(c));
    }
    function gainOf(c: var): real {
        return c.mute || c.level <= silence ? 0 : Math.pow(10, c.level / 20);
    }
    function trimmed(c: var): bool {
        return c.inAt > 0 || c.outAt < lengthOf(c) || c.cuts.length > 0 || c.taken.length > 0;
    }
    function touched(c: var): bool {
        return trimmed(c) || !!c.crop || c.speed !== 1 || c.level < 0 || c.mute;
    }

    // ---- the steps --------------------------------------------------------
    // the state as a hand took hold of something, till it lets go: one step
    property var grip: null
    // and the last key's change, which another of the same kind goes on
    // with for a moment
    property string kind: ""
    property real kindAt: 0

    function push(was: var): void {
        undos = undos.concat([was]).slice(-mostSteps);
        redos = [];
    }
    function put(next: var, what = ""): void {
        if (!settling)
            trouble = "";
        const was = state;
        const goesOn = what !== "" && what === kind && Date.now() - kindAt < 900;
        kind = what;
        kindAt = Date.now();
        state = next;
        if (grip === null && !goesOn)
            push(was);
    }
    function hold(): void {
        if (grip === null)
            grip = state;
    }
    function letGo(): void {
        const was = grip;
        grip = null;
        kind = "";
        if (was !== null && was !== state)
            push(was);
    }
    function undo(): void {
        if (!canUndo)
            return;
        const back = undos[undos.length - 1];
        redos = redos.concat([state]);
        undos = undos.slice(0, -1);
        kind = "";
        trouble = "";
        state = back;
        turned();
    }
    function redo(): void {
        if (!canRedo)
            return;
        const next = redos[redos.length - 1];
        undos = undos.concat([state]);
        redos = redos.slice(0, -1);
        kind = "";
        trouble = "";
        state = next;
        turned();
    }

    // ---- the clips --------------------------------------------------------
    function withClip(i: int, change: var): var {
        const list = clips.slice();
        list[i] = Object.assign({}, list[i], change);
        return Object.assign({}, state, {
            clips: list
        });
    }
    // a change to one clip; the same as it was is no step
    function change(i: int, what: var, kind = ""): void {
        const c = clips[i];
        if (c && Object.keys(what).some(k => c[k] !== what[k]))
            put(withClip(i, what), kind);
    }
    function setOut(what: var, kind = ""): void {
        if (Object.keys(what).some(k => out[k] !== what[k]))
            put(Object.assign({}, state, {
                out: Object.assign({}, out, what)
            }), kind);
    }
    function fresh(path: string, length: real): var {
        return {
            id: ++lastId,
            path: path,
            length: length,
            taken: [],
            inAt: 0,
            outAt: length,
            cuts: [],
            crop: null,
            shape: "free",
            speed: 1,
            level: 0,
            mute: false
        };
    }

    function setIn(i: int, ms: real, kind = ""): void {
        const c = clips[i];
        change(i, {
            inAt: Math.max(0, Math.min(c.outAt - Math.min(least, lengthOf(c)), Math.round(ms)))
        }, kind);
    }
    function setEnd(i: int, ms: real, kind = ""): void {
        const c = clips[i];
        change(i, {
            outAt: Math.min(lengthOf(c), Math.max(c.inAt + Math.min(least, lengthOf(c)), Math.round(ms)))
        }, kind);
    }
    // CUT can be pressed: something is marked, and enough is left
    function canCut(i: int): bool {
        const c = clips[i];
        return !!c && grip === null && spansOf(c).length > 0 && keptOf(c) >= Math.min(least, lengthOf(c));
    }
    function cut(i: int): void {
        if (!canCut(i))
            return;
        const c = clips[i];
        const next = Spans.cut(c.taken, spansOf(c));
        const now = Spans.carried(c.taken, next, c.inAt, c.outAt, [], c.length, Math.min(least, c.length));
        put(withClip(i, {
            taken: next,
            inAt: now.inAt,
            outAt: now.outAt,
            cuts: []
        }));
    }
    // back to the whole clip, as it is
    function reset(i: int): void {
        const c = clips[i];
        if (c && touched(c))
            put(withClip(i, Object.assign(fresh(c.path, c.length), {
                id: c.id
            })));
    }
    // the clip at `from` put at `to`
    function move(from: int, to: int): void {
        if (from === to || !clips[from] || to < 0 || to >= clips.length)
            return;
        const list = clips.slice();
        list.splice(to, 0, list.splice(from, 1)[0]);
        put(Object.assign({}, state, {
            clips: list
        }));
    }
    function remove(i: int): void {
        if (clips.length < 2 || !clips[i])
            return;
        put(Object.assign({}, state, {
            clips: clips.filter((c, k) => k !== i)
        }));
    }

    // ---- files read -------------------------------------------------------
    // `then` is called with the facts once the file is one that can be used
    function read(path: string, then: var): void {
        reading = reading.concat([
            {
                path: path,
                then: then
            }
        ]);
        reader.read(path);
    }
    // a video opened: an edit of its own (the one there was is a step back)
    function open(path: string): void {
        trouble = "";
        read(path, f => begin(path, f));
    }
    function begin(path: string, f: var): void {
        const was = clips.length;
        put(Object.assign({}, state, {
            clips: [fresh(path, Math.round(f.length * 1000))],
            out: Object.assign({}, out, {
                exact: false
            })
        }));
        // (from the list there is nothing to go back to)
        if (!was)
            undos = [];
        added(0);
    }
    // and one more, after the clip at `after`
    function add(path: string, after: int): void {
        trouble = "";
        read(path, f => join(path, f, after));
    }
    function join(path: string, f: var, after: int): void {
        const list = clips.slice();
        const at = Math.min(list.length, after + 1);
        list.splice(at, 0, fresh(path, Math.round(f.length * 1000)));
        put(Object.assign({}, state, {
            clips: list
        }));
        added(at);
    }
    // Several, one after another at the end; `afresh`: the first of them
    // that can be used is opened, in place of the edit there is.
    function addAll(paths: var, afresh: bool): void {
        trouble = "";
        let first = afresh;
        for (const p of paths)
            read(p, f => {
                if (first)
                    begin(p, f);
                else
                    join(p, f, mostClips);
                first = false;
            });
    }
    // the file was cut over: it is read again, and is an edit of its own
    // with nothing to undo (what there was to undo was of the file before)
    property bool rereading: false
    // What was done to a file that is another now can't be gone back to:
    // the cuts were of the one before. (The edit there is may be of another
    // video by then, whose own steps stay.)
    function forget(path: string): void {
        const other = s => !s.clips.some(c => c.path === path);
        undos = undos.filter(other);
        redos = redos.filter(other);
    }
    function again(path: string): void {
        undos = [];
        redos = [];
        read(path, f => {
            rereading = true;
            state = Object.assign({}, state, {
                clips: [fresh(path, Math.round(f.length * 1000))]
            });
            undos = [];
            redos = [];
            rereading = false;
            turned();
        });
    }

    // ---- over a restart of the shell --------------------------------------
    function leaves(): var {
        return clips.length ? {
            clips: clips,
            out: out
        } : null;
    }
    // Each file is read again first: a clip whose file is gone, or is not
    // the one it was, is left out.
    function takes(c: var, then: var): void {
        const kept = (Array.isArray(c?.clips) ? c.clips : []).filter(k => k && typeof k.path === "string" && k.length > 0);
        const paths = kept.map(k => k.path).filter((p, i, all) => all.indexOf(p) === i);
        if (!paths.length)
            return;
        let left = paths.length;
        const settled = () => {
            if (--left > 0)
                return;
            const good = kept.filter(k => facts[k.path] && Math.abs(facts[k.path].length * 1000 - k.length) < 50);
            if (good.length < kept.length)
                trouble = kept.length - good.length === 1 ? "A clip was left out: its file is gone, or is another now" : "Some clips were left out: their files are gone, or are others now";
            if (!good.length || clips.length)
                return;
            state = {
                clips: good.map(k => Object.assign(fresh(k.path, k.length), k, {
                        id: ++lastId
                    })),
                out: Object.assign({}, out, c.out)
            };
            turned();
            then();
        };
        for (const p of paths) {
            reading = reading.concat([
                {
                    path: p,
                    then: settled,
                    always: true
                }
            ]);
            reader.read(p);
        }
    }

    VideoFacts {
        id: reader

        // (answered in the order they were asked for, whichever is read
        // first: that is the order the clips go in)
        onGot: (path, facts) => {
            const i = root.reading.findIndex(r => r.path === path && !r.facts);
            if (i < 0)
                return;
            root.reading[i].facts = facts;
            while (root.reading.length > 0 && root.reading[0].facts) {
                const asked = root.reading[0];
                root.reading = root.reading.slice(1);
                root.settle(asked);
            }
        }
    }
    function settle(asked: var): void {
        const f = asked.facts;
        if (f.why === "")
            facts = Object.assign({}, facts, {
                [asked.path]: f
            });
        else if (!asked.always)
            trouble = asked.path.slice(asked.path.lastIndexOf("/") + 1) + ": " + f.why;
        if (f.why === "" || asked.always) {
            settling = true;
            asked.then(f);
            settling = false;
        }
    }
}
