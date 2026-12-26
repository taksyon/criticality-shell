// modules/tools/SoundTrimLevel.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// The sound trimmer's volume slide (SoundTrimDeck.qml): a fader standing
// beside the waveform, its cap at the top for the sound's own level and at
// the bottom for silence. Drag the cap, press the rail to bring it there,
// or turn the wheel over it; a double click puts it back at the top. It
// keeps nothing itself: it shows `level` and says where it is wanted.
Item {
    id: root

    // in dB: 0 at the top, `silence` and under at the bottom
    property real level: 0
    property real silence: -60
    readonly property real capHeight: Tokens.s(16)
    // how far the cap travels
    readonly property real run: Math.max(1, height - capHeight)
    // what the wheel still owes (Scroll.notches)
    property real owed: 0

    signal picked(real db)
    signal stepped(int dir)

    // A mixer's taper: half way down is -12 dB, so the loud end, where a
    // small change is heard, has the most of the rail.
    function place(db: real): real {
        return db <= silence ? 0 : Math.pow(10, db / 40);
    }
    function levelAt(up: real): real {
        return up <= place(silence + 0.05) ? silence : Math.min(0, 40 * Math.log10(up));
    }
    // the middle of the cap for that level
    function yOf(db: real): real {
        return Math.round(capHeight / 2 + (1 - place(db)) * run);
    }

    // (the rig's check drags it)
    objectName: "soundTrimLevel"
    width: rail.width + Tokens.s(14) + widest.implicitWidth
    opacity: enabled ? 1 : 0.45

    // the rail, lit up to the cap
    Rectangle {
        id: rail

        x: Tokens.s(3)
        width: Tokens.s(26)
        height: parent.height
        color: Colours.crust
        border.color: hand.containsMouse ? Colours.edgeStrong : Colours.edge

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: root.yOf(0)
            width: Tokens.s(4)
            height: root.run
            color: Colours.edge
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: root.yOf(root.level)
            width: Tokens.s(4)
            height: root.yOf(root.silence) - y
            color: Colours.coolant
        }
    }
    // the marks beside it, in dB down (with no sign, as on a mixer: beside
    // its tick a minus reads as two)
    Txt {
        id: widest

        visible: false
        label: true
        text: "OFF"
    }
    Repeater {
        model: [0, -3, -6, -12, -24, root.silence]

        Item {
            id: mark

            required property real modelData

            x: rail.x + rail.width + Tokens.s(2)
            y: root.yOf(modelData)

            Rectangle {
                width: Tokens.s(5)
                height: 1
                color: Colours.engraving
            }
            Txt {
                x: Tokens.s(9)
                anchors.verticalCenter: parent.verticalCenter
                label: true
                color: Math.abs(root.level - mark.modelData) < 0.05 ? Colours.bright : Colours.engraving
                text: mark.modelData <= root.silence ? "OFF" : -mark.modelData
            }
        }
    }
    // the cap
    Rectangle {
        x: rail.x - Tokens.s(3)
        y: root.yOf(root.level) - height / 2
        width: rail.width + Tokens.s(6)
        height: root.capHeight
        color: hand.pressed ? Colours.surface2 : Colours.surface1
        border.color: hand.pressed || root.level < 0 ? Colours.coolant : Colours.overlay0

        Rectangle {
            anchors.centerIn: parent
            width: parent.width - 4
            height: 2
            color: root.level < 0 ? Colours.bright : Colours.coolant
        }
    }

    MouseArea {
        id: hand

        // how far from the cap's middle it was taken hold of
        property real hold: 0
        property bool dragging: false
        property int detent: 20

        function to(my: real): void {
            const up = 1 - (my - hold - root.capHeight / 2) / root.run;
            const now = Math.round(Math.max(0, Math.min(1, up)) * 20);
            if (now !== detent)
                Sounds.play("tick");
            detent = now;
            root.picked(root.levelAt(up));
        }

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        // (taken hold of by the cap it stays where it is till the hand moves)
        onPressed: mouse => {
            const off = mouse.y - root.yOf(root.level);
            const cap = Math.abs(off) <= root.capHeight / 2;
            hold = cap ? off : 0;
            dragging = true;
            if (!cap)
                to(mouse.y);
        }
        onPositionChanged: mouse => {
            if (dragging)
                to(mouse.y);
        }
        onReleased: dragging = false
        onCanceled: dragging = false
        // (let go as well, or the hand's tremble would move it off again)
        onDoubleClicked: {
            dragging = false;
            Sounds.play("tick");
            root.picked(0);
        }
        onWheel: wheel => {
            const n = Scroll.notches(root, wheel, true);
            for (let i = 0; i < Math.abs(n); i++)
                root.stepped(n > 0 ? 1 : -1);
        }
    }
}
