// modules/tools/TrimDeck.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components
import qs.modules.settings
import "Spans.js" as Spans

// TRIM VIDEO's deck (TrimWindow.qml): the edit played over the rail of its
// clips, the strip of the one in front, and the bench of keys. What lies
// between the strip's handles is kept; drag a handle (the picture follows
// it), or put the playhead where you want and press I or O. A drag between
// them marks a span to cut out, and CUT takes it out and closes the clip up
// over it, as the sound trimmer's does. The slide beside the picture is the
// clip's sound. The picture is what comes out: PLAY goes over the cuts and
// from clip to clip, at the speed, the level and the crop each has, round
// and round.
// The save writes <name>_trim or <name>_edit beside the first video and
// never over anything; SAVE OVER, pressed twice, puts it in the video's
// place and the original in the trash. A video with only its ends off is
// copied as it is; EXACT, and every other change, encodes it again.
//   Space play · ←/→ a second (Shift: a tenth) · Home/End to the ends kept ·
//   I/O set the ends · M mark from, and to · Delete cut · C unmark ·
//   Ctrl+Z, Ctrl+Shift+Z undo, redo · R reset the clip · ↑/↓ its level, 0
//   its own · V mute · [/] slower, faster · B crop · A add a clip ·
//   PgUp/PgDn the clip before, after (Ctrl: move it there) · Ctrl+S save
Item {
    id: root

    property TrimEdit edit: null
    property TrimFrames frames: null

    // the clip in front, by its id; and where the playhead is, in the
    // clip's file (the player knows; without one, where it was put)
    property int ownClip: 0
    property real ownAt: 0
    // (no type named: that would need Qt Multimedia for the deck itself)
    readonly property var screen: player.item
    readonly property int clipId: screen ? screen.clipId : ownClip
    readonly property real at: screen ? screen.at : ownAt
    readonly property int index: Math.max(0, edit.clips.findIndex(c => c.id === clipId))
    readonly property var clip: edit.clips[index] ?? null
    readonly property var facts: clip ? edit.facts[clip.path] ?? null : null
    // the clip closed up over its cuts, and the playhead there
    readonly property real total: clip ? edit.lengthOf(clip) : 0
    readonly property real head: clip ? Spans.shown(clip.taken, at) : 0
    readonly property var spans: clip ? edit.spansOf(clip) : []
    // the clip has a sound to turn down
    readonly property bool heard: facts?.sound ?? false

    readonly property bool ready: clip !== null
    // it can be changed (not under a save that is being made of it)
    readonly property bool live: ready && !VideoTrim.busy
    readonly property bool canPlay: ready && screen !== null
    readonly property bool playing: screen?.playing ?? false
    readonly property string fault: screen?.fault ?? ""

    property bool cropping: false
    // a span marked from here on, till it is marked to (-1: none)
    property real markFrom: -1
    // SAVE OVER, pressed once
    property bool confirming: false
    // only the ends are off: it need not be encoded again
    readonly property bool couldCopy: edit.plan !== null && (edit.plan.copied || (edit.out.exact && VideoTrim.plan(edit.forSave, Object.assign({}, edit.forOut, {
                exact: false
            })).copied))

    readonly property var shapes: [["free", "FREE", 0], ["16:9", "16:9", 16 / 9], ["4:3", "4:3", 4 / 3], ["1:1", "1:1", 1], ["4:5", "4:5", 4 / 5], ["9:16", "9:16", 9 / 16], ["whole", "WHOLE", 0]]

    // the list of videos: another one, or one more
    signal picking
    signal adding
    // the window's keys back to the deck
    signal takeKeys

    onClipIdChanged: {
        markFrom = -1;
        confirming = false;
    }
    onIndexChanged: Qt.callLater(keepUp)

    // stand on a place in a clip's file
    function look(id: int, ms: real): void {
        ownClip = id;
        ownAt = ms;
        screen?.look(id, ms);
    }
    // the clip at `i`, at the start of what is kept of it
    function go(i: int): void {
        const c = edit.clips[Math.max(0, Math.min(edit.clips.length - 1, i))];
        if (c)
            look(c.id, Spans.inFile(c.taken, c.inAt, false));
    }
    // the clip in front has gone (removed, undone): the one in its place
    property int lastIndex: 0
    function keepUp(): void {
        if (edit.clips.some(c => c.id === clipId))
            lastIndex = index;
        else if (edit.clips.length)
            go(lastIndex);
    }
    // a place in the clip closed up
    function seek(ms: real): void {
        const was = playing;
        look(clip.id, Spans.inFile(clip.taken, Math.max(0, Math.min(total, ms)), false));
        if (was)
            screen.play();
    }
    function step(ms: real): void {
        const to = head + ms;
        if (to > total && index < edit.clips.length - 1)
            go(index + 1);
        else if (to < 0 && index > 0) {
            const c = edit.clips[index - 1];
            look(c.id, Spans.inFile(c.taken, c.outAt, true));
        } else
            seek(to);
    }
    function toggle(): void {
        if (!canPlay)
            return;
        Sounds.play(playing ? "tape-stop" : "tape-play");
        if (playing) {
            screen.stop();
            return;
        }
        cropping = false;
        screen.play();
    }

    function mark(): void {
        if (markFrom < 0) {
            markFrom = head;
            return;
        }
        const from = Math.min(markFrom, head), to = Math.max(markFrom, head);
        markFrom = -1;
        if (to - from >= 1)
            edit.change(index, {
                cuts: Spans.within(clip.cuts.concat([[Math.round(from), Math.round(to)]]), clip.inAt, clip.outAt)
            });
    }
    function cut(): void {
        if (markFrom >= 0)
            mark();
        edit.cut(index);
    }
    function unmark(): void {
        markFrom = -1;
        if (clip.cuts.length)
            edit.change(index, {
                cuts: []
            });
    }
    function mute(): void {
        if (heard)
            edit.change(index, {
                mute: !clip.mute
            });
    }
    function setLevel(db: real): void {
        if (heard)
            edit.change(index, {
                level: db <= edit.silence ? edit.silence : Math.min(0, Math.round(db * 10) / 10),
                mute: false
            }, "level");
    }
    // one step up or down: a dB, or three where the sound is faint and one
    // would hardly be heard (`far`, 6)
    function stepLevel(dir: int, far: bool): void {
        const step = far ? 6 : clip.level + (dir > 0 ? 0.5 : -0.5) > -24 ? 1 : 3;
        setLevel(clip.level + dir * step);
    }
    function levelText(c: var): string {
        const gain = edit.gainOf(c);
        return gain === 0 ? "SILENT" : (c.level === 0 ? "0" : c.level.toFixed(c.level % 1 ? 1 : 0)) + " dB · " + (gain < 0.1 ? (gain * 100).toFixed(1) : Math.round(gain * 100)) + "%";
    }
    function stepSpeed(dir: int): void {
        const all = edit.speeds;
        edit.change(index, {
            speed: all[Math.max(0, Math.min(all.length - 1, all.indexOf(clip.speed) + dir))]
        });
    }

    function crop(): void {
        cropping = !cropping;
        if (cropping)
            screen?.stop();
    }
    function cropText(c: var): string {
        const f = edit.facts[c.path];
        return f ? Math.round(f.width * c.crop.width / 2) * 2 + "×" + Math.round(f.height * c.crop.height / 2) * 2 : "";
    }
    function setCrop(r: rect): void {
        const whole = r.width > 0.995 && r.height > 0.995;
        edit.change(index, {
            crop: whole ? null : {
                x: r.x,
                y: r.y,
                width: r.width,
                height: r.height
            }
        }, "crop");
    }
    function shape(name: string): void {
        const ratio = shapes.find(s => s[0] === name)[2];
        edit.hold();
        edit.change(index, {
            shape: name === "whole" ? "free" : name
        });
        if (name === "whole")
            setCrop(Qt.rect(0, 0, 1, 1));
        else if (ratio > 0)
            setCrop(cropper.largest(ratio));
        edit.letGo();
    }

    function save(over: bool): void {
        if (!live || !edit.canSave || (over && edit.clips.length !== 1))
            return;
        if (over && !confirming) {
            confirming = true;
            return;
        }
        confirming = false;
        edit.trouble = "";
        screen?.stop();
        VideoTrim.save(edit.forSave, edit.forOut, over);
    }

    // the window's keys
    function key(event: var): void {
        const k = event.key, shift = !!(event.modifiers & Qt.ShiftModifier), ctrl = !!(event.modifiers & Qt.ControlModifier);
        if (!ready || (event.modifiers & (Qt.AltModifier | Qt.MetaModifier)))
            return;
        if (k === Qt.Key_Space && !ctrl)
            toggle();
        else if (k === Qt.Key_Escape && confirming)
            confirming = false;
        else if (k === Qt.Key_Escape && cropping)
            cropping = false;
        else if (k === Qt.Key_Escape && markFrom >= 0)
            markFrom = -1;
        else if (k === Qt.Key_PageUp && !ctrl)
            go(index - 1);
        else if (k === Qt.Key_PageDown && !ctrl)
            go(index + 1);
        else if (k === Qt.Key_Home)
            seek(clip.inAt);
        else if (k === Qt.Key_End)
            seek(clip.outAt);
        else if (!live)
            return;
        else if (cropping && clip.crop && [Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down].includes(k)) {
            const by = shift ? 20 : 2;
            const dx = (k === Qt.Key_Left ? -by : k === Qt.Key_Right ? by : 0) / facts.width, dy = (k === Qt.Key_Up ? -by : k === Qt.Key_Down ? by : 0) / facts.height;
            setCrop(cropper.dragged(cropper.part, "", dx, dy));
        } else if (k === Qt.Key_Left)
            step(shift ? -100 : -1000);
        else if (k === Qt.Key_Right)
            step(shift ? 100 : 1000);
        else if (k === Qt.Key_Up || k === Qt.Key_Down)
            stepLevel(k === Qt.Key_Up ? 1 : -1, shift);
        else if (k === Qt.Key_S && ctrl)
            save(false);
        else if (k === Qt.Key_Z && ctrl) {
            if (shift)
                edit.redo();
            else
                edit.undo();
        } else if (k === Qt.Key_PageUp)
            edit.move(index, index - 1);
        else if (k === Qt.Key_PageDown)
            edit.move(index, index + 1);
        else if (ctrl)
            return;
        else if (k === Qt.Key_I)
            edit.setIn(index, head);
        else if (k === Qt.Key_O)
            edit.setEnd(index, head);
        else if (k === Qt.Key_M)
            mark();
        else if (k === Qt.Key_Delete)
            cut();
        else if (k === Qt.Key_C)
            unmark();
        else if (k === Qt.Key_R)
            edit.reset(index);
        else if (k === Qt.Key_0)
            setLevel(0);
        else if (k === Qt.Key_V)
            mute();
        else if (k === Qt.Key_BracketLeft)
            stepSpeed(-1);
        else if (k === Qt.Key_BracketRight)
            stepSpeed(1);
        else if (k === Qt.Key_B)
            crop();
        else if (k === Qt.Key_A)
            adding();
        else
            return;
        event.accepted = true;
    }

    Component.onCompleted: go(0)
    onVisibleChanged: if (!visible)
        screen?.stop()

    Connections {
        target: root.edit

        // (what was asked, and what a save came to, was of the edit as it
        // then was)
        function onStateChanged(): void {
            root.confirming = false;
            if (!VideoTrim.busy && !root.edit.rereading)
                VideoTrim.last = null;
        }
        function onClipsChanged(): void {
            Qt.callLater(root.keepUp);
        }
        function onAdded(i: int): void {
            root.go(i);
        }
        function onTurned(): void {
            root.markFrom = -1;
        }
    }
    // cut over: the file is another now, so it is read afresh
    Connections {
        target: VideoTrim

        function onSaved(source: string, path: string, over: bool): void {
            if (!over)
                return;
            root.frames.forget(source);
            root.edit.forget(source);
            if (!root.edit.clips.some(c => c.path === source))
                return;
            root.edit.again(source);
            root.screen?.reread();
        }
    }

    // what the picture keeps of a window too low for all of it, where the
    // bench scrolls
    readonly property real leastPicture: Math.max(Tokens.s(96), Math.min(Tokens.s(120), height * 0.3))

    // ---- the picture, and the clip's sound beside it ----------------------
    Item {
        id: top

        width: parent.width
        height: Math.max(root.leastPicture, root.height - below.height - Tokens.s(10))

        Rectangle {
            id: board

            width: parent.width - slide.width - Tokens.s(12)
            height: parent.height
            color: Colours.crust
            border.color: Colours.edge

            Loader {
                id: player

                anchors.fill: parent
                anchors.margins: 1
                source: "TrimPlayer.qml"
                onLoaded: {
                    item.edit = Qt.binding(() => root.edit);
                    item.cropping = Qt.binding(() => root.cropping);
                    if (root.ownClip)
                        item.look(root.ownClip, root.ownAt);
                }
            }
            Txt {
                visible: player.status === Loader.Error
                anchors.centerIn: parent
                width: parent.width - Tokens.s(40)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: Colours.hazard
                text: "The video can't be shown or played without Qt Multimedia (qt6-multimedia, with its FFmpeg backend). It can still be cut and saved."
            }
            MouseArea {
                anchors.fill: parent
                enabled: !root.cropping
                onClicked: root.toggle()
            }
            TrimCrop {
                id: cropper

                visible: root.cropping
                enabled: root.live
                x: (root.screen?.frame.x ?? 0) + player.x
                y: (root.screen?.frame.y ?? 0) + player.y
                width: root.screen?.frame.width ?? 0
                height: root.screen?.frame.height ?? 0
                part: root.clip?.crop ? Qt.rect(root.clip.crop.x, root.clip.crop.y, root.clip.crop.width, root.clip.crop.height) : Qt.rect(0, 0, 1, 1)
                shape: root.shapes.find(s => s[0] === root.clip?.shape)?.[2] ?? 0
                pictureShape: root.facts ? root.facts.width * root.facts.pixel / root.facts.height : 16 / 9
                onHeld: root.edit.hold()
                onPicked: part => root.setCrop(part)
                onLetGo: root.edit.letGo()
            }
            // saving: the picture waits
            Rectangle {
                anchors.fill: parent
                visible: VideoTrim.busy
                color: Colours.alpha(Colours.crust, 0.8)

                Txt {
                    anchors.centerIn: parent
                    color: Colours.uranium
                    font.pixelSize: Tokens.font.large
                    text: VideoTrim.copying ? "CUTTING" : "ENCODING"
                }
            }
        }
        SoundTrimLevel {
            id: slide

            objectName: "trimLevel"
            anchors.right: parent.right
            height: parent.height
            enabled: root.live && root.heard
            level: !root.heard || root.clip?.mute ? root.edit.silence : root.clip?.level ?? 0
            silence: root.edit.silence
            onPicked: db => root.setLevel(db)
            onStepped: dir => root.stepLevel(dir, false)
        }
    }

    Column {
        id: below

        anchors.bottom: parent.bottom
        width: parent.width
        spacing: Tokens.s(10)

        // ---- the clips, once there are two -------------------------------
        Item {
            id: shelf

            readonly property bool out: root.edit.clips.length > 1
            // (what is in it comes up with its edge)
            height: out ? rail.implicitHeight : 0
            visible: height > 0
            width: parent.width
            clip: true
            onOutChanged: Sounds.move(out ? Sounds.pick("clip-rail-out", "slide") : Sounds.pick("clip-rail-in", "slide"))

            Behavior on height {
                enabled: root.visible

                Anim {}
            }

            TrimRail {
                id: rail

                y: parent.height - height
                width: parent.width - clipKeys.width - Tokens.s(8)
                height: implicitHeight
                edit: root.edit
                frames: root.frames
                clipId: root.clipId
                live: root.live
                onPicked: id => {
                    const i = root.edit.clips.findIndex(c => c.id === id);
                    if (id !== root.clipId)
                        root.go(i);
                }
            }
            Row {
                id: clipKeys

                anchors.right: parent.right
                y: rail.y + (rail.height - height) / 2
                spacing: Tokens.s(6)

                Key {
                    enabled: root.live && root.index > 0
                    icon: "arrow_back"
                    tip: "This clip one place earlier (Ctrl+PgUp)"
                    onClicked: root.edit.move(root.index, root.index - 1)
                }
                Key {
                    enabled: root.live && root.index < root.edit.clips.length - 1
                    icon: "arrow_forward"
                    tip: "This clip one place later (Ctrl+PgDn)"
                    onClicked: root.edit.move(root.index, root.index + 1)
                }
                Key {
                    enabled: root.live
                    icon: "add"
                    tip: "One more clip, after this one (A)"
                    onClicked: root.adding()
                }
                Key {
                    enabled: root.live
                    icon: "delete"
                    tip: "This clip out of the edit. Its file stays"
                    onClicked: root.edit.remove(root.index)
                }
            }
        }

        // ---- the strip of the clip in front ------------------------------
        CutStrip {
            id: strip

            property var before: []

            mark: "trim"
            seeks: true
            tint: Colours.uranium
            ready: root.ready
            live: root.live
            total: root.total
            inAt: root.clip?.inAt ?? 0
            outAt: root.clip?.outAt ?? 0
            // (a span being marked from the keys goes with the playhead)
            spans: root.markFrom >= 0 ? Spans.within((root.clip?.cuts ?? []).concat([[root.markFrom, root.head]]), inAt, outAt) : root.spans
            seams: root.clip ? Spans.seams(root.clip.taken, root.total) : []
            head: root.head
            headShown: true
            width: parent.width
            height: Tokens.s(64)
            onTaken: what => {
                if (what === "seek")
                    return;
                before = root.clip.cuts;
                root.markFrom = -1;
                root.screen?.stop();
                root.edit.hold();
            }
            // (the picture goes with the hand)
            onHandled: (which, ms) => {
                if (which === "in")
                    root.edit.setIn(root.index, ms);
                else
                    root.edit.setEnd(root.index, ms);
                root.look(root.clip.id, Spans.inFile(root.clip.taken, which === "in" ? root.clip.inAt : root.clip.outAt, which !== "in"));
            }
            onMarked: (from, to, more) => {
                root.edit.change(root.index, {
                    cuts: (more ? before : []).concat([[Math.round(Math.min(from, to)), Math.round(Math.max(from, to))]])
                });
                root.look(root.clip.id, Spans.inFile(root.clip.taken, to, false));
            }
            onUnmarked: ms => {
                root.edit.change(root.index, {
                    cuts: root.spans.filter(c => ms < c[0] || ms > c[1])
                });
            }
            onSought: ms => root.seek(ms)
            onReleased: what => {
                if (what === "seek")
                    return;
                if (what === "span")
                    root.edit.change(root.index, {
                        cuts: root.spans
                    });
                root.edit.letGo();
            }

            Rectangle {
                anchors.fill: parent
                color: Colours.crust
                border.color: Colours.edge
                clip: true

                Row {
                    anchors.fill: parent
                    anchors.margins: 1

                    Repeater {
                        id: slots

                        // (each about as wide as a video is, whatever the
                        // window's width)
                        model: Math.max(6, Math.min(24, Math.round(strip.width / (strip.height * 1.6))))

                        Image {
                            required property int index

                            width: (strip.width - 2) / slots.count
                            height: strip.height - 2
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                            clip: true
                            source: root.clip && root.frames ? root.frames.shot(root.clip.path, Spans.inFile(root.clip.taken, (index + 0.5) / slots.count * root.total, false)) : ""
                        }
                    }
                }
            }
        }

        // ---- the bench, which scrolls in a window too low for it ----------
        Flickable {
            id: shelfOfKeys

            Coast {
                target: shelfOfKeys
            }

            width: parent.width
            height: Math.max(Tokens.s(60), Math.min(contentHeight, root.height - root.leastPicture - Tokens.s(64) - (shelf.visible ? shelf.height + parent.spacing : 0) - Tokens.s(10) * 2))
            clip: contentHeight > height + 1
            boundsBehavior: Flickable.StopAtBounds
            contentHeight: bench.implicitHeight
            T.ScrollBar.vertical: SetScrollBar {}

            TrimBench {
                id: bench

                width: shelfOfKeys.width - (shelfOfKeys.clip ? Tokens.t(16) : 0)
                deck: root
            }
        }
    }
}
