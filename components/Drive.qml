// components/Drive.qml
import QtQuick
import qs.config
import qs.services

// Drives a drawer out and back: `target.reveal` runs 0 (shut) .. 1 (out) on
// one of Tokens.anim.strokes when `open` changes, and is pulled back on the
// retract curve. Where the stroke has a knock, `kick` (a Translate) is
// knocked back towards the frame along `axis`; `outward` is the sign of the
// way out (+1 right or down, -1 left or up). The Popouts and Dashboard
// drawers do this inline; newer drawers use this.
Item {
    id: root

    required property QtObject target
    property bool open: false
    property string stroke: "slide"
    // what it sounds like going out and coming in: the stroke's own sound
    // (assets/sounds) unless named; "" for none
    property string soundOut: ({
            slide: "slide",
            servo: "servo",
            stage: "drawer-out",
            ram: "ram"
        })[stroke] ?? "slide"
    property string soundIn: "drawer-in"
    // the panel's own pair, if the sounds directory has them: "<sound>-out"
    // and "<sound>-in" are played in place of soundOut and soundIn
    property string sound: ""
    // how loud the way out is, against the sound as made
    property real soundOutGain: 1
    property QtObject kick: null
    property string axis: "x"
    property real outward: 1

    property real knockAt: -1
    property bool knocked: false
    readonly property bool running: anim.running

    visible: false

    onOpenChanged: drive()

    // there at once, without the stroke or its sound: a drawer put back as
    // it was (the assistant's plate after the shell restarts)
    property bool instant: false

    function drive(): void {
        if (instant) {
            anim.stop();
            target.reveal = open ? 1 : 0;
            return;
        }
        const m = Tokens.anim.strokes[stroke] ?? Tokens.anim.strokes.slide;
        anim.stop();
        anim.from = target.reveal;
        anim.to = open ? 1 : 0;
        const distance = Math.abs(anim.to - anim.from);
        if (open) {
            anim.duration = Math.max(60, m.duration * distance);
            anim.easing.bezierCurve = m.curve;
            knockAt = m.knockAt > 0 ? anim.from + distance * m.knockAt : -1;
            knock.amount = m.amount * outward;
        } else {
            anim.duration = Math.max(60, Tokens.anim.retract * distance);
            anim.easing.bezierCurve = Tokens.anim.retractCurve;
            knockAt = -1;
        }
        knocked = false;
        // the sounds are cut to a whole stroke: a short correction is silent
        if (distance > 0.5) {
            const out = Sounds.pick(sound && sound + "-out", soundOut), back = Sounds.pick(sound && sound + "-in", soundIn);
            Sounds.stop(open ? back : out);
            Sounds.move(open ? out : back, open && out === soundOut ? soundOutGain : 1);
        }
        anim.start();
    }

    // stop where it is, e.g. while a hand drags the drawer
    function halt(): void {
        anim.stop();
    }

    function check(): void {
        if (!knocked && knockAt > 0 && root.target.reveal >= knockAt - 0.002) {
            knocked = true;
            if (root.kick)
                knock.restart();
        }
    }

    NumberAnimation {
        id: anim

        target: root.target
        property: "reveal"
        easing.type: Easing.BezierSpline
        onFinished: root.check()
    }

    Connections {
        target: root.target

        function onRevealChanged(): void {
            if (anim.running)
                root.check();
        }
    }

    Recoil {
        id: knock

        target: root.kick
        axis: root.axis
    }
}
