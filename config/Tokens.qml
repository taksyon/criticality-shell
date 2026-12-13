pragma Singleton

import QtQuick
import Quickshell

// Design tokens: spacing, type sizes, motion. Colours live in Colours.
Singleton {
    id: root

    readonly property QtObject font: QtObject {
        readonly property string mono: Config.appearance.font
        readonly property string icon: Config.appearance.iconFont
        // control-room labels are small, wide-tracked capitals
        readonly property real tiny: 9
        readonly property real small: 10
        readonly property real body: 12
        readonly property real large: 15
        readonly property real huge: 22
        readonly property real tracking: 2.2 // letterSpacing for labels
        readonly property real trackingWide: 3.4
    }

    readonly property QtObject spacing: QtObject {
        readonly property int xs: 2
        readonly property int s: 4
        readonly property int m: 8
        readonly property int l: 12
        readonly property int xl: 18
    }

    readonly property QtObject bar: QtObject {
        readonly property int width: Math.max(40, Config.bar.width)
        readonly property int inner: width - 12 // width of the plates inside the bar
        readonly property int padding: 8
    }

    readonly property QtObject anim: QtObject {
        readonly property real speed: Config.appearance.animationSpeed
        readonly property int fast: 140 * speed
        readonly property int normal: 260 * speed
        readonly property int slow: 420 * speed
        readonly property int spatial: 380 * speed
        // decelerate hard, like a heavy control rod settling into place
        readonly property var curve: [0.2, 0, 0, 1, 1, 1]
        readonly property var emphasized: [0.05, 0.7, 0.1, 1, 1, 1]
    }
}
