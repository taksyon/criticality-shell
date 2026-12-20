// services/Session.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The session's ways out. Shutting down and logging out go by way of the
// containment doors (modules/lock/SessionDoors): they shut over every
// screen, then the command runs. Suspend and hibernate have the lock's own
// doors (lock.beforeSleep), and a restart goes at once.
Singleton {
    id: root

    function run(command: list<string>): void {
        if (command && command.length)
            Quickshell.execDetached(command);
    }

    // the doors are wanted shut, and what runs once they have met
    property bool closing: false
    property var departing: []
    // the doors' windows are up (until they are open again)
    property bool curtain: false

    function depart(command: list<string>): void {
        if (!command || !command.length || closing)
            return;
        departing = command;
        // (wanted shut before the doors' windows are up: they open at 0
        // and would take that for having opened again)
        closing = true;
        curtain = true;
        Sounds.stop("door-open");
        Sounds.move("door-close");
        // should no door ever say it has shut
        backstop.interval = 4000;
        backstop.restart();
    }
    // a screen's doors have met (SessionDoors)
    function doorsMet(): void {
        if (!closing || departing.length === 0)
            return;
        // the trip alarm has the last word: the command waits for it
        const left = alarmUntil - Date.now();
        if (left > 0) {
            alarmWait.interval = left;
            alarmWait.restart();
            return;
        }
        const command = departing;
        departing = [];
        if (dryRun) {
            dryRun = false;
            console.log("Session: scram test, would run:", JSON.stringify(command));
            backstop.interval = 1500;
            backstop.restart();
            return;
        }
        run(command);
        // still here after this long (an inhibitor, a command that
        // failed): the doors open again
        backstop.interval = 15000;
        backstop.restart();
    }

    // The SCRAM: a short trip alarm, the doors shut, and once both are
    // done, the machine goes down. `dry` does all of it but the last step
    // (crit-shell ipc call session scramTest) and opens the doors again.
    property bool dryRun: false
    property real alarmUntil: 0

    function scram(dry: bool): void {
        if (closing)
            return;
        dryRun = dry;
        // the output woken first, so the alarm isn't lost to it waking
        // (an announcement waits for it; see Sounds.play)
        Sounds.prime();
        Sounds.play("alarm");
        // alarm.wav is one 1.04 s cycle; a little over for the wake
        alarmUntil = Date.now() + 1300;
        depart(Config.session.shutdown);
    }

    Timer {
        id: alarmWait

        onTriggered: root.doorsMet()
    }

    IpcHandler {
        target: "session"

        // the whole SCRAM sequence but the power-off
        function scramTest(): void {
            root.scram(true);
        }
    }

    Timer {
        id: backstop

        onTriggered: {
            if (root.departing.length > 0) {
                root.doorsMet();
                return;
            }
            Sounds.stop("door-close");
            Sounds.move("door-open");
            root.closing = false;
        }
    }

    // the shell's own lock screen, or session.lock when that's turned off
    function lock(): void {
        if (Config.lock.enabled)
            ShellState.lockRequested();
        else
            run(Config.session.lock);
    }

    function logout(): void {
        depart(Config.session.logout);
    }

    function suspend(): void {
        run(Config.session.suspend);
    }

    function hibernate(): void {
        run(Config.session.hibernate);
    }

    function reboot(): void {
        run(Config.session.reboot);
    }

    function shutdown(): void {
        scram(false);
    }
}
