// services/Hardware.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The penetrations survey: what each port and adapter of this machine is
// and what it can do (modules/hardware). services/hardware-survey.py reads
// it from sysfs, without root, and says it as JSON. It is read when the
// window opens, on REFRESH, and when udev sees a device come or go while
// the window is open; never on a timer, and nothing runs while it is shut.
// (The window's first page, the port map, is services/Ports'.)
//   crit-shell ipc call hardware toggle | open | close
Singleton {
    id: root

    property bool open: false
    // [{ key, title, cards: [{ title, tag, state, line, rows }] }]
    property var groups: []
    // the time of the last survey, as the helper said it
    property string readAt: ""
    property string error: ""
    readonly property bool surveying: survey.running
    // how many surveys have been read (the rig waits on it)
    property int surveys: 0
    // the window's pane while it is up (modules/hardware/HardwarePane)
    property var pane: null

    readonly property string helper: Quickshell.shellDir + "/services/hardware-survey.py"

    onOpenChanged: {
        if (open) {
            refresh();
        } else {
            groups = [];
            // (one asked for is not owed to the next opening, which reads
            // for itself)
            again = false;
        }
    }

    function refresh(): void {
        if (survey.running)
            again = true;
        else
            survey.running = true;
    }
    // a refresh asked for while one runs: once more when it ends, as what
    // it read may be from before the change
    property bool again: false

    Process {
        id: survey

        command: ["setpriv", "--pdeathsig", "TERM", Quickshell.env("CRITICALITY_PYTHON") || "python3", root.helper]
        onRunningChanged: {
            if (!running && root.again && root.open) {
                root.again = false;
                running = true;
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.open)
                    return;
                try {
                    const d = JSON.parse(text);
                    root.groups = d.groups;
                    root.readAt = d.read;
                    root.error = "";
                } catch (e) {
                    root.error = "THE SURVEY SAID NOTHING READABLE";
                }
                root.surveys++;
            }
        }
    }

    // devices coming and going, only while the window is open (a hub or a
    // dock brings a burst of events: read once they stop)
    Process {
        running: root.open
        command: ["sh", "-c", "command -v udevadm >/dev/null || exit 0; exec setpriv --pdeathsig TERM udevadm monitor --udev --subsystem-match=usb --subsystem-match=typec --subsystem-match=drm --subsystem-match=power_supply --subsystem-match=sound --subsystem-match=block --subsystem-match=net --subsystem-match=thunderbolt --subsystem-match=video4linux"]
        stdout: SplitParser {
            onRead: line => {
                if (/\b(add|remove|change|bind|unbind)\b/.test(line))
                    settle.restart();
            }
        }
    }
    Timer {
        id: settle

        interval: 800
        onTriggered: if (root.open)
            root.refresh()
    }
}
