// modules/gitconsole/GitConsolePane.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// CONFIGURATION CONTROL: one repository's changes, branches and history,
// as a plant keeps every change to its design under control
// (services/GitConsole).
//   - The folder field opens a repository (Enter, or OPEN); the last few
//     are keys beside it.
//   - CHANGES: what is staged, changed and untracked, each with STAGE or
//     UNSTAGE; a file picked shows its diff, and a changed one can have its
//     changes thrown away with a held DISCARD. The message box commits
//     what is staged (COMMIT, or Ctrl+Enter).
//   - BRANCHES: every local branch; SWITCH to one, make one, or hold
//     DELETE (git's own -d: never one not merged, never the one you are on).
//   - HISTORY: the log, newest first; a commit picked shows its files and
//     its diff.
//   - REFRESH (or F5) reads it all again. Nothing is read on a timer.
//   crit-shell ipc call gitconsole toggle | open [path] | close
Item {
    id: pane

    Component.onCompleted: GitConsole.pane = pane
    Component.onDestruction: {
        if (GitConsole.pane === pane)
            GitConsole.pane = null;
    }

    // "changes", "branches" or "history"
    property string page: "changes"
    // A narrow window (a tile): the page keys go under the name, sharing the
    // width; and where the two bays do not fit side by side, one is shown
    // at a time: the list, and over it what is picked in it (`deep`), with
    // a key back to the list.
    readonly property bool narrow: width < Tokens.t(830)
    readonly property bool single: width < Tokens.t(700)
    property bool deep: false
    onPageChanged: deep = false
    // the branch picked in BRANCHES
    property string pickedBranch: ""
    readonly property var picked: GitConsole.branches.find(b => b.name === pickedBranch) ?? null

    // what comes back with the window after a restart (AppWindow.shows)
    // (the repository and what is picked in it are GitConsole's)
    function leaves(): var {
        return {
            page: page,
            branch: pickedBranch,
            message: message.text
        };
    }
    function takes(c: var): void {
        if (["changes", "branches", "history"].includes(c.page))
            page = c.page;
        pickedBranch = String(c.branch ?? "");
        message.text = String(c.message ?? "");
    }

    function codeColour(c: string): color {
        return c === "A" || c === "?" ? Colours.coolant : c === "D" ? Colours.accent : c === "U" ? Colours.hazard : c === "R" || c === "C" ? Colours.ion : Colours.uranium;
    }
    function codeWord(c: string): string {
        return ({
                "M": "MODIFIED",
                "A": "ADDED",
                "D": "DELETED",
                "R": "RENAMED",
                "C": "COPIED",
                "T": "TYPE CHANGED",
                "U": "CONFLICT",
                "?": "UNTRACKED"
            })[c] ?? c;
    }
    function base(p: string): string {
        return p.replace(/\/+$/, "").split("/").pop();
    }
    function doCommit(): void {
        Sounds.play("tab");
        if (GitConsole.commit(message.text))
            message.text = "";
    }

    // A diff, a line to a row, coloured as a diff reads: added in the
    // coolant's green, taken away in red, the hunk heads in ion.
    component DiffView: ListView {
        id: dv

        property string text: ""

        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: text === "" ? [] : text.split("\n")
        // as wide as the longest line, so a long one scrolls sideways
        contentWidth: Math.max(width, longest)
        flickableDirection: Flickable.AutoFlickIfNeeded
        property real longest: 0
        onTextChanged: longest = 0

        Coast {
            target: dv
        }

        delegate: Txt {
            required property string modelData

            text: modelData === "" ? " " : modelData
            width: Math.max(dv.width, implicitWidth + Tokens.t(16))
            leftPadding: Tokens.t(8)
            height: Tokens.t(18)
            font.family: Tokens.font.fixed
            font.pixelSize: Tokens.font.tiny
            color: modelData.startsWith("+++") || modelData.startsWith("---") ? Colours.bright : modelData.startsWith("+") ? Colours.coolant : modelData.startsWith("-") ? Colours.accent : modelData.startsWith("@@") ? Colours.ion : /^(diff|index|commit|Author:|Date:|new file|deleted file|similarity|rename)/.test(modelData) ? Colours.label : Colours.text
            Component.onCompleted: dv.longest = Math.max(dv.longest, width)

            Rectangle {
                anchors.fill: parent
                z: -1
                visible: /^[+-]/.test(parent.modelData) && !/^(\+\+\+|---) /.test(parent.modelData)
                color: Colours.alpha(parent.color, 0.08)
            }
        }
    }

    // a boxed panel with a legend along its top
    component Bay: Item {
        id: bay

        property string legend: ""
        property string note: ""
        default property alias body: inner.data

        CutBox {
            anchors.fill: parent
            tr: Tokens.t(10)
            bl: Tokens.t(6)
            color: Colours.alpha(Colours.crust, 0.5)
            borderColor: Colours.edge
        }
        Txt {
            x: Tokens.t(12)
            y: Tokens.t(6)
            width: parent.width - Tokens.t(24)
            text: bay.legend + (bay.note ? "  ·  " + bay.note : "")
            elide: Text.ElideMiddle
            label: true
            color: Colours.label
            font.pixelSize: Tokens.font.tiny
        }
        Item {
            id: inner

            x: Tokens.t(6)
            y: Tokens.t(26)
            width: parent.width - Tokens.t(12)
            height: parent.height - Tokens.t(32)
        }
    }

    Item {
        id: keys

        anchors.fill: parent
        focus: true
        Keys.onPressed: e => {
            if (e.key === Qt.Key_F5) {
                GitConsole.reread();
                e.accepted = true;
            }
        }

        // ---- header ------------------------------------------------------
        Item {
            id: header

            x: Tokens.t(20)
            y: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            height: Tokens.t(44) + (pane.narrow ? Tokens.t(10) + tabs.height : 0)

            Rectangle {
                width: Tokens.t(4)
                height: Tokens.t(44)
                color: GitConsole.error ? Colours.hazard : GitConsole.busy ? Colours.uranium : Colours.coolant
            }
            Column {
                x: Tokens.t(14)
                y: Math.round((Tokens.t(44) - height) / 2)
                width: (pane.narrow ? refresh.x : tabs.x) - x - Tokens.t(16)
                spacing: Tokens.t(3)

                Txt {
                    width: parent.width
                    text: "CONFIGURATION CONTROL"
                    elide: Text.ElideRight
                    color: Colours.bright
                    // (smaller in a narrow window before it is cut)
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: Tokens.font.small
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    width: parent.width
                    elide: Text.ElideRight
                    text: GitConsole.error || GitConsole.notice || (GitConsole.repo === "" ? "NO REPOSITORY: TYPE A FOLDER BELOW" : ["ON " + (GitConsole.branch || "…"), GitConsole.upstream ? GitConsole.upstream + "  +" + GitConsole.ahead + " −" + GitConsole.behind : "NO UPSTREAM", GitConsole.staged.length + " STAGED", GitConsole.unstaged.length + " CHANGED", GitConsole.untracked.length + " UNTRACKED"].join("  ·  "))
                    label: true
                    color: GitConsole.error ? Colours.hazard : GitConsole.notice ? Colours.coolant : Colours.ion
                    font.pixelSize: Tokens.font.tiny
                }
            }
            Row {
                id: tabs

                // (side by side with the name, or a line of their own that
                // they share out)
                readonly property real each: pane.narrow ? Math.floor((header.width - spacing * 2) / 3) : Tokens.t(108)

                x: pane.narrow ? 0 : refresh.x - Tokens.t(18) - width
                y: pane.narrow ? Tokens.t(54) : Math.round((Tokens.t(44) - height) / 2)
                spacing: Tokens.t(6)

                Repeater {
                    model: [["changes", "CHANGES"], ["branches", "BRANCHES"], ["history", "HISTORY"]]

                    Key {
                        required property var modelData

                        width: tabs.each
                        height: Tokens.t(36)
                        text: modelData[1]
                        latch: true
                        led: true
                        lit: pane.page === modelData[0]
                        lamp: Colours.coolant
                        onClicked: {
                            Sounds.play("tab");
                            pane.page = modelData[0];
                        }
                    }
                }
            }
            Key {
                id: refresh

                anchors.right: parent.right
                y: Math.round((Tokens.t(44) - height) / 2)
                width: pane.narrow ? Tokens.t(40) : Tokens.t(96)
                height: Tokens.t(36)
                text: pane.narrow ? "" : "REFRESH"
                icon: pane.narrow ? "refresh" : ""
                tip: "Read the repository again"
                led: true
                lit: GitConsole.busy
                lamp: Colours.ion
                enabled: GitConsole.repo !== ""
                onClicked: {
                    Sounds.play("tab");
                    GitConsole.reread();
                }
            }
        }

        // ---- the repository ----------------------------------------------
        Item {
            id: repoRow

            x: Tokens.t(20)
            anchors.top: header.bottom
            anchors.topMargin: Tokens.t(14)
            width: parent.width - Tokens.t(40)
            height: Tokens.t(30)

            Txt {
                id: folderLegend

                visible: !pane.narrow
                anchors.verticalCenter: parent.verticalCenter
                text: "REPOSITORY"
                label: true
                font.pixelSize: Tokens.font.tiny
            }
            SetField {
                id: folder

                x: pane.narrow ? 0 : folderLegend.width + Tokens.t(10)
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(Tokens.t(460), pane.narrow ? parent.width - browseKey.width - openKey.width - Tokens.t(12) : parent.width * 0.4)
                height: Tokens.t(28)
                scratch: true
                hint: "a folder in a repository: ~/Dev/project"
                onAccepted: GitConsole.go(text)
                Component.onCompleted: text = GitConsole.repo

                // (the repository opened, by whatever means, is what it shows)
                Connections {
                    target: GitConsole

                    function onRepoChanged(): void {
                        folder.text = GitConsole.repo;
                    }
                }
            }
            BrowseKey {
                id: browseKey

                objectName: "gitBrowse"
                anchors.left: folder.right
                anchors.leftMargin: Tokens.t(6)
                anchors.verticalCenter: parent.verticalCenter
                height: folder.height
                want: ({
                        caller: "git",
                        mode: "folder",
                        title: "A folder in a repository",
                        path: GitConsole.repo
                    })
                onGot: answer => GitConsole.go(answer.path)
            }
            Key {
                id: openKey

                anchors.left: browseKey.right
                anchors.leftMargin: Tokens.t(6)
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.t(64)
                height: Tokens.t(30)
                text: "OPEN"
                onClicked: {
                    Sounds.play("tab");
                    GitConsole.go(folder.text);
                }
            }
            // the last few, by their folder's name
            Row {
                anchors.left: openKey.right
                anchors.leftMargin: Tokens.t(14)
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(6)
                clip: true

                Repeater {
                    model: GitConsole.recent

                    Item {
                        id: chip

                        required property string modelData
                        readonly property bool here: modelData === GitConsole.repo

                        width: chipText.implicitWidth + Tokens.t(20)
                        height: Tokens.t(26)

                        CutBox {
                            anchors.fill: parent
                            tr: Tokens.t(6)
                            color: chip.here ? Colours.plate : "transparent"
                            borderColor: chip.here ? Colours.coolant : chipMouse.containsMouse ? Colours.label : Colours.edge
                        }
                        Txt {
                            id: chipText

                            anchors.centerIn: parent
                            text: pane.base(chip.modelData)
                            color: chip.here ? Colours.coolant : Colours.text
                            font.pixelSize: Tokens.font.tiny
                        }
                        MouseArea {
                            id: chipMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Sounds.play("tab");
                                GitConsole.go(chip.modelData);
                            }
                        }
                    }
                }
            }
        }

        // a held repository: what it would run, and TRUST, over the bays
        TrustPlacard {
            anchors.fill: body
            visible: GitConsole.held
        }
        Item {
            id: body

            visible: !GitConsole.held
            x: Tokens.t(20)
            anchors.top: repoRow.bottom
            anchors.topMargin: Tokens.t(14)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            readonly property real leftWidth: pane.single ? width : Math.max(Tokens.t(340), width * 0.4)
            // what is picked: beside the list, or in its place under the
            // key back to it
            readonly property bool listShown: !pane.single || !pane.deep
            readonly property bool pickShown: !pane.single || pane.deep
            readonly property real pickX: pane.single ? 0 : leftWidth + Tokens.t(12)
            readonly property real pickY: pane.single ? backKey.height + Tokens.t(10) : 0

            Key {
                id: backKey

                objectName: "gitBack"
                visible: pane.single && pane.deep
                width: Tokens.t(110)
                height: Tokens.t(30)
                icon: "arrow_back"
                text: "BACK"
                onClicked: {
                    Sounds.play("tab");
                    pane.deep = false;
                }
            }

            // ---- CHANGES -------------------------------------------------
            Item {
                anchors.fill: parent
                visible: pane.page === "changes"

                Bay {
                    id: changesBay

                    visible: body.listShown
                    width: body.leftWidth
                    height: parent.height - commitBay.height - Tokens.t(12)
                    legend: "CHANGES"
                    note: GitConsole.files.length + " FILES"

                    Key {
                        anchors.right: parent.right
                        y: -Tokens.t(24)
                        width: Tokens.t(96)
                        height: Tokens.t(22)
                        text: "STAGE ALL"
                        fontSize: Tokens.font.tiny
                        enabled: GitConsole.unstaged.length + GitConsole.untracked.length > 0
                        onClicked: {
                            Sounds.play("tab");
                            GitConsole.stageAll();
                        }
                    }

                    ListView {
                        id: changes

                        objectName: "gitChanges"
                        anchors.fill: parent
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: {
                            const rows = [];
                            for (const [area, title] of [["staged", "STAGED"], ["unstaged", "CHANGED"], ["untracked", "UNTRACKED"]]) {
                                const fs = GitConsole.files.filter(f => f.area === area);
                                if (fs.length === 0)
                                    continue;
                                rows.push({
                                    head: title + "  " + fs.length
                                });
                                for (const f of fs)
                                    rows.push(f);
                            }
                            return rows;
                        }

                        Coast {
                            target: changes
                        }

                        delegate: Item {
                            id: row

                            required property var modelData
                            readonly property bool head: modelData.head !== undefined
                            readonly property bool chosen: !head && GitConsole.chosenPath === modelData.path && GitConsole.chosenArea === modelData.area

                            width: changes.width
                            height: head ? Tokens.t(26) : Tokens.t(28)

                            Txt {
                                visible: row.head
                                x: Tokens.t(6)
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: Tokens.t(4)
                                text: row.modelData.head ?? ""
                                label: true
                                color: Colours.bright
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: Tokens.font.trackingWide
                            }
                            Rectangle {
                                visible: !row.head
                                anchors.fill: parent
                                color: row.chosen ? Colours.plate : rowMouse.containsMouse ? Colours.alpha(Colours.plate, 0.5) : "transparent"
                                border.width: row.chosen ? 1 : 0
                                border.color: Colours.coolant
                            }
                            MouseArea {
                                id: rowMouse

                                visible: !row.head
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play("tab");
                                    GitConsole.choose(row.modelData.path, row.modelData.area);
                                    pane.deep = true;
                                }
                            }
                            Txt {
                                id: code

                                visible: !row.head
                                x: Tokens.t(8)
                                width: Tokens.t(16)
                                anchors.verticalCenter: parent.verticalCenter
                                text: row.modelData.code ?? ""
                                color: pane.codeColour(text)
                                font.family: Tokens.font.fixed
                                font.pixelSize: Tokens.font.small
                                font.weight: Font.Bold
                            }
                            Txt {
                                visible: !row.head
                                anchors.left: code.right
                                anchors.leftMargin: Tokens.t(6)
                                anchors.right: act.left
                                anchors.rightMargin: Tokens.t(8)
                                anchors.verticalCenter: parent.verticalCenter
                                text: (row.modelData.orig ? row.modelData.orig + " → " : "") + (row.modelData.path ?? "")
                                elide: Text.ElideLeft
                                color: row.chosen ? Colours.bright : Colours.text
                                font.pixelSize: Tokens.font.small
                            }
                            Key {
                                id: act

                                visible: !row.head
                                anchors.right: parent.right
                                anchors.rightMargin: Tokens.t(4)
                                anchors.verticalCenter: parent.verticalCenter
                                width: Tokens.t(84)
                                height: Tokens.t(22)
                                text: row.modelData.area === "staged" ? "UNSTAGE" : "STAGE"
                                fontSize: Tokens.font.tiny
                                onClicked: {
                                    Sounds.play("tab");
                                    if (row.modelData.area === "staged")
                                        GitConsole.unstage(row.modelData.path, row.modelData.orig);
                                    else
                                        GitConsole.stage(row.modelData.path);
                                }
                            }
                        }
                    }
                    Txt {
                        anchors.centerIn: parent
                        visible: GitConsole.repo !== "" && GitConsole.reads > 0 && GitConsole.files.length === 0
                        text: "WORKING TREE CLEAN"
                        label: true
                        color: Colours.coolant
                    }
                }

                // the message, and the key that commits what is staged
                Bay {
                    id: commitBay

                    objectName: "gitCommitBay"
                    visible: body.listShown
                    anchors.bottom: parent.bottom
                    width: body.leftWidth
                    // (gives way in a short window, down to two lines of
                    // message, so the list of changes keeps a few rows)
                    height: Math.max(Tokens.t(110), Math.min(Tokens.t(150), parent.height * 0.45))
                    legend: "COMMIT"
                    note: GitConsole.staged.length + " STAGED  ·  CTRL+ENTER"

                    Rectangle {
                        width: parent.width
                        height: parent.height - commitKey.height - Tokens.t(8)
                        color: Colours.display
                        border.width: 1
                        border.color: message.activeFocus ? Colours.coolant : Colours.displayEdge

                        TextReach {
                            field: message
                        }
                        Flickable {
                            id: messageView

                            anchors.fill: parent
                            anchors.margins: Tokens.t(6)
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
                                Keys.onPressed: e => {
                                    if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ControlModifier)) {
                                        pane.doCommit();
                                        e.accepted = true;
                                    }
                                }
                                onCursorRectangleChanged: {
                                    if (cursorRectangle.y < messageView.contentY)
                                        messageView.contentY = cursorRectangle.y;
                                    else if (cursorRectangle.y + cursorRectangle.height > messageView.contentY + messageView.height)
                                        messageView.contentY = cursorRectangle.y + cursorRectangle.height - messageView.height;
                                }

                                Txt {
                                    visible: message.text === "" && !message.activeFocus
                                    text: "the message: a line saying what changed, then why"
                                    color: Colours.displayLabel
                                    font.pixelSize: Tokens.font.small
                                    font.italic: true
                                }
                            }
                        }
                    }
                    Key {
                        id: commitKey

                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        width: Tokens.t(110)
                        height: Tokens.t(32)
                        text: "COMMIT"
                        led: true
                        ledLit: GitConsole.staged.length > 0 && message.text.trim() !== ""
                        lamp: Colours.coolant
                        enabled: GitConsole.repo !== ""
                        onClicked: pane.doCommit()
                    }
                }

                // the diff of the file picked
                Bay {
                    id: diffBay

                    objectName: "gitDiffBay"
                    visible: body.pickShown
                    x: body.pickX
                    y: body.pickY
                    width: parent.width - x
                    height: parent.height - y - (discard.wanted ? discard.height + Tokens.t(10) : 0)
                    legend: GitConsole.chosenPath === "" ? "DIFF" : "DIFF  ·  " + (GitConsole.chosenArea === "staged" ? "STAGED" : GitConsole.chosenArea === "untracked" ? "UNTRACKED" : "NOT STAGED")
                    note: GitConsole.chosenPath

                    DiffView {
                        id: diffView

                        anchors.fill: parent
                        text: GitConsole.diff
                    }
                    Txt {
                        anchors.centerIn: parent
                        visible: GitConsole.diff === ""
                        width: Math.min(implicitWidth, parent.width - Tokens.t(16))
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                        text: GitConsole.chosenPath === "" ? "PICK A FILE TO SEE ITS DIFF" : "NO TEXT DIFFERENCE"
                        label: true
                        color: Colours.label
                    }
                }
                HoldButton {
                    id: discard

                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    width: Math.min(Tokens.t(400), diffBay.width)
                    height: Tokens.t(48)
                    readonly property bool wanted: GitConsole.chosenArea === "unstaged" && GitConsole.unstaged.some(f => f.path === GitConsole.chosenPath && f.code !== "U")

                    visible: wanted && body.pickShown
                    label: "DISCARD CHANGES"
                    detail: "HOLD TO PUT THE FILE BACK"
                    icon: "undo"
                    accent: Colours.accent
                    onActivated: GitConsole.discard(GitConsole.chosenPath)
                }
            }

            // ---- BRANCHES ------------------------------------------------
            Item {
                anchors.fill: parent
                visible: pane.page === "branches"

                Bay {
                    id: branchBay

                    visible: body.listShown
                    width: body.leftWidth
                    height: parent.height
                    legend: "BRANCHES"
                    note: GitConsole.branches.length + " LOCAL"

                    // (its form is beside the list where there is room)
                    Key {
                        objectName: "gitNewBranch"
                        visible: pane.single
                        anchors.right: parent.right
                        y: -Tokens.t(24)
                        width: Tokens.t(110)
                        height: Tokens.t(22)
                        text: "NEW BRANCH"
                        fontSize: Tokens.font.tiny
                        onClicked: {
                            Sounds.play("tab");
                            pane.pickedBranch = "";
                            pane.deep = true;
                        }
                    }

                    ListView {
                        id: branchList

                        anchors.fill: parent
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: GitConsole.branches

                        Coast {
                            target: branchList
                        }

                        delegate: Item {
                            id: brow

                            required property var modelData
                            readonly property bool chosen: pane.pickedBranch === modelData.name

                            width: branchList.width
                            height: Tokens.t(42)

                            Rectangle {
                                anchors.fill: parent
                                anchors.bottomMargin: Tokens.t(2)
                                color: brow.chosen ? Colours.plate : bmouse.containsMouse ? Colours.alpha(Colours.plate, 0.5) : "transparent"
                                border.width: brow.chosen ? 1 : 0
                                border.color: Colours.coolant
                            }
                            Rectangle {
                                x: Tokens.t(10)
                                anchors.verticalCenter: parent.verticalCenter
                                width: Tokens.t(9)
                                height: width
                                radius: width / 2
                                color: brow.modelData.current ? Colours.coolant : Colours.base
                                border.width: 1
                                border.color: Colours.edgeStrong
                            }
                            Column {
                                x: Tokens.t(28)
                                width: parent.width - x - Tokens.t(8)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Tokens.t(2)

                                Txt {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: brow.modelData.name + (brow.modelData.upstream ? "  →  " + brow.modelData.upstream : "")
                                    color: brow.modelData.current ? Colours.coolant : Colours.bright
                                    font.pixelSize: Tokens.font.small
                                    font.weight: brow.modelData.current ? Font.Bold : Font.Medium
                                }
                                Txt {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: brow.modelData.hash + "  " + brow.modelData.subject
                                    color: Colours.label
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                            MouseArea {
                                id: bmouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play("tab");
                                    pane.pickedBranch = brow.modelData.name;
                                    pane.deep = true;
                                }
                                onDoubleClicked: GitConsole.switchTo(brow.modelData.name)
                            }
                        }
                    }
                }

                // (what is done to the branch picked, scrolled in a short window)
                Flickable {
                    id: branchPage

                    objectName: "gitBranchPage"
                    visible: body.pickShown
                    x: body.pickX + (pane.single ? 0 : Tokens.t(8))
                    y: body.pickY
                    width: parent.width - x
                    height: parent.height - y
                    contentWidth: width
                    contentHeight: branchDetail.height
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Coast {
                        target: branchPage
                    }

                    Column {
                        id: branchDetail

                        width: branchPage.width
                        spacing: Tokens.t(12)

                        Txt {
                            text: pane.picked ? pane.picked.name : "PICK A BRANCH"
                            width: parent.width
                            elide: Text.ElideRight
                            color: pane.picked ? Colours.bright : Colours.label
                            font.pixelSize: Tokens.font.large
                            font.weight: Font.Bold
                        }
                        Txt {
                            visible: pane.picked !== null
                            width: parent.width
                            // (a branch can be set to follow a name of any
                            // length: two lines of it, no more)
                            wrapMode: Text.WrapAnywhere
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            text: pane.picked ? (pane.picked.current ? "THE BRANCH YOU ARE ON" : "NOT CHECKED OUT") + (pane.picked.upstream ? "  ·  FOLLOWS " + pane.picked.upstream : "") : ""
                            label: true
                            color: pane.picked && pane.picked.current ? Colours.coolant : Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                        // (one under the other where there is no room beside)
                        Flow {
                            width: parent.width
                            spacing: Tokens.t(10)
                            visible: pane.picked !== null && !pane.picked.current

                            Key {
                                width: Tokens.t(120)
                                height: Tokens.t(48)
                                text: "SWITCH"
                                led: true
                                lamp: Colours.coolant
                                onClicked: {
                                    Sounds.play("tab");
                                    GitConsole.switchTo(pane.pickedBranch);
                                }
                            }
                            HoldButton {
                                id: deleteKey

                                objectName: "gitDeleteBranch"
                                // (narrows rather than run out of the column)
                                width: Math.min(Tokens.t(380), branchDetail.width - (pane.single ? 0 : Tokens.t(130)))
                                height: Tokens.t(48)
                                label: "DELETE BRANCH"
                                detail: "HOLD: ONLY IF MERGED"
                                icon: "delete"
                                accent: Colours.accent
                                onActivated: GitConsole.deleteBranch(pane.pickedBranch)
                            }
                        }
                        Rectangle {
                            width: parent.width
                            height: 1
                            color: Colours.edge
                        }
                        Txt {
                            text: "NEW BRANCH, FROM WHERE YOU ARE"
                            label: true
                            font.pixelSize: Tokens.font.tiny
                        }
                        Row {
                            spacing: Tokens.t(6)

                            SetField {
                                id: newBranch

                                width: Math.min(Tokens.t(300), branchDetail.width - createKey.width - Tokens.t(6))
                                height: Tokens.t(30)
                                scratch: true
                                hint: "name: fix/the-thing"
                                onAccepted: createKey.clicked()
                            }
                            Key {
                                id: createKey

                                width: Tokens.t(96)
                                height: Tokens.t(30)
                                text: "CREATE"
                                enabled: newBranch.text.trim() !== ""
                                onClicked: {
                                    Sounds.play("tab");
                                    if (GitConsole.createBranch(newBranch.text.trim()))
                                        newBranch.text = "";
                                }
                            }
                        }
                    }
                }
            }

            // ---- HISTORY -------------------------------------------------
            Item {
                anchors.fill: parent
                visible: pane.page === "history"

                Bay {
                    id: logBay

                    visible: body.listShown
                    width: body.leftWidth
                    height: parent.height
                    legend: "HISTORY"
                    note: GitConsole.history.length >= GitConsole.historyMax ? "THE LAST " + GitConsole.historyMax : GitConsole.history.length + " COMMITS"

                    ListView {
                        id: logList

                        anchors.fill: parent
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: GitConsole.history

                        Coast {
                            target: logList
                        }

                        delegate: Item {
                            id: crow

                            required property var modelData
                            readonly property bool chosen: GitConsole.chosenCommit === modelData.hash

                            width: logList.width
                            height: Tokens.t(42)

                            Rectangle {
                                anchors.fill: parent
                                anchors.bottomMargin: Tokens.t(2)
                                color: crow.chosen ? Colours.plate : cmouse.containsMouse ? Colours.alpha(Colours.plate, 0.5) : "transparent"
                                border.width: crow.chosen ? 1 : 0
                                border.color: Colours.coolant
                            }
                            Column {
                                x: Tokens.t(8)
                                width: parent.width - Tokens.t(16)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Tokens.t(2)

                                Txt {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: crow.modelData.subject
                                    color: crow.chosen ? Colours.bright : Colours.text
                                    font.pixelSize: Tokens.font.small
                                }
                                Txt {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: crow.modelData.short + "  ·  " + crow.modelData.author + "  ·  " + crow.modelData.when
                                    color: Colours.label
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                            MouseArea {
                                id: cmouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play("tab");
                                    GitConsole.chooseCommit(crow.modelData.hash);
                                    pane.deep = true;
                                }
                            }
                        }
                    }
                    Txt {
                        anchors.centerIn: parent
                        visible: GitConsole.repo !== "" && GitConsole.history.length === 0
                        text: "NO COMMITS YET"
                        label: true
                        color: Colours.label
                    }
                }

                Bay {
                    id: filesBay

                    visible: body.pickShown
                    x: body.pickX
                    y: body.pickY
                    width: parent.width - x
                    height: Math.min(parent.height * 0.3, Tokens.t(40) + GitConsole.commitFiles.length * Tokens.t(22))
                    legend: "FILES"
                    note: GitConsole.chosenCommit === "" ? "" : GitConsole.commitFiles.length + " IN " + GitConsole.chosenCommit.slice(0, 10)

                    ListView {
                        id: commitFileList

                        anchors.fill: parent
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: GitConsole.commitFiles

                        Coast {
                            target: commitFileList
                        }

                        delegate: Item {
                            id: frow

                            required property var modelData

                            width: commitFileList.width
                            height: Tokens.t(22)

                            Txt {
                                id: fcode

                                x: Tokens.t(6)
                                width: Tokens.t(16)
                                anchors.verticalCenter: parent.verticalCenter
                                text: frow.modelData.code
                                color: pane.codeColour(text)
                                font.family: Tokens.font.fixed
                                font.pixelSize: Tokens.font.small
                                font.weight: Font.Bold
                            }
                            Txt {
                                anchors.left: fcode.right
                                anchors.leftMargin: Tokens.t(6)
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                elide: Text.ElideLeft
                                text: frow.modelData.path
                                font.pixelSize: Tokens.font.small
                            }
                        }
                    }
                }
                Bay {
                    visible: body.pickShown
                    anchors.left: filesBay.left
                    anchors.right: parent.right
                    anchors.top: filesBay.bottom
                    anchors.topMargin: Tokens.t(12)
                    anchors.bottom: parent.bottom
                    legend: "DIFF"

                    DiffView {
                        anchors.fill: parent
                        text: GitConsole.commitDiff
                    }
                    Txt {
                        anchors.centerIn: parent
                        visible: GitConsole.commitDiff === ""
                        width: Math.min(implicitWidth, parent.width - Tokens.t(16))
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                        text: GitConsole.chosenCommit === "" ? "PICK A COMMIT TO SEE WHAT IT CHANGED" : "READING…"
                        label: true
                        color: Colours.label
                    }
                }
            }
        }
    }
}
