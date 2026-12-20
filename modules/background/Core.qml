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
// plain rectangles whose colour changes once a plant sample (a second or
// so), the glow is one gradient drawn once and cached, and only a dozen
// coolant streaks move, on the shell's ambient tick (services/Pulse.qml)
// rather than every display frame. It stops moving while `running` is
// false: the screen locked or off, or a fullscreen window over it.
Rectangle {
    id: root

    // over the image, not through it
    color: Colours.background

    // move with the ambient tick; false holds the last frame
    property bool running: true

    // seconds of ambient motion; held while paused, so the picture
    // doesn't jump when it resumes
    property real t: 0

    readonly property var usage: Plant.monitor.coreUsage
    readonly property int cores: Math.max(1, usage.length)
    readonly property real mem: Plant.pressure
    readonly property real activity: Plant.activity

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

    Connections {
        target: Pulse
        enabled: root.running && root.visible

        function onTimeChanged(): void {
            root.t = Pulse.time;
        }
    }

    // the pool's glow: one radial gradient, rendered once to a texture;
    // only its opacity follows the load
    Shape {
        anchors.centerIn: parent
        width: root.side * 1.5
        height: width
        layer.enabled: true
        opacity: 0.25 + 0.55 * root.activity * (root.running && root.visible ? Pulse.wave(9, 0.85, 1) : 1)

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

        Behavior on opacity {
            NumberAnimation {
                duration: 900 * Tokens.anim.speed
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
                property real heat: Math.min(1, (root.usage[index % root.cores] ?? 0) * (0.55 + 0.45 * modelData.peak) * 1.15)

                x: modelData.x * root.pitch + (root.pitch - root.cell) / 2
                y: modelData.y * root.pitch + (root.pitch - root.cell) / 2
                width: root.cell
                height: root.cell
                radius: Tokens.s(2)
                color: Qt.tint(Colours.surfaceContainer, Qt.alpha(Colours.coolant, 0.08 + 0.8 * heat))
                border.width: 1
                border.color: Qt.alpha(Colours.coolant, 0.15 + 0.6 * heat)

                Behavior on heat {
                    NumberAnimation {
                        duration: 600 * Tokens.anim.speed
                    }
                }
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
                    readonly property real speed: root.side * (0.03 + 0.12 * root.mem) * (0.8 + 0.4 * ((index * 7) % 5) / 4)
                    readonly property real span: root.side + height

                    x: gap * root.pitch - width / 2
                    width: Math.max(1, Tokens.s(2))
                    height: root.pitch * 2.5
                    y: root.side - ((root.t * speed + index * root.side * 0.37) % span)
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
