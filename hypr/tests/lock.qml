//@ pragma ShellId test-lock
// hypr/tests/lock.qml
// A lock screen for the restart tests: up at the start, gone (and the
// process with it) once /tmp/q/unlock is there.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    WlSessionLock {
        id: lock

        locked: true

        WlSessionLockSurface {
            color: "#400060"

            Text {
                anchors.centerIn: parent
                text: "LOCKED"
                color: "white"
                font.pixelSize: 60
            }
        }
    }
    Process {
        command: ["sh", "-c", "until [ -e /tmp/q/unlock ]; do sleep 0.1; done"]
        running: true
        onExited: {
            lock.locked = false;
            quit.start();
        }
    }
    Timer {
        id: quit

        interval: 300
        onTriggered: Qt.quit()
    }
}
