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

    implicitWidth: 120
    implicitHeight: 120

    Timer {
        // 12.5 fps at full power, a slow flicker when idle
        interval: Math.round(80 / Math.max(0.25, root.activity))
        repeat: true
        running: root.running && root.visible && !root.scram
        onTriggered: root.frame = (root.frame + 1) % 40
    }

    // one frame clock turns both rings, so speed follows `activity` live
    FrameAnimation {
        running: root.running && root.visible && root.showRings
        onTriggered: {
            const rate = 0.3 + root.activity * 1.7; // ~6 to 40 deg/s
            dial.rotation = (dial.rotation + frameTime * 6 * rate) % 360;
            band.rotation = (band.rotation - frameTime * 10 * rate) % 360;
        }
    }

    Image {
        visible: root.showGlow
        anchors.centerIn: parent
        width: parent.width * 1.6
        height: width
        source: Assets.url(root.scram ? "glow-red.png" : "glow-teal.png")
        sourceSize: Qt.size(360, 360)
        smooth: true
        opacity: (root.scram ? 0.55 : 0.5 + 0.4 * root.activity) * breathe.value

        QtObject {
            id: breathe

            property real value: 0.85

            SequentialAnimation on value {
                loops: Animation.Infinite
                running: root.running && root.visible
                NumberAnimation { to: 1.0; duration: 2600; easing.type: Easing.InOutSine }
                NumberAnimation { to: 0.7; duration: 2600; easing.type: Easing.InOutSine }
            }
        }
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

    Image {
        anchors.centerIn: parent
        width: parent.width * (root.showRings ? 0.7 : 1)
        height: width
        source: Assets.core(root.frame)
        sourceSize: Qt.size(192, 192)
        smooth: true
        mipmap: true
        opacity: root.scram ? 0.25 : 1

        Behavior on opacity {
            Anim { duration: Tokens.anim.slow }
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
