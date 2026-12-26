// modules/files/ClashPrompt.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The question a copy, a move or a restore asks when the name it is about
// to use is taken (FileOps.question): both sides shown, and what to do.
//   R replace · S skip · B keep both (as "name (2)") · M merge (a folder
//   into a folder) · A the same for the rest · Esc cancels the job
// Tab goes along the keys and Enter takes the one lit; KEEP BOTH is lit as
// it opens, the choice that loses nothing. The job waits; the rest of the
// shell does not. Closing the window leaves the question standing: it is
// here again when the window comes back.
// The editor's window has one too, while it is a process of its own: the
// jobs of its tree are its own then, and only it can be asked
// (EditorPane.qml).
Item {
    id: root

    readonly property var q: Files.ops.question
    readonly property bool open: q.id !== undefined
    property bool all: false
    // a size and a date, formatted the way the panes do
    required property var fmt
    // It comes up over somebody typing: the keys are taken but mean nothing
    // until they have rested this long (ms), or the next letter of a word
    // would answer. 0: they were on the files already
    property int quiet: 0

    signal answered

    visible: open
    onOpenChanged: {
        if (open) {
            all = false;
            takeKeys();
            Sounds.play("tick");
        }
    }
    // a question still standing as the window opens again
    Component.onCompleted: if (open)
        Qt.callLater(takeKeys)
    function takeKeys(): void {
        if (quiet > 0 && !(following.running && following.job === q.id)) {
            still.interval = quiet;
            still.restart();
            forceActiveFocus();
        } else {
            still.stop();
            bothKey.forceActiveFocus();
        }
    }
    // The job's next name taken, asked right behind an answer: they are at
    // the question, not typing, whatever got the keys back in between
    Timer {
        id: following

        property int job: -1

        interval: 250
    }
    Timer {
        id: still

        onTriggered: if (root.activeFocus)
            bothKey.forceActiveFocus()
    }
    function answer(choice: string): void {
        if (!open)
            return;
        if (choice === "replace" && !q.canReplace)
            return;
        if (choice === "merge" && !q.canMerge)
            return;
        following.job = q.id;
        following.restart();
        Files.ops.answer(q.id, choice, all);
        answered();
    }
    Keys.onPressed: event => {
        const k = event.key;
        if (still.running) {
            still.restart();
            event.accepted = true;
            return;
        }
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier))
            return;
        if (k === Qt.Key_R)
            answer("replace");
        else if (k === Qt.Key_S)
            answer("skip");
        else if (k === Qt.Key_B)
            answer("both");
        else if (k === Qt.Key_M)
            answer("merge");
        else if (k === Qt.Key_A)
            all = !all;
        else if (k === Qt.Key_Escape)
            answer("cancel");
        else if (k === Qt.Key_Tab || k === Qt.Key_Backtab) {
            // round the keys of the prompt, never out to the panes
            const keys = [replaceKey, mergeKey, skipKey, bothKey, allKey, cancelKey].filter(b => b.visible && b.enabled);
            const at = keys.findIndex(b => b.activeFocus);
            keys[(at + (k === Qt.Key_Tab ? 1 : keys.length - 1)) % keys.length].forceActiveFocus();
        } else
            return;
        event.accepted = true;
    }

    // the panes dimmed, and deaf, while it asks
    Rectangle {
        anchors.fill: parent
        color: Colours.alpha(Colours.crust, 0.6)

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            onWheel: wheel => wheel.accepted = true
        }
    }
    CutBox {
        id: box

        anchors.centerIn: parent
        width: Math.min(parent.width - Tokens.t(24), Tokens.t(640))
        height: col.implicitHeight + Tokens.t(32)
        tl: Tokens.t(8)
        br: Tokens.t(8)
        color: Colours.base
        borderColor: Colours.hazard

        Column {
            id: col

            x: Tokens.t(18)
            y: Tokens.t(16)
            width: parent.width - Tokens.t(36)
            spacing: Tokens.t(10)

            Txt {
                width: parent.width
                text: (root.q.dstDir ? "A FOLDER" : "A FILE") + " CALLED THIS IS ALREADY THERE"
                label: true
                color: Colours.hazard
                font.pixelSize: Tokens.font.small
                wrapMode: Text.Wrap
            }
            Txt {
                width: parent.width
                text: root.q.name ?? ""
                color: Colours.bright
                font.pixelSize: Tokens.font.body
                font.weight: Font.Bold
                elide: Text.ElideMiddle
            }
            Side {
                head: root.q.kind === "restore" ? "COMING BACK FROM THE TRASH" : root.q.kind === "move" || root.q.kind === "unmove" ? "BEING MOVED" : "BEING COPIED"
                where: root.fmt.shortDir(root.q.src ?? "")
                isDir: !!root.q.srcDir
                bytes: root.q.srcSize ?? 0
                changed: root.q.srcTime ?? new Date(0)
            }
            Side {
                head: "ALREADY THERE"
                where: root.fmt.shortDir(root.q.dst ?? "")
                isDir: !!root.q.dstDir
                bytes: root.q.dstSize ?? 0
                changed: root.q.dstTime ?? new Date(0)
            }

            Flow {
                width: parent.width
                spacing: Tokens.t(8)

                SetButton {
                    id: replaceKey

                    visible: !!root.q.canReplace
                    glyph: "swap_horiz"
                    text: "REPLACE  R"
                    tone: Colours.accent
                    onClicked: root.answer("replace")
                    Keys.onReturnPressed: clicked()
                    Keys.onEnterPressed: clicked()
                }
                SetButton {
                    id: mergeKey

                    visible: !!root.q.canMerge
                    glyph: "merge"
                    text: "MERGE  M"
                    onClicked: root.answer("merge")
                    Keys.onReturnPressed: clicked()
                    Keys.onEnterPressed: clicked()
                }
                SetButton {
                    id: skipKey

                    glyph: "skip_next"
                    text: "SKIP  S"
                    onClicked: root.answer("skip")
                    Keys.onReturnPressed: clicked()
                    Keys.onEnterPressed: clicked()
                }
                SetButton {
                    id: bothKey

                    glyph: "file_copy"
                    text: "KEEP BOTH  B"
                    onClicked: root.answer("both")
                    Keys.onReturnPressed: clicked()
                    Keys.onEnterPressed: clicked()
                }
            }
            Item {
                width: parent.width
                height: Math.max(allKey.height, cancelKey.height)

                SetButton {
                    id: allKey

                    glyph: root.all ? "check_box" : "check_box_outline_blank"
                    text: "THE SAME FOR THE REST  A"
                    onClicked: root.all = !root.all
                    Keys.onReturnPressed: clicked()
                    Keys.onEnterPressed: clicked()
                }
                SetButton {
                    id: cancelKey

                    anchors.right: parent.right
                    text: "CANCEL THE JOB  ESC"
                    onClicked: root.answer("cancel")
                    Keys.onReturnPressed: clicked()
                    Keys.onEnterPressed: clicked()
                }
            }
        }
    }

    component Side: Item {
        id: sideItem

        required property string head
        required property string where
        required property bool isDir
        required property real bytes
        required property var changed

        width: parent.width
        height: sideCol.implicitHeight

        Icon {
            y: Tokens.t(2)
            text: sideItem.isDir ? "folder" : "draft"
            fill: sideItem.isDir ? 1 : 0
            size: 20
            color: sideItem.isDir ? Colours.hazard : Colours.label
        }
        Column {
            id: sideCol

            x: Tokens.t(34)
            width: parent.width - x
            spacing: Tokens.t(2)

            Txt {
                text: sideItem.head
                label: true
                font.pixelSize: Tokens.font.tiny
                color: Colours.coolant
            }
            Txt {
                width: parent.width
                text: sideItem.where
                elide: Text.ElideMiddle
                font.pixelSize: Tokens.font.small
                color: Colours.text
            }
            Txt {
                text: (sideItem.isDir ? "folder" : root.fmt.size(sideItem.bytes)) + "  ·  changed " + Qt.formatDateTime(sideItem.changed, "dd MMM yyyy hh:mm")
                font.pixelSize: Tokens.font.tiny
                color: Colours.label
            }
        }
    }
}
