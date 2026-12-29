// services/Idle.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Criticality
import qs.config

// The vigilance device: the shell's own idle timeouts (idle.enabled), in
// place of hypridle. Each counts seconds without input, from the last key,
// touch or pointer move, as the compositor reports them (ext-idle-notify),
// and waits while anything holds the session awake: keep-awake, a playing
// video, a fullscreen window with Hyprland's idle_inhibit.
//
//   dim        the backlight down to idle.dimLevel %; back as it was on
//              any input. wluma, if it runs, is stopped meanwhile
//   lock       idle.warning seconds before it, the vigilance plate comes
//              down with a countdown: any input acknowledges it and the
//              count starts again. At nought, the session locks
//   screenOff  the screens off (Hyprland DPMS); on again with any input
//   sleep      idle.sleepCommand, or session.suspend
//
// Sound and playing media hold all of it off too (idle.holdOnAudio,
// idle.holdOnVideo), as keep-awake does: the counts start again from
// nought when it stops. Sound is an app's output stream that is running
// (not paused: pactl's `corked`), looked at every few seconds while any
// app has a stream at all; media is an MPRIS player that says it is
// playing, which is a video in a browser or a player, sound or none.
//
// 0 turns any of them off. idle.hosts gives a machine its own: a host
// name to the keys that differ there ({ "tower": { "lock": 600, "dim": 0 } }),
// so one shell.json serves a desktop and a laptop.
//   crit-shell ipc call idle status
Singleton {
    id: root

    // this machine's name (Config's), and what idle.hosts says of it
    readonly property string hostName: Config.hostName
    readonly property var host: {
        const h = Config.idle.hosts?.[hostName];
        return h !== null && typeof h === "object" ? h : ({});
    }
    // a setting as it stands on this machine
    function opt(key: string): var {
        return key in host ? host[key] : Config.idle[key];
    }
    readonly property bool wanted: !!opt("enabled")
    readonly property int dimAt: Math.max(0, Number(opt("dim")) || 0)
    readonly property int dimLevel: Math.max(1, Math.min(100, Number(opt("dimLevel")) || 10))
    readonly property int screenOffAt: Math.max(0, Number(opt("screenOff")) || 0)
    readonly property int sleepAt: Math.max(0, Number(opt("sleep")) || 0)
    readonly property var sleepCommand: Array.from(opt("sleepCommand") ?? [])

    // an app is making sound; a media player is playing
    property bool sounding: false
    readonly property bool playing: Mpris.players.values.some(p => p.isPlaying)
    readonly property string heldBy: !!opt("holdOnAudio") && sounding ? "sound playing" : !!opt("holdOnVideo") && playing ? "media playing" : ""

    readonly property bool enabled: wanted && !KeepAwake.active && heldBy === ""
    onHeldByChanged: if (wanted)
        Logger.info("idle", heldBy ? "held: " + heldBy : "no longer held")

    // which of the apps' streams are running. PipeWire's nodes say a
    // stream is there, not whether it plays (a paused tab keeps its own)
    readonly property bool listening: wanted && !!opt("holdOnAudio") && Audio.allStreams.some(n => !String(n.name ?? "").startsWith("criticality-"))
    onListeningChanged: {
        if (listening)
            soundProbe.running = true;
        else
            sounding = false;
    }
    Timer {
        running: root.listening
        interval: 8000
        repeat: true
        onTriggered: soundProbe.running = true
    }
    Process {
        id: soundProbe

        command: ["pactl", "-f", "json", "list", "sink-inputs"]
        stdout: StdioCollector {
            onStreamFinished: {
                let on = false;
                try {
                    // (not the shell's own clicks and alarms, whose stream
                    // is always open, nor any app's notification sounds)
                    on = JSON.parse(text).some(s => {
                        const p = s.properties ?? {};
                        return s.corked === false && p["media.role"] !== "event" && !String(p["node.name"] ?? "").startsWith("criticality-");
                    });
                } catch (e) {}
                root.sounding = on && root.listening;
            }
        }
    }
    readonly property int lockAt: Math.max(0, Number(opt("lock")) || 0)
    readonly property int warning: lockAt > 0 ? Math.max(0, Math.min(Number(opt("warning")) || 0, lockAt - 5)) : 0

    // the vigilance plate is down, counting
    readonly property bool vigilant: warnMonitor.isIdle && root.enabled && lockAt > 0 && warning > 0 && !ShellState.sessionLocked
    property bool counting: false
    // the plate put down by `idle test`: it goes up again at nought
    property bool trial: false
    property real deadline: 0
    // seconds left on the plate
    property int left: 0

    // the backlight before dimming, to put back; -1 not dimmed
    property real undim: -1
    property bool screensOff: false
    // Somebody can see the desktop: the screens on and the session open.
    // What moves or reads only to be looked at stops without it. (Behind
    // the lock the desktop's own surfaces get no frames, but what steps
    // their parts would go on.)
    readonly property bool watched: !screensOff && !ShellState.sessionLocked
    // nobody at the machine: the screens off, or locked and left alone
    readonly property bool unattended: screensOff || (ShellState.sessionLocked && !ShellState.lockAttended)
    // the plant is sampled slower then. (Told from here: Plant is loaded by
    // the apps' own processes too, which have no idle watch.)
    Binding {
        target: Plant
        property: "resting"
        value: root.unattended
    }

    onVigilantChanged: {
        if (vigilant) {
            counting = true;
            deadline = Date.now() + warning * 1000;
            left = warning;
            Sounds.over("advisory");
            Logger.info("idle", `vigilance: locking in ${warning} s`);
        } else if (counting && !trial) {
            counting = false;
            Logger.info("idle", "vigilance acknowledged");
        }
    }

    Timer {
        running: root.counting
        interval: 250
        repeat: true
        onTriggered: {
            const l = Math.max(0, Math.ceil((root.deadline - Date.now()) / 1000));
            if (l !== root.left) {
                root.left = l;
                if (l > 0 && l <= 5)
                    Sounds.play("tick");
            }
            if (l === 0) {
                root.counting = false;
                if (root.trial)
                    root.trial = false;
                else
                    root.lockNow();
            }
        }
    }

    function lockNow(): void {
        if (ShellState.sessionLocked)
            return;
        Logger.info("idle", "lock");
        Session.lock();
    }

    // the plate's own key, for a pointer that can't move (a touch)
    function acknowledge(): void {
        counting = false;
        trial = false;
        // the compositor's idle state clears with the click that got here
    }

    function setScreens(on: bool): void {
        if (screensOff === !on)
            return;
        screensOff = !on;
        if (Hyprland.usingLua)
            Hypr.dispatch(`hl.dsp.dpms({ action = "${on ? "enable" : "disable"}" })`);
        else
            Hypr.dispatch(on ? "dpms on" : "dpms off");
    }

    // the plate counts down to the lock
    IdleMonitor {
        id: warnMonitor

        enabled: root.enabled && root.lockAt > 0
        timeout: Math.max(1, root.lockAt - root.warning)
        respectInhibitors: true
        // with no countdown the lock is this monitor's own
        onIsIdleChanged: if (isIdle && root.warning === 0 && root.enabled && !ShellState.sessionLocked)
            root.lockNow()
    }

    // only a backlight is dimmed: a monitor is slow to take a level, and
    // each write wears its memory
    readonly property bool dims: enabled && dimAt > 0 && Brightness.available && Brightness.backlit

    IdleMonitor {
        enabled: root.dims
        timeout: Math.max(1, root.dimAt)
        respectInhibitors: true
        onIsIdleChanged: {
            if (isIdle)
                root.dim();
            else if (root.undim >= 0)
                root.undo();
        }
    }

    readonly property real dimTo: Math.max(0.01, dimLevel / 100)
    // dimming, as the timeout asks it or a check does
    property bool dimming: false

    function dim(): void {
        undim = Brightness.value;
        dimming = true;
        if (Brightness.value <= dimTo)
            return;
        wlumaBack.stop();
        if (wlumaPaused)
            Brightness.setQuietly(dimTo);
        else
            wlumaPause.running = true; // it dims once wluma is stopped
    }

    // put the backlight back, unless someone moved it meanwhile, and wluma
    // with it
    function undo(): void {
        Brightness.setQuietly(undim);
        undim = -1;
        dimming = false;
        if (wlumaPaused)
            wlumaBack.restart();
    }

    // wluma (automatic brightness), where it runs as the user unit
    // wluma.service, is stopped while the backlight is dimmed and started
    // again after it is put back: it takes any change it did not make for
    // one of yours and learns from it, so it would learn the dimming. The
    // file says the stop was the shell's, so a shell that went while dimmed
    // starts it again when it next starts.
    readonly property string wlumaMark: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/criticality/wluma-paused"
    property bool wlumaPaused: false

    Process {
        id: wlumaPause

        command: ["sh", "-c", 'if systemctl --user is-active --quiet wluma.service; then mkdir -p "${1%/*}" && : > "$1"; systemctl --user stop wluma.service; echo paused; fi', "sh", root.wlumaMark]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim() === "paused") {
                    root.wlumaPaused = true;
                    Logger.info("idle", "wluma stopped while dimmed");
                }
                // dimmed now, if still idle
                if (root.dimming)
                    Brightness.setQuietly(root.dimTo);
                else if (root.wlumaPaused)
                    wlumaBack.restart();
            }
        }
    }

    // a moment after the backlight is put back, so that wluma finds it as
    // it was and not the dimmed level
    Timer {
        id: wlumaBack

        interval: 1500
        onTriggered: {
            if (!root.wlumaPaused || root.dimming)
                return;
            root.wlumaPaused = false;
            wlumaStart.running = true;
            Logger.info("idle", "wluma started again");
        }
    }

    Process {
        id: wlumaStart

        command: ["sh", "-c", 'if [ -e "$1" ]; then rm -f "$1"; systemctl --user start wluma.service; fi', "sh", root.wlumaMark]
    }

    // left stopped by a shell that went while dimmed
    Component.onCompleted: wlumaStart.running = true

    IdleMonitor {
        enabled: root.enabled && root.screenOffAt > 0
        timeout: Math.max(1, root.screenOffAt)
        respectInhibitors: true
        onIsIdleChanged: root.setScreens(!isIdle)
    }

    IdleMonitor {
        enabled: root.enabled && root.sleepAt > 0
        timeout: Math.max(1, root.sleepAt)
        respectInhibitors: true
        onIsIdleChanged: {
            if (!isIdle)
                return;
            Logger.info("idle", "sleep");
            const cmd = root.sleepCommand;
            if (cmd.length > 0)
                Session.sleepWith(cmd);
            else
                Session.suspend();
        }
    }

    // turned off (or kept awake) half way: undo what was done
    onEnabledChanged: if (!enabled) {
        counting = false;
        if (undim >= 0)
            undo();
        setScreens(true);
    }

    IpcHandler {
        target: "idle"

        // the shell's idle timeouts (idle.enabled): what is armed, and when
        function status(): string {
            if (!root.wanted)
                return "off (idle.enabled)";
            if (KeepAwake.active)
                return "held awake (keepAwake)";
            if (root.heldBy)
                return "held: " + root.heldBy;
            const at = [["dim", root.dimAt], ["lock", root.lockAt], ["screens off", root.screenOffAt], ["sleep", root.sleepAt]].filter(a => a[1] > 0).map(a => `${a[0]} at ${a[1]} s`).join(", ");
            return (root.counting ? `LOCKING IN ${root.left} s; ` : "") + (at || "no timeouts") + (Object.keys(root.host).length > 0 ? ` (idle.hosts.${root.hostName})` : "");
        }
        // the VIGILANCE count, with no lock at the end
        function test(): void {
            // put the plate down now, to see it
            root.trial = true;
            root.counting = true;
            root.deadline = Date.now() + Math.max(5, root.warning) * 1000;
            root.left = Math.max(5, root.warning);
        }
        // stop the count
        function cancel(): void {
            root.acknowledge();
        }
    }
}
