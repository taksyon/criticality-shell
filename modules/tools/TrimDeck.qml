// modules/tools/TrimDeck.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components

// The trimmer's deck (TrimWindow.qml): the video, a strip of its frames
// with a handle at each end, and the keys. What lies between the handles is
// kept and plays round; the rest is dimmed and goes. Drag a handle (the
// picture follows it), or put the playhead where you want and press I or O.
// SAVE COPY writes <name>_trim beside the video; SAVE OVER, pressed twice,
// puts it in the video's place and the original in the trash. EXACT encodes
// the video again so it begins on the very frame; without it the streams
// are copied untouched, and the start falls back to the keyframe before.
//   Space play · I/O set the ends at the playhead · ←/→ a second (Shift: a
//   tenth) · Home/End to the ends kept · R reset · Ctrl+S save a copy
Item {
    id: root

    property string file
    // milliseconds
    readonly property real total: Math.max(1, player.duration)
    property real inAt: 0
    property real outAt: 0
    readonly property bool ready: player.duration > 0 && !failed
    property bool failed: false
    readonly property bool trimmed: ready && (inAt > 0 || outAt < total)
    property bool exact: false
    property bool confirming: false
    // the least that can be kept
    readonly property real least: Math.min(200, total)
    // a new picture of the file after it has been cut over
    property int stamp: 0
    // the file has yet to be read: its length sets the handles, once
    property bool fresh: true
    // playing is what was asked for (the player stops itself at the end)
    property bool playing: false

    signal picking

    function url(path: string): string {
        return "file://" + path.split("/").map(encodeURIComponent).join("/");
    }

    function clock(ms: real): string {
        const t = Math.max(0, ms) / 1000;
        const m = Math.floor(t / 60), s = t - m * 60;
        return m + ":" + (s < 10 ? "0" : "") + s.toFixed(1);
    }

    function seek(ms: real): void {
        // short of the very end, where the player would stop
        player.position = Math.max(0, Math.min(total - 40, Math.round(ms)));
    }

    function setIn(ms: real): void {
        inAt = Math.max(0, Math.min(outAt - least, Math.round(ms)));
        confirming = false;
    }

    function setOut(ms: real): void {
        outAt = Math.min(total, Math.max(inAt + least, Math.round(ms)));
        confirming = false;
    }

    function reset(): void {
        inAt = 0;
        outAt = total;
        confirming = false;
    }

    function toggle(): void {
        if (!ready)
            return;
        if (playing) {
            playing = false;
            player.pause();
            return;
        }
        if (player.position < inAt || player.position >= outAt - 60)
            seek(inAt);
        playing = true;
        player.play();
    }

    function save(over: bool): void {
        if (!trimmed || Instruments.trimBusy)
            return;
        if (over && !confirming) {
            confirming = true;
            return;
        }
        confirming = false;
        playing = false;
        player.pause();
        Instruments.cut(file, inAt / 1000, (outAt - inAt) / 1000, exact, over);
    }

    // the window's keys
    function key(event: var): void {
        const k = event.key, shift = event.modifiers & Qt.ShiftModifier;
        if (k === Qt.Key_S && (event.modifiers & Qt.ControlModifier))
            save(false);
        else if (k === Qt.Key_Space)
            toggle();
        else if (k === Qt.Key_I)
            setIn(player.position);
        else if (k === Qt.Key_O)
            setOut(player.position);
        else if (k === Qt.Key_R)
            reset();
        else if (k === Qt.Key_Left)
            seek(player.position - (shift ? 100 : 1000));
        else if (k === Qt.Key_Right)
            seek(player.position + (shift ? 100 : 1000));
        else if (k === Qt.Key_Home)
            seek(inAt);
        else if (k === Qt.Key_End)
            seek(outAt);
        else
            return;
        event.accepted = true;
    }

    onFileChanged: {
        fresh = true;
        playing = false;
        failed = false;
        confirming = false;
        inAt = 0;
        outAt = 0;
        strip.shots = [];
    }

    Connections {
        target: Instruments

        // cut over: the file is another now, so it is read afresh
        function onTrimDone(path: string, over: bool): void {
            if (!path || !over)
                return;
            root.fresh = true;
            root.playing = false;
            root.inAt = 0;
            root.outAt = 0;
            strip.shots = [];
            root.stamp++;
        }
    }

    MediaPlayer {
        id: player

        // (the stamp only makes the address new, so the file is read again)
        source: root.file ? root.url(root.file) + (root.stamp ? "?" + root.stamp : "") : ""
        videoOutput: picture
        audioOutput: AudioOutput {
            id: sound
        }

        onDurationChanged: {
            if (player.duration <= 0 || !root.fresh)
                return;
            root.fresh = false;
            root.inAt = 0;
            root.outAt = player.duration;
            // a first frame to look at
            player.pause();
            strip.make();
        }
        onErrorOccurred: (error, text) => {
            root.failed = true;
            failNote.text = text || "The file can't be played";
        }
        // what is kept plays round
        onPositionChanged: {
            if (root.playing && player.position >= root.outAt)
                player.position = root.inAt;
        }
        onMediaStatusChanged: {
            if (player.mediaStatus === MediaPlayer.EndOfMedia) {
                player.position = root.inAt;
                if (root.playing)
                    player.play();
                else
                    player.pause();
            }
        }
    }

    Column {
        anchors.fill: parent
        spacing: Tokens.s(10)

        // ---- the picture ---------------------------------------------
        Rectangle {
            width: parent.width
            height: Math.max(Tokens.s(120), root.height - below.height - parent.spacing)
            color: Colours.crust
            border.color: Colours.edge

            VideoOutput {
                id: picture

                anchors.fill: parent
                anchors.margins: 1
                fillMode: VideoOutput.PreserveAspectFit
            }
            MouseArea {
                anchors.fill: parent
                onClicked: root.toggle()
            }
            Txt {
                id: failNote

                visible: root.failed
                anchors.centerIn: parent
                width: parent.width - Tokens.s(40)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: Colours.hazard
            }
            Txt {
                visible: !root.ready && !root.failed
                anchors.centerIn: parent
                label: true
                text: "READING THE VIDEO"
            }
            // cutting: the picture waits
            Rectangle {
                anchors.fill: parent
                visible: Instruments.trimBusy
                color: Colours.alpha(Colours.crust, 0.8)

                Txt {
                    anchors.centerIn: parent
                    color: Colours.uranium
                    font.pixelSize: Tokens.font.large
                    text: root.exact ? "ENCODING THE CUT" : "CUTTING"
                }
            }
        }

        Column {
            id: below

            width: parent.width
            spacing: Tokens.s(10)

            // ---- the strip, its handles and the playhead ---------------
            Item {
                id: strip

                // frames along the strip, and how many have been drawn
                readonly property int count: 12
                property var shots: []
                readonly property string dir: Instruments.runtimeDir + "/trim"
                readonly property real grip: Tokens.s(12)
                function at(ms: real): real {
                    return ms / root.total * width;
                }
                function make(): void {
                    shots = [];
                    framer.running = false;
                    framer.command = ["sh", "-c", `
command -v ffmpeg >/dev/null || exit 127
src=$1 dir=$2 n=$3 total=$4
mkdir -p "$dir" && rm -f -- "$dir"/frame-*.jpg
i=0
while [ $i -lt $n ]; do
    t=$(awk -v i=$i -v n=$n -v d=$total 'BEGIN { printf "%.3f", (i + 0.5) * d / n }')
    ffmpeg -v error -nostdin -y -ss "$t" -i "$src" -frames:v 1 -vf scale=-2:96 -q:v 6 "$dir/frame-$i.jpg" && echo $i
    i=$((i + 1))
done`, "trim-frames", root.file, dir, String(count), (root.total / 1000).toFixed(3)];
                    framer.running = true;
                }

                width: parent.width
                height: Tokens.s(64)

                Process {
                    id: framer

                    stdout: SplitParser {
                        onRead: line => {
                            const s = strip.shots.slice();
                            s[Number(line)] = Date.now();
                            strip.shots = s;
                        }
                    }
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
                            model: strip.count

                            Image {
                                required property int index
                                readonly property var made: strip.shots[index]

                                width: (strip.width - 2) / strip.count
                                height: strip.height - 2
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: false
                                clip: true
                                source: made ? "file://" + strip.dir + "/frame-" + index + ".jpg?" + made : ""
                            }
                        }
                    }
                }
                // what goes
                Rectangle {
                    visible: root.ready
                    width: strip.at(root.inAt)
                    height: parent.height
                    color: Colours.alpha(Colours.crust, 0.78)
                }
                Rectangle {
                    visible: root.ready
                    x: strip.at(root.outAt)
                    width: parent.width - x
                    height: parent.height
                    color: Colours.alpha(Colours.crust, 0.78)
                }
                // what stays
                Rectangle {
                    visible: root.ready
                    x: strip.at(root.inAt)
                    width: strip.at(root.outAt) - x
                    height: parent.height
                    color: "transparent"
                    border.color: Colours.uranium
                    border.width: 2
                }
                // the handles
                Repeater {
                    model: 2

                    Rectangle {
                        required property int index

                        visible: root.ready
                        x: strip.at(index ? root.outAt : root.inAt) - (index ? 0 : width)
                        y: -Tokens.s(3)
                        width: Tokens.s(8)
                        height: parent.height + Tokens.s(6)
                        color: Colours.uranium

                        Rectangle {
                            anchors.centerIn: parent
                            width: 2
                            height: parent.height / 3
                            color: Colours.crust
                        }
                    }
                }
                // the playhead
                Rectangle {
                    visible: root.ready
                    x: Math.round(strip.at(player.position)) - 1
                    y: -Tokens.s(5)
                    width: 2
                    height: parent.height + Tokens.s(10)
                    color: Colours.bright
                }

                MouseArea {
                    // "in", "out" or "seek", from where the press landed
                    property string held: ""
                    property bool wasPlaying: false

                    anchors.fill: parent
                    anchors.margins: -Tokens.s(6)
                    enabled: root.ready && !Instruments.trimBusy
                    cursorShape: Qt.PointingHandCursor

                    function ms(mx: real): real {
                        return Math.max(0, Math.min(1, (mx + anchors.margins) / strip.width)) * root.total;
                    }
                    function drag(mx: real): void {
                        const t = ms(mx);
                        if (held === "in") {
                            root.setIn(t);
                            root.seek(root.inAt);
                        } else if (held === "out") {
                            root.setOut(t);
                            root.seek(root.outAt);
                        } else {
                            root.seek(t);
                        }
                    }
                    onPressed: mouse => {
                        const x = mouse.x + anchors.margins;
                        const dIn = Math.abs(x - strip.at(root.inAt) + Tokens.s(4));
                        const dOut = Math.abs(x - strip.at(root.outAt) - Tokens.s(4));
                        held = Math.min(dIn, dOut) > strip.grip ? "seek" : dIn <= dOut ? "in" : "out";
                        wasPlaying = root.playing;
                        if (held !== "seek") {
                            root.playing = false;
                            player.pause();
                        }
                        drag(mouse.x);
                    }
                    onPositionChanged: mouse => drag(mouse.x)
                    onReleased: {
                        // back to the start of what is kept, to see the cut
                        if (held !== "seek" && wasPlaying) {
                            root.seek(root.inAt);
                            root.playing = true;
                            player.play();
                        }
                        held = "";
                    }
                }
            }

            // ---- the readings ------------------------------------------
            Flow {
                width: parent.width
                spacing: Tokens.s(18)

                Repeater {
                    model: [["AT", root.clock(player.position), Colours.bright], ["IN", root.clock(root.inAt), Colours.uranium], ["OUT", root.clock(root.outAt), Colours.uranium], ["KEPT", root.clock(root.outAt - root.inAt), Colours.text], ["CUT", root.clock(root.total - (root.outAt - root.inAt)), root.trimmed ? Colours.hazard : Colours.engraving]]

                    Row {
                        required property var modelData

                        spacing: Tokens.s(6)

                        Txt {
                            label: true
                            anchors.baseline: value.baseline
                            text: parent.modelData[0]
                        }
                        Txt {
                            id: value

                            text: root.ready ? parent.modelData[1] : "-:--.-"
                            color: parent.modelData[2]
                            font.family: Tokens.font.mono
                        }
                    }
                }
            }

            // ---- the keys ----------------------------------------------
            Flow {
                width: parent.width
                spacing: Tokens.s(8)

                Key {
                    enabled: root.ready
                    icon: root.playing ? "pause" : "play_arrow"
                    text: root.playing ? "PAUSE" : "PLAY"
                    onClicked: root.toggle()
                }
                Key {
                    enabled: root.ready
                    text: "SET IN"
                    onClicked: root.setIn(player.position)
                }
                Key {
                    enabled: root.ready
                    text: "SET OUT"
                    onClicked: root.setOut(player.position)
                }
                Key {
                    enabled: root.trimmed
                    text: "RESET"
                    onClicked: root.reset()
                }
                Key {
                    latch: true
                    led: true
                    lit: sound.muted
                    icon: sound.muted ? "volume_off" : "volume_up"
                    onClicked: sound.muted = !sound.muted
                }
                Key {
                    latch: true
                    led: true
                    lit: root.exact
                    lamp: Colours.coolant
                    text: "EXACT"
                    onClicked: root.exact = !root.exact
                }
                Key {
                    enabled: root.trimmed && !Instruments.trimBusy
                    lamp: Colours.uranium
                    text: "SAVE COPY"
                    onClicked: root.save(false)
                }
                Key {
                    enabled: root.trimmed && !Instruments.trimBusy
                    lit: root.confirming
                    lamp: Colours.hazard
                    text: root.confirming ? "CONFIRM" : "SAVE OVER"
                    onClicked: root.save(true)
                }
                Key {
                    text: "OTHER VIDEO"
                    onClicked: root.picking()
                }
            }

            Txt {
                width: parent.width
                wrapMode: Text.WordWrap
                label: true
                color: root.confirming ? Colours.hazard : Colours.engraving
                text: root.confirming ? "REPLACE " + root.file.slice(root.file.lastIndexOf("/") + 1) + "? THE ORIGINAL GOES TO THE TRASH · PRESS AGAIN" : root.exact ? "EXACT: ENCODED AGAIN, BEGINS ON THE FRAME" : "COPIED AS IT IS: THE START FALLS BACK TO THE KEYFRAME BEFORE"
            }
        }
    }
}
