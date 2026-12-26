// components/CoreView.qml
import QtQuick
import qs.config
import qs.services

// The live reactor core from the boot screens: 40 seamless core frames, the
// graduated dial and the hazard band spinning in opposite directions, and
// the Cherenkov glow breathing behind. `activity` (0..1) sets how fast it
// all turns; `scram` drops the rods: the core dims and the glow turns red.
Item {
    id: root

    property real activity: 0.3
    property bool running: Config.appearance.animateCore
    property bool scram: false
    property bool showRings: true
    property bool showGlow: true
    property int frame: 0

    implicitWidth: Tokens.s(120)
    implicitHeight: Tokens.s(120)

    // Thirty steps a second (`fluid`), for the big cores that are only up
    // for a while, in a small window of their own (the core monitor, the
    // dashboard); else on the shared ambient tick (Pulse), for the one
    // always on screen in the bar and those of the lock screen, whose one
    // window is redrawn whole for each step.
    // (Thirty, not the display's rate: the rings' edge goes about a pixel a
    // step at full power and a fraction of one at rest, and every frame of a
    // 60 or 120 Hz display was twice or four times the work for the same
    // picture.)
    property bool fluid: false
    readonly property bool moving: running && visible
    // glow brightness, breathing slowly
    property real breath: 0.85
    property real clock: 0
    property real frames: 0
    property real lastPulse: -1

    function advance(dt: real): void {
        // (a step too long to be a tick is dropped: the machine was
        // asleep. One of a second is a tick, at ambientFps 1.)
        if (dt <= 0 || dt > 1.5)
            return;
        clock += dt;
        const rate = 0.3 + activity * 1.7; // ~6 to 40 deg/s
        if (showRings) {
            dial.rotation = (dial.rotation + dt * 6 * rate) % 360;
            band.rotation = (band.rotation - dt * 10 * rate) % 360;
        }
        // the core's own frames: 12.5 fps at full power, a slow flicker
        // when idle
        if (!scram) {
            frames += dt * 12.5 * Math.max(0.25, activity);
            frame = Math.floor(frames) % 40;
        }
        breath = 0.85 + 0.15 * Math.sin(clock * 2 * Math.PI / 5.2);
    }

    // carry on from where another view of the core had got to (the bar's
    // core changes hands between two of them, see CoreLogo)
    property alias dialAngle: dial.rotation
    property alias bandAngle: band.rotation

    function adopt(other: var): void {
        clock = other.clock;
        frames = other.frames;
        frame = other.frame;
        breath = other.breath;
        dialAngle = other.dialAngle;
        bandAngle = other.bandAngle;
    }

    // (named for the rig, which looks for it under the dashboard)
    Timer {
        property real last: 0

        objectName: "coreSpin"
        running: root.moving && root.fluid
        interval: 33
        repeat: true
        onRunningChanged: last = Date.now()
        onTriggered: {
            const now = Date.now();
            // (made running, it may never have said so)
            if (last > 0)
                root.advance((now - last) / 1000);
            last = now;
        }
    }

    Connections {
        target: Pulse
        enabled: root.moving && !root.fluid

        function onTimeChanged(): void {
            if (root.lastPulse >= 0)
                root.advance(Pulse.time - root.lastPulse);
            root.lastPulse = Pulse.time;
        }
    }
    onMovingChanged: lastPulse = -1
    // keeps the shared tick going while this steps on it
    readonly property bool onPulse: moving && !fluid
    PulseReader {
        on: root.onPulse
    }

    // the viewport: a dark port into the pool, in every scheme. The ring
    // scale is drawn in pale ink, which vanishes on a light plate
    Rectangle {
        visible: root.showRings
        anchors.centerIn: parent
        width: parent.width
        height: width
        radius: width / 2
        color: Colours.display
        border.color: Colours.displayEdge
        border.width: 1
    }

    Image {
        visible: root.showGlow
        anchors.centerIn: parent
        width: parent.width * 1.6
        height: width
        source: Assets.url(root.scram ? "glow-red.png" : "glow-teal.png")
        sourceSize: Qt.size(360, 360)
        smooth: true
        opacity: (root.scram ? 0.55 : 0.5 + 0.4 * root.activity) * root.breath
    }

    Image {
        id: dial

        visible: root.showRings
        anchors.centerIn: parent
        width: parent.width
        height: width
        source: Assets.url("ring-outer.png")
        sourceSize: Qt.size(304, 304)
        smooth: true
        mipmap: true
    }

    Image {
        id: band

        visible: root.showRings
        anchors.centerIn: parent
        width: parent.width * 0.88
        height: width
        source: Assets.url("ring-hazard.png")
        sourceSize: Qt.size(256, 256)
        smooth: true
        mipmap: true
        opacity: root.scram ? 0.6 : 1
    }

    // The core's frames, all forty held loaded and one shown. A single
    // Image stepping its source had each frame's PNG decoded again as it
    // came round (Qt's cache of images nobody shows is smaller than the
    // set), on the main thread, a few times a second for good.
    Item {
        anchors.centerIn: parent
        width: parent.width * (root.showRings ? 0.7 : 1)
        height: width
        opacity: root.scram ? 0.25 : 1

        Behavior on opacity {
            Anim {
                duration: Tokens.anim.slow
            }
        }

        Repeater {
            model: 40

            Image {
                required property int index

                anchors.fill: parent
                visible: index === root.frame
                source: Assets.core(index)
                sourceSize: Qt.size(192, 192)
                asynchronous: true
                smooth: true
                mipmap: true
            }
        }
    }

    Image {
        visible: root.scram
        anchors.centerIn: parent
        width: parent.width * 0.34
        height: width
        source: Assets.url("trefoil-red.png")
        sourceSize: Qt.size(128, 128)
        smooth: true
    }
}
