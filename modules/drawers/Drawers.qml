// modules/drawers/Drawers.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config

// One frame + bar per screen.
Variants {
    model: Quickshell.screens

    Scope {
        id: scope

        required property ShellScreen modelData
        readonly property bool excluded: Config.bar.excludedScreens.includes(modelData.name)
        // the frame window, for the test rig's probe (modules/rig)
        readonly property alias frame: win

        Exclusions {
            screen: scope.modelData
            leftZone: win.exclusiveLeft
            rightZone: win.exclusiveRight
            topZone: win.exclusiveTop
            bottomZone: win.exclusiveBottom
        }

        ContentWindow {
            id: win

            screen: scope.modelData
            barEnabled: !scope.excluded
        }
    }
}
