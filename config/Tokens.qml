pragma Singleton

import QtQuick
import Quickshell

// Design tokens: spacing, type sizes, motion. Colours live in Colours.
Singleton {
    id: root

    readonly property QtObject font: QtObject {
        readonly property string mono: Config.appearance.font
        readonly property string sans: Config.appearance.sansFont
        readonly property string icon: Config.appearance.iconFont
        // appearance.fontScale: every size below goes through it
        readonly property real scale: Math.max(0.5, Math.min(3, Config.appearance.fontScale))
        // control-room labels are small, wide-tracked capitals. The sizes
        // are logical pixels: at 1x on a ~96 DPI screen, 14 px is the usual
        // desktop body size, and 11 px about the least that reads easily
        readonly property int tiny: px(11)
        readonly property int small: px(12)
        readonly property int body: px(14)
        readonly property int large: px(17)
        readonly property int huge: px(26)

        // a size in px, scaled
        function px(size: real): int {
            return Math.round(size * scale);
        }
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
        // a drawer's full stroke, detent included
        readonly property int actuate: 460 * speed
        // any drawer pulled back in
        readonly property int retract: 210 * speed

        // Motion is mechanical, not organic: things are driven, they don't
        // float. Each curve is a list of cubic segments (c1, c2, end).
        //
        // servo: accelerates hard, arrives still moving, stops dead and
        // rebounds a hair, as a positioning servo does. The default.
        readonly property var servo: [0.3, 0, 0.45, 1.07, 0.7, 1.03, 0.8, 1.0, 0.88, 0.995, 1, 1]
        // actuator: a two-stage stroke. Drives 60% of the way, catches on a
        // detent, then drives home and hits the stop. For drawers and doors.
        readonly property var actuator: [0.18, 0, 0.3, 0.6, 0.42, 0.6, 0.46, 0.6, 0.5, 0.6, 0.54, 0.6, 0.66, 0.6, 0.88, 0.9, 1, 1]
        // retract: pulled back in, picking up speed as it goes
        readonly property var retractCurve: [0.45, 0, 0.85, 0.45, 1, 1]

        // Strokes for the popout drawers. Not every drawer is the same
        // machine: most run out on smooth slides, a few are heavier and you
        // feel them. knockAt is where on the stroke the plate knocks (a
        // detent it catches on, or the end stop); -1 for none.
        readonly property var strokes: ({
                // a plain slide on good bearings, slowing into place
                slide: {
                    curve: [0.22, 1, 0.36, 1, 1, 1],
                    duration: 280 * speed,
                    knockAt: -1,
                    amount: 0
                },
                // servo-positioned: arrives a hair past and settles
                servo: {
                    curve: servo,
                    duration: 320 * speed,
                    knockAt: -1,
                    amount: 0
                },
                // two-stage: catches on a detent 60% out, knocks, drives home
                stage: {
                    curve: actuator,
                    duration: 460 * speed,
                    knockAt: 0.6,
                    amount: 2.5
                },
                // locking in: runs almost the whole way, catches just short
                // of the end, then snaps the last few percent into the lock
                // with the knock. Used both ways by the dashboard, so it
                // locks open and locks shut.
                lock: {
                    curve: [0.2, 0, 0.32, 0.93, 0.56, 0.93, 0.62, 0.93, 0.68, 0.93, 0.76, 0.93, 0.86, 0.93, 0.92, 0.955, 1, 1],
                    duration: 480 * speed,
                    knockAt: 1,
                    amount: 3
                },
                // a heavy ram: gathers speed the whole way and slams the stop
                ram: {
                    curve: [0.5, 0, 0.82, 0.55, 1, 1],
                    duration: 300 * speed,
                    knockAt: 1,
                    amount: 4
                }
            })
        // which drawer runs on which stroke; anything else slides
        readonly property var popoutStrokes: ({
                core: "stage",
                session: "ram",
                audio: "servo",
                bluetooth: "servo",
                window: "servo",
                battery: "servo"
            })

        // the level gauges pop out often, so they slide; the launcher
        // is driven out on a servo
        readonly property string osdStroke: "slide"
        readonly property string launcherStroke: "servo"

        // smooth deceleration, for colour (an overshoot there would flash)
        readonly property var curve: [0.2, 0, 0, 1, 1, 1]
        readonly property var emphasized: [0.05, 0.7, 0.1, 1, 1, 1]
    }
}
