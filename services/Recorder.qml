// services/Recorder.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config

// Screen recording, with wf-recorder: the focused screen, or a region picked
// with slurp (one window: gpu-screen-recorder, below), optionally with
// what's playing (the default output's monitor) and the microphone (the
// default input). wf-recorder takes one audio source, so with both a null
// sink is made for the recording and each is looped into it (pactl, on
// PipeWire's Pulse server); it's taken down when the recording ends.
// A single window is picked in the window switcher (ShellState.pickWindow)
// and recorded by gpu-screen-recorder through the screen-share portal
// (xdg-desktop-portal-hyprland), which follows that window alone: the
// window's address is left in $XDG_RUNTIME_DIR/criticality-share-pick for
// the portal's picker, hypr/share-picker.sh (crit-share-picker), to answer
// with. Without that picker set up, the portal asks with its own.
// Saved as Recording_<date>.mp4 in recording.directory (default
// Videos/Recordings). Hardware encoding (VA-API) is tried first when
// recording.hardware is on; if the encoder won't start, it falls back to
// software at once. Stopping sends SIGINT, so wf-recorder finishes the file,
// and with recording.trimAfter the trimmer opens on it (modules/tools).
//   criticality-shell ipc call record toggle | start | stop | window
Singleton {
    id: root

    // the next recording's options (the control panel's keys)
    property bool region: false
    // a window picked in the switcher (over region)
    property bool window: false
    property bool sound: false
    property bool mic: false

    readonly property bool running: proc.running || picking
    // the switcher is up for the window to record
    property bool picking: false
    // false while the region or the window is being picked
    property bool recording: false
    property real startedAt: 0
    property string lastFile: ""
    // why the last recording failed ("" when it didn't)
    property string failure: ""
    // a recording has been written
    signal saved(string file)

    function start(): void {
        if (running)
            return;
        recording = false;
        lastFile = "";
        failure = "";
        if (window) {
            picking = true;
            ShellState.pickWindow("record");
            return;
        }
        launch("");
    }

    // the recording itself; `address` the window's ("" a screen or region)
    function launch(address: string): void {
        proc.command = ["bash", "-c", script, "recorder", Config.recording.directory, region ? "1" : "0", sound ? "1" : "0", mic ? "1" : "0", Config.recording.hardware ? "1" : "0", Hypr.focusedMonitor?.name ?? "", address];
        proc.running = true;
    }

    function stop(): void {
        if (picking) {
            picking = false;
            ShellState.switcherOpen = false;
        } else if (proc.running)
            proc.signal(2);
    }

    function toggle(): void {
        if (running)
            stop();
        else
            start();
    }

    readonly property string script: `
dir=$1 region=$2 sound=$3 mic=$4 hw=$5 output=$6 window=$7
[ -n "$dir" ] || dir="$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Videos")/Recordings"
case $dir in "~"*) dir="$HOME\${dir#\\~}" ;; esac
mkdir -p "$dir" || exit 2
file="$dir/Recording_$(date +%Y-%m-%d_%H-%M-%S).mp4"
pid= stopped=0
trap 'stopped=1; [ -n "$pid" ] && kill -INT "$pid" 2>/dev/null' INT TERM
record() {
    "$@" >/dev/null 2>&1 &
    pid=$!
    echo REC
    while :; do
        wait "$pid"; code=$?
        kill -0 "$pid" 2>/dev/null || break
    done
    return $code
}
if [ -n "$window" ]; then
    # one window: gpu-screen-recorder asks the screen-share portal, whose
    # picker (hypr/share-picker.sh) takes the window from this file
    command -v gpu-screen-recorder >/dev/null || exit 6
    pick="\${XDG_RUNTIME_DIR:-/tmp}/criticality-share-pick"
    printf '%s\\n' "$window" >"$pick" || exit 2
    trap 'rm -f -- "$pick"' EXIT
    args=(-w portal -c mp4 -f 60)
    if [ "$sound" = 1 ] && [ "$mic" = 1 ]; then
        args+=(-a "default_output|default_input")
    elif [ "$sound" = 1 ]; then
        args+=(-a default_output)
    elif [ "$mic" = 1 ]; then
        args+=(-a default_input)
    fi
    [ "$hw" = 1 ] || args+=(-encoder cpu)
    record gpu-screen-recorder "\${args[@]}" -o "$file"
    code=$?
    [ $code -eq 127 ] && exit 6
    [ -s "$file" ] || exit 7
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
began=$(date +%s)
if [ "$hw" = 1 ]; then
    record wf-recorder "\${args[@]}" -c h264_vaapi -d /dev/dri/renderD128 -f "$file" -y
    code=$?
    # the encoder wouldn't start: record in software instead
    if [ $code -ne 0 ] && [ "$stopped" = 0 ] && [ $(( $(date +%s) - began )) -lt 3 ]; then
        rm -f -- "$file"
        record wf-recorder "\${args[@]}" -f "$file" -y
        code=$?
    fi
else
    record wf-recorder "\${args[@]}" -f "$file" -y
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
                return;
            }
            if (code === 3)
                return;
            root.failure = code === 5 ? "Couldn't mix the sound and the microphone (pactl)" : code === 6 ? "Recording a window needs gpu-screen-recorder, which isn't installed" : code === 7 ? "gpu-screen-recorder couldn't record the window through the screen-share portal" : "wf-recorder couldn't record (exit " + code + ")";
            Quickshell.execDetached(["notify-send", "-a", "Criticality", "-u", "critical", "Recording failed", root.failure]);
        }
    }

    Connections {
        target: ShellState

        function onWindowPicked(purpose: string, address: string): void {
            if (purpose === "record" && root.picking) {
                root.picking = false;
                root.launch(address);
            }
        }
        function onWindowPickCancelled(purpose: string): void {
            if (purpose === "record")
                root.picking = false;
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
        // pick a window in the switcher and record it alone (through the
        // screen-share portal), or stop the recording running
        function window(): void {
            if (!root.running) {
                root.region = false;
                root.window = true;
            }
            root.toggle();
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
                root.window = false;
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
                root.window = false;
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
                root.window = false;
                root.sound = false;
                root.mic = false;
            }
            root.toggle();
        }
    }
    GlobalShortcut {
        appid: "criticality"
        name: "recordWindow"
        description: "Start or stop recording a window picked in the switcher"
        onPressed: {
            if (!root.running) {
                root.region = false;
                root.window = true;
                root.sound = false;
                root.mic = false;
            }
            root.toggle();
        }
    }
}
