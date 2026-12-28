// modules/lock/Lock.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Criticality
import qs.config
import qs.services

// SEAL CONTAINMENT: the lock screen. One surface per screen, all sharing
// this state: the operator console on one, the core on the rest.
//
// Ways in: logind's Lock signal (`loginctl lock-session`, hypridle), sleep
// (lock.beforeSleep), the bar's power panel, `crit-shell ipc call
// lock lock`, and the Hyprland global shortcut criticality:lock. Ways out:
// the passkey, or logind's Unlock (`loginctl unlock-session`).
Scope {
    id: root

    // Kept here rather than bound to the WlSessionLock: Quickshell doesn't
    // notify `locked` when it's set back to false, so a binding stays true
    property bool locked: false
    onLockedChanged: ShellState.sessionLocked = locked
    // every screen has its surface up: the compositor shows nothing else
    property bool secure: false
    // passkey accepted: the doors are opening, the lock releases after
    property bool unsealing: false
    // sealing again after a restart under a locked session: no door stroke
    property bool recovering: false
    // asleep is waiting on the compositor's word that the lock is up
    property bool sleepWaitsOnSecure: false
    onSecureChanged: if (secure && sleepWaitsOnSecure)
        releaseIfSecure()
    // the screen that gets the operator console, picked when locking
    property string consoleScreen: ""
    readonly property string hostName: hostFile.text().trim()
    readonly property Auth auth: authenticator

    // how long the doors take to open or shut
    readonly property int doorMs: Tokens.anim.slow * 1.5
    // The machine is going to sleep (or hibernating): the doors slam, in
    // sleepDoorMs, and the board stays off them until it wakes. The screen
    // stops drawing within moments of logind's word, so the usual stroke
    // was cut off half way; logind is held (a delay inhibitor) just until
    // the doors have met.
    property bool sleeping: false
    readonly property int sleepDoorMs: 150
    // The doors have met on the way to sleep: every screen goes black, so
    // what the panel holds while the machine writes itself out (a
    // hibernate's last frame stays up for seconds) is nothing at all.
    // Lit again on waking.
    property bool dark: false
    // when the slam was struck, so logind is held until it has been heard:
    // a sound still playing as the machine stops is cut, and its tail
    // comes out on waking
    property real slamAt: 0

    // Somebody at the lock: a key, a click, a touch or the pointer moving on
    // any of its screens (LockSurface), or a finger turned away. For a while after, what moves on it
    // moves at its full rate; left alone it steps once a second, and with
    // the screens off not at all (services/Pulse.qml).
    function touched(): void {
        ShellState.lockAttended = true;
        alone.restart();
    }
    function left(): void {
        alone.stop();
        ShellState.lockAttended = false;
    }
    Timer {
        id: alone

        interval: 12000
        onTriggered: root.left()
    }
    property real sealedAt: 0

    onSleepingChanged: if (!sleeping) {
        dark = false;
        // the board comes back up on the shut doors
        if (lock.locked && !unsealing)
            Sounds.move(Sounds.pick("board-wake", "glitch"));
        // awake again: a look for a face (Howdy), where there is one
        authenticator.look();
    }

    // the usual 1.4 s of doors rolling shut never fits before the machine
    // stops: the slam's own sound instead (door-slam, under half a second)
    function slam(): void {
        if (slamAt > 0 && Date.now() - slamAt < 3000)
            return;
        Sounds.stop("door-close");
        Sounds.play("door-slam");
        slamAt = Date.now();
    }
    function slamLeft(): int {
        const ms = Sounds.board("door-slam").duration("door-slam") * 1000;
        return Math.max(0, slamAt + ms - Date.now());
    }

    function seal(): void {
        if (lock.locked) {
            // locked again while the doors were opening: shut them
            if (unsealing) {
                release.stop();
                grant.stop();
                unsealing = false;
                Sounds.stop("door-open");
                if (!sleeping)
                    Sounds.move("door-close");
                authenticator.reset();
                authenticator.arm();
            }
            return;
        }
        Logger.info("lock", "sealed");
        sealedAt = Date.now();
        left();
        Sounds.stop("door-open");
        if (!sleeping)
            Sounds.move("door-close");
        consoleScreen = pickConsoleScreen();
        authenticator.reset();
        unsealing = false;
        locked = true;
        lock.locked = true;
        authenticator.arm();
    }

    function unseal(): void {
        if (!lock.locked || unsealing)
            return;
        Logger.info("lock", "unsealed");
        Sounds.stop("door-close");
        Sounds.stop("board-wake");
        Sounds.move("door-open");
        grant.stop();
        authenticator.disarm();
        unsealing = true;
        release.restart();
    }

    function pickConsoleScreen(): string {
        const names = Quickshell.screens.map(s => s.name);
        for (const n of [Config.lock.consoleScreen, Hypr.focusedMonitor?.name])
            if (n && names.includes(n))
                return n;
        return names[0] ?? "";
    }

    WlSessionLock {
        id: lock

        onSecureStateChanged: root.secure = secure

        LockSurface {
            lockScreen: root
        }
    }

    Auth {
        id: authenticator

        // a beat on ACCESS GRANTED before the doors move
        onSucceeded: grant.restart()
        // (a finger not known is somebody at the lock too: its fault lamp
        // lights at once)
        onRejected: root.touched()
    }

    Timer {
        id: grant

        interval: 350
        onTriggered: root.unseal()
    }

    Timer {
        id: release

        interval: root.doorMs + 60
        onTriggered: {
            lock.locked = false;
            root.locked = false;
            root.secure = false;
            root.unsealing = false;
            root.recovering = false;
            root.left();
            authenticator.reset();
        }
    }

    function holdSleep(): void {
        if (Config.lock.enabled && Config.lock.beforeSleep)
            logind.holdSleep();
        else
            logind.releaseSleep();
    }

    Component.onCompleted: holdSleep()

    Connections {
        target: Config.lock

        function onBeforeSleepChanged(): void {
            root.holdSleep();
        }
        function onEnabledChanged(): void {
            root.holdSleep();
        }
    }

    // a lock surface's doors have met (LockSurface)
    function doorsMet(): void {
        if (!sleeping)
            return;
        dark = true;
        // the black has to reach the screen, and the slam to finish
        shown.interval = Math.min(1200, Math.max(160, slamLeft() + 40));
        shown.restart();
    }

    Timer {
        id: letSleep

        interval: 2000
        onTriggered: root.releaseIfSecure()
    }

    // Sleep goes ahead only once Hyprland says the lock is up. Until then
    // the delay inhibitor stays held; logind's own InhibitDelayMaxSec is
    // the last word if the compositor never answers.
    function releaseIfSecure(): void {
        if (secure) {
            sleepWaitsOnSecure = false;
            letSleep.stop();
            shown.stop();
            logind.releaseSleep();
        } else {
            sleepWaitsOnSecure = true;
            Logger.warn("lock", "sleep held: the lock isn't confirmed yet");
        }
    }
    // a few frames, for the black over the shut doors to reach the screen
    // (set in doorsMet)
    Timer {
        id: shown

        interval: 160
        onTriggered: root.releaseIfSecure()
    }

    LogindSession {
        id: logind

        lockedHint: root.secure
        onLockRequested: root.seal()
        onUnlockRequested: root.unseal()
        onPrepareForSleep: sleeping => {
            root.sleeping = sleeping && Config.lock.beforeSleep;
            if (sleeping && Config.lock.beforeSleep) {
                // doors that are still open, or only now closing, slam
                const wasShut = root.locked && !root.unsealing && Date.now() - root.sealedAt > root.doorMs;
                root.seal();
                if (!wasShut)
                    root.slam();
                // released once the doors have met (doorsMet); this is
                // only the backstop, should no surface ever say so
                letSleep.restart();
            } else if (!sleeping) {
                root.sleepWaitsOnSecure = false;
                letSleep.stop();
                root.holdSleep();
            } else {
                logind.releaseSleep();
            }
            // the reader sleeps too: start a fresh scan on waking
            rearm.stop();
            authenticator.disarm();
            if (!sleeping && root.locked && !root.unsealing)
                authenticator.arm(1500);
        }
    }

    Connections {
        target: ShellState

        function onLockRequested(): void {
            root.seal();
        }

        // the reader is let go of before the machine sleeps, not by it
        // (Session.sleepWith); waking arms it again
        function onSleepComing(): void {
            authenticator.disarm();
            rearm.restart();
        }
    }

    // the sleep that was coming never came: the reader back on
    Timer {
        id: rearm

        interval: 15000
        onTriggered: {
            if (root.locked && !root.unsealing && !root.sleeping && !authenticator.armed)
                authenticator.arm();
        }
    }

    IpcHandler {
        target: "lock"

        // lock the screen
        function lock(): void {
            root.seal();
        }

        // true or false
        function isLocked(): bool {
            return root.locked;
        }
    }

    // bind it with hl.dsp.global("criticality:lock")
    GlobalShortcut {
        appid: "criticality"
        name: "lock"
        description: "Seal containment (lock the session)"
        onPressed: root.seal()
    }

    // The shell restarted (or crashed) under a locked session: Hyprland
    // keeps the session locked and waits for a new lock client, so be it.
    Process {
        running: Hypr.available
        command: ["hyprctl", "-j", "locked"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    if (JSON.parse(text).locked === true) {
                        root.recovering = true;
                        root.seal();
                    }
                } catch (e) {}
            }
        }
    }

    FileView {
        id: hostFile

        path: "/etc/hostname"
        printErrors: false
    }
}
