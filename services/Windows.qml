// services/Windows.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

// The keepers of the apps' windows (WindowKeep.qml): one for each app of
// services/ShellApps.qml whose window has a title.
// A service reads this only inside a function or a handler, never in a
// binding or Component.onCompleted: making it makes ShellApps, which
// reads most services.
Singleton {
    id: root

    Variants {
        id: keepers

        model: ShellApps.all.filter(a => a.title !== "")

        WindowKeep {
            hub: root
        }
    }
    function keeper(key: string): WindowKeep {
        return keepers.instances.find(k => k.app.key === key) ?? null;
    }
    // ask for an app's window: ShellApp.summon
    function summon(key: string, toggle: bool): void {
        ShellApps.find(key)?.summon(toggle);
    }

    // once, from shell.qml: it makes the keepers
    function begin(): void {
    }
}
