import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

// The stand-in for a restart (restart.sh): while the shell is away, this
// keeps the screen edges it had reserved, so the windows don't spread into
// the frame's space and back. It notes what each screen has reserved, takes
// that over the moment the shell's own reservations close, and goes when
// the new shell's open (or after a while, whatever happens).
ShellRoot {
    id: root

    // screen name -> [left, top, right, bottom], as the old shell had it
    property var reserved: ({})
    property bool holding: false
    property bool done: false

    Process {
        running: true
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                const all = {};
                try {
                    for (const m of JSON.parse(text))
                        if (m.reserved?.length === 4)
                            all[m.name] = m.reserved;
                } catch (e) {}
                if (!root.holding)
                    root.reserved = all;
            }
        }
    }

    Connections {
        target: Hyprland

        function onRawEvent(event: HyprlandEvent): void {
            if (event.data !== "criticality-exclusion")
                return;
            if (event.name === "closelayer" && !root.done)
                root.holding = true;
            else if (event.name === "openlayer" && root.holding) {
                // let go at once: leaving takes longer than that
                root.holding = false;
                root.done = true;
            }
        }
    }

    Timer {
        running: root.done
        interval: 400
        onTriggered: Qt.quit()
    }
    Timer {
        running: true
        interval: 15000
        onTriggered: Qt.quit()
    }

    Variants {
        model: Quickshell.screens

        Scope {
            id: edges

            required property ShellScreen modelData
            readonly property var zones: root.holding ? (root.reserved[modelData.name] ?? [0, 0, 0, 0]) : [0, 0, 0, 0]

            component Zone: PanelWindow {
                screen: edges.modelData
                color: "transparent"
                mask: Region {}
                implicitWidth: 1
                implicitHeight: 1
                WlrLayershell.namespace: "criticality-hold"
                WlrLayershell.layer: WlrLayer.Bottom
            }

            Zone {
                anchors.left: true
                exclusiveZone: edges.zones[0]
            }
            Zone {
                anchors.top: true
                exclusiveZone: edges.zones[1]
            }
            Zone {
                anchors.right: true
                exclusiveZone: edges.zones[2]
            }
            Zone {
                anchors.bottom: true
                exclusiveZone: edges.zones[3]
            }
        }
    }
}
