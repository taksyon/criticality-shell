// modules/tools/SoundTrimDeck.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components

// The sound trimmer's deck (SoundTrimWindow.qml): a sound file's waveform
// with a handle at each end. What lies between the handles is kept; the
// rest is dimmed and goes. Drag a handle, click to bring the nearer one
// there, or move the one that is lit with the arrows. A drag between the
// handles marks a span to cut out of what is kept (with Shift, one more).
// CUT takes the marked spans out and closes the sound up over them, a
// seam where the sides meet, and what is marked after that is marked on
// the shorter sound; UNDO and REDO go a cut at a time. The file is as it
// was until it is saved, and spans still marked then are cut as well.
// PLAY plays what is kept,
// from the start handle, over the spans; with LOOP lit it goes round and
// round, and follows the handles as they move, until stopped or unlit.
// SAVE writes <name>-trim beside the file and asks before it replaces one
// (Instruments.cutSound). SAVE OVER cuts the file itself, once it has
// asked, and then shows what is left of it. FADE fades the two ends in
// and out. The slide beside the waveform (SoundTrimLevel.qml) turns the
// sound down, from its own level to silence; the waveform sinks with it.
//
// The waveform is read once, by ffprobe and ffmpeg in a process of their
// own, as the peaks of some thousands of slices of the sound, so a long
// file never holds the shell up. The player is loaded by name
// (SoundTrimPlayer.qml): without Qt Multimedia only PLAY is missing.
//   Space play, stop · Tab the other handle · ←/→ move it a tenth of a
//   second (Shift: a second) · Delete cut the marked spans out · C unmark
//   them · Ctrl+Z, Ctrl+Shift+Z undo, redo a cut · R reset · F fade ·
//   L loop · ↑/↓ the level · 0 its own level · Ctrl+S save · Escape stops playing, or the question
Item {
    id: root

    property string file
    // the file's own length, in milliseconds
    property real fileLength: 0
    // What CUT has taken out: [from, to] in milliseconds of the file, in
    // order, none touching. The handles, the marks and the readings are all
    // in the time of the sound closed up over these; only the player and
    // the save go by the file's (inFile and shown go between the two).
    property var taken: []
    // the length of the sound closed up
    readonly property real total: fileLength - taken.reduce((n, c) => n + c[1] - c[0], 0)
    // where two sides meet, in the sound closed up
    readonly property var seams: taken.map(c => shown(c[0])).filter(t => t > 0 && t < total)
    // `taken` as it was before each cut, and after each one undone
    property var undos: []
    property var redos: []
    // the handles and marks are being carried over to another `taken`
    property bool retiming: false
    // the loudest point of each slice of the file, 0 to 1 of the loudest
    // of all
    property var peaks: []
    // why there is no waveform ("" while there is, or while it is read)
    property string note: ""
    readonly property bool ready: total > 0 && note === ""
    property real inAt: 0
    property real outAt: 0
    // the handle the arrows move: "in" or "out"
    property string held: "in"
    property bool fade: false
    // what is kept plays round and round (unlit while it plays, it goes
    // on to the end handle and stops there)
    property bool loop: false
    // a loop's round to the start handle is asked for: positions at the
    // end handle until its seek takes are the old round's, not a new one
    property bool rounding: false
    // How far the sound is turned down, in dB: 0 is its own level, and
    // `silence` and under none at all. Never over 0: the player can't
    // play a sound louder than it is, so a boost could not be heard here.
    property real level: 0
    readonly property real silence: -60
    readonly property real gain: level <= silence ? 0 : Math.pow(10, level / 20)
    readonly property bool trimmed: ready && (inAt > 0 || outAt < total)
    // the spans marked to be cut out, [from, to] in milliseconds, as they
    // were drawn (in any order, over each other, past the handles)
    property var cuts: []
    // what of them is cut: inside the handles, in order, none touching
    readonly property var spans: joined(cuts.map(c => [Math.max(inAt, Math.min(c[0], c[1])), Math.min(outAt, Math.max(c[0], c[1]))]))
    readonly property real cutLength: spans.reduce((n, c) => n + c[1] - c[0], 0)
    // what the copy will be, in milliseconds
    readonly property real keptLength: outAt - inAt - cutLength
    // the handles in the file
    readonly property real fileIn: inFile(inAt, false)
    readonly property real fileOut: inFile(outAt, true)
    // the stretches of the file that stay: between the handles, less the
    // spans marked and those taken out
    readonly property var runs: {
        const out = [];
        const add = (a, b) => {
            let from = inFile(a, false);
            const to = inFile(b, true);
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
    // and what playing goes over: from the start handle to the first of
    // them, and between them
    readonly property var gaps: {
        const out = [];
        let from = fileIn;
        for (const r of runs) {
            if (r[0] > from)
                out.push([from, r[0]]);
            from = r[1];
        }
        return out;
    }
    // where playing ends, in the file: the end of the last of them
    readonly property real playEnd: runs.length ? runs[runs.length - 1][1] : fileIn
    // CUT can be pressed: something is marked, and enough is left
    readonly property bool canCut: ready && spans.length > 0 && keptLength >= least && still
    readonly property bool canUndo: ready && undos.length > 0 && still
    readonly property bool canRedo: ready && redos.length > 0 && still
    // (no cut under a mark being drawn, or a save being made)
    readonly property bool still: !hand.pressed && !Instruments.soundTrimBusy
    // something to save: the ends cut, a span cut out, a fade, or the
    // level turned down, and enough left
    readonly property bool changed: (trimmed || fade || level < 0 || spans.length > 0 || taken.length > 0) && keptLength >= least
    // the end (in the file) of the last gap skipped in this round of play: a seek that
    // lands short of it, as one in a compressed file may, plays on rather
    // than seeking again
    property real passed: -1
    // the least that can be kept
    readonly property real least: Math.min(100, total)
    // a file in the way of the save, while it asks what to do
    property string clash: ""
    // SAVE OVER, while it asks whether the file itself is to be cut
    property bool asking: false
    // only a sound file is saved over: a video's sound is a file of its own
    readonly property bool own: {
        const dot = file.lastIndexOf(".");
        return dot > file.lastIndexOf("/") + 1 && Instruments.soundKinds.includes(file.slice(dot + 1).toLowerCase());
    }
    // the last file saved
    property string saved: ""
    // (the player's item goes before its status says so, as it is let go)
    readonly property bool canPlay: player.status === Loader.Ready && player.item !== null
    readonly property bool playing: canPlay && (player.item?.playing ?? false)
    // where it plays, in milliseconds of the sound closed up
    readonly property real at: canPlay ? shown(player.item?.position ?? 0) : 0
    // The playhead, in milliseconds of the file. The player says where it
    // is some ten times a second; between two of its reports the line goes
    // on by the clock (`run`), at every frame of the screen.
    property real head: 0
    // its last report, and the milliseconds since
    property real reported: 0
    property real since: 0
    // somebody can see it: the window is on a workspace on show, the
    // screens are on and unlocked
    readonly property bool seen: visible && Idle.watched && (QsWindow.window?.backingWindowVisible ?? false) && Journal.onView(Hypr.shellToplevel(QsWindow.window?.title ?? ""))
    // (for the rig)
    readonly property bool gliding: glide.running
    // why it can't play this file ("" while it can)
    readonly property string fault: canPlay ? player.item?.fault ?? "" : ""
    // the fade, in milliseconds, as the cut makes it
    readonly property real fadeLength: Math.min(500, keptLength / 4)

    signal picking

    // (the question was about the cut as it then was)
    onFadeChanged: asking = false
    onLevelChanged: {
        clash = "";
        asking = false;
    }
    // (heard at once, playing or not)
    onGainChanged: sound()
    onCutsChanged: {
        clash = "";
        asking = false;
    }
    // a start handle moved past the playhead takes a loop along. Only a
    // move does: a seek that lands a little short of the handle, as one
    // in a compressed file may, plays on from there
    onInAtChanged: if (loop && playing && !retiming && at < inAt)
        begin()

    // spans in order, those that touch as one, and none under 1 ms
    function joined(list: var): var {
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

    // `ms` of the file in the sound closed up: what was taken out has no
    // length there
    function shown(ms: real): real {
        return taken.reduce((t, c) => t - Math.max(0, Math.min(ms, c[1]) - c[0]), ms);
    }

    // and the other way. A seam is two places in the file: the one after
    // what was taken out there, or with `before` the one before it
    function inFile(ms: real, before: bool): real {
        let t = ms;
        for (const c of taken) {
            if (before ? t <= c[0] : t < c[0])
                break;
            t += c[1] - c[0];
        }
        return t;
    }

    // Another `taken`, the handles and marks staying where they are in the
    // file. A handle at a seam goes to the outer side of what comes back
    // there, so that one that was at an end is at that end again; what
    // comes back is marked, as it was before it was cut.
    function retime(next: var): void {
        const a = inFile(inAt, true), b = inFile(outAt, false);
        const marks = cuts.map(c => [inFile(Math.min(c[0], c[1]), false), inFile(Math.max(c[0], c[1]), true)]);
        for (const c of taken) {
            let from = c[0];
            for (const n of next)
                if (n[1] > from && n[0] < c[1]) {
                    marks.push([from, n[0]]);
                    from = n[1];
                }
            marks.push([from, c[1]]);
        }
        retiming = true;
        taken = next;
        inAt = shown(a);
        outAt = shown(b);
        // (a cut done again over the handles moved since)
        if (outAt - inAt < least) {
            inAt = 0;
            outAt = total;
        }
        cuts = joined(marks.map(c => [shown(c[0]), shown(c[1])]));
        retiming = false;
    }

    // CUT: the marked spans out of the sound, and its sides together
    function cut(): void {
        if (!canCut)
            return;
        const next = joined(taken.concat(spans.map(c => [inFile(c[0], false), inFile(c[1], true)])));
        undos = undos.concat([taken]);
        redos = [];
        retime(next);
    }

    function undo(): void {
        if (!canUndo)
            return;
        const next = undos[undos.length - 1];
        redos = redos.concat([taken]);
        undos = undos.slice(0, -1);
        retime(next);
    }

    function redo(): void {
        if (!canRedo)
            return;
        const next = redos[redos.length - 1];
        undos = undos.concat([taken]);
        redos = redos.slice(0, -1);
        retime(next);
    }

    // the loudest point between two places of the sound closed up, of the
    // slices either side of a seam and none taken out there
    function loudest(a: real, b: real): real {
        const slice = fileLength / peaks.length;
        const to = inFile(b, true);
        let from = inFile(a, false), v = 0;
        const upTo = end => {
            const first = Math.round(from / slice);
            const last = Math.max(first + 1, Math.round(end / slice));
            for (let j = first; j < last && j < peaks.length; j++)
                v = Math.max(v, peaks[j]);
        };
        for (const c of taken)
            if (c[0] > from && c[0] < to) {
                upTo(c[0]);
                from = c[1];
            }
        upTo(to);
        return v;
    }

    function setIn(ms: real): void {
        inAt = Math.max(0, Math.min(outAt - least, Math.round(ms)));
        clash = "";
        asking = false;
    }

    function setOut(ms: real): void {
        outAt = Math.min(total, Math.max(inAt + least, Math.round(ms)));
        clash = "";
        asking = false;
    }

    function nudge(ms: real): void {
        if (held === "in")
            setIn(inAt + ms);
        else
            setOut(outAt + ms);
    }

    function setLevel(db: real): void {
        level = db <= silence ? silence : Math.min(0, Math.round(db * 10) / 10);
    }

    // one step up or down: a dB, or three where the sound is faint and
    // one would hardly be heard (`far`, 6)
    function stepLevel(dir: int, far: bool): void {
        const step = far ? 6 : level + (dir > 0 ? 0.5 : -0.5) > -24 ? 1 : 3;
        setLevel(level + dir * step);
    }

    // the level as it is read: "-6 dB · 50%"
    function levelText(): string {
        return gain === 0 ? "SILENT" : (level === 0 ? "0" : level.toFixed(level % 1 ? 1 : 0)) + " dB · " + (gain < 0.1 ? (gain * 100).toFixed(1) : Math.round(gain * 100)) + "%";
    }

    // the player at the level and as far into the fade as it has come
    function sound(): void {
        if (!canPlay)
            return;
        const f = fadeLength, t = heard(at);
        player.item.volume = gain * (fade && f > 0 ? Math.max(0, Math.min(1, t / f, (keptLength - t) / f)) : 1);
    }

    // (the cuts undone at once are one step back)
    function reset(): void {
        if (taken.length) {
            undos = undos.concat([taken]);
            redos = [];
            taken = [];
        }
        inAt = 0;
        outAt = total;
        cuts = [];
        level = 0;
        clash = "";
        asking = false;
    }

    function stop(): void {
        if (canPlay)
            player.item.stop();
    }

    function toggle(): void {
        if (!ready || !canPlay)
            return;
        if (playing) {
            stop();
            return;
        }
        begin();
    }

    // play from the start handle (a loop's every round starts here), or
    // from the end of a span cut from there. With everything kept cut
    // out there is nothing to play: it stops (a loop with it)
    function begin(): void {
        if (!runs.length) {
            stop();
            return;
        }
        const from = runs[0][0];
        passed = from;
        // (faded in, it begins silent)
        player.item.volume = fade && fadeLength > 0 ? 0 : gain;
        player.item.play(from);
        put(from);
    }

    // over a span, to where the sound goes on
    function skip(): void {
        if (!playing)
            return;
        player.item.play(passed);
        put(passed);
    }

    // the playhead at a place, at once: play started there, or jumped there
    function put(ms: real): void {
        head = ms;
        reported = ms;
        since = 0;
    }

    // The playhead `ms` milliseconds on. It runs at the sound's own pace
    // and makes up a tenth of what it is off by at each frame, faster or
    // slower but never backwards, so a report that comes early or late
    // does not show as a jerk; only a seek moves it at once.
    function run(ms: real): void {
        // (a player that has gone quiet is waiting for the file: so does
        // the line)
        since = Math.min(400, since + ms);
        const off = reported + since - head - ms;
        let to = head + ms + (Math.abs(off) > 250 ? off : Math.max(-ms / 2, Math.min(ms / 2, off / 10)));
        // the end, and a gap the player has yet to go over, hold it: the
        // player is told a little after it has come to one
        const wall = gaps.find(c => c[1] > passed && head <= c[0] && to > c[0]);
        if (wall)
            to = wall[0];
        head = Math.min(to, playEnd);
    }

    // how far into the copy `ms` of the sound closed up is
    function heard(ms: real): real {
        return spans.reduce((t, c) => t - Math.max(0, Math.min(ms, c[1]) - c[0]), ms - inAt);
    }

    // the stretches that stay, in seconds from the start handle, for the
    // cut ([] with nothing cut out between the handles)
    function pieces(): var {
        if (runs.length === 1 && runs[0][0] === fileIn && runs[0][1] === fileOut)
            return [];
        return runs.map(r => [(r[0] - fileIn) / 1000, (r[1] - fileIn) / 1000]);
    }

    // a span drawn by a drag, added to the others (`more`) or in place of
    // them
    function mark(a: real, b: real, more: bool, base: var): void {
        cuts = (more ? base : []).concat([[Math.round(Math.min(a, b)), Math.round(Math.max(a, b))]]);
    }

    // the span at `ms` taken back out of the cut
    function unmark(ms: real): void {
        cuts = spans.filter(c => ms < c[0] || ms > c[1]);
    }

    // a loop's next round, if it still loops
    function round(): void {
        if (loop && playing)
            begin();
    }

    // `mode` as Instruments.cutSound takes it: "ask", "over", "next" or
    // "self" (the file itself, which SAVE OVER asks about first)
    function save(mode: string): void {
        if (!ready || !changed || Instruments.soundTrimBusy || (mode === "self" && !own))
            return;
        stop();
        clash = "";
        asking = false;
        saved = "";
        Instruments.cutSound(file, fileIn / 1000, (fileOut - fileIn) / 1000, fade, mode, pieces(), gain);
    }

    // the file itself was cut: what is left of it is read and played, the
    // handles at its ends, and no fade, which it now has, nor a level
    function again(): void {
        fade = false;
        level = 0;
        held = "in";
        fileLength = 0;
        peaks = [];
        note = "";
        cuts = [];
        forget();
        inAt = 0;
        outAt = 0;
        if (canPlay)
            player.item.reload();
        look();
    }

    // no cuts, and none to undo: they were the last file's
    function forget(): void {
        taken = [];
        undos = [];
        redos = [];
    }

    // the window's keys
    function key(event: var): void {
        const k = event.key, shift = event.modifiers & Qt.ShiftModifier;
        if (k === Qt.Key_S && (event.modifiers & Qt.ControlModifier))
            save("ask");
        else if (k === Qt.Key_Z && (event.modifiers & Qt.ControlModifier)) {
            if (shift)
                redo();
            else
                undo();
        } else if (k === Qt.Key_Delete)
            cut();
        else if (k === Qt.Key_Space)
            toggle();
        else if (k === Qt.Key_Tab || k === Qt.Key_Backtab)
            held = held === "in" ? "out" : "in";
        else if (k === Qt.Key_Left && ready)
            nudge(shift ? -1000 : -100);
        else if (k === Qt.Key_Right && ready)
            nudge(shift ? 1000 : 100);
        else if ((k === Qt.Key_Up || k === Qt.Key_Down) && ready)
            stepLevel(k === Qt.Key_Up ? 1 : -1, shift);
        else if (k === Qt.Key_0 && !(event.modifiers & Qt.ControlModifier) && ready)
            level = 0;
        else if (k === Qt.Key_R && ready)
            reset();
        else if (k === Qt.Key_C && !(event.modifiers & Qt.ControlModifier) && cuts.length)
            cuts = [];
        else if (k === Qt.Key_F)
            fade = !fade;
        else if (k === Qt.Key_L && canPlay)
            loop = !loop;
        else if (k === Qt.Key_Escape && (clash || asking)) {
            clash = "";
            asking = false;
        } else if (k === Qt.Key_Escape && playing)
            stop();
        else
            return;
        event.accepted = true;
    }

    // what the reader said: "F <file>", "D <seconds>", then ffmpeg's
    // lines, a peak in dB on each Peak_level one; or "FAIL <why>". `code`
    // is how it ended (ffmpeg's own exit code).
    function read(text: string, code: int): void {
        const lines = text.split("\n");
        if (lines[0] !== "F " + file)
            return;
        const fail = lines.find(l => l.startsWith("FAIL "));
        if (fail) {
            note = fail.slice(5);
            return;
        }
        if (code !== 0) {
            note = "ffmpeg couldn't read it";
            return;
        }
        const length = Number((lines.find(l => l.startsWith("D ")) ?? "").slice(2));
        if (!(length > 0)) {
            note = "Its length can't be read";
            return;
        }
        const key = "lavfi.astats.Overall.Peak_level=";
        const p = lines.filter(l => l.startsWith(key)).map(l => l.slice(key.length)).map(v => v === "-inf" ? 0 : Math.pow(10, Number(v) / 20)).map(v => isFinite(v) ? v : 0);
        const most = p.reduce((a, b) => Math.max(a, b), 0);
        peaks = most > 0 ? p.map(v => v / most) : p;
        fileLength = Math.round(length * 1000);
        inAt = 0;
        outAt = total;
    }

    // read the file's waveform; one read under way is stopped for it
    // (its ffmpeg with it), and a new one starts once it has ended
    function look(): void {
        if (reader.running || reader.left > 0) {
            reader.again = true;
            reader.running = false;
            return;
        }
        reader.again = false;
        if (!file)
            return;
        reader.left = 2;
        // (more slices than the strip has bars: what is left after a few
        // cuts is drawn as finely)
        reader.command = ["sh", "-c", reader.script, "sound-peaks", file, "4000"];
        reader.running = true;
    }

    onFileChanged: {
        stop();
        fileLength = 0;
        peaks = [];
        note = "";
        clash = "";
        asking = false;
        saved = "";
        held = "in";
        cuts = [];
        forget();
        level = 0;
        inAt = 0;
        outAt = 0;
        look();
    }

    Connections {
        target: Instruments

        // (a cut of another file, left while it was made, is not this one's)
        function onSoundTrimClash(source: string, path: string): void {
            if (source === root.file)
                root.clash = path;
        }
        function onSoundTrimDone(source: string, path: string): void {
            if (source !== root.file)
                return;
            root.saved = path;
            if (path === root.file)
                root.again();
        }
    }

    // stops at the end handle, or goes round to the start one, skips the
    // spans cut out, and fades as the cut will
    Connections {
        target: root.canPlay ? player.item : null

        function onPositionChanged(): void {
            if (!root.playing)
                return;
            // (in the file, as the gaps are)
            const pos = player.item.position;
            root.reported = pos;
            root.since = 0;
            // (only the end handle sends a loop round, once each time it
            // gets there: where a seek lands is never a reason to seek)
            if (pos >= root.playEnd) {
                if (!root.loop)
                    root.stop();
                else if (!root.rounding) {
                    root.rounding = true;
                    // (round again once this change is over: a seek from
                    // inside it would be a binding loop on the position)
                    Qt.callLater(root.round);
                }
                return;
            }
            root.rounding = false;
            // (each gap once a round, so that a seek landing short of
            // its end is not a reason to seek again)
            const over = root.gaps.find(c => pos >= c[0] && pos < c[1] && c[1] > root.passed);
            if (over) {
                root.passed = over[1];
                Qt.callLater(root.skip);
                return;
            }
            root.sound();
        }
        // the end of the file, with the end handle there: round again
        function onEnded(): void {
            if (root.loop && root.ready)
                root.begin();
        }
    }

    // (it ticks only while there is a line to move and somebody sees it)
    FrameAnimation {
        id: glide

        running: root.playing && root.seen
        // (nothing moved it while it was not seen)
        onRunningChanged: if (running)
            root.put(player.item.position)
        onTriggered: root.run(frameTime * 1000)
    }

    Loader {
        id: player

        source: "SoundTrimPlayer.qml"
        onLoaded: item.source = Qt.binding(() => root.file ? Instruments.fileUrl(root.file) : "")
    }

    Process {
        id: reader

        property bool again: false
        // what is still to come of a read: its output and its end
        property int left: 0
        property string got: ""
        property int code: -1
        function settle(): void {
            if (--left > 0)
                return;
            if (!again)
                root.read(got, code);
            else
                root.look();
        }

        // (ffmpeg takes the shell's place, so stopping the read stops it)
        readonly property string script: `
src=$1 n=$2
printf 'F %s\\n' "$src"
command -v ffprobe >/dev/null || { echo "FAIL ffmpeg isn't installed"; exit 0; }
[ -f "$src" ] || { echo "FAIL The file isn't there"; exit 0; }
info=$(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name,duration:format=duration -of default=nw=1 -i "$src" 2>/dev/null)
codec=$(printf '%s\\n' "$info" | sed -n 's/^codec_name=//p' | head -n 1)
[ -n "$codec" ] || { echo "FAIL There is no sound in it"; exit 0; }
# the sound's own length first (a video's sound can end before the video),
# then the file's
dur=$(printf '%s\\n' "$info" | sed -n 's/^duration=\\([0-9][0-9.]*\\)$/\\1/p' | head -n 1)
[ -n "$dur" ] || { echo "FAIL Its length can't be read"; exit 0; }
echo "D $dur"
size=$(awk -v d="$dur" -v n="$n" 'BEGIN { print int(d * 8000 / n) + 1 }')
exec ffmpeg -v error -nostdin -i "$src" -map 0:a:0 -af "aformat=channel_layouts=mono,aresample=8000,asetnsamples=n=$size:p=0,astats=metadata=1:reset=1:measure_overall=Peak_level:measure_perchannel=none,ametadata=print:key=lavfi.astats.Overall.Peak_level:file=/dev/stdout" -f null - 2>/dev/null`

        stdout: StdioCollector {
            onStreamFinished: {
                reader.got = text;
                reader.settle();
            }
        }
        onExited: code => {
            reader.code = code;
            reader.settle();
        }
    }

    Column {
        anchors.fill: parent
        spacing: Tokens.s(10)

        // ---- the waveform, its handles and the playhead ------------------
        Item {
            id: strip

            // (the rig's check clicks it at a time)
            objectName: "soundTrimStrip"
            readonly property real grip: Tokens.s(14)
            function at(ms: real): real {
                return root.total > 0 ? ms / root.total * width : 0;
            }

            width: parent.width - slide.width - Tokens.s(12)
            height: Math.max(Tokens.s(120), root.height - below.height - parent.spacing)

            Rectangle {
                anchors.fill: parent
                color: Colours.crust
                border.color: Colours.edge
            }
            Canvas {
                id: wave

                readonly property color tint: Colours.coolant
                // the sound's own level, behind what is left of it
                readonly property color under: Colours.alpha(Colours.coolant, 0.28)
                readonly property real gain: root.gain

                anchors.fill: parent
                anchors.margins: Tokens.s(4)
                onTintChanged: requestPaint()
                onGainChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    if (!root.peaks.length || !(root.total > 0))
                        return;
                    const step = Tokens.s(3), bar = Math.max(1, step - 1);
                    const n = Math.max(1, Math.floor(width / step));
                    const mid = height / 2;
                    for (let i = 0; i < n; i++) {
                        const v = root.loudest(i * root.total / n, (i + 1) * root.total / n);
                        if (gain < 1) {
                            const own = Math.max(1, v * height);
                            ctx.fillStyle = under;
                            ctx.fillRect(i * step, mid - own / 2, bar, own);
                        }
                        const h = Math.max(1, v * height * gain);
                        ctx.fillStyle = tint;
                        ctx.fillRect(i * step, mid - h / 2, bar, h);
                    }
                }

                Connections {
                    target: root

                    function onPeaksChanged(): void {
                        wave.requestPaint();
                    }
                    function onTotalChanged(): void {
                        wave.requestPaint();
                    }
                    function onTakenChanged(): void {
                        wave.requestPaint();
                    }
                }
            }
            Txt {
                visible: !root.ready
                anchors.centerIn: parent
                width: parent.width - Tokens.s(40)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                label: !root.note
                color: root.note ? Colours.hazard : Colours.engraving
                text: root.note || "READING THE SOUND"
            }
            // what goes
            Rectangle {
                visible: root.ready
                width: strip.at(root.inAt)
                height: parent.height
                color: Colours.alpha(Colours.crust, 0.8)
            }
            Rectangle {
                visible: root.ready
                x: strip.at(root.outAt)
                width: parent.width - x
                height: parent.height
                color: Colours.alpha(Colours.crust, 0.8)
            }
            // what stays
            Rectangle {
                visible: root.ready
                x: strip.at(root.inAt)
                width: strip.at(root.outAt) - x
                height: parent.height
                color: "transparent"
                border.color: Colours.coolant
                border.width: 2
            }
            // the seams, where a cut has closed the sound up
            Repeater {
                model: root.ready ? root.seams : []

                Rectangle {
                    required property real modelData

                    objectName: "soundTrimSeam"
                    x: Math.round(strip.at(modelData) - width / 2)
                    y: Tokens.s(1)
                    width: 2
                    height: parent.height - y * 2
                    color: Colours.hazard
                }
            }
            // the spans to cut out: dimmed as what goes, and struck through
            Repeater {
                model: root.ready ? root.spans : []

                Rectangle {
                    required property var modelData

                    x: strip.at(modelData[0])
                    width: Math.max(1, strip.at(modelData[1]) - x)
                    height: parent.height
                    color: Colours.alpha(Colours.crust, 0.7)
                    border.color: Colours.hazard
                    border.width: 1

                    Rectangle {
                        anchors.fill: parent
                        color: Colours.alpha(Colours.hazard, 0.18)
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        height: 2
                        color: Colours.hazard
                    }
                }
            }
            // the handles: the one the arrows move is lit
            Repeater {
                model: ["in", "out"]

                Rectangle {
                    required property string modelData
                    readonly property bool lit: root.held === modelData

                    visible: root.ready
                    x: strip.at(modelData === "out" ? root.outAt : root.inAt) - (modelData === "out" ? 0 : width)
                    y: -Tokens.s(3)
                    width: Tokens.s(lit ? 10 : 8)
                    height: parent.height + Tokens.s(6)
                    color: lit ? Colours.bright : Colours.coolant

                    Rectangle {
                        anchors.centerIn: parent
                        width: 2
                        height: parent.height / 3
                        color: Colours.crust
                    }
                }
            }
            // the playhead (between two pixels too: in a long sound it is
            // a while on each)
            Rectangle {
                objectName: "soundTrimHead"
                visible: root.ready && root.playing
                antialiasing: true
                x: strip.at(root.shown(root.head)) - 1
                y: -Tokens.s(5)
                width: 2
                height: parent.height + Tokens.s(10)
                color: Colours.bright
            }

            MouseArea {
                id: hand

                anchors.fill: parent
                anchors.margins: -Tokens.s(6)
                enabled: root.ready && !Instruments.soundTrimBusy
                cursorShape: Qt.PointingHandCursor

                // what the press does: "handle" (the nearer one comes to
                // it, and follows), "" (between the handles, until it is a
                // click or a drag), "span" (a drag marking a span)
                property string doing: ""
                property real pressX: 0
                property bool more: false
                // the spans there were before a drag that adds one
                property var before: []

                function ms(mx: real): real {
                    return Math.max(0, Math.min(1, (mx + anchors.margins) / strip.width)) * root.total;
                }
                function drag(mx: real): void {
                    if (root.held === "in")
                        root.setIn(ms(mx));
                    else
                        root.setOut(ms(mx));
                }
                // the nearer handle takes the press, and comes to it
                function grab(mx: real): void {
                    doing = "handle";
                    const x = mx + anchors.margins;
                    const dIn = Math.abs(x - strip.at(root.inAt)), dOut = Math.abs(x - strip.at(root.outAt));
                    root.held = dIn < dOut || (dIn === dOut && x < strip.at(root.inAt)) ? "in" : "out";
                    // (a loop plays on, and follows the handle)
                    if (!root.loop)
                        root.stop();
                    drag(mx);
                }
                function clamp(ms: real): real {
                    return Math.max(root.inAt, Math.min(root.outAt, ms));
                }
                // on a handle's grip, or outside what is kept, a press is
                // the handle's; between the handles it waits to see
                onPressed: mouse => {
                    Sounds.play("tick");
                    const x = mouse.x + anchors.margins;
                    if (x <= strip.at(root.inAt) + strip.grip / 2 || x >= strip.at(root.outAt) - strip.grip / 2) {
                        grab(mouse.x);
                        return;
                    }
                    doing = "";
                    pressX = mouse.x;
                    more = !!(mouse.modifiers & Qt.ShiftModifier);
                    before = root.cuts;
                }
                onPositionChanged: mouse => {
                    if (doing === "handle")
                        drag(mouse.x);
                    else if (doing === "span" || Math.abs(mouse.x - pressX) >= Tokens.s(4)) {
                        doing = "span";
                        root.mark(clamp(ms(pressX)), clamp(ms(mouse.x)), more, before);
                    }
                }
                // a click between the handles takes a span there back
                // out of the cut, or else brings the nearer handle there
                onReleased: mouse => {
                    if (doing === "span")
                        root.cuts = root.spans;
                    if (doing !== "") {
                        doing = "";
                        return;
                    }
                    const at = ms(mouse.x);
                    if (root.spans.some(c => at >= c[0] && at <= c[1]))
                        root.unmark(at);
                    else
                        grab(mouse.x);
                    doing = "";
                }
            }

            // ---- the level ---------------------------------------------
            SoundTrimLevel {
                id: slide

                anchors.left: parent.right
                anchors.leftMargin: Tokens.s(12)
                height: parent.height
                enabled: root.ready && !Instruments.soundTrimBusy
                level: root.level
                silence: root.silence
                onPicked: db => root.setLevel(db)
                onStepped: dir => root.stepLevel(dir, false)
            }
        }

        Column {
            id: below

            width: parent.width
            spacing: Tokens.s(10)

            // ---- the readings ------------------------------------------
            Flow {
                width: parent.width
                spacing: Tokens.s(18)

                Repeater {
                    model: [["START", root.inAt, "in"], ["END", root.outAt, "out"], ["MARKED", root.cutLength, "spans"], ["CUT OUT", root.fileLength - root.total, "taken"], ["KEPT", root.keptLength, ""], ["OF", root.total, ""], ["LEVEL", root.levelText(), "level"], ["AT", root.at, "playing"]]

                    Row {
                        id: reading

                        required property var modelData
                        readonly property string handle: modelData[2]

                        visible: (handle !== "playing" || root.playing) && (handle !== "spans" || root.spans.length > 0) && (handle !== "taken" || root.taken.length > 0)
                        spacing: Tokens.s(6)

                        Txt {
                            label: true
                            anchors.baseline: value.baseline
                            color: reading.handle === root.held ? Colours.bright : Colours.engraving
                            text: reading.modelData[0]
                        }
                        Txt {
                            id: value

                            text: !root.ready ? (reading.handle === "level" ? "--" : "--:--.-") : reading.handle === "level" ? reading.modelData[1] : Instruments.clock(reading.modelData[1])
                            color: reading.handle === "level" && root.level < 0 || reading.handle === "in" || reading.handle === "out" ? Colours.coolant : Colours.text
                            font.family: Tokens.font.mono

                            MouseArea {
                                anchors.fill: parent
                                enabled: reading.handle === "in" || reading.handle === "out"
                                onClicked: {
                                    Sounds.play("tick");
                                    root.held = reading.handle;
                                }
                            }
                        }
                    }
                }
            }

            // ---- the keys ----------------------------------------------
            Flow {
                width: parent.width
                spacing: Tokens.s(8)

                Key {
                    enabled: root.ready && root.canPlay
                    icon: root.playing ? "stop" : "play_arrow"
                    text: root.playing ? "STOP" : "PLAY"
                    onClicked: root.toggle()
                }
                Key {
                    enabled: root.canPlay
                    latch: true
                    led: true
                    lit: root.loop
                    lamp: Colours.coolant
                    text: "LOOP"
                    onClicked: root.loop = !root.loop
                }
                Key {
                    latch: true
                    led: true
                    lit: root.fade
                    lamp: Colours.coolant
                    text: "FADE"
                    onClicked: root.fade = !root.fade
                }
                Key {
                    enabled: root.trimmed || root.cuts.length > 0 || root.taken.length > 0 || root.level < 0
                    text: "RESET"
                    onClicked: root.reset()
                }
                Key {
                    enabled: root.canCut
                    text: "CUT"
                    onClicked: root.cut()
                }
                Key {
                    enabled: root.spans.length > 0
                    text: "UNMARK"
                    onClicked: root.cuts = []
                }
                Key {
                    enabled: root.canUndo
                    text: "UNDO"
                    onClicked: root.undo()
                }
                Key {
                    enabled: root.canRedo
                    text: "REDO"
                    onClicked: root.redo()
                }
                Key {
                    enabled: root.ready && root.changed && !Instruments.soundTrimBusy && !root.clash && !root.asking
                    lamp: Colours.coolant
                    text: Instruments.soundTrimBusy ? "SAVING" : "SAVE"
                    onClicked: root.save("ask")
                }
                Key {
                    visible: root.own && !root.clash && !root.asking
                    enabled: root.ready && root.changed && !Instruments.soundTrimBusy
                    lamp: Colours.hazard
                    text: "SAVE OVER"
                    onClicked: {
                        root.stop();
                        root.asking = true;
                    }
                }
                Key {
                    visible: root.asking
                    enabled: root.ready && root.changed && !Instruments.soundTrimBusy
                    lamp: Colours.hazard
                    text: "SAVE OVER IT"
                    onClicked: root.save("self")
                }
                Key {
                    visible: !!root.clash
                    lamp: Colours.hazard
                    text: "REPLACE IT"
                    onClicked: root.save("over")
                }
                Key {
                    visible: !!root.clash
                    text: "KEEP BOTH"
                    onClicked: root.save("next")
                }
                Key {
                    visible: !!root.clash || root.asking
                    text: "CANCEL"
                    onClicked: {
                        root.clash = "";
                        root.asking = false;
                    }
                }
                Key {
                    visible: !root.clash && !root.asking
                    text: "OTHER FILE"
                    onClicked: root.picking()
                }
            }

            Txt {
                width: parent.width
                wrapMode: Text.WordWrap
                label: true
                color: root.clash || root.asking ? Colours.hazard : root.saved ? Colours.coolant : Colours.engraving
                text: root.asking ? "SAVE OVER " + root.file.slice(root.file.lastIndexOf("/") + 1).toUpperCase() + " ITSELF? " + (root.trimmed || root.cuts.length > 0 || root.taken.length > 0 ? "WHAT IS CUT OFF" : "THE LEVEL IT HAS NOW") + " CAN'T BE GOT BACK" : root.clash ? root.clash.slice(root.clash.lastIndexOf("/") + 1).toUpperCase() + " IS THERE ALREADY · REPLACE IT, OR KEEP BOTH" : Instruments.soundTrimBusy && Instruments.soundCutSource !== root.file ? "STILL SAVING A CUT OF " + Instruments.soundCutSource.slice(Instruments.soundCutSource.lastIndexOf("/") + 1).toUpperCase() : root.saved ? "SAVED: " + root.saved.slice(root.saved.lastIndexOf("/") + 1).toUpperCase() : root.fault ? "CAN'T PLAY: " + root.fault.toUpperCase() : !root.canPlay && player.status === Loader.Error ? "PLAY NEEDS QT MULTIMEDIA (QT6-MULTIMEDIA, WITH ITS FFMPEG BACKEND)" : "TAB PICKS A HANDLE · ← → MOVE IT A TENTH (SHIFT: A SECOND) · DRAG BETWEEN THE HANDLES MARKS A SPAN (SHIFT: ONE MORE) · DELETE CUTS IT OUT · C UNMARKS · CTRL+Z UNDOES A CUT · ↑ ↓ THE LEVEL · SPACE PLAYS · L LOOPS · CTRL+S SAVES"
            }
        }
    }
}
