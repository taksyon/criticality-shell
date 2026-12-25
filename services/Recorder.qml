// services/Recorder.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config

// Screen recording, with wf-recorder: the focused screen, or a region picked
// with slurp, optionally with what's playing (the default output's monitor)
// and the microphone (the default input). wf-recorder takes one audio
// source, so with both a null sink is made for the recording and each is
// looped into it (pactl, on PipeWire's Pulse server); it's taken down when
// the recording ends.
// Saved as Recording_<date>.mp4 in recording.directory (default
// Videos/Recordings). Hardware encoding (VA-API) is tried first when
// recording.hardware is on; if the encoder won't start, it falls back to
// software at once. Stopping sends SIGINT, so wf-recorder finishes the file,
// and with recording.trimAfter the trimmer opens on it (modules/tools).
// With recording.portal a region is recorded by gpu-screen-recorder through
// the screen-share portal instead, whose picker is the shell's shutter
// (hypr/share-picker.sh): a window can be picked there, and is recorded as
// itself, wherever it goes and whatever covers it, which a rectangle of the
// screen can't be.
//   criticality-shell ipc call record toggle | start | stop
Singleton {
    id: root

    // the next recording's options (the control panel's keys)
    property bool region: false
    property bool sound: false
    property bool mic: false

    readonly property bool running: proc.running
    // false while the region is being picked
    property bool recording: false
    property real startedAt: 0
    property string lastFile: ""
    // a recording has been written
    signal saved(string file)

    function start(): void {
        if (proc.running)
            return;
        recording = false;
        lastFile = "";
        proc.command = ["bash", "-c", script, "recorder", Config.recording.directory, region ? "1" : "0", sound ? "1" : "0", mic ? "1" : "0", Config.recording.hardware ? "1" : "0", Hypr.focusedMonitor?.name ?? "", region && Config.recording.portal ? "1" : "0"];
        proc.running = true;
    }

    function stop(): void {
        if (proc.running)
            proc.signal(2);
    }

    function toggle(): void {
        if (proc.running)
            stop();
        else
            start();
    }

    readonly property string script: `
dir=$1 region=$2 sound=$3 mic=$4 hw=$5 output=$6 portal=$7
[ -n "$dir" ] || dir="$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Videos")/Recordings"
case $dir in "~"*) dir="$HOME\${dir#\\~}" ;; esac
mkdir -p "$dir" || exit 2
file="$dir/Recording_$(date +%Y-%m-%d_%H-%M-%S).mp4"
pid= stopped=0
trap 'stopped=1; [ -n "$pid" ] && kill -INT "$pid" 2>/dev/null' INT TERM
# Through the portal: its picker (the shell's, with xdph's
# custom_picker_binary) chooses a screen, a window or a region. No restored
# session, so each recording is picked afresh. gpu-screen-recorder mixes
# sources joined by |, so no sink is made. Recording has begun once the
# file has something in it; none at all means the pick was refused.
if [ "$portal" = 1 ]; then
    command -v gpu-screen-recorder >/dev/null || exit 6
    gargs=(-w portal -restore-portal-session no -k h264 -o "$file")
    if [ "$hw" = 1 ]; then gargs+=(-encoder gpu -fallback-cpu-encoding yes); else gargs+=(-encoder cpu); fi
    if [ "$sound" = 1 ] && [ "$mic" = 1 ]; then gargs+=(-a "default_output|default_input")
    elif [ "$sound" = 1 ]; then gargs+=(-a default_output)
    elif [ "$mic" = 1 ]; then gargs+=(-a default_input); fi
    gpu-screen-recorder "\${gargs[@]}" >/dev/null 2>&1 &
    pid=$!
    while kill -0 "$pid" 2>/dev/null; do
        [ -s "$file" ] && { echo REC; break; }
        sleep 0.2
    done
    while :; do
        wait "$pid"
        kill -0 "$pid" 2>/dev/null || break
    done
    [ -s "$file" ] || { rm -f -- "$file"; exit 7; }
    echo "SAVED $file"
    exit 0
fi
args=()
if [ "$region" = 1 ]; then
    # (stdin from nothing: slurp reads boxes from a stdin that isn't a
    # terminal before it shows, and the shell's pipe never ends)
    geometry=$(slurp </dev/null) || exit 3
    [ "$stopped" = 1 ] && exit 3
    args+=(-g "$geometry")
elif [ -n "$output" ]; then
    args+=(-o "$output")
fi
# the mix sink of a recording that never got to take it down
unmix() {
    pactl list short modules 2>/dev/null | awk '/sink_name=crit-rec-mix|sink=crit-rec-mix/ { print $1 }' |
        while read -r m; do pactl unload-module "$m"; done
}
if [ "$sound" = 1 ] && [ "$mic" = 1 ]; then
    unmix
    trap unmix EXIT
    out=$(pactl get-default-sink) && in=$(pactl get-default-source) || exit 5
    pactl load-module module-null-sink sink_name=crit-rec-mix \
        sink_properties="device.description=Criticality-recording priority.session=1 priority.driver=1" >/dev/null || exit 5
    for src in "$out.monitor" "$in"; do
        pactl load-module module-loopback source="$src" sink=crit-rec-mix latency_msec=20 \
            source_dont_move=true sink_dont_move=true >/dev/null || exit 5
    done
    args+=(--audio=crit-rec-mix.monitor)
elif [ "$sound" = 1 ]; then
    args+=(--audio=@DEFAULT_MONITOR@)
elif [ "$mic" = 1 ]; then
    args+=(--audio=@DEFAULT_SOURCE@)
fi
record() {
    wf-recorder "\${args[@]}" "$@" -f "$file" -y >/dev/null 2>&1 &
    pid=$!
    echo REC
    while :; do
        wait "$pid"; code=$?
        kill -0 "$pid" 2>/dev/null || break
    done
    return $code
}
began=$(date +%s)
if [ "$hw" = 1 ]; then
    record -c h264_vaapi -d /dev/dri/renderD128
    code=$?
    # the encoder wouldn't start: record in software instead
    if [ $code -ne 0 ] && [ "$stopped" = 0 ] && [ $(( $(date +%s) - began )) -lt 3 ]; then
        rm -f -- "$file"
        record
        code=$?
    fi
else
    record
    code=$?
fi
[ -s "$file" ] || exit 4
echo "SAVED $file"
`

    Process {
        id: proc

        stdout: SplitParser {
            onRead: line => {
                if (line === "REC") {
                    root.recording = true;
                    root.startedAt = Date.now();
                } else if (line.startsWith("SAVED ")) {
                    root.lastFile = line.slice(6);
                }
            }
        }
        onExited: code => {
            root.recording = false;
            if (code === 0 && root.lastFile) {
                Quickshell.execDetached(["notify-send", "-a", "Criticality", "-i", "video-x-generic", "Recording saved", root.lastFile]);
                root.saved(root.lastFile);
            }
            else if (code === 5)
                Quickshell.execDetached(["notify-send", "-a", "Criticality", "-u", "critical", "Recording failed", "Couldn't mix the sound and the microphone (pactl)"]);
            else if (code === 6)
                Quickshell.execDetached(["notify-send", "-a", "Criticality", "-u", "critical", "Recording failed", "gpu-screen-recorder isn't installed (recording.portal)"]);
            else if (code === 7)
                Quickshell.execDetached(["notify-send", "-a", "Criticality", "Nothing recorded", "The screen-share pick was refused, or gpu-screen-recorder couldn't record"]);
            else if (code !== 3)
                Quickshell.execDetached(["notify-send", "-a", "Criticality", "-u", "critical", "Recording failed", "wf-recorder couldn't record (exit " + code + ")"]);
        }
    }

    IpcHandler {
        target: "record"

        // a screen recording
        function toggle(): void {
            root.toggle();
        }
        function start(): void {
            root.start();
        }
        function stop(): void {
            root.stop();
        }
    }

    // bind with hl.dsp.global("criticality:record"); recordRegion and
    // recordSound start one with those options (or stop the one running)
    GlobalShortcut {
        appid: "criticality"
        name: "record"
        description: "Start or stop recording the focused screen"
        onPressed: {
            if (!root.running) {
                root.region = false;
                root.sound = false;
                root.mic = false;
            }
            root.toggle();
        }
    }
    GlobalShortcut {
        appid: "criticality"
        name: "recordSound"
        description: "Start or stop recording the focused screen with sound"
        onPressed: {
            if (!root.running) {
                root.region = false;
                root.sound = true;
                root.mic = false;
            }
            root.toggle();
        }
    }
    GlobalShortcut {
        appid: "criticality"
        name: "recordRegion"
        description: "Start or stop recording a region"
        onPressed: {
            if (!root.running) {
                root.region = true;
                root.sound = false;
                root.mic = false;
            }
            root.toggle();
        }
    }
}
