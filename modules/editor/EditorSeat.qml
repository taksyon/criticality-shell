// modules/editor/EditorSeat.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// Where a host (the window, the bench, the assistant's window) puts the editor. While `wanted` (the
// host is up and showing) it takes the one editor for itself
// (Procedures.seat) and the editor fills it; letting go parks it, with
// everything in it kept. When another host has taken it, a placard says
// where it is, with a TAKE key to have it back here. A seat that is wanted
// takes the editor back by itself once the other host lets it go.
Item {
    id: seat

    property bool wanted: false
    // the editor's own window shortcuts (F4, Ctrl+`, ...) are on while it
    // sits here; the bench turns them off while the assistant has the keys
    property bool keys: true
    // the room the editor leaves round its edges here (the bench's plate
    // has its own)
    property real margin: Tokens.t(14)
    // and at the right of what is under its header: in a window of its own
    // none, so that the text's scrollbar is on the window's edge
    readonly property real edge: ownWindow ? 0 : margin
    // the window the seat is in, whose resize holds the editor's text
    // till it rests (AppWindow.resizing; the bench has none)
    property AppWindow host: null
    readonly property bool holds: Procedures.seat === seat
    // Ctrl and plus, minus or 0 make everything in the editor larger or
    // smaller: one zoom (services/Zoom.qml, "editor") wherever it sits. Its
    // own window zooms all it holds (AppWindow). A guest elsewhere, on the
    // bench or beside the conversation, it is zoomed by itself: laid out at
    // the seat's size over `paneZoom` and drawn at it (EditorDepot).
    readonly property bool ownWindow: host?.app === "editor"
    readonly property real paneZoom: ownWindow ? 1 : Zoom.factor("editor")
    // the next stop in (1) or out (-1), or back to 100% (0)
    function zoomBy(dir: int): void {
        if (ownWindow) {
            host.zoomBy(dir);
            return;
        }
        if (dir === 0)
            Zoom.set("editor", 1);
        else
            Zoom.step("editor", dir);
        readout.show();
    }
    readonly property string elsewhere: {
        const n = Procedures.seat?.objectName ?? "";
        // (a bench whose editor another screen's bench took names that screen)
        if (n.startsWith("bench"))
            return seat.objectName.startsWith("bench") ? "ON THE BENCH ON " + n.slice(n.indexOf(":") + 1) : "ON THE BENCH";
        if (n === "assistant")
            return "IN THE ASSISTANT WINDOW";
        return n === "window" ? "IN THE WINDOW" : "PUT AWAY";
    }

    function take(): void {
        Procedures.claim(seat);
    }

    onWantedChanged: {
        if (wanted)
            take();
        else
            Procedures.release(seat);
    }
    Component.onCompleted: {
        if (objectName === "window")
            Procedures.windowSeat = seat;
        else if (objectName === "assistant")
            Procedures.assistantSeat = seat;
        if (wanted)
            take();
    }
    Component.onDestruction: {
        if (Procedures.windowSeat === seat)
            Procedures.windowSeat = null;
        if (Procedures.assistantSeat === seat)
            Procedures.assistantSeat = null;
        Procedures.release(seat);
    }

    // the other host let it go: back here, if this one is still up
    Connections {
        target: Procedures

        function onSeatChanged(): void {
            if (!Procedures.seat && seat.wanted)
                Qt.callLater(() => {
                    if (!Procedures.seat && seat.wanted)
                        seat.take();
                });
        }
    }

    // how far, a moment after each change (its own window has one already)
    ZoomReadout {
        id: readout

        zoom: seat.paneZoom
    }

    // ---- the placard: the editor is with the other host --------------------
    Column {
        anchors.centerIn: parent
        visible: seat.wanted && !seat.holds
        spacing: Tokens.t(14)

        Icon {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "description"
            size: Tokens.ti(34)
            color: Colours.label
        }
        Txt {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "PROCEDURES ARE " + seat.elsewhere
            label: true
            color: Colours.text
            font.pixelSize: Tokens.font.body
        }
        Key {
            anchors.horizontalCenter: parent.horizontalCenter
            icon: "move_down"
            text: "TAKE"
            lamp: Colours.coolant
            onClicked: seat.take()
        }
    }
}
