// modules/editor/JobStrip.qml
import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The file job of the editor's tree, a line under it while the editor is a
// process of its own: Fuel handling's header, which has the same keys, sees
// only the jobs of its own process then. While one runs, what it is and
// CANCEL; after, UNDO for as long as the last can be taken back
// (FileOps.undoWords).
Item {
    id: strip

    readonly property var job: Files.ops.active
    readonly property bool busy: job.id !== undefined
    readonly property bool shown: Role.app && (busy || Files.ops.undoWords !== "")
    // the words give way to the key in a narrow tree, the key's to the words
    readonly property bool slim: width < Tokens.t(230)

    signal done

    implicitHeight: shown ? key.implicitHeight + Tokens.t(10) : 0
    height: implicitHeight
    visible: shown
    clip: true

    Rectangle {
        width: parent.width
        height: 1
        color: Colours.displayEdge
    }
    Txt {
        objectName: "editorJobWords"
        anchors.left: parent.left
        anchors.leftMargin: Tokens.t(8)
        anchors.right: key.left
        anchors.rightMargin: Tokens.t(8)
        anchors.verticalCenter: parent.verticalCenter
        elide: Text.ElideMiddle
        textFormat: Text.PlainText
        font.pixelSize: Tokens.font.tiny
        color: strip.busy ? Colours.hazard : Colours.displayLabel
        text: {
            if (!strip.busy)
                return Files.ops.undoWords;
            const j = strip.job;
            let s = j.words + (j.state === "waiting" ? " · waiting for an answer" : j.state === "cancelling" ? " · stopping" : j.itemsTotal > 1 ? " · " + j.itemsDone + " of " + j.itemsTotal : "");
            if (Files.ops.pending > 0)
                s += " · " + Files.ops.pending + " waiting";
            return s;
        }
    }
    SetButton {
        id: key

        objectName: "editorJobKey"
        anchors.right: parent.right
        anchors.rightMargin: Tokens.t(6)
        anchors.verticalCenter: parent.verticalCenter
        implicitHeight: Tokens.t(28)
        implicitWidth: Tokens.t(strip.slim ? 36 : 96)
        glyph: strip.busy ? "cancel" : "undo"
        text: strip.slim ? "" : strip.busy ? "CANCEL" : "UNDO"
        tone: strip.busy ? Colours.hazard : Colours.coolant
        tip: strip.busy ? "Stop it" : Files.ops.undoWords
        onClicked: {
            if (strip.busy)
                Files.ops.cancel(strip.job.id);
            else
                Files.undo();
            strip.done();
        }
    }
}
