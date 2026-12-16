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
        // a bar popout coming out (it glitches on the way: see GlitchHit)
        readonly property int popout: 300 * speed

        // Motion is mechanical, not organic: things are driven, they don't
        // float. Each curve is a list of cubic segments (c1, c2, end).
        //
        // servo: accelerates hard, arrives still moving, stops dead and
        // rebounds a hair, as a positioning servo does. The default.
        readonly property var servo: [0.3, 0, 0.45, 1.07, 0.7, 1.03, 0.8, 1.0, 0.88, 0.995, 1, 1]
        // actuator: a two-stage stroke. Drives 60% of the way, catches on a
        // detent, then drives home and hits the stop. For drawers and doors.
        readonly property var actuator: [0.18, 0, 0.3, 0.6, 0.42, 0.6, 0.46, 0.6, 0.5, 0.6, 0.54, 0.6, 0.66, 0.6, 0.88, 0.9, 1, 1]
        // popout: out fast and easing in, no overshoot or knock; the bar
        // popouts glitch instead
        readonly property var popoutCurve: [0.2, 0.8, 0.35, 1, 1, 1]
        // retract: pulled back in, picking up speed as it goes
        readonly property var retractCurve: [0.45, 0, 0.85, 0.45, 1, 1]
        // slide: sets off gently and eases to rest, with nothing to hit. For
        // a drawer that should go back in without the knock.
        readonly property var slide: [0.4, 0, 0.2, 1, 1, 1]

        // Strokes for the drawers that still move like machines (the
        // dashboard, the launcher, the level gauges: see Drive). knockAt is
        // where on the stroke the plate knocks (a detent it catches on, or
        // the end stop); -1 for none.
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
                // dropped from an overhead drawer: heavy, so it falls the
                // way a weight does, slow off the latch and still gathering
                // speed when it hits the bottom stop. `rebound` is how many
                // pixels it comes back up off the stop before it sits (0
                // for none). The dashboard opening.
                drop: {
                    curve: [0.45, 0, 0.8, 0.4, 1, 1],
                    duration: 340 * speed,
                    knockAt: -1,
                    amount: 0,
                    rebound: 5
                },
                // pushed back up into its drawer: starts slow against its
                // weight and picks up speed until it's gone. The dashboard
                // closing.
                lift: {
                    curve: [0.45, 0, 0.75, 0.3, 1, 1],
                    duration: 320 * speed,
                    knockAt: -1,
                    amount: 0
                },
                // a heavy ram: gathers speed the whole way and slams the stop
                ram: {
                    curve: [0.5, 0, 0.82, 0.55, 1, 1],
                    duration: 300 * speed,
                    knockAt: 1,
                    amount: 4
                }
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
