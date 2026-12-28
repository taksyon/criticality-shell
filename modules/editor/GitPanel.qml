// modules/editor/GitPanel.qml
pragma ComponentBehavior: Bound

import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// Git beside the text (Ctrl+Shift+G), down the left where the file tree is:
// the branch with how far it is ahead and behind, the changed files, a
// message and COMMIT, and SYNC. GitWork.qml has what it knows and does, and
// the rules it keeps; the git console (modules/gitconsole) is the larger
// one, with diffs, branches and history, and where a held repository is
// looked over and trusted.
//
// A click on a file opens it, its + stages it and its − takes it out again.
// Keys, in the list: the arrows, Enter opens, Space stages or unstages, F5
// reads it all again, Escape is back to the text. In the message Ctrl+Enter
// commits.
Item {
    id: panel

    required property Item pane
    // the folder whose repository it is
    property string root: ""

    readonly property alias work: work
    // a commit's message is being written (`focus`: it is so while the window
    // is without the keys as well)
    readonly property bool writing: message.focus && message.text !== ""

    signal openFile(string path)

    function focusField(): void {
        if (message.visible)
            message.forceActiveFocus();
        else
            list.forceActiveFocus();
    }

    GitWork {
        id: work

        folder: panel.root
        live: panel.visible && (panel.Window.window?.visible ?? false)
        onCommitted: message.text = ""
    }
    // back at the window: something may have changed meanwhile (not for a
    // pointer that only crosses it)
    readonly property bool attended: Window.active && visible
    onAttendedChanged: if (attended)
        back.restart()
    else
        back.stop()
    Timer {
        id: back

        interval: 700
        onTriggered: work.touch()
    }

    function base(p: string): string {
        return p.replace(/\/+$/, "").split("/").pop();
    }
    function folderOf(p: string): string {
        return p.replace(/\/+$/, "").split("/").slice(0, -1).join("/");
    }
    function codeColour(c: string): color {
        return c === "A" || c === "?" ? Colours.displayCoolant : c === "D" ? Colours.displayAccent : c === "U" ? Colours.displayHazard : c === "R" || c === "C" ? Colours.displayBlue : Colours.displayUranium;
    }
    function codeWord(c: string): string {
        return ({
                "M": "Modified",
                "A": "Added",
                "D": "Deleted",
                "R": "Renamed",
                "C": "Copied",
                "T": "Type changed",
                "U": "In conflict",
                "?": "Not tracked"
            })[c] ?? c;
    }

    // the rows: a head for each lot, then its files
    readonly property var rows: {
        const r = [];
        for (const [area, title] of [["staged", "STAGED"], ["unstaged", "CHANGED"], ["untracked", "UNTRACKED"]]) {
            const fs = work.files.filter(f => f.area === area);
            if (fs.length > 0)
                r.push({
                    head: title,
                    count: fs.length
                }, ...fs);
        }
        return r;
    }
    // the row picked, kept by its file and lot as the rows are made again
    property string pickedKey: ""
    function keyOf(r: var): string {
        return r && !r.head ? r.area + " " + r.path : "";
    }
    onRowsChanged: {
        const i = pickedKey === "" ? -1 : rows.findIndex(r => keyOf(r) === pickedKey);
        // (staged, it is in the other lot now: the row that took its place)
        list.currentIndex = i >= 0 || pickedKey === "" ? i : nearest(Math.min(list.was, rows.length - 1));
        pickedKey = keyOf(rows[list.currentIndex]);
    }
    function nearest(i: int): int {
        for (let k = i; k < rows.length; k++)
            if (rows[k] && !rows[k].head)
                return k;
        for (let k = i; k >= 0; k--)
            if (rows[k] && !rows[k].head)
                return k;
        return -1;
    }
    function pick(i: int): void {
        list.currentIndex = i;
        list.was = i;
        pickedKey = keyOf(rows[i]);
        list.positionViewAtIndex(i, ListView.Contain);
    }
    function step(by: int): void {
        let i = list.currentIndex;
        do
            i += by;
        while (rows[i]?.head)
        if (rows[i])
            pick(i);
    }
    function open(r: var): void {
        if (!r || r.head || r.path.endsWith("/"))
            return;
        Sounds.play("tick");
        openFile(work.top.replace(/\/$/, "") + "/" + r.path);
    }
    function flip(r: var): void {
        if (!r || r.head || work.busy)
            return;
        Sounds.play("tick");
        if (r.area === "staged")
            work.unstage(r.path, r.orig);
        else
            work.stage(r.path);
    }
    function doCommit(): void {
        Sounds.play("tab");
        work.commit(message.text);
    }
    // the keys any part of it has; false for the part's own
    function keys(e: var): bool {
        if (e.key === Qt.Key_F5)
            work.reread();
        else if (e.key === Qt.Key_Escape)
            pane.focusEditor();
        else
            return pane.commonKeys(e);
        return true;
    }

    readonly property bool usable: work.top !== "" && !work.held

    Column {
        id: head

        x: Tokens.t(8)
        y: Tokens.t(8)
        width: parent.width - Tokens.t(16)
        spacing: Tokens.t(6)

        // the branch, and how far it is from where it goes
        Item {
            width: parent.width
            height: Math.max(branch.implicitHeight, again.height)

            Icon {
                id: mark

                anchors.verticalCenter: parent.verticalCenter
                text: "account_tree"
                size: Tokens.ti(16)
                color: work.busy ? Colours.uranium : Colours.coolant
            }
            Txt {
                id: branch

                objectName: "editorGitBranch"
                anchors.left: mark.right
                anchors.leftMargin: Tokens.t(6)
                anchors.right: counts.left
                anchors.rightMargin: Tokens.t(6)
                anchors.verticalCenter: parent.verticalCenter
                text: !panel.usable ? "Git" : work.branch === "(detached)" ? "No branch" : work.branch
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
                font.weight: Font.Bold
                font.pixelSize: Tokens.font.small
                color: Colours.bright
            }
            Txt {
                id: counts

                objectName: "editorGitCounts"
                anchors.right: again.left
                anchors.rightMargin: Tokens.t(6)
                anchors.verticalCenter: parent.verticalCenter
                text: panel.usable && work.upstream !== "" ? "↑" + work.ahead + " ↓" + work.behind : ""
                font.pixelSize: Tokens.font.small
                color: work.ahead + work.behind > 0 ? Colours.displayUranium : Colours.displayLabel
            }
            SetButton {
                id: again

                objectName: "editorGitRefresh"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: Tokens.t(30)
                glyph: "refresh"
                tip: "Read it again (F5)"
                onClicked: work.reread()
            }
        }
        // where it goes, or what the last action did or could not
        Txt {
            objectName: "editorGitSays"
            width: parent.width
            text: work.error !== "" ? work.error : work.notice !== "" ? work.notice : ({
                    fetch: "FETCHING",
                    pull: "PULLING",
                    push: "PUSHING",
                    commit: "COMMITTING"
                })[work.doing] ?? (work.upstream !== "" ? work.upstream : "NO UPSTREAM")
            visible: panel.usable && (work.known || work.error !== "")
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 5
            elide: Text.ElideRight
            // (a branch's name is written as it is)
            label: work.error !== "" || work.notice !== "" || work.doing !== "" || work.upstream === ""
            font.pixelSize: Tokens.font.tiny
            color: work.error !== "" ? Colours.displayHazard : work.notice !== "" ? Colours.displayCoolant : Colours.displayLabel
        }

        // the message, a line at first and up to six as it grows
        Rectangle {
            visible: panel.usable && work.trusted
            width: parent.width
            height: messageView.height + Tokens.t(12)
            color: Colours.display
            border.width: 1
            border.color: message.activeFocus ? Colours.coolant : Colours.displayEdge

            TextReach {
                field: message
            }

            Flickable {
                id: messageView

                x: Tokens.t(6)
                y: Tokens.t(6)
                width: parent.width - Tokens.t(12)
                height: Math.min(message.contentHeight, lines.height * 6)
                clip: true
                contentHeight: message.height
                boundsBehavior: Flickable.StopAtBounds

                Coast {
                    target: messageView
                }

                TextEdit {
                    id: message

                    Keys.forwardTo: [messageVim]

                    VimField {
                        id: messageVim

                        px: n => Tokens.t(n)
                    }

                    objectName: "editorGitMessage"
                    width: messageView.width
                    height: Math.max(messageView.height, contentHeight)
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    color: Colours.displayText
                    selectionColor: Colours.coolant
                    selectedTextColor: Colours.crust
                    selectByMouse: true
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.small
                    renderType: Zoom.renderType(message)
                    Keys.onPressed: e => {
                        if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ControlModifier)) {
                            panel.doCommit();
                            e.accepted = true;
                        } else if (panel.keys(e))
                            e.accepted = true;
                    }
                    onCursorRectangleChanged: {
                        if (cursorRectangle.y < messageView.contentY)
                            messageView.contentY = cursorRectangle.y;
                        else if (cursorRectangle.y + cursorRectangle.height > messageView.contentY + messageView.height)
                            messageView.contentY = cursorRectangle.y + cursorRectangle.height - messageView.height;
                    }

                    Txt {
                        visible: message.text === "" && !message.activeFocus
                        width: message.width
                        text: "What changed, then why"
                        elide: Text.ElideRight
                        color: Colours.displayLabel
                        font.pixelSize: Tokens.font.small
                        font.italic: true
                    }
                }
            }
            // (a line of it, for the height it grows to)
            TextMetrics {
                id: lines

                font: message.font
                text: "Ag"
            }
        }
        // (two rows of keys where they don't fit in one)
        Flow {
            visible: panel.usable
            width: parent.width
            spacing: Tokens.t(6)

            SetButton {
                objectName: "editorGitCommit"
                visible: work.trusted
                glyph: "commit"
                text: "Commit" + (work.staged.length > 0 ? " " + work.staged.length : "")
                tip: "Commit what is staged (Ctrl+Enter in the message)"
                enabled: work.staged.length > 0 && message.text.trim() !== "" && work.doing === ""
                onClicked: panel.doCommit()
            }
            SetButton {
                objectName: "editorGitSync"
                visible: work.trusted
                glyph: work.stoppable ? "stop" : "sync"
                text: work.stoppable ? "Stop" : "Sync"
                tip: "Fetch, pull if it is a fast forward, then push"
                enabled: work.stoppable || work.known && work.doing === ""
                onClicked: work.stoppable ? work.stop() : work.sync()
            }
            SetButton {
                objectName: "editorGitStageAll"
                glyph: "done_all"
                text: "Stage all"
                enabled: work.loose.length > 0 && work.doing === ""
                onClicked: work.stageAll()
            }
        }

        // the folder isn't trusted: it can be looked at, no more
        Column {
            visible: panel.usable && !work.trusted
            width: parent.width
            spacing: Tokens.t(6)

            Txt {
                objectName: "editorGitUntrusted"
                width: parent.width
                text: work.trustable ? "Commit and Sync are held until this folder is trusted: they can run what the repository names. Trusting it covers every folder in it, and lets its language servers run." : "Commit and Sync are held: this folder is one that is never trusted."
                wrapMode: Text.Wrap
                font.pixelSize: Tokens.font.tiny
                color: Colours.displayText
            }
            Item {
                visible: work.trustable
                width: parent.width
                height: trustKey.height
                clip: true

                HoldButton {
                    id: trustKey

                    objectName: "editorGitTrust"
                    width: parent.width
                    height: Tokens.t(42)
                    label: "TRUST FOLDER"
                    detail: "HOLD · " + panel.base(work.top)
                    icon: ""
                    accent: Colours.hazard
                    // (only the folder it names: one put in its place while
                    // the key was held is not it)
                    onActivated: {
                        const t = work.top;
                        if (FolderTrust.realPath(t) === t)
                            EditorTrust.trust(t);
                    }
                }
            }
        }
        // held: it names programs of its own
        Column {
            visible: work.held
            width: parent.width
            spacing: Tokens.t(6)

            Txt {
                text: "Repository held"
                label: true
                color: Colours.hazard
            }
            Txt {
                width: parent.width
                text: "It names programs of its own, which git would run. Nothing has run. Look it over in the git console, and trust it there only if you know where it came from."
                wrapMode: Text.Wrap
                font.pixelSize: Tokens.font.tiny
                color: Colours.displayText
            }
            SetButton {
                objectName: "editorGitConsole"
                glyph: "gpp_maybe"
                tone: Colours.hazard
                text: "Git console"
                onClicked: Procedures.showGit(work.top)
            }
        }
    }
    Rectangle {
        y: head.y + head.height + Tokens.t(7)
        width: parent.width
        height: 1
        color: Colours.displayEdge
    }

    ListView {
        id: list

        // where the row picked last was, for when it goes
        property int was: 0

        objectName: "editorGitList"
        y: head.y + head.height + Tokens.t(8)
        width: parent.width
        height: Math.max(0, parent.height - y)
        clip: true
        // (what a held repository would run is listed in place of its files)
        model: work.held ? work.heldItems.map(t => ({
                    held: t
                })) : panel.rows
        currentIndex: -1
        boundsBehavior: Flickable.StopAtBounds
        highlightMoveDuration: 0
        Keys.onPressed: e => {
            const k = e.key;
            const plain = !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier));
            if (plain && (k === Qt.Key_Down || k === Qt.Key_J))
                panel.step(1);
            else if (plain && (k === Qt.Key_Up || k === Qt.Key_K))
                panel.step(-1);
            else if (plain && (k === Qt.Key_Return || k === Qt.Key_Enter))
                panel.open(panel.rows[currentIndex]);
            else if (plain && k === Qt.Key_Space)
                panel.flip(panel.rows[currentIndex]);
            else if (!panel.keys(e))
                return;
            e.accepted = true;
        }

        Coast {
            target: list
        }

        delegate: Item {
            id: row

            required property var modelData
            required property int index
            readonly property bool title: modelData.head !== undefined
            readonly property bool line: modelData.held !== undefined
            readonly property bool file: !title && !line
            readonly property bool picked: file && ListView.isCurrentItem

            width: list.width
            height: Math.max(Tokens.t(24), name.implicitHeight + Tokens.t(6))

            Rectangle {
                visible: row.file
                anchors.fill: parent
                color: row.picked ? Colours.alpha(Colours.coolant, 0.18) : rowHit.containsMouse ? Colours.alpha(Colours.displayLabel, 0.1) : "transparent"
            }
            Rectangle {
                visible: row.picked
                width: Tokens.t(2)
                height: parent.height
                color: list.activeFocus ? Colours.coolant : Colours.alpha(Colours.coolant, 0.4)
            }
            Txt {
                visible: !row.file
                x: Tokens.t(8)
                width: parent.width - Tokens.t(16)
                anchors.verticalCenter: parent.verticalCenter
                text: row.title ? row.modelData.head + "  " + row.modelData.count : row.modelData.held ?? ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                label: row.title
                font.family: row.line ? Tokens.font.fixed : Tokens.font.mono
                font.pixelSize: Tokens.font.tiny
                color: row.line ? Colours.displayUranium : Colours.displayLabel
            }
            Txt {
                id: code

                visible: row.file
                x: Tokens.t(8)
                width: Tokens.t(16)
                anchors.verticalCenter: parent.verticalCenter
                text: row.modelData.code ?? ""
                color: panel.codeColour(text)
                font.family: Tokens.font.fixed
                font.pixelSize: Tokens.font.small
                font.weight: Font.Bold
            }
            Txt {
                id: name

                visible: row.file
                x: code.x + code.width + Tokens.t(4)
                width: Math.min(implicitWidth, Math.max(0, flipKey.x - x - Tokens.t(4)))
                anchors.verticalCenter: parent.verticalCenter
                text: panel.base(row.modelData.path ?? "")
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
                font.pixelSize: Tokens.font.small
                font.strikeout: row.modelData.code === "D"
                color: Colours.displayText
            }
            Txt {
                visible: row.file && width > Tokens.t(24)
                x: name.x + name.width + Tokens.t(6)
                width: Math.max(0, flipKey.x - x - Tokens.t(4))
                anchors.verticalCenter: parent.verticalCenter
                text: panel.folderOf(row.modelData.path ?? "")
                textFormat: Text.PlainText
                elide: Text.ElideLeft
                font.pixelSize: Tokens.font.tiny
                color: Colours.displayLabel
            }
            MouseArea {
                id: rowHit

                visible: row.file
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    panel.pick(row.index);
                    panel.open(row.modelData);
                }

                SetTip {
                    // (outside the zoom, as the menus: EditorPane)
                    scale: Zoom.factor("editor")
                    transformOrigin: Item.TopLeft
                    want: rowHit.containsMouse
                    text: panel.codeWord(row.modelData.code ?? "") + "\n" + (row.modelData.orig ? row.modelData.orig + " → " : "") + (row.modelData.path ?? "")
                }
            }
            // stage it, or take it out again
            Item {
                id: flipKey

                objectName: "editorGitFlip"
                visible: row.file
                x: parent.width - width - Tokens.t(6)
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.t(24)
                height: Tokens.t(20)

                CutBox {
                    anchors.fill: parent
                    tl: Tokens.t(4)
                    br: Tokens.t(4)
                    color: flipHit.containsMouse ? Colours.surface1 : Colours.base
                    borderColor: flipHit.containsMouse ? Colours.coolant : Colours.edge
                }
                Icon {
                    anchors.centerIn: parent
                    text: row.modelData.area === "staged" ? "remove" : "add"
                    size: Tokens.ti(14)
                    color: row.modelData.area === "staged" ? Colours.uranium : Colours.coolant
                }
                MouseArea {
                    id: flipHit

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        list.forceActiveFocus();
                        panel.pick(row.index);
                        panel.flip(row.modelData);
                    }

                    SetTip {
                        scale: Zoom.factor("editor")
                        transformOrigin: Item.TopLeft
                        want: flipHit.containsMouse
                        text: (row.modelData.area === "staged" ? "Unstage" : "Stage") + " (Space)"
                    }
                }
            }
        }
    }
    Txt {
        anchors.horizontalCenter: list.horizontalCenter
        y: list.y + Tokens.t(24)
        width: parent.width - Tokens.t(24)
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        visible: text !== ""
        text: work.absent !== "" ? "No git repository here" : panel.usable && work.known && work.files.length === 0 ? "Nothing changed" : ""
        label: true
        font.pixelSize: Tokens.font.tiny
        color: work.absent !== "" ? Colours.displayLabel : Colours.displayCoolant
    }
}
