// modules/background/Core.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services

// The live wallpaper (wallpaper.live): the reactor core seen from above,
// filling the background. Each fuel assembly is one CPU core's share of the
// load and glows from dark plate up to Cherenkov blue as that core works;
// coolant rises through the channels between them, faster the fuller the
// memory is; the whole pool breathes a slow blue glow with the plant's
// activity.
//
// It is cheap on purpose. Nothing here is a Canvas: the assemblies are
// plain rectangles, the glow is one gradient drawn once and cached, and a
// dozen coolant streaks move. Nothing here is a Behavior either: an
// animation of its own runs at the display's rate and has this
// screen-sized window drawn again at every frame. All that moves or eases
// (the streaks, the glow, the assemblies taking a new sample) is stepped
// on one tick of its own, appearance.ambientFps times a second. (Not the
// shell's shared tick, services/Pulse.qml: that one slows with the load,
// which says nothing about how fast the coolant goes, and to hold it up
// would have every other part on it drawn as often.) All of it holds as
// it is while `running` is false: the screen locked or off, or a
// fullscreen window over it.
Rectangle {
    id: root

    objectName: "liveCore"
    // over the image, not through it
    color: Colours.background

    // false holds the picture as it is
    property bool running: true
    readonly property bool moving: running && visible
    // stepping: not with the ambient motion turned off (ambientFps 0, or
    // no animation at all), when a sample is shown as it comes
    readonly property bool ticking: moving && Pulse.cap > 0 && Tokens.anim.speed > 0

    readonly property var usage: Plant.monitor.coreUsage
    readonly property int cores: Math.max(1, usage.length)
    // (not readonly: the rig gives it a figure of its own)
    property real mem: Plant.pressure
    readonly property real activity: Plant.activity

    // How far the coolant has risen, in sides of the core, added up a
    // tick at a time. Its speed follows the memory; worked out as time x
    // speed, every sample that moved the memory figure by a hair rescaled
    // the whole way come since the shell started, and the streaks leapt,
    // forwards or back.
    property real flow: 0
    // the glow's brightness, eased towards wantGlow() on the tick, and
    // the seconds it has breathed for
    property real glow: 0
    property real clock: 0
    // The assemblies go from the sample before to the last one as `mix`
    // runs 0 to 1, on the tick: each core's share as it is shown now is
    // in `levels`.
    property var before: []
    property var after: []
    property real mix: 1
    readonly property var levels: {
        const out = [];
        for (let i = 0; i < cores; i++) {
            const a = before[i] ?? 0, b = after[i] ?? 0;
            out.push(a + (b - a) * mix);
        }
        return out;
    }
    // when the last tick was taken, in seconds; -1 after a pause, so
    // that the pause is not taken for one long step
    property real last: -1

    // (a slow breath, 9 s round, over what the load gives)
    function wantGlow(): real {
        return 0.25 + 0.55 * activity * (0.925 + 0.075 * Math.sin(clock * 2 * Math.PI / 9));
    }
    // the last sample: eased to from what is shown, or shown at once
    // where nothing steps
    function take(): void {
        before = ticking ? levels : usage;
        after = usage;
        mix = ticking ? 0 : 1;
        if (!ticking)
            glow = wantGlow();
    }
    function step(): void {
        const now = Date.now() / 1000;
        // the step in seconds: none for the first tick after a pause, and
        // none for one too long to be a tick (the machine asleep, the
        // clock put right)
        let dt = last < 0 ? 0 : now - last;
        if (dt < 0 || dt > 1.5)
            dt = 0;
        last = now;
        clock += dt;
        flow += dt * (0.03 + 0.12 * mem);
        glow += (wantGlow() - glow) * Math.min(1, dt * 3);
        if (mix < 1)
            mix = Math.min(1, mix + dt / (0.6 * Tokens.anim.speed));
    }

    onUsageChanged: if (moving)
        take()
    // (on show again, or the stepping turned off in the middle of an
    // ease: what the plant says now)
    onTickingChanged: {
        last = -1;
        if (moving)
            take();
    }
    Component.onCompleted: take()

    // assemblies across the core's widest row; the core is the circle of
    // them that fits in the shorter side of the screen
    readonly property int across: 15
    readonly property real side: Math.min(width, height) * 0.82
    readonly property real pitch: side / across
    readonly property real cell: pitch * 0.82

    // where the assemblies sit: a square lattice cut to a circle, the
    // corners left as reflector
    readonly property var lattice: {
        const out = [];
        const r = across / 2;
        for (let y = 0; y < across; y++)
            for (let x = 0; x < across; x++) {
                const dx = x + 0.5 - r, dy = y + 0.5 - r;
                if (dx * dx + dy * dy <= r * r * 0.96)
                    out.push({
                        x: x,
                        y: y,
                        // the middle is hotter than the rim, as in a real core
                        peak: 1 - 0.45 * Math.sqrt(dx * dx + dy * dy) / r
                    });
            }
        return out;
    }

    Timer {
        interval: Math.round(1000 / Math.max(1, Pulse.cap))
        repeat: true
        running: root.ticking
        onTriggered: root.step()
    }

    // the pool's glow: one radial gradient, rendered once to a texture;
    // only its opacity follows the load, a breath on top of it
    Shape {
        anchors.centerIn: parent
        width: root.side * 1.5
        height: width
        layer.enabled: true
        opacity: root.glow

        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: root.side * 0.75
                centerY: root.side * 0.75
                centerRadius: root.side * 0.75
                focalX: centerX
                focalY: centerY
                GradientStop {
                    position: 0
                    color: Qt.alpha(Colours.coolant, 0.55)
                }
                GradientStop {
                    position: 0.55
                    color: Qt.alpha(Colours.coolant, 0.12)
                }
                GradientStop {
                    position: 1
                    color: "transparent"
                }
            }
            PathRectangle {
                width: root.side * 1.5
                height: root.side * 1.5
            }
        }
    }

    // the lattice
    Item {
        id: lattice

        anchors.centerIn: parent
        width: root.side
        height: root.side

        // the vessel wall
        Rectangle {
            anchors.centerIn: parent
            width: root.side * 1.04
            height: width
            radius: width / 2
            color: "transparent"
            border.width: Math.max(1, Tokens.s(2))
            border.color: Qt.alpha(Colours.outlineVariant, 0.8)
        }

        Repeater {
            model: root.lattice

            Rectangle {
                id: fuel

                required property var modelData
                required property int index

                // one core's load, weighted by where the assembly sits
                // (in 64 steps: a figure that moves by less changes
                // nothing here, so an idle sample redraws next to none)
                readonly property real heat: Math.round(Math.min(1, (root.levels[index % root.cores] ?? 0) * (0.55 + 0.45 * modelData.peak) * 1.15) * 64) / 64

                x: modelData.x * root.pitch + (root.pitch - root.cell) / 2
                y: modelData.y * root.pitch + (root.pitch - root.cell) / 2
                width: root.cell
                height: root.cell
                radius: Tokens.s(2)
                color: Qt.tint(Colours.surfaceContainer, Qt.alpha(Colours.coolant, 0.08 + 0.8 * heat))
                border.width: 1
                border.color: Qt.alpha(Colours.coolant, 0.15 + 0.6 * heat)
            }
        }

        // coolant: streaks rising up the gaps between columns, quicker the
        // fuller the memory. Clipped to the vessel by its square, which is
        // near enough under the glow.
        Item {
            anchors.fill: parent
            clip: true

            Repeater {
                model: 12

                Rectangle {
                    required property int index

                    // a gap between columns, spread across the core
                    readonly property int gap: 1 + Math.round(index * (root.across - 2) / 11)
                    // (each a little quicker or slower than the flow)
                    readonly property real pace: 0.8 + 0.4 * ((index * 7) % 5) / 4
                    readonly property real span: root.side + height

                    x: gap * root.pitch - width / 2
                    width: Math.max(1, Tokens.s(2))
                    height: root.pitch * 2.5
                    objectName: "coolant"
                    y: root.side - ((root.flow * root.side * pace + index * root.side * 0.37) % span)
                    radius: width / 2
                    opacity: 0.35 + 0.4 * root.mem
                    gradient: Gradient {
                        GradientStop {
                            position: 0
                            color: Qt.alpha(Colours.coolant, 0.9)
                        }
                        GradientStop {
                            position: 1
                            color: "transparent"
                        }
                    }
                }
            }
        }
    }
}
