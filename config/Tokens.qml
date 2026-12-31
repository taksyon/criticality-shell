// config/Tokens.qml
pragma Singleton

import QtQuick
import Quickshell

// Design tokens: spacing, type sizes, motion. Colours live in Colours.
Singleton {
    id: root

    // How big the shell's own furniture is drawn, from appearance.fontScale.
    // Text always takes the font scale whole (font.px). Between uiLo and uiHi
    // only the text changes and every plate keeps its size (ui is 1); past
    // either end the plates grow or shrink in step with the text, so a large
    // scale gives a large shell and not large words in small boxes.
    readonly property real uiLo: 0.85
    readonly property real uiHi: 1.1
    readonly property real uiNatural: font.scale / Math.max(uiLo, Math.min(uiHi, font.scale))
    // The most the shell may grow and its big panels still fit the smallest
    // screen connected, as laid out at ui 1. Across, the dashboard is the
    // measure: 956 px with its gussets, clear of a bar's width (52) either
    // side of the screen's centre. Down, the core monitor popout: the
    // tallest panel, about 780 with the frame. In the screens' own
    // (logical) px, as every length here is.
    readonly property real fitWidth: 1064
    readonly property real fitHeight: 790
    readonly property real uiFit: {
        let fit = Infinity;
        for (const scr of Quickshell.screens)
            fit = Math.min(fit, scr.width / fitWidth, scr.height / fitHeight);
        return fit;
    }
    // In steps of 1/40, so that sizes move together and seldom. The fit
    // only ever holds growth back: it never takes the shell under ui 1, as
    // a screen too small for today's layout is no better served by a
    // smaller one with full-size text in it.
    readonly property real ui: {
        const step = 40;
        let u = Math.round(uiNatural * step) / step;
        if (u > 1)
            u = Math.max(1, Math.min(u, Math.floor(uiFit * step) / step));
        return u;
    }

    // a length in px at the UI scale, whole. At ui 1 it is n itself, so the
    // default layout is exactly what is written
    function s(n: real): real {
        return ui === 1 ? n : Math.round(n * ui);
    }
    // A length that goes with the text and not with the plates: n at the
    // font scale, whole. For a window of forms (the settings), where a box
    // is sized by the words in it, so the two must grow together at every
    // scale and not only past uiLo and uiHi.
    function t(n: real): real {
        return font.scale === 1 ? n : Math.round(n * font.scale);
    }
    // an Icon's `size` (which Icon takes at the UI scale) for one that goes
    // with the text
    function ti(n: real): int {
        return Math.round(n * font.scale / ui);
    }
    // the same, not rounded: for drawing maths (centres, radii, path points)
    function sf(n: real): real {
        return n * ui;
    }

    readonly property QtObject font: QtObject {
        readonly property string mono: Config.appearance.font
        // The panel font's letters are all one width: an "i" takes the
        // room of a "W". A grid of cells (a terminal) and code need that,
        // and the panel font may be a sans. The default, Hack Nerd Font
        // Propo, counts: only its icons are proportional.
        // (advanceWidth() is a call, not a property: the font is read for
        // the binding to follow it)
        readonly property bool monoFixed: {
            monoFace.font;
            return Math.abs(monoFace.advanceWidth("i") - monoFace.advanceWidth("W")) < 0.5 && Math.abs(monoFace.advanceWidth(".") - monoFace.advanceWidth("M")) < 0.5;
        }
        // The face for text set in columns (the terminal's screen, the
        // editor's code): the panel font when it is monospaced, else the
        // system's monospace.
        readonly property string fixed: monoFixed ? mono : "monospace"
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

    // the panel font, measured for font.monoFixed
    FontMetrics {
        id: monoFace

        font.family: Config.appearance.font
        font.pixelSize: 20
    }

    readonly property QtObject spacing: QtObject {
        readonly property int xs: root.s(2)
        readonly property int s: root.s(4)
        readonly property int m: root.s(8)
        readonly property int l: root.s(12)
        readonly property int xl: root.s(18)
    }

    // bar.width, bar.height and border.* in the settings are px at ui 1
    readonly property QtObject bar: QtObject {
        // along the top or bottom of the screen (bar.side), not up a side
        readonly property bool horizontal: Config.bar.side === "top" || Config.bar.side === "bottom"
        // the bar's thickness across the screen edge: bar.width standing up
        // a side, bar.height lying along the top or bottom
        readonly property int width: widthOf(horizontal)
        readonly property int inner: innerOf(horizontal) // across the plates inside the bar

        // the same for a bar lying along (`along`) or standing up, wherever
        // it is now: the bar's entries go by their own bar's (a bar being
        // carried to another edge is drawn as it will stand there)
        function widthOf(along: bool): int {
            return root.s(Math.max(40, along ? Config.bar.height : Config.bar.width));
        }
        function innerOf(along: bool): int {
            return widthOf(along) - root.s(6) * 2;
        }
        readonly property int padding: root.s(8)

        // A screen's own bar (bar.screens.<output>: `side`, `width`,
        // `height`), which stands for everyone's above on that screen:
        // what is drawn on a screen, or sized by its bar, asks these with
        // the screen's name. With nothing of its own there (or "" for no
        // screen) they say what the ones above do.
        readonly property var sides: ["left", "right", "top", "bottom"]
        function sideOn(screen: string): string {
            const own = Config.bar.screens?.[screen]?.side;
            const side = sides.includes(own) ? own : Config.bar.side;
            return sides.includes(side) ? side : "left";
        }
        function horizontalOn(screen: string): bool {
            const side = sideOn(screen);
            return side === "top" || side === "bottom";
        }
        // bar.width (standing) or bar.height (lying `along`), as written
        function sizeOn(screen: string, along: bool): int {
            const own = Config.bar.screens?.[screen]?.[along ? "height" : "width"];
            return typeof own === "number" && own > 0 ? Math.round(own) : along ? Config.bar.height : Config.bar.width;
        }
        // the bar's thickness on that screen, where it stands now, or
        // (`along` given) lying or standing
        function widthOn(screen: string, along): int {
            return root.s(Math.max(40, sizeOn(screen, along === undefined ? horizontalOn(screen) : !!along)));
        }
    }

    readonly property QtObject border: QtObject {
        readonly property int thickness: root.s(Config.border.thickness)
        readonly property int rounding: root.s(Config.border.rounding)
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
        // the editor's bench out of the assistant's plate, and back in: a
        // plate near the width of the screen, so it takes longer about it
        // (its sound is timed to this: EditorBench)
        readonly property int bench: 480 * speed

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
        // rail: a console carried on a motorised rail, as a servo drives
        // it. It speeds up evenly, runs at one speed, brakes to 1% short of
        // its stop (by 56%), waits a beat, then takes one quick last step
        // home (70 to 76%; it locks at about 74%, where the launcher's and
        // dashboard's sounds hit) and holds. No overshoot and nothing
        // bounces: it is put there. The dashboard and the launcher coming out (RailLock
        // flashes as it locks).
        readonly property var rail: [0.04667, 0, 0.09333, 0.05372, 0.14, 0.16116, 0.24, 0.39139, 0.34, 0.62162, 0.44, 0.85185, 0.48, 0.94395, 0.52, 0.99, 0.56, 0.99, 0.60667, 0.99, 0.65333, 0.99, 0.7, 0.99, 0.72, 0.99, 0.735, 1, 0.76, 1, 0.84, 1, 0.92, 1, 1, 1]
        // railIn: the same rail run back. A beat while the motor takes
        // hold, the even speed-up, the run, and it brakes into the frame
        readonly property var railIn: [0.03333, 0, 0.06667, 0, 0.1, 0, 0.15, 0, 0.2, 0.03448, 0.25, 0.10345, 0.43333, 0.35632, 0.61667, 0.6092, 0.8, 0.86207, 0.86667, 0.95402, 0.93333, 1, 1, 1]

        // Strokes for the drawers that still move like machines (the
        // dashboard, the launcher, the level gauges: see Drive). knockAt is
        // where on the stroke the plate knocks (a detent it catches on, or
        // the end stop); -1 for none. `back`, where a stroke has one, is
        // how it goes back in, in place of the retract curve.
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
                // run out on a motorised rail (the rail curve), and back in
                // on it. knockAt 1 is the lock, where RailLock flashes. The
                // launcher (and the emoji picker, on the launcher's stroke).
                rail: {
                    curve: rail,
                    duration: 320 * speed,
                    knockAt: 1,
                    amount: 0,
                    back: {
                        curve: railIn,
                        duration: retract
                    }
                },
                // the dashboard's rail, down out of the top frame and back
                // up into it: longer, it carries more (it locks at 300 ms,
                // on the drop sound's hit)
                drop: {
                    curve: rail,
                    duration: 400 * speed,
                    knockAt: 1,
                    amount: 0
                },
                lift: {
                    curve: railIn,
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
        // is run out on its rail
        readonly property string osdStroke: "slide"
        readonly property string launcherStroke: "rail"

        // smooth deceleration, for colour (an overshoot there would flash)
        readonly property var curve: [0.2, 0, 0, 1, 1, 1]
        readonly property var emphasized: [0.05, 0.7, 0.1, 1, 1, 1]
    }
}
