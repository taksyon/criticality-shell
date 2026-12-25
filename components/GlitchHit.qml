// components/GlitchHit.qml
import QtQuick
import qs.config
import qs.services

// The bar rail's glitch, turned well down, for a plate on the move: enough
// to catch the eye, not enough to get in the way. For the first `span` ms
// of a move (`live`) the plate is drawn on a coarse clock and grid (see
// `ticked`), dims a touch now and then, and throws a few artefacts in its
// accent and the coolant: a displaced echo of its leading edge, stray
// blocks, specks, a torn band. Then it glides the rest of the way clean.
// hit() is the lock-on: a quick, faint stutter once it arrives. It draws
// over its parent, so put it last inside the plate; `fade` is what dims and
// `kick` (a Translate on the plate) what jitters.
Item {
    id: root

    property QtObject kick
    property Item fade
    property color tone: Colours.accent
    property color echoTone: Qt.lighter(tone, 1.35)
    // the second, off-colour channel
    property color crossTone: Colours.coolant
    property bool moving: false
    // how long a move glitches for, in ms
    property int span: 170
    // the grid the plate moves on, in px; the clock is `ticker`
    property real step: 4
    // how much goes wrong: 1 is the full set; lower makes the artefacts
    // rarer and fainter, the dimming and jitter gentler
    property real intensity: 1

    readonly property bool live: moving && burst.running && Tokens.anim.speed > 0

    // a new position may be drawn: the owner samples its motion here
    signal ticked

    property real n1: 0
    property real n2: 0
    property real n3: 0
    property var specks: []
    property real flicker: 1
    readonly property bool active: live || lockOn.running

    function hit(): void {
        if (Tokens.anim.speed > 0)
            lockOn.restart();
    }

    function roll(): void {
        n1 = Math.random();
        n2 = Math.random();
        n3 = Math.random();
        // a few pixels of noise near the leading edge
        const list = [];
        const count = Math.floor(Math.random() * (1 + 3 * intensity));
        for (let i = 0; i < count; i++)
            list.push({
                x: Math.random(),
                y: Math.random(),
                w: 1 + Math.floor(Math.random() * 3),
                c: Math.random()
            });
        specks = list;
        if (kick)
            kick.x = live && n2 > 1 - 0.12 * intensity ? (n3 < 0.5 ? -1 : 1) : 0;
    }

    anchors.fill: parent
    z: 100
    visible: active

    onMovingChanged: {
        if (moving) {
            burst.restart();
            roll();
        } else {
            burst.stop();
        }
    }
    onLiveChanged: if (!live && kick && !lockOn.running)
        kick.x = 0

    Timer {
        id: burst

        interval: root.span * Math.max(0.1, Tokens.anim.speed)
    }

    Binding {
        when: root.fade !== null
        target: root.fade
        property: "opacity"
        // barely: a flicker, not a dropout
        value: (root.live && root.n1 > 1 - 0.1 * root.intensity ? 1 - 0.18 * root.intensity : 1) * root.flicker
    }

    Timer {
        id: ticker

        interval: 33
        repeat: true
        running: root.active
        onTriggered: {
            root.roll();
            if (root.live)
                root.ticked();
        }
    }

    // locking on: a faint stutter, one tear, and it holds
    SequentialAnimation {
        id: lockOn

        ScriptAction {
            script: {
                root.roll();
                if (root.kick && root.intensity >= 0.5)
                    root.kick.x = root.n3 < 0.5 ? -1 : 1;
            }
        }
        PropertyAction {
            target: root
            property: "flicker"
            value: 1 - 0.15 * root.intensity
        }
        PauseAnimation {
            duration: 30
        }
        ScriptAction {
            script: if (root.kick)
                root.kick.x = 0
        }
        PropertyAction {
            target: root
            property: "flicker"
            value: 1 - 0.05 * root.intensity
        }
        PauseAnimation {
            duration: 25
        }
        PropertyAction {
            target: root
            property: "flicker"
            value: 1
        }
    }

    // a displaced echo of the leading edge, a grid step off
    Rectangle {
        visible: root.live && root.n1 > 1 - 0.7 * root.intensity
        x: parent.width - width - (root.n2 > 0.5 ? root.step : 0)
        y: Math.floor(root.n3 * (parent.height - height) / root.step) * root.step
        width: 2
        height: Math.min(parent.height, Math.max(root.step, parent.height * (0.2 + root.n2 * 0.35)))
        color: Colours.alpha(root.echoTone, 0.6)
    }
    // and its off-colour twin, split the other way
    Rectangle {
        visible: root.live && root.n2 > 1 - 0.55 * root.intensity
        x: parent.width - width - (root.n2 > 0.5 ? 0 : root.step) - 1
        y: Math.floor(root.n1 * (parent.height - height) / root.step) * root.step
        width: 1
        height: Math.min(parent.height, Math.max(root.step, parent.height * (0.15 + root.n3 * 0.3)))
        color: Colours.alpha(root.crossTone, 0.55)
    }

    // a stray block of signal left behind the edge
    Rectangle {
        visible: root.live && root.n2 < 0.5 * root.intensity
        x: parent.width - width - Math.round(1 + root.n1 * 4) * root.step
        y: Math.floor(root.n3 * (parent.height - height) / root.step) * root.step
        width: root.n1 > 0.6 ? root.step * 3 : root.step
        height: root.step / 2
        color: Colours.alpha(root.n3 > 0.6 ? root.crossTone : root.tone, 0.55)
    }

    // specks
    Repeater {
        model: root.live || root.flicker < 1 ? root.specks : []

        Rectangle {
            required property var modelData

            x: Math.round(parent.width * (0.55 + modelData.x * 0.45) - width)
            y: Math.round(modelData.y * (parent.height - height))
            width: modelData.w
            height: 1
            color: Colours.alpha(modelData.c > 0.66 ? root.crossTone : modelData.c > 0.33 ? root.tone : Colours.bright, 0.7)
        }
    }

    // a torn band across the plate: now and then on the way, and once
    // when it locks on
    Rectangle {
        visible: (root.live && root.n3 > 1 - 0.2 * root.intensity) || root.flicker < 0.9
        x: Math.round((root.n1 - 0.5) * 2) * root.step
        y: Math.round(root.n2 * (parent.height - height))
        width: parent.width
        height: 1 + Math.round(root.n3 * 2)
        color: Colours.alpha(root.tone, 0.18)
    }
}
