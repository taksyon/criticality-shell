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

    function lock(): void {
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
