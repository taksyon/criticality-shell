// apps/common/ShellApps.qml
pragma Singleton

import QtQuick
import Quickshell
import Criticality
import qs.config

// The apps as an app process has them, in place of services/ShellApps.qml:
// itself, and no other. Its window's title is what the core gave, and it
// closes by telling the core (services/CoreLink.qml).
Singleton {
    id: root

    // the process is going: a window that shuts now was not shut by you
    // (components/AppWindow.qml)
    property bool leaving: false

    Connections {
        target: LastCall

        function onCalled(): void {
            root.leaving = true;
        }
    }

    readonly property list<ShellApp> all: [
        ShellApp {
            key: Role.name
            title: CoreLink.title
            isOpen: CoreLink.shown
            closes: () => CoreLink.closed()
        }
    ]

    // the app of that key, or null
    function find(key: string): ShellApp {
        return all.find(a => a.key === key) ?? null;
    }
}
