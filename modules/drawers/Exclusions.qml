pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland

// The frame is drawn by a window that ignores exclusive zones (so it can sit
// over everything), so tiny invisible windows on each edge reserve the space
// that tiled windows must keep clear of. Same trick as Caelestia.
Scope {
    id: root

    required property ShellScreen screen
    property int leftZone
    property int zone

    component Zone: PanelWindow {
        screen: root.screen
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
        exclusiveZone: root.zone
    }
    Zone {
        anchors.right: true
        exclusiveZone: root.zone
    }
    Zone {
        anchors.bottom: true
        exclusiveZone: root.zone
    }
}
