// modules/editor/EditorBench.qml
import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components

// The procedures bench: the editor (EditorPane, the one there is) on a
// plate slid out from under the assistant plate's free edge: about two
// thirds of the room left across the screen and three quarters of the
// assistant's height, level with its middle. The plate's editor key, or the slot on
// that edge, brings it out and puts it back (AssistantPlate `benchOut`), as do `editor bench` and the
// criticality:editorBench shortcut; it goes back in with the plate.
//
// It is laid out and mirrored exactly as the assistant plate is (the
// window gives both the same anchors and transform), so its sums are in
// the plate's own coordinates: x 0 is the far edge of the screen, the
// plate's frame edge at `assistant.frameEdge`. Declared just before the
// plate, it lies under it and over the panels declared before.
//
// The keyboard: it holds it while `engaged`, from a click on it (or its
// slot, or the request that brought it out) until a click on the
// assistant's plate or elsewhere. The editor's window shortcuts (F4,
// Ctrl+`, Ctrl+Shift+E, Ctrl+1) only work while it is engaged and has the
// keys, so typing to the assistant never sets them off.
Item {
    id: bench

    required property Item assistant
    // the far edge of the screen's frame or bar, in the plate's coordinates
    property real farEdge: 0
    // laid out mirrored (a bar on the right): what is read is flipped back
    property bool mirrored: false
    property string screenName: ""

    // its overlap under the plate's free edge, and the room it leaves
    // before the far frame or bar
    readonly property real rim: Tokens.s(8)
    readonly property real clear: Tokens.s(12)
    readonly property real gap: assistant.bezel + Tokens.s(10)
    // where the plate's free edge stands fully out, and now
    readonly property real freeEdgeOpen: assistant.frameEdge - assistant.bodyWidth
    readonly property real freeEdge: assistant.frameEdge - assistant.bodyWidth * assistant.reveal
    // all the room there is for its body (fixed from where the plate
    // stands fully out, so the editor never resizes as it slides)
    readonly property real roomW: Math.max(0, freeEdgeOpen - farEdge - clear)
    readonly property real roomH: assistant.bodyHeight
    // its body: a part of that room, but where the part would be too small
    // to work in (a small screen, a plate dragged wide or low), as much as it needs
    readonly property real benchW: Math.min(roomW, Math.max(Tokens.s(760), Math.round(roomW * 0.69)))
    readonly property real benchH: Math.min(roomH, Math.max(Tokens.s(480), Math.round(roomH * 0.77)))
    // out only once the plate is all the way out
    readonly property bool out: Config.editor.enabled && !Procedures.apart && assistant.benchOut && assistant.isOpen && assistant.reveal > 0.99 && benchW > Tokens.s(200)
    // 0 in .. 1 out
    property real reveal: out ? 1 : 0
    // how far out it is drawn. The plate goes back in sooner than the bench
    // would by itself: going in under it, the bench is in no later
    readonly property real shown: assistant.isOpen ? reveal : Math.min(reveal, assistant.reveal)
    // All of it moves, the editor with it, as one piece driven out from
    // under the plate: nothing is laid out or drawn anew for a move. It
    // goes in whole px of the screen from where it rests, so the text (set
    // for the screen's px) keeps its spacing on the way. Past home the
    // curve's rebound is a few px whatever the bench's width: less than
    // the rim, or the joint would open.
    readonly property real stroke: benchW + rim
    readonly property real dpr: QsWindow.window?.devicePixelRatio ?? 1
    readonly property real travel: stroke - Math.round((1 - shown) * (shown > 1 ? Tokens.s(100) : stroke) * dpr) / dpr
    // The servo curve is home at three fifths of the stroke and only settles
    // after, and tray-out's click is 200 ms into the sound (at its own
    // speed): how long the sound waits, to click as the bench is home
    readonly property int soundWait: Math.max(0, Math.round(Tokens.anim.bench * 0.61 - 200 / Sounds.speed))
    // tray-out is waiting to begin (for the rig)
    readonly property alias soundDue: outSound.running

    property bool engaged: false
    readonly property bool wantsKeyboard: out && engaged
    readonly property alias hitbox: hitbox
    readonly property alias seat: seat

    // the keys to the editor (a click on it, its slot, a request)
    function engage(): void {
        engaged = true;
        if (seat.holds && Procedures.pane)
            Procedures.pane.focusEditor();
    }
    function disengage(): void {
        engaged = false;
    }

    Behavior on reveal {
        Anim {
            duration: Tokens.anim.bench
        }
    }
    onOutChanged: {
        if (out)
            Procedures.started = true;
        else
            engaged = false;
        // (put away again before the click: it is not heard on the way in,
        // nor begun if it was still waiting)
        Sounds.stop(out ? "tray-in" : "tray-out");
        if (out) {
            // (the output awake by the time it is wanted)
            Sounds.prime();
            outSound.restart();
        } else {
            outSound.stop();
            // (it runs from the first moment, its clunk well after)
            Sounds.move("tray-in");
        }
    }

    Timer {
        id: outSound

        interval: bench.soundWait
        onTriggered: Sounds.move("tray-out")
    }

    // the assistant's box to type in took the keys
    Connections {
        target: bench.assistant

        function onTypingChanged(): void {
            if (bench.assistant.typing)
                bench.engaged = false;
        }
    }
    // the editor came here while engaged: the keys go to it
    Connections {
        target: seat

        function onHoldsChanged(): void {
            if (seat.holds && bench.engaged && Procedures.pane)
                Qt.callLater(Procedures.pane.focusEditor);
        }
    }

    // A direct, untransformed child, so the window's mirrored stand-in for
    // the input mask can read its x as it is; zero-sized when in, so it
    // leaves no dead patch on the screen. Its right edge rides the plate's
    // free edge, a rim under it, and never past the plate's frame edge
    // while that goes back in.
    Item {
        id: hitbox

        x: Math.min(bench.freeEdge + bench.rim, bench.assistant.frameEdge) - width
        y: bench.assistant.plateY + Math.round((bench.roomH - bench.benchH) / 2)
        width: bench.travel
        height: bench.benchH + bench.assistant.gusset * 2
        clip: true
        visible: bench.shown > 0

        MachinedPlate {
            id: plate

            // (its outer edge is the hitbox's: it slides, and what is
            // still under the plate is clipped)
            edge: "right"
            along: bench.benchH
            out: bench.stroke
            gusset: bench.assistant.gusset
            cutStart: Tokens.s(14)
            cutEnd: Tokens.s(8)
            notchAt: 0.8
            accent: Colours.coolant
            bezel: bench.assistant.bezel

            // a press on the plate itself (not on the editor) gives the
            // editor the keys
            MouseArea {
                anchors.fill: parent
                onPressed: bench.engage()
            }

            Item {
                id: content

                // (the window lays this module out mirrored: what is read
                // stays the right way round)
                transform: Scale {
                    origin.x: content.width / 2
                    xScale: bench.mirrored ? -1 : 1
                }

                x: bench.gap
                y: bench.assistant.gusset + bench.gap
                width: bench.benchW - bench.gap * 2
                height: bench.benchH - bench.gap * 2

                EditorSeat {
                    id: seat

                    anchors.fill: parent
                    objectName: "bench:" + bench.screenName
                    // claimed once it is out, held until it is all the way in
                    wanted: bench.out || (seat.holds && bench.shown > 0)
                    keys: bench.engaged
                    margin: 0
                }
            }

            // A press anywhere on the editor gives the bench the keys back
            // (after a click on the assistant, or elsewhere with the plate
            // locked). Over all of it, only watching: the press still goes
            // to what is under it, which takes the keys itself; if that is
            // nothing that does (the menu key, a label), they go to the text.
            Item {
                anchors.fill: content
                z: 1000

                PointHandler {
                    acceptedButtons: Qt.AllButtons
                    onActiveChanged: {
                        if (!active || bench.engaged)
                            return;
                        bench.engaged = true;
                        Qt.callLater(() => {
                            const p = Procedures.pane;
                            if (p && seat.holds && !p.focus)
                                p.focusEditor();
                        });
                    }
                }
            }
        }
    }
}
