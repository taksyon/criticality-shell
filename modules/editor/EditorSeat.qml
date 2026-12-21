// modules/editor/EditorSeat.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// Where a host (the window, the bench) puts the editor. While `wanted` (the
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
    readonly property bool holds: Procedures.seat === seat
    readonly property string elsewhere: {
        const n = Procedures.seat?.objectName ?? "";
        return n.startsWith("bench") ? "ON THE BENCH" : n === "window" ? "IN THE WINDOW" : "PUT AWAY";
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
        if (wanted)
            take();
    }
    Component.onDestruction: {
        if (Procedures.windowSeat === seat)
            Procedures.windowSeat = null;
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
