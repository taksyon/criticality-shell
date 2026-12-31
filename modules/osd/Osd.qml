// modules/osd/Osd.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components

// The level gauges: a plate driven out of the right side of the frame with
// the output volume and the screen backlight as vertical rod tracks, like
// the rod-position indicators on a reactor console. It comes out by itself
// when either level changes (keys, a gesture, another app), stays while the
// pointer is on it, and goes back in a moment after the last change. Touch
// the right edge to bring it out by hand (it waits for the pointer to rest
// there a moment: windows keep their scrollbars on that edge); drag, click
// or scroll a rod to set it, click the readout to mute. The wheel sets a
// rod only once the pointer has moved since the plate came out, so a
// scroll meant for the window it came out over never reaches the levels.
Item {
    id: root

    required property real thickness
    // laid out for the right frame and shown mirrored in the left one (a
    // bar on the right): the window flips this whole item, and what is
    // read on the plate is flipped back
    property bool mirrored: false
    // levels changing bring it out only where this is set (the focused screen)
    property bool follows: true
    // something on this screen already shows the volume (the audio popout)
    property bool quiet: false

    property bool isOpen: false
    readonly property alias hitbox: clipper
    readonly property alias trigger: trigger
    readonly property bool triggerHovered: triggerHover.hovered
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    readonly property real frameEdge: width - thickness
    readonly property real centreY: Math.round(thickness + (height - thickness * 2) / 2)

    // 0 in the frame .. 1 out; driven by `drive`, never bound
    property real reveal: 0
    readonly property real bodyWidth: gauges.implicitWidth + gap * 2
    readonly property real bodyHeight: gauges.implicitHeight + gap * 2

    readonly property bool showBrightness: Config.osd.brightness && Brightness.available

    // how long the pointer rests on the edge before it comes out
    readonly property int dwell: 350
    // the wheel works the rods: only after the pointer has moved on the
    // plate since it came out (where it stood when it came out, on screen)
    property bool wheelArmed: false
    property var outAt: null
    onIsOpenChanged: {
        wheelArmed = false;
        outAt = null;
    }

    function show(): void {
        if (!Config.osd.enabled)
            return;
        isOpen = true;
        Stacking.raise("levels");
        hideTimer.restart();
    }

    function hide(): void {
        hideTimer.stop();
        isOpen = false;
    }

    // a level changed somewhere
    function changed(): void {
        if (armed && follows && !quiet)
            show();
        else if (isOpen)
            hideTimer.restart();
    }

    // the levels all "change" as the services come up; ignore that
    property bool armed: false

    Timer {
        running: true
        interval: 2500
        onTriggered: root.armed = true
    }

    Connections {
        target: Audio

        function onVolumeChanged(): void {
            root.changed();
        }
        function onMutedChanged(): void {
            root.changed();
        }
    }

    Connections {
        target: Brightness
        enabled: root.showBrightness

        function onRawChanged(): void {
            // only a change the shell asked for: not the idle dimmer's own,
            // nor one from outside (wluma, brightnessctl run by hand)
            if (Brightness.hushed || !Brightness.asked)
                return;
            root.changed();
        }
    }

    Timer {
        id: hideTimer

        interval: Math.max(300, Config.osd.hideDelay)
        onTriggered: if (!plateHover.hovered && !triggerHover.hovered)
            root.isOpen = false
    }

    Drive {
        target: root
        sound: "osd"
        open: root.isOpen
        stroke: Tokens.anim.osdStroke
        // a panel's own pair of sounds, not the drawers'
        soundOut: "panel-out"
        soundIn: "panel-in"
        kick: kick
        axis: "x"
        outward: -1
    }

    // where it lives: a mark in the right frame, lit while it's out
    Rectangle {
        x: root.width - root.thickness / 2 - width / 2
        y: root.centreY - height / 2
        width: 2
        height: Tokens.s(34)
        // (dark: only while it is out; the service bay has its LEVELS key)
        visible: Config.osd.enabled && root.thickness > 2 && !FrameTools.bay && FrameTools.has("levels") && (!FrameTools.dark || root.isOpen)
        color: root.isOpen ? Colours.coolant : Colours.overlay0
        opacity: root.isOpen ? 1 : 0.7

        Behavior on color {
            enabled: root.thickness > 2
            CAnim {
                duration: Tokens.anim.fast
            }
        }
    }

    // the strip of right frame that brings it out
    Item {
        id: trigger

        x: root.width - width
        y: root.centreY - height / 2
        // zero-sized when off, so the input mask lets the edge through
        width: visible ? Math.max(Tokens.s(4), root.thickness) : 0
        height: visible ? Math.max(Tokens.s(160), root.bodyHeight * 0.6) : 0
        visible: Config.osd.enabled && Config.osd.showOnHover && root.thickness > 0 && !FrameTools.bay && FrameTools.has("levels")

        HoverHandler {
            id: triggerHover

            onHoveredChanged: {
                if (hovered) {
                    dwellTimer.restart();
                } else {
                    dwellTimer.stop();
                    hideTimer.restart();
                }
            }
        }
    }

    Timer {
        id: dwellTimer

        interval: root.dwell
        onTriggered: if (triggerHover.hovered)
            root.show()
    }

    // the visible window of the drawer, just inside the right frame edge
    Item {
        id: clipper

        x: root.frameEdge + 1 - width
        y: root.centreY - root.bodyHeight / 2 - root.gusset
        width: (root.bodyWidth + 2) * root.reveal
        height: root.bodyHeight + root.gusset * 2
        clip: true
        visible: root.reveal > 0

        HoverHandler {
            id: plateHover

            // Qt sends hover moves as the plate slides under a pointer
            // standing still: on screen it hasn't moved, so it isn't armed
            onPointChanged: {
                if (root.wheelArmed || !hovered)
                    return;
                const p = point.scenePosition;
                if (!root.outAt)
                    root.outAt = Qt.point(p.x, p.y);
                else if (Math.abs(p.x - root.outAt.x) + Math.abs(p.y - root.outAt.y) >= 3)
                    root.wheelArmed = true;
            }
            onHoveredChanged: {
                if (hovered)
                    hideTimer.stop();
                else
                    hideTimer.restart();
            }
        }

        Item {
            id: drawer

            // its frame side stays on the frame edge; the rest slides out
            x: root.frameEdge - root.bodyWidth * root.reveal - clipper.x
            width: root.bodyWidth
            height: parent.height

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the plate joins it (an
            // opaque frame; a see-through one leaves a gap in the line
            // instead, where this strip would only darken the frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                x: root.bodyWidth - 0.25
                width: 1.5
                height: parent.height
                color: Colours.frame
            }
            // and keeps the frame's own column the frame's colour while the
            // plate moves: its knock at the end stop would otherwise push
            // the plate's edge into the frame for an instant (a grey strip)
            // (only over an opaque frame: on a see-through one it would
            // darken that column for good)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                x: root.frameEdge - clipper.x - drawer.x - kick.x
                width: 1
                height: parent.height
                color: Colours.frame
            }

            MachinedPlate {
                edge: "right"
                along: root.bodyHeight
                out: root.bodyWidth
                gusset: root.gusset
                cutStart: Tokens.s(18)
                cutEnd: Tokens.s(10)
                notchAt: 0.5
                accent: Colours.coolant
            }

            RowLayout {
                id: gauges

                // (the window lays this module out mirrored, for the left
                // frame: what is read stays the right way round)
                transform: Scale {
                    origin.x: gauges.width / 2
                    xScale: root.mirrored ? -1 : 1
                }

                x: root.gap + 2
                y: root.gusset + root.gap
                spacing: Tokens.s(16)

                Gauge {
                    heading: "VOL"
                    icon: Audio.volumeIcon(Audio.volume, Audio.muted)
                    // 0..150% up the rod, the top third in amber
                    value: Audio.volume
                    range: 1.5
                    muted: Audio.muted
                    colour: Colours.coolant
                    onAdjust: v => Audio.setVolume(v)
                    wheelArmed: root.wheelArmed
                    onToggle: {
                        Sounds.play(Audio.muted ? "lever-on" : "lever-off");
                        Audio.toggleMute();
                    }
                }

                Gauge {
                    visible: root.showBrightness
                    heading: "LUM"
                    icon: Brightness.value < 0.35 ? "brightness_low" : Brightness.value < 0.7 ? "brightness_medium" : "brightness_high"
                    value: Brightness.value
                    colour: Colours.hazard
                    onAdjust: v => Brightness.set(v)
                    wheelArmed: root.wheelArmed
                }
            }
        }
    }

    component Gauge: ColumnLayout {
        id: gauge

        property string heading
        property string icon
        property real value
        property real range: 1
        property bool muted
        property bool wheelArmed: true
        property color colour

        signal adjust(real v)
        signal toggle

        spacing: Tokens.s(8)

        Txt {
            Layout.alignment: Qt.AlignHCenter
            text: gauge.heading
            label: true
            font.pixelSize: Tokens.font.tiny
        }

        Icon {
            Layout.alignment: Qt.AlignHCenter
            text: gauge.icon
            fill: 1
            size: 18
            color: gauge.muted ? Colours.accent : gauge.colour
        }

        Item {
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: rod.width + Tokens.s(10)
            implicitHeight: rod.height

            // engraved scale: a tick every quarter, a long one at 100%
            Repeater {
                model: 5

                Rectangle {
                    required property int index
                    readonly property real at: index / 4 / gauge.range

                    visible: at <= 1
                    x: 0
                    y: Math.round(rod.height * (1 - at)) - (index === 4 ? 1 : 0)
                    width: index === 4 ? Tokens.s(6) : Tokens.s(3)
                    height: 1
                    color: index === 4 && gauge.range > 1 ? Colours.hazard : Colours.engraving
                }
            }

            RodBar {
                id: rod

                x: Tokens.s(10)
                width: Tokens.s(14)
                height: Tokens.s(168)
                vertical: true
                cells: 24
                interactive: true
                gap: 2
                value: gauge.value / gauge.range
                overFrom: 1 / gauge.range
                step: 0.05 / gauge.range
                colour: gauge.muted ? Colours.surface2 : gauge.colour
                wheelArmed: gauge.wheelArmed
                overColour: gauge.muted ? Colours.surface2 : Colours.hazard
                onMoved: v => gauge.adjust(v * gauge.range)
            }
        }

        Txt {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: Tokens.s(40)
            horizontalAlignment: Text.AlignHCenter
            text: gauge.muted ? "MUTE" : Math.round(gauge.value * 100)
            color: gauge.muted ? Colours.accent : Colours.bright
            font.pixelSize: gauge.muted ? Tokens.font.tiny : Tokens.font.body
            font.weight: Font.Bold
            font.letterSpacing: gauge.muted ? 1 : 0

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: gauge.toggle()
            }
        }
    }
}
