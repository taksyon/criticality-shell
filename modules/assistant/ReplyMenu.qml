// modules/assistant/ReplyMenu.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The reply menu: a small plate of keys by the words selected in
// a reply, over them where there is room and under them where
// there is not, going with them as the conversation scrolls and
// away when they are out of sight. REPLY quotes them into the
// box (PaneState `quote`), COPY copies them, PASS ON sends them to
// another Claude Code tab.
Plate {
    id: chosenMenu

    required property PaneState pane
    // the conversation and the box it stands in
    required property Item view
    required property Item box

    objectName: "replyMenu"
    // where the selected words are on this box: their left end,
    // top and bottom (null: none, or scrolled out of sight)
    readonly property var span: {
        chosenMenu.view.contentY;
        chosenMenu.view.contentHeight;
        chosenMenu.box.width;
        chosenMenu.box.height;
        const e = chosenMenu.pane.choosing ? chosenMenu.pane.chosenEdit : null;
        if (e === null || e.selectedText === "")
            return null;
        const a = e.positionToRectangle(e.selectionStart), b = e.positionToRectangle(e.selectionEnd);
        const p = e.mapToItem(chosenMenu.box, a.x, a.y), q = e.mapToItem(chosenMenu.box, b.x, b.y + b.height);
        return q.y < 0 || p.y > chosenMenu.box.height ? null : {
            x: p.x,
            top: p.y,
            bottom: q.y
        };
    }
    readonly property real gap: Tokens.s(6)

    visible: span !== null && chosenMenu.pane.listed === ""
    z: 5
    width: chosenKeys.width + Tokens.s(12)
    height: chosenKeys.height + Tokens.s(10)
    x: span === null ? 0 : Math.max(Tokens.s(6), Math.min(chosenMenu.box.width - width - Tokens.s(14), span.x))
    y: span === null ? 0 : span.top - height - gap >= 0 ? span.top - height - gap : Math.max(0, Math.min(chosenMenu.box.height - height, span.bottom + gap))
    color: Colours.plateRaised
    accent: Colours.coolant
    cut: Tokens.s(4)

    // (a press on its rim or between its keys is the plate's:
    // it does not fall through to the words under it and let
    // go of the selection. The wheel goes through.)
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
    }
    Row {
        id: chosenKeys

        x: Tokens.s(6)
        y: Tokens.s(6)
        spacing: Tokens.s(6)

        Key {
            objectName: "replyKey"
            height: Tokens.s(30)
            cut: Tokens.s(4)
            strong: true
            icon: "reply"
            iconSize: 15
            text: "REPLY"
            fontSize: Tokens.font.tiny
            onClicked: chosenMenu.pane.quote()
        }
        Key {
            objectName: "chosenCopyKey"
            height: Tokens.s(30)
            cut: Tokens.s(4)
            strong: true
            icon: "content_copy"
            iconSize: 15
            text: "COPY"
            fontSize: Tokens.font.tiny
            onClicked: {
                Sounds.play("copy");
                chosenMenu.pane.copyChosen();
            }
        }
        Key {
            objectName: "chosenPassKey"
            height: Tokens.s(30)
            cut: Tokens.s(4)
            strong: true
            icon: "forward"
            iconSize: 15
            text: "PASS ON"
            fontSize: Tokens.font.tiny
            onClicked: chosenMenu.pane.passReply(chosenMenu.pane.chosenRow)
        }
    }
}
