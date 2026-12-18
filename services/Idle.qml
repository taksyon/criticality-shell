pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Criticality
import qs.config

// The vigilance device: the shell's own idle timeouts (idle.enabled), in
// place of hypridle. Each counts seconds without input, from the last key,
// touch or pointer move, as the compositor reports them (ext-idle-notify),
// and waits while anything holds the session awake: keep-awake, a playing
// video, a fullscreen window with Hyprland's idle_inhibit.
//
//   dim        the backlight down to idle.dimLevel %; back as it was on
//              any input
//   lock       idle.warning seconds before it, the vigilance plate comes
//              down with a countdown: any input acknowledges it and the
//              count starts again. At nought, the session locks
//   screenOff  the screens off (Hyprland DPMS); on again with any input
//   sleep      idle.sleepCommand, or session.suspend
//
// 0 turns any of them off.
//   crit-shell ipc call idle status
Singleton {
    id: root

    readonly property bool enabled: Config.idle.enabled && !KeepAwake.active
    readonly property int lockAt: Math.max(0, Config.idle.lock)
    readonly property int warning: lockAt > 0 ? Math.max(0, Math.min(Config.idle.warning, lockAt - 5)) : 0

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

    IdleMonitor {
        enabled: root.enabled && Config.idle.dim > 0 && Brightness.available
        timeout: Math.max(1, Config.idle.dim)
        respectInhibitors: true
        onIsIdleChanged: {
            if (isIdle) {
                root.undim = Brightness.value;
                const to = Math.max(0.01, Config.idle.dimLevel / 100);
                if (Brightness.value > to)
                    Brightness.set(to);
            } else if (root.undim >= 0) {
                // put back, unless someone moved it meanwhile
                Brightness.set(root.undim);
                root.undim = -1;
            }
        }
    }

    IdleMonitor {
        enabled: root.enabled && Config.idle.screenOff > 0
        timeout: Math.max(1, Config.idle.screenOff)
        respectInhibitors: true
        onIsIdleChanged: root.setScreens(!isIdle)
    }

    IdleMonitor {
        enabled: root.enabled && Config.idle.sleep > 0
        timeout: Math.max(1, Config.idle.sleep)
        respectInhibitors: true
        onIsIdleChanged: {
            if (!isIdle)
                return;
            Logger.info("idle", "sleep");
            const cmd = Array.from(Config.idle.sleepCommand);
            if (cmd.length > 0)
                Quickshell.execDetached(cmd);
            else
                Session.suspend();
        }
    }

    // turned off (or kept awake) half way: undo what was done
    onEnabledChanged: if (!enabled) {
        counting = false;
        if (undim >= 0) {
            Brightness.set(undim);
            undim = -1;
        }
        setScreens(true);
    }

    IpcHandler {
        target: "idle"

        function status(): string {
            if (!Config.idle.enabled)
                return "off (idle.enabled)";
            if (KeepAwake.active)
                return "held awake (keepAwake)";
            const at = [["dim", Config.idle.dim], ["lock", root.lockAt], ["screens off", Config.idle.screenOff], ["sleep", Config.idle.sleep]].filter(a => a[1] > 0).map(a => `${a[0]} at ${a[1]} s`).join(", ");
            return (root.counting ? `LOCKING IN ${root.left} s; ` : "") + (at || "no timeouts");
        }
        // put the plate down now, to see it
        function test(): void {
            root.trial = true;
            root.counting = true;
            root.deadline = Date.now() + Math.max(5, root.warning) * 1000;
            root.left = Math.max(5, root.warning);
        }
        function cancel(): void {
            root.acknowledge();
        }
    }
}
