// services/Sounds.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.UPower
import Criticality
import qs.config

// The panel sounds (assets/sounds, made by tools/gen-sounds.py): everything
// that makes a noise calls play() here with a sound's name. Config.sounds
// turns them off, down, or leaves some out.
//
// Config.sounds.source says whose sounds are heard, the shell's or the
// desktop's ("system": the sound theme's event sounds). The shell's stand
// the desktop's down: GTK's are turned off (org.gnome.desktop.sound
// event-sounds), and $XDG_RUNTIME_DIR/criticality-sounds says who has the
// floor and this shell's pid ("shell 1234"), for scripts that play event
// sounds to check. With "system" the shell is silent.
//
// With the floor, the shell also rings the terminal bell: Hyprland says
// when an app rings (its `bell` event) and is told not to play its own
// (misc.bell_sound, over `hyprctl eval`; what it was set to is kept in a
// Lua global and put back with "system"). And it watches udev for USB
// devices coming and going (`udevadm monitor`).
//
// Config.sounds.own puts a file of the user's own in place of one sound:
// each is made into a WAV under $XDG_STATE_HOME/criticality/sounds-own by
// ffmpeg (again only when the file or the choice changes), and that board
// is asked first.
//
// Nothing sounds for the first moments after the shell starts, while every
// service reports its state as if it had just changed.
//
// An app process (config/Role.qml) plays its own keys and strokes here by
// the same settings; all that listens, claims or is asked is the core's.
Singleton {
    id: root

    readonly property bool system: Config.sounds.source === "system"
    readonly property bool on: Config.sounds.enabled && Config.sounds.volume > 0 && !system

    //@ if env("CRITICALITY_ROLE") !== "app"
    function claim(): void {
        floor.setText(`${system ? "system" : "shell"} ${Quickshell.processId}\n`);
        Quickshell.execDetached(["sh", "-c", "command -v gsettings >/dev/null && gsettings set org.gnome.desktop.sound event-sounds \"$1\" 2>/dev/null", "sh", system ? "true" : "false"]);
    }

    onSystemChanged: {
        claim();
        applyBell();
    }

    // Hyprland's own bell stands down while the shell rings it
    function applyBell(): void {
        if (!Hypr.available || !Hyprland.usingLua)
            return;
        Quickshell.execDetached(["hyprctl", "eval", system ? "if _G.criticalityBell ~= nil then hl.config({ misc = { bell_sound = _G.criticalityBell } }); _G.criticalityBell = nil end" : "if _G.criticalityBell == nil then _G.criticalityBell = hl.get_config(\"misc.bell_sound\") end; hl.config({ misc = { bell_sound = \"none\" } })"]);
    }

    Connections {
        target: Hypr.available ? Hyprland : null

        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "bell")
                root.play("bell");
            else
            // a special workspace shown or put away: a detent, as for the
            // numbered ones below
            if (event.name === "activespecial")
                Qt.callLater(root.detent);
            else if (event.name === "configreloaded" && !root.system)
                root.applyBell();
        }
    }

    // USB devices: the external ones only (not the root hubs, nor what the
    // firmware marks as built in: webcam, fingerprint reader, Bluetooth).
    // A device that has gone has no attributes left to tell by, so the
    // script names the external ones as they come and this keeps the list.
    property var usbExternal: ({})
    property real usbQuietUntil: 0
    property real usbLast: 0

    function usbEvent(line: string): void {
        const [what, path] = line.split(" ");
        if (!path)
            return;
        const known = usbExternal[path] === true;
        if (what === "remove")
            delete usbExternal[path];
        else
            usbExternal[path] = true;
        if (what === "have" || (what === "remove" && !known))
            return;
        // a hub brings several at once, and waking re-enumerates them all
        const now = Date.now();
        if (now < usbQuietUntil || now - usbLast < 1500)
            return;
        usbLast = now;
        play(what === "add" ? "usb-in" : "usb-out");
    }

    Process {
        running: root.on
        // (the trap: stopping this must take udevadm with it)
        command: ["setpriv", "--pdeathsig", "TERM", "sh", "-c", "command -v udevadm >/dev/null || exit 0; " + "ext() { case ${1##*/} in usb*) return 1;; esac; [ \"$(cat \"/sys$1/removable\" 2>/dev/null)\" != fixed ]; }; " + "for d in /sys/bus/usb/devices/*; do case ${d##*/} in *:*) continue;; esac; p=$(readlink -f \"$d\"); p=${p#/sys}; ext \"$p\" && echo \"have $p\"; done; " + "setpriv --pdeathsig TERM udevadm monitor --udev --subsystem-match=usb/usb_device | while read -r _ _ action path _; do case $action in add) ext \"$path\" && echo \"add $path\";; remove) echo \"remove $path\";; esac; done & " + "trap 'pkill -P $$' TERM; wait"]
        stdout: SplitParser {
            onRead: line => root.usbEvent(line)
        }
    }

    LogindSession {
        onPrepareForSleep: sleeping => root.usbQuietUntil = sleeping ? Infinity : Date.now() + 6000
    }

    FileView {
        id: floor

        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/criticality-sounds"
        printErrors: false
        blockLoading: true
    }
    //@ endif

    // (in an app there is no start to keep quiet for)
    property bool armed: Role.app
    // motion sounds are cut to the strokes' lengths; with animations off
    // there is no stroke to go with
    readonly property bool moving: Tokens.anim.speed > 0

    // Config.sounds.speed: the playback rate of every sound. With
    // Config.sounds.followAnimation they keep step with the strokes instead:
    // animation time is a duration (2 is twice as slow), so its inverse;
    // with animations off there is no stroke to follow
    readonly property real speed: Config.sounds.followAnimation && Tokens.anim.speed > 0 ? Math.max(0.25, Math.min(4, 1 / Tokens.anim.speed)) : Config.sounds.speed

    function allowed(name: string): bool {
        // ("" is what pick() gives where nothing is to be heard)
        if (!name || !on || !armed)
            return false;
        for (const m of Config.sounds.muted)
            if (m && name.startsWith(m))
                return false;
        return true;
    }

    // the user's own file of that name, if they keep any (sounds.own can
    // be anything in a file written by hand, null too)
    function board(name: string): SoundBoard {
        if (mapped.directory && Config.sounds.own?.[name] && mapped.has(name))
            return mapped;
        return own.directory && own.has(name) ? own : bundled;
    }

    // ---- a file of the user's own per sound (Config.sounds.own) ----------

    readonly property string mappedDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality/sounds-own"
    // the names whose file ffmpeg could not read: the bundled sound plays
    property var unreadable: []
    // names are plain words: they become file names
    readonly property var mapping: {
        const m = Config.sounds.own;
        const out = [];
        if (m && typeof m === "object")
            for (const k of Object.keys(m).sort())
                if (/^[a-z0-9][a-z0-9-]*$/.test(k) && typeof m[k] === "string" && m[k].trim())
                    out.push([k, whole(m[k].trim())]);
        return out;
    }
    onMappingChanged: makeOwn.restart()
    // a file with no directory to it is one of the shell's own sounds
    // ("alarm.wav"), wherever this build keeps them
    function whole(file: string): string {
        return /^[a-z0-9][a-z0-9-]*\.wav$/.test(file) ? Assets.dir + "/sounds/" + file : file;
    }

    // what stands for that sound now: "own" (Config.sounds.own), "directory"
    // (sounds.directory) or "bundled"
    function standing(name: string): string {
        const b = board(name);
        return b === mapped ? "own" : b === own ? "directory" : "bundled";
    }

    // the user's sounds directory has one of that name
    function inDirectory(name: string): bool {
        return !!own.directory && own.has(name);
    }

    // the file it has with none chosen for it: the sounds directory's, else
    // the shell's own by its name; "" for none. (Asking the directory reads
    // the sound in, to stay: ask for what is on show, not for them all.)
    function usual(name: string): string {
        void made;
        if (inDirectory(name))
            return Config.sounds.directory.replace(/\/+$/, "") + "/" + name + ".wav";
        return played.includes(name) ? name + ".wav" : "";
    }

    // played to hear it, from the settings: muted names and the quiet
    // spell at start do not hold it back, the switch and the volume do
    function audition(name: string): void {
        if (on)
            board(name).play(name, 1, 0, true);
    }

    Timer {
        id: makeOwn

        // (an app reads what the core has made of them by then)
        interval: Role.app ? 5000 : 300
        onTriggered: {
            if (Role.app) {
                mapped.directory = "";
                mapped.directory = root.mappedDir;
                return;
            }
            converter.running = false;
            converter.command = ["sh", "-c", root.convertScript, "sh", root.mappedDir].concat(...root.mapping);
            converter.running = true;
        }
    }

    // each pair "name file": made again only when the WAV is older than the
    // file or was made from another; the WAVs of names no longer mapped go.
    // Prints the names that could not be made
    readonly property string convertScript: `
dir=$1
shift
[ $# -gt 0 ] || [ -d "$dir" ] || exit 0
mkdir -p "$dir" || exit 1
keep=" "
while [ $# -ge 2 ]; do
    n=$1 src=$2
    shift 2
    keep="$keep$n "
    case $src in "~"/*) src=$HOME/\${src#"~/"} ;; esac
    d=$dir/$n.wav
    if [ -f "$d" ] && [ "$(cat "$d.from" 2>/dev/null)" = "$src" ] && [ "$d" -nt "$src" ]; then
        continue
    fi
    if [ -f "$src" ] && ffmpeg -nostdin -loglevel error -y -i "file:$src" -t 30 -vn -ac 1 -ar 48000 -c:a pcm_s16le -f wav "$d.part" </dev/null; then
        mv -f "$d.part" "$d" && printf %s "$src" >"$d.from"
    else
        rm -f "$d.part" "$d" "$d.from"
        echo "$n"
    fi
done
for f in "$dir"/*.wav; do
    [ -e "$f" ] || continue
    n=\${f##*/}
    n=\${n%.wav}
    case $keep in *" $n "*) ;; *) rm -f "$f" "$f.from" ;; esac
done
`

    Process {
        id: converter

        stdout: StdioCollector {
            onStreamFinished: root.unreadable = text.split("\n").filter(l => l.length > 0)
        }
        // the board remembers what it read, misses too: read afresh
        onExited: {
            mapped.directory = "";
            mapped.directory = root.mappedDir;
            root.made++;
        }
    }
    // goes up each time the WAVs have been made (for the settings page)
    property int made: 0

    function play(name, gain, delayMs) {
        if (allowed(name)) {
            note(name);
            asked("play", name);
            // an announcement is heard even if the output took a while
            // to wake; a click that late is let go (see SoundBoard)
            board(name).play(name, gain ?? 1, delayMs ?? 0, !unremarkable.some(u => name.startsWith(u)));
        }
    }

    // a click is likely soon: have the output awake for it
    function prime(): void {
        if (on)
            bundled.prime();
    }

    //@ if env("CRITICALITY_ROLE") !== "app"
    // Config.sounds.awake: the output held awake between sounds, so none
    // is lost to it waking. A board pauses its stream after two seconds
    // with nothing to play; primed each second, it never gets there. Not
    // while the session is locked or its screens are off: nobody is at it
    readonly property bool held: on && armed && !ShellState.sessionLocked && !Idle.screensOff && (Config.sounds.awake === "always" || (Config.sounds.awake === "mains" && !UPower.onBattery))

    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: root.held
        onTriggered: {
            bundled.prime();
            if (own.directory)
                own.prime();
            // (only with a file mapped: a board primed opens a stream
            // of its own and holds it awake)
            if (root.mapping.length > 0 && mapped.directory)
                mapped.prime();
        }
    }
    //@ endif

    function loop(name, gain) {
        if (allowed(name)) {
            note(name);
            asked("loop", name);
            board(name).loop(name, gain ?? 1);
        }
    }

    // What has sounded lately, for telling what a noise was:
    //   crit-shell ipc call sounds recent
    // The keys, detents and strokes under the pointer are left out: they
    // come by the hundred and you know what made them.
    property var heard: []
    readonly property var unremarkable: ["key-", "tick", "tab", "passkey", "hold-", "drawer-", "panel-", "tray-", "slide", "servo", "bay-", "drop", "lift", "ram", "glitch", "geiger-", "launcher-", "controls-", "calculator-", "chrono-", "clip-", "osd-", "bar-", "frame-", "popout-", "map-", "osk-", "open-", "scram-guard-", "settings-panels-", "archive-", "bank-", "dock-", "faults-", "files-drop", "rack-", "tree-", "checklist-note-", "station-"]

    // The sounds the shell plays that it has a file for (assets/sounds has
    // one more, red-alert, which nothing plays). check_static holds the
    // list to the files and the code.
    readonly property var played: ["ack", "advisory", "alarm", "auth-fail", "auth-ok", "battery-critical", "battery-low", "bell", "charger-in", "charger-out", "copy", "dismiss", "door-close", "door-open", "door-slam", "drawer-in", "drawer-out", "drop", "flap", "freeze", "geiger-1", "geiger-2", "geiger-3", "glitch", "hold-charge", "hold-fire", "key-down", "key-up", "lamp-test", "lap", "lever-off", "lever-on", "lift", "lockout", "notify", "panel-in", "panel-out", "passkey", "peaking-boost", "power-balanced", "power-on", "power-saver", "rad-alert", "ram", "reset", "rod-in", "rod-scram", "scram", "servo", "shutter", "slide", "tab", "tape-play", "tape-seek", "tape-stop", "tick", "timer", "toast-error", "toast-info", "toast-ok", "toast-warn", "tray-in", "tray-out", "usb-in", "usb-out"]
    // every sound there is to hear, by name: what the settings list
    readonly property var names: played.concat(optional).sort()
    // what sounds.muted can be given: each of them, and the start several
    // share, for all of those
    readonly property var mutable: {
        const starts = names.filter(n => n.includes("-")).map(n => n.slice(0, n.indexOf("-") + 1));
        const groups = starts.filter((s, i) => starts.indexOf(s) === i && starts.lastIndexOf(s) !== i);
        return names.concat(groups).sort().map(n => ({
                    v: n,
                    l: n.endsWith("-") ? n + "…" : n
                }));
    }

    // The sounds only a folder of the user's own can hold: none is
    // bundled, and without a file each gives way to the shared one its
    // place names (pick(), or a Drive's `sound`). Listed for the settings
    // page (YOUR SOUNDS); check_static holds the list to the code.
    readonly property var optional: ["archive-out", "bank-in", "bank-out", "bar-carry", "bar-in", "bar-out", "bar-swing", "bay-edit-in", "bay-edit-out", "bay-in", "bay-out", "board-wake", "calculator-in", "calculator-out", "checklist-in", "checklist-note-in", "checklist-note-out", "checklist-out", "chrono-in", "chrono-out", "clip-chips-in", "clip-chips-out", "clip-rail-in", "clip-rail-out", "clip-shift", "controls-in", "controls-out", "dock-in", "dock-out", "faults-in", "faults-out", "files-drop", "frame-in", "frame-out", "handover-in", "handover-out", "hold-drain", "launcher-in", "launcher-out", "map-in", "map-out", "open-file", "open-folder", "osd-in", "osd-out", "osk-drag", "popout-move", "popout-swap", "rack-grid", "rack-list", "scram-guard-close", "scram-guard-open", "settings-panels-in", "settings-panels-out", "station-carry", "tree-in", "tree-out", "wallpaper-set"]

    // each sound as it is asked of a board ("play", "loop"), or told to
    // "stop": for the rig, which has no other way to hear one
    signal asked(what: string, name: string)

    function note(name: string): void {
        if (Role.app || unremarkable.some(u => name.startsWith(u)))
            return;
        const last = heard.length > 0 ? heard[heard.length - 1] : null;
        if (last && last.name === name && Date.now() - last.at < 2000) {
            last.times++;
            return;
        }
        heard.push({
            name: name,
            at: Date.now(),
            times: 1,
            own: board(name) !== bundled
        });
        if (heard.length > 80)
            heard.shift();
        keep.restart();
    }

    //@ if env("CRITICALITY_ROLE") !== "app"
    // kept through a restart of the shell (not a logout), so the list
    // doesn't begin again at each power-on
    readonly property string heardPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/criticality-sounds-heard"

    FileView {
        id: heardFile

        path: root.heardPath
        printErrors: false
        onLoaded: {
            try {
                const before = JSON.parse(text());
                if (Array.isArray(before))
                    root.heard = before.concat(root.heard).slice(-80);
            } catch (e) {}
        }
    }

    Timer {
        id: keep

        interval: 1000
        onTriggered: heardFile.setText(JSON.stringify(root.heard))
    }
    // (the shell stopped inside that second)
    Connections {
        target: LastCall

        function onClosing(): void {
            if (keep.running)
                heardFile.setText(JSON.stringify(root.heard));
            heardFile.waitForJob();
        }
    }

    IpcHandler {
        target: "sounds"

        // the last 30 sounds and when each was (keys and panel strokes left
        // out); kept through a restart of the shell
        function recent(): string {
            return last(30);
        }

        // the same, as many as you ask for (up to 80)
        function last(count: int): string {
            if (root.heard.length === 0)
                return "nothing yet";
            return root.heard.slice(-Math.max(1, count)).map(h => `${Qt.formatDateTime(new Date(h.at), "HH:mm:ss")}  ${h.name}${h.times > 1 ? " ×" + h.times : ""}${h.own ? "  (your file)" : ""}`).join("\n");
        }
    }
    //@ endif

    // `name` where a sound of that name is kept, else `fallback`
    function pick(name: string, fallback: string): string {
        return name && (board(name) !== bundled || bundled.has(name)) ? name : fallback;
    }

    function stop(name: string): void {
        asked("stop", name);
        bundled.stop(name);
        own.stop(name);
        mapped.stop(name);
    }

    // a stroke's sound: only with animations on, and not under a sound
    // that speaks for it (hush())
    function move(name, gain) {
        if (moving && Date.now() >= strokesQuietUntil)
            play(name, gain);
    }

    // One action, one sound. What sets several things moving at once (a
    // window going fullscreen folds the frame away and every plate that is
    // out with it) is sounded by one of them, and the strokes the others
    // start in the same moment stand down, as does the workspace's detent.
    // Nobody works two things within the 200 ms. Nothing is hushed for a
    // sound that is not heard (muted, or none).
    property real strokesQuietUntil: 0

    function hush(name: string): void {
        if (allowed(name))
            strokesQuietUntil = Date.now() + 200;
    }
    // that one sound
    function lead(name, gain) {
        play(name, gain);
        hush(name);
    }
    // the same for a stroke, itself silent under another's
    function leadMove(name, gain) {
        if (moving && Date.now() >= strokesQuietUntil)
            lead(name, gain);
    }

    // A thing in hand: `name` round and round for as long as it is held,
    // where the user keeps a sound of that name; else the bundled knock of
    // its being picked up and, from putDown(), set down. What calls carry()
    // calls putDown() however the hold ends, or stop(name) where something
    // else sounds then.
    function carry(name: string, gain: real): void {
        if (pick(name, "") !== "")
            loop(name, gain);
        else
            play("lift", 0.6);
    }
    function putDown(name: string): void {
        stop(name);
        if (pick(name, "") === "")
            play("drop", 0.6);
    }

    // A key that is held: charging from the press, and let go early
    // (`progress`, 0 to 1), draining back. A mere click has charged
    // nothing to speak of, so it drains without a sound.
    function charge(): void {
        stop("hold-drain");
        play("hold-charge");
    }
    function letGo(progress: real): void {
        stop("hold-charge");
        if (progress > 0.05)
            play(pick("hold-drain", "key-up"));
    }

    // a sound that says what a toast is about to: the toast's own note
    // (which follows, see toast()) stands down for it
    property real toastQuietUntil: 0

    function over(name, gain) {
        toastQuietUntil = Date.now() + 200;
        play(name, gain);
    }

    function toast(level: string): void {
        Qt.callLater(() => {
            if (Date.now() >= root.toastQuietUntil)
                root.play("toast-" + level);
        });
    }

    // the annunciator's horn: for Config.sounds.horn seconds, or until
    // silenced (acknowledged). True when it starts afresh (not already
    // sounding), for the lamps to take their time from
    property bool hornOn: false

    function horn(): bool {
        const s = Config.sounds.horn;
        if (s === 0 || !allowed("alarm"))
            return false;
        toastQuietUntil = Date.now() + 200;
        const fresh = !hornOn;
        hornOn = true;
        loop("alarm");
        if (s > 0) {
            hornOff.interval = s * 1000;
            hornOff.restart();
        } else {
            hornOff.stop();
        }
        return fresh;
    }

    // the horn's loop, and its first sound, in seconds as heard (Alarms
    // flashes the lamps to it)
    function hornCycle(): real {
        return board("alarm").duration("alarm");
    }
    function hornLit(): real {
        return board("alarm").firstSound("alarm");
    }

    function silence(): void {
        hornOff.stop();
        hornOn = false;
        stop("alarm");
    }

    // one count on the radiation monitor's speaker (several in one reading
    // are spread over it)
    function count(n: int, overMs: int): void {
        if (!Config.sounds.geiger)
            return;
        for (let i = 0; i < Math.min(n, 4); i++)
            play("geiger-" + (1 + Math.floor(Math.random() * 3)), 0.7 + 0.3 * Math.random(), i === 0 ? 0 : 1 + Math.floor(Math.random() * overMs));
    }

    onOnChanged: if (!on) {
        hornOff.stop();
        hornOn = false;
        bundled.stopAll();
        own.stopAll();
        mapped.stopAll();
    }

    SoundBoard {
        id: bundled

        directory: Assets.dir + "/sounds"
        volume: root.on ? Config.sounds.volume : 0
        speed: root.speed
    }

    // (its directory is set as the shell starts, when any file is mapped,
    // and again each time the WAVs have been made: converter)
    SoundBoard {
        id: mapped

        directory: Role.app && root.mapping.length > 0 ? root.mappedDir : ""
        volume: root.on ? Config.sounds.volume : 0
        speed: root.speed
    }

    SoundBoard {
        id: own

        directory: Config.sounds.directory.replace(/^~(?=\/|$)/, Quickshell.env("HOME"))
        volume: root.on ? Config.sounds.volume : 0
        speed: root.speed
    }

    Timer {
        id: hornOff

        onTriggered: {
            root.hornOn = false;
            root.stop("alarm");
        }
    }

    //@ if env("CRITICALITY_ROLE") !== "app"
    Timer {
        running: true
        interval: 2500
        onTriggered: {
            root.volumeStep = Math.round(Audio.volume * 20);
            root.lightStep = Brightness.available ? Math.round(Brightness.value * 20) : -1;
            root.armed = true;
        }
    }

    // the shell coming up (PowerOn), before the rest is let through
    Component.onCompleted: {
        claim();
        applyBell();
        // the WAVs made last time stand until they have been looked over,
        // so a file of the user's own for power-on is heard now
        if (mapping.length > 0)
            mapped.directory = mappedDir;
        makeOwn.restart();
        powerOn();
    }

    function powerOn(): void {
        if (on && !Config.sounds.muted.some(m => m && "power-on".startsWith(m)))
            note("power-on"), board("power-on").play("power-on", 1, 0, true);
    }

    // a detent for each step of the volume and the backlight (5% a step,
    // however it was moved), and for each workspace along the rail
    property int volumeStep: -1
    property int lightStep: -1

    Connections {
        target: Audio

        function onVolumeChanged(): void {
            const step = Math.round(Audio.volume * 20);
            if (step !== root.volumeStep && root.volumeStep >= 0)
                root.play("tick");
            root.volumeStep = step;
        }
    }

    Connections {
        target: Brightness

        function onValueChanged(): void {
            // (none yet: a monitor is slow to say, and its first word is no step)
            const step = Brightness.available ? Math.round(Brightness.value * 20) : -1;
            if (step !== root.lightStep && root.lightStep >= 0 && step >= 0)
                root.play("tick");
            root.lightStep = step;
        }
    }

    Connections {
        target: Hypr

        function onFocusedWorkspaceChanged(): void {
            Qt.callLater(root.detent);
        }
    }

    // the workspace's detent, once whatever else the switch set off has
    // had its say (the frame folding away for a fullscreen window there,
    // the fuel map zooming into it): see hush()
    property real detentAt: 0

    function detent(): void {
        if (Date.now() < strokesQuietUntil)
            return;
        if (allowed("tick"))
            detentAt = Date.now();
        play("tick", 0.8);
    }

    // the key map and the window switcher are made only while they are up,
    // so what they sound like coming and going is said here
    Connections {
        target: ShellState

        function onCheatsheetOpenChanged(): void {
            root.move(ShellState.cheatsheetOpen ? "panel-out" : "panel-in");
        }
        function onSwitcherOpenChanged(): void {
            if (ShellState.switcherOpen)
                root.play("tick");
        }
    }

    // the charger: a contactor either way
    Connections {
        target: UPower

        function onOnBatteryChanged(): void {
            if (UPower.displayDevice?.isLaptopBattery)
                root.over(UPower.onBattery ? "charger-out" : "charger-in");
        }
    }
    //@ endif
}
