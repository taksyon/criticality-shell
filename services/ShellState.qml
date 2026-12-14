pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// Shell-wide state and the IPC surface:
//   qs -c criticality ipc call bar toggle
//   qs -c criticality ipc call bar open session     (or core, audio, ...)
//   qs -c criticality ipc call bar close
Singleton {
    id: root

    // runtime override of Config.bar.persistent (toggled over IPC)
    property bool barHidden: false

    // windows on the focused monitor listen for these
    signal openRequested(string name)
    signal closeRequested
    // the lock screen (modules/lock) listens for this
    signal lockRequested

    IpcHandler {
        target: "bar"

        function toggle(): void {
            root.barHidden = !root.barHidden;
        }

        function open(name: string): void {
            root.openRequested(name);
        }

        function close(): void {
            root.closeRequested();
        }
    }
}
