pragma Singleton

import QtQuick
import Quickshell
import qs.config

Singleton {
    id: root

    function run(command: list<string>): void {
        if (command && command.length)
            Quickshell.execDetached(command);
    }

    // the shell's own lock screen, or session.lock when that's turned off
    function lock(): void {
        if (Config.lock.enabled)
            ShellState.lockRequested();
        else
            run(Config.session.lock);
    }

    function logout(): void {
        run(Config.session.logout);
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
        run(Config.session.shutdown);
    }
}
