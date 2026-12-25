// modules/widgets/WidgetWindows.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services

// The desk widgets' windows: each is made while its keeper says it is to
// be up (services/WidgetKeep.qml) and found by the name of its file (`type`
// in services/Widgets.qml), the first time it is wanted. So a widget that
// is never put out is never read, and one whose file does not load is a
// line in the log: the others, and the shell, go on as they were.
Scope {
    Variants {
        model: Widgets.all

        LazyLoader {
            id: loader

            required property var modelData
            readonly property bool up: Widgets.keeper(modelData.key)?.up ?? false

            // (set by hand and in this order: a loader made active before
            // it has its component makes nothing, then or later)
            function follow(): void {
                if (up && !component) {
                    const made = Qt.createComponent("qs.modules.widgets", modelData.type, Component.PreferSynchronous, loader);
                    if (made.status === Component.Ready)
                        component = made;
                    else {
                        console.error("Widget", modelData.key, "does not load:", made.errorString());
                        made.destroy();
                    }
                }
                active = up && !!component;
            }
            onUpChanged: follow()
            Component.onCompleted: follow()
        }
    }
}
