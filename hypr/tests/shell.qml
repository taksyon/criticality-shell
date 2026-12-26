// hypr/tests/shell.qml
//@ pragma ShellId criticality
// What the restart tests run in the shell's place: a bar on the layer
// hypr/restart.sh waits for, and the app windows /tmp/q/windows.json lists:
//   { title, w, h, color, delay, rule }
// each opened `delay` ms after the start (and, with `rule`, once Hyprland
// has been given that piece of Lua, as services/WindowKeep.qml does), with
// something in it to tell a picture of it by.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    property var windows: JSON.parse(list.text())

    FileView {
        id: list
        path: "/tmp/q/windows.json"
        blockLoading: true
    }

    PanelWindow {
        // (the same one each time: which is the first in the list varies)
        screen: [...Quickshell.screens].sort((a, b) => a.x - b.x)[0]
        WlrLayershell.namespace: "criticality-shell"
        anchors.top: true
        anchors.left: true
        anchors.right: true
        exclusionMode: ExclusionMode.Ignore
        implicitHeight: 16
        color: "#202020"
    }

    Variants {
        model: root.windows

        LazyLoader {
            id: loader

            required property var modelData

            property Timer wait: Timer {
                interval: loader.modelData.delay ?? 0
                running: true
                onTriggered: {
                    if (loader.modelData.rule)
                        loader.ruling.exec(["hyprctl", "eval", loader.modelData.rule]);
                    else
                        loader.active = true;
                }
            }
            property Process ruling: Process {
                onExited: loader.active = true
            }

            FloatingWindow {
                title: loader.modelData.title
                implicitWidth: loader.modelData.w ?? 400
                implicitHeight: loader.modelData.h ?? 300
                color: loader.modelData.color ?? "#103050"

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 1
                    color: "transparent"
                    border.color: "white"
                }
                Column {
                    anchors.centerIn: parent
                    spacing: 7

                    Text {
                        text: loader.modelData.title
                        color: "white"
                        font.pixelSize: 30
                    }
                    Repeater {
                        model: 6

                        Text {
                            required property int index

                            text: `line ${index}: iIl1 the quick brown fox`
                            color: Qt.hsla(index / 6, 0.8, 0.6, 1)
                            font.pixelSize: 11 + index
                        }
                    }
                }
            }
        }
    }
}
