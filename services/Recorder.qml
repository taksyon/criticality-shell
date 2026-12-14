pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config

// Screen recording, with wf-recorder: the focused screen, or a region picked
// with slurp, optionally with what's playing (the default output's monitor).
// Saved as Recording_<date>.mp4 in recording.directory (default
// Videos/Recordings). Hardware encoding (VA-API) is tried first when
// recording.hardware is on; if the encoder won't start, it falls back to
// software at once. Stopping sends SIGINT, so wf-recorder finishes the file.
//   criticality-shell ipc call record toggle | start | stop
Singleton {
    id: root

    // the next recording's options (the control panel's keys)
    property bool region: false
    property bool sound: false

    readonly property bool running: proc.running
    // false while the region is being picked
    property bool recording: false
    property real startedAt: 0
    property string lastFile: ""

    function start(): void {
        if (proc.running)
            return;
        recording = false;
        lastFile = "";
        proc.command = ["bash", "-c", script, "recorder", Config.recording.directory, region ? "1" : "0", sound ? "1" : "0", Config.recording.hardware ? "1" : "0", Hypr.focusedMonitor?.name ?? ""];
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
dir=$1 region=$2 sound=$3 hw=$4 output=$5
[ -n "$dir" ] || dir="$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Videos")/Recordings"
case $dir in "~"*) dir="$HOME\${dir#\\~}" ;; esac
mkdir -p "$dir" || exit 2
file="$dir/Recording_$(date +%Y-%m-%d_%H-%M-%S).mp4"
pid= stopped=0
trap 'stopped=1; [ -n "$pid" ] && kill -INT "$pid" 2>/dev/null' INT TERM
args=()
if [ "$region" = 1 ]; then
    geometry=$(slurp) || exit 3
    [ "$stopped" = 1 ] && exit 3
    args+=(-g "$geometry")
elif [ -n "$output" ]; then
    args+=(-o "$output")
fi
[ "$sound" = 1 ] && args+=(--audio=@DEFAULT_MONITOR@)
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
            if (code === 0 && root.lastFile)
                Quickshell.execDetached(["notify-send", "-a", "Criticality", "-i", "video-x-generic", "Recording saved", root.lastFile]);
            else if (code !== 3)
                Quickshell.execDetached(["notify-send", "-a", "Criticality", "-u", "critical", "Recording failed", "wf-recorder couldn't record (exit " + code + ")"]);
        }
    }

    IpcHandler {
        target: "record"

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
            }
            root.toggle();
        }
    }
}
