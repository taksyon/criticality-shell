pragma Singleton

import QtQuick
import Quickshell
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
        const command = departing;
        departing = [];
        run(command);
        // still here after this long (an inhibitor, a command that
        // failed): the doors open again
        backstop.interval = 15000;
        backstop.restart();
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
        depart(Config.session.shutdown);
    }
}
