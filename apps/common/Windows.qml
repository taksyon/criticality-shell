// apps/common/Windows.qml
pragma Singleton

import QtQuick
import Quickshell
import qs.config

// The keeper of an app process's one window, in place of
// services/Windows.qml, whose keepers (and their file) are the core's.
Singleton {
    id: root

    WindowKeep {
        id: own
    }

    function keeper(key: string): WindowKeep {
        return key === Role.name ? own : null;
    }
}
