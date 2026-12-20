// modules/drawers/Exclusions.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services

// The frame is drawn by a window that ignores exclusive zones (so it can sit
// over everything), so tiny invisible windows on each edge reserve the space
// that tiled windows must keep clear of. Same trick as Caelestia. Where
// Hyprland can reserve the edges itself it does (services/Reserved.qml), and
// these windows aren't made.
Scope {
    id: root

    required property ShellScreen screen
    // the bar's edge takes the bar's width (bar.side), the others the frame's
    property int leftZone
    property int rightZone
    property int topZone
    property int bottomZone
    readonly property var edges: [leftZone, topZone, rightZone, bottomZone]

    function report(): void {
        if (Reserved.compositor && screen)
            Reserved.set(screen.name, edges);
    }

    onEdgesChanged: report()
    Component.onCompleted: report()
    Component.onDestruction: Reserved.forget(screen?.name ?? "")

    Connections {
        target: Reserved

        function onCompositorChanged(): void {
            root.report();
        }
    }

    component Zone: PanelWindow {
        screen: root.screen
        visible: Reserved.decided && !Reserved.compositor
        color: "transparent"
        mask: Region {}
        implicitWidth: 1
        implicitHeight: 1
        WlrLayershell.namespace: "criticality-exclusion"
        WlrLayershell.layer: WlrLayer.Bottom
    }

    Zone {
        anchors.left: true
        exclusiveZone: root.leftZone
    }
    Zone {
        anchors.top: true
        exclusiveZone: root.topZone
    }
    Zone {
        anchors.right: true
        exclusiveZone: root.rightZone
    }
    Zone {
        anchors.bottom: true
        exclusiveZone: root.bottomZone
    }
}
