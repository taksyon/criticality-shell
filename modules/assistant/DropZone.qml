// modules/assistant/DropZone.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// A file or a picture dragged onto the pane (from the file manager, a
// browser's downloads, the desktop) is attached to the next message,
// as one picked from the list is; words dragged in are typed.
DropArea {
    id: dropZone

    required property PaneState pane
    // the conversation, which says DROP TO ATTACH meanwhile
    required property Item box

    objectName: "dropZone"
    anchors.fill: parent

    // the files of a drop, as paths (none for what isn't on this machine)
    function files(urls: var): var {
        const out = [];
        for (const u of urls ?? []) {
            const m = /^file:\/\/(?:localhost)?(\/.*)$/.exec(String(u));
            if (m)
                out.push(decodeURIComponent(m[1]));
        }
        return out;
    }
    function take(urls: var, text: string): bool {
        const found = files(urls);
        for (const f of found)
            dropZone.pane.talk.attach(f);
        if (found.length === 0) {
            if (text.trim() === "")
                return false;
            dropZone.pane.entry.insert(dropZone.pane.entry.cursorPosition, text);
        }
        dropZone.pane.sheet = "";
        dropZone.pane.engage();
        return true;
    }

    onDropped: drop => {
        if (dropZone.take(drop.hasUrls ? drop.urls : [], drop.hasText ? drop.text : ""))
            drop.accept(Qt.CopyAction);
    }

    Rectangle {
        visible: dropZone.containsDrag
        x: dropZone.box.x
        y: dropZone.box.y
        width: dropZone.box.width
        height: dropZone.box.height
        color: Colours.alpha(Colours.base, 0.85)
        border.width: 1
        border.color: Colours.peach

        Column {
            anchors.centerIn: parent
            spacing: Tokens.s(8)

            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "attach_file"
                size: 32
                color: Colours.peach
            }
            Txt {
                text: "DROP TO ATTACH"
                label: true
                color: Colours.peach
                font.pixelSize: Tokens.font.small
            }
        }
    }
}
