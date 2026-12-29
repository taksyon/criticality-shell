// modules/tools/TrimPlayer.qml
import QtQuick
import QtMultimedia
import qs.config
import qs.services

// TRIM VIDEO's picture and sound (TrimDeck.qml): the edit played as it
// comes out, each clip cropped onto the frame, at its speed and level, over
// what is cut and from one clip into the next, round and round. There are
// two players: while one plays a stretch the other stands ready on the
// first frame of the next, and they change over there, so a cut shows no
// gap. The deck loads this by name: without Qt Multimedia only the picture
// and PLAY are missing.
Item {
    id: root

    property var edit: null
    // the files are let go, to be read again (one was cut over)
    property bool away: false
    // the clip on show by its id, and where it is, in milliseconds of its
    // file
    property int clipId: 0
    readonly property real at: front.wanted >= 0 ? front.goal : front.position
    readonly property bool playing: root.piece >= 0
    // the stretch (of edit.pieces) that is playing, -1 while none is
    property int piece: -1
    // the whole picture of the clip is shown, to crop it
    property bool cropping: false
    // why it can't be played ("" while it can)
    readonly property string fault: front.fault
    // the frame that comes out, and the clip's own picture on it, in this
    // item's px
    readonly property rect frame: Qt.rect(stage.x, stage.y, stage.width, stage.height)

    readonly property Reel front: one.leads ? one : two
    readonly property Reel back: one.leads ? two : one
    // (for the rig: the picture there is, and what is heard)
    readonly property bool shown: front.hasPicture
    readonly property real volume: front.gain
    readonly property real rate: front.speed

    function reread(): void {
        stop();
        away = true;
        Qt.callLater(() => away = false);
    }
    function clipOf(id: int): var {
        return edit?.clips.find(c => c.id === id) ?? null;
    }

    // stand still on a place
    function look(id: int, ms: real): void {
        stop();
        clipId = id;
        front.put(id, ms);
    }

    function stop(): void {
        if (piece < 0)
            return;
        turn.stop();
        silent.stop();
        piece = -1;
        front.halt();
    }

    // play from where it stands; from outside what comes out, from the next
    // place that does
    function play(): void {
        const all = edit?.pieces ?? [];
        if (!all.length)
            return;
        const i = next(all);
        start(i, holds(all[i]) ? at : all[i].from);
    }
    function holds(p: var): bool {
        return edit.clips[p.clip]?.id === clipId && at >= p.from - 1 && at < p.to - 60;
    }
    function next(all: var): int {
        const own = edit.clips.findIndex(c => c.id === clipId);
        const i = all.findIndex(p => holds(p) || p.clip > own || (p.clip === own && p.from > at));
        return i < 0 ? 0 : i;
    }

    function start(i: int, ms: real): void {
        const p = edit.pieces[i];
        const id = edit.clips[p.clip].id;
        piece = i;
        clipId = id;
        front.put(id, ms);
        front.run();
        ready();
    }
    // the other player on the first frame of the stretch after this one
    function ready(): void {
        const all = edit.pieces;
        if (!all.length)
            return;
        const p = all[(piece + 1) % all.length];
        const id = edit.clips[p.clip].id;
        if (back.clipId !== id || Math.abs(back.goal - p.from) > 0.5)
            back.put(id, p.from);
    }
    function advance(): void {
        const all = edit.pieces;
        if (piece < 0)
            return;
        if (!all.length) {
            stop();
            return;
        }
        turn.stop();
        silent.stop();
        const was = front;
        ready();
        piece = (piece + 1) % all.length;
        one.leads = !one.leads;
        clipId = front.clipId;
        front.run();
        was.halt();
        was.goal = -1;
        was.placed = -1;
        ready();
    }
    // The stretch ends between two of the player's reports, which are some
    // milliseconds apart: the rest is waited out. (Not to its very end: a
    // timer comes with the screen's next picture, and one of what is cut
    // must not be seen first.)
    function heed(): void {
        const p = edit?.pieces[piece];
        if (!p || front.wanted >= 0 || front.clipId !== edit.clips[p.clip]?.id)
            return;
        silent.stop();
        const left = (p.to - front.position) / p.speed - 40;
        if (left <= 2) {
            advance();
            return;
        }
        // (set again only for a change: each start would put it off to the
        // picture after)
        const due = Date.now() + left;
        if (!turn.running || Math.abs(due - turn.due) > 40)
            turn.until(left);
    }
    // (Qt's timers go by the clock of its animations, which after a stall,
    // as when a player opens its decoder, leaps: one of a second and a half
    // can be up in a quarter of one. So each is held to the real clock.)
    component Wait: Timer {
        property double due: 0

        function until(ms: real): void {
            due = Date.now() + ms;
            interval = Math.max(1, ms);
            restart();
        }
        onTriggered: {
            const left = due - Date.now();
            if (left > 30)
                until(left);
            else
                root.advance();
        }
    }
    Wait {
        id: turn
    }
    // A player says where it is only with a picture, and a recording of a
    // screen that stood still has none for a minute at a time: one that has
    // begun and says nothing is over when its stretch is, by the clock. The
    // first report ends this.
    function begun(): void {
        const p = edit?.pieces[piece];
        if (!p || turn.running)
            return;
        silent.until((p.to - front.position) / p.speed);
    }
    Wait {
        id: silent
    }

    // the edit changed under it: the same place, in the stretch it is in now
    Connections {
        target: root.edit

        function onPiecesChanged(): void {
            if (root.playing)
                Qt.callLater(root.follow);
        }
    }
    function follow(): void {
        if (!playing)
            return;
        const all = edit.pieces;
        if (!all.length || !clipOf(clipId)) {
            stop();
            return;
        }
        const i = next(all);
        if (holds(all[i])) {
            piece = i;
            ready();
            heed();
        } else {
            start(i, all[i].from);
        }
    }

    component Reel: Item {
        id: reel

        property bool leads: false
        // the clip in it, and the place it was last put, and that place
        // while the file is yet to be read
        property int clipId: 0
        property real goal: -1
        property real wanted: -1
        // where the player itself was told to stand for that: half a frame
        // on, or it shows the frame before (and the one a save begins with
        // is the nearest)
        property real placed: -1
        property bool going: false
        readonly property var clip: root.clipOf(clipId)
        // (a string of its own: the player starts afresh each time it is
        // given its source, the same one too, and every step of the edit
        // is another `clip`)
        readonly property string path: clip?.path ?? ""
        readonly property real speed: clip?.speed ?? 1
        readonly property real gain: clip ? root.edit.gainOf(clip) : 0
        readonly property real position: player.position === placed ? goal : player.position
        readonly property bool hasPicture: picture.sourceRect.width > 0
        property string fault: ""

        function put(id: int, ms: real): void {
            clipId = id;
            goal = ms;
            placed = -1;
            // (short of the very end, where the player would stop)
            const rate = (pane.facts?.rate ?? "30").split("/");
            wanted = Math.max(0, Math.min((clip?.length ?? 0) - 40, Math.round(ms + 500 * (rate[1] ?? 1) / rate[0])));
            settle();
        }
        function run(): void {
            going = true;
            correct();
            settle();
        }
        // A player told off just as its file ended is at the start again a
        // moment later, wherever it was put meanwhile.
        function correct(): void {
            if (wanted < 0 && placed >= 0 && player.position !== placed)
                wanted = placed;
        }
        function halt(): void {
            going = false;
            player.pause();
        }
        function settle(): void {
            if (![MediaPlayer.LoadedMedia, MediaPlayer.BufferingMedia, MediaPlayer.BufferedMedia, MediaPlayer.StalledMedia, MediaPlayer.EndOfMedia].includes(player.mediaStatus))
                return;
            const ms = wanted;
            wanted = -1;
            if (ms >= 0) {
                placed = ms;
                if (player.position !== ms)
                    player.position = ms;
            }
            if (going) {
                player.play();
                if (leads && root.playing)
                    root.begun();
            } else
                player.pause();
        }

        anchors.fill: parent
        // (seen through and not hidden: a picture that is hidden keeps the
        // frame it last showed, and would come up with that)
        opacity: leads ? 1 : 0

        MediaPlayer {
            id: player

            source: reel.path && !root.away ? Instruments.fileUrl(reel.path) : ""
            playbackRate: reel.speed
            videoOutput: picture
            audioOutput: AudioOutput {
                volume: reel.gain
            }
            onSourceChanged: reel.fault = ""
            onErrorOccurred: (error, text) => {
                reel.fault = text || "The file can't be played";
            }
            onPositionChanged: if (reel.leads && root.playing)
                root.heed()
            onPlaybackRateChanged: if (reel.leads && root.playing)
                root.heed()
            onMediaStatusChanged: {
                if (player.mediaStatus === MediaPlayer.EndOfMedia && reel.leads && root.playing && reel.wanted < 0)
                    root.advance();
                else if (player.mediaStatus === MediaPlayer.EndOfMedia && !reel.going) {
                    reel.correct();
                    reel.settle();
                } else if (reel.wanted >= 0 || (reel.going && player.mediaStatus === MediaPlayer.LoadedMedia))
                    reel.settle();
            }
        }

        // the part of the picture that stays, fitted on the frame
        Item {
            id: pane

            readonly property var facts: root.edit?.facts[reel.path] ?? null
            readonly property rect part: root.cropping || !reel.clip?.crop ? Qt.rect(0, 0, 1, 1) : Qt.rect(reel.clip.crop.x, reel.clip.crop.y, reel.clip.crop.width, reel.clip.crop.height)
            readonly property real wide: (facts?.width ?? 16) * (facts?.pixel ?? 1) * part.width
            readonly property real high: (facts?.height ?? 9) * part.height
            readonly property real k: Math.min(parent.width / wide, parent.height / high)

            anchors.centerIn: parent
            width: wide * k
            height: high * k
            clip: true

            VideoOutput {
                id: picture

                x: -pane.part.x * width
                y: -pane.part.y * height
                width: pane.width / pane.part.width
                height: pane.height / pane.part.height
                fillMode: VideoOutput.Stretch
            }
        }
    }

    Rectangle {
        id: stage

        readonly property var facts: root.edit?.facts[root.clipOf(root.clipId)?.path ?? ""] ?? null
        readonly property var plan: root.edit?.plan ?? null
        // the shape of what comes out; while cropping, of the whole picture
        readonly property real shape: root.cropping && facts ? facts.width * facts.pixel / facts.height : plan && plan.height > 0 ? plan.width / plan.height : 16 / 9

        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height * shape)
        height: Math.min(parent.height, parent.width / shape)
        // (a film's bars, whatever the scheme)
        color: "black"
        clip: true

        Reel {
            id: one

            leads: true
        }
        Reel {
            id: two

            leads: !one.leads
        }
    }
}
