import QtQuick
import qs.config
import qs.services

// A hit taken as a bad signal rather than a knock: for a few frames the
// plate jumps sideways in whole pixels, tears into offset slices of its
// accent and drops out, then snaps back clean. It drives `kick` (a
// Translate on the plate) and draws its tears over its parent, so put it
// last inside the plate. Call hit().
Item {
    id: root

    property QtObject kick
    property color tone: Colours.accent
    // the widest jump, in px
    property real amount: 3
    // how many frames it lasts
    property int frames: 6

    property bool running: false
    property int frame: 0
    property real n1: 0
    property real n2: 0
    property real n3: 0

    function hit(): void {
        if (Tokens.anim.speed <= 0)
            return;
        frame = 0;
        running = true;
        roll();
        ticker.restart();
    }

    function roll(): void {
        n1 = Math.random();
        n2 = Math.random();
        n3 = Math.random();
        if (kick)
            // never still on the first frame, so the hit always reads
            kick.x = (frame === 0 ? (n1 < 0.5 ? -1 : 1) : Math.round((n1 - 0.5) * 2)) * Math.round(amount * (frame === 0 ? 1 : 0.6));
    }

    function settle(): void {
        running = false;
        ticker.stop();
        if (kick)
            kick.x = 0;
    }

    anchors.fill: parent
    visible: running
    z: 100

    Timer {
        id: ticker

        interval: Math.max(16, 32 * Tokens.anim.speed)
        repeat: true
        onTriggered: {
            root.frame++;
            if (root.frame >= root.frames)
                root.settle();
            else
                root.roll();
        }
    }

    // a dropout: the whole plate dims for a frame
    Rectangle {
        anchors.fill: parent
        visible: root.n1 > 0.7
        color: Colours.alpha(Colours.shadow, 0.35)
    }

    // a torn band, shifted sideways and tinted with the accent
    Rectangle {
        x: Math.round((root.n3 - 0.5) * 14)
        y: Math.round(root.n2 * (parent.height - height))
        width: parent.width
        height: 3 + Math.round(root.n3 * 6)
        color: Colours.alpha(root.tone, 0.3)
    }
    // and a thinner one, brighter
    Rectangle {
        visible: root.n2 > 0.35
        x: Math.round((root.n1 - 0.5) * 10)
        y: Math.round(root.n3 * (parent.height - height))
        width: parent.width * (0.4 + root.n2 * 0.6)
        height: 1 + Math.round(root.n1 * 2)
        color: Colours.alpha(Colours.bright, 0.22)
    }
    // a stray block of signal at the leading edge
    Rectangle {
        visible: root.n3 > 0.5
        x: parent.width - width - Math.round(root.n1 * 20)
        y: Math.round(root.n1 * (parent.height - height))
        width: 6 + Math.round(root.n2 * 18)
        height: 2
        color: Colours.alpha(root.tone, 0.7)
    }
}
