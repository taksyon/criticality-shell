// modules/assistant/TalkRow.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// A row of the assistant's conversation (TalkView's delegate): what you
// said, a reply of Claude's, a tool at work, a stretch of tool calls
// folded into one (focus mode), or a word from the panel.
Item {
    id: row

    required property PaneState pane
    required property Item view

    required property int index
    required property string role
    required property string body
    required property string tag
    required property string outcome
    required property real at
    required property string ref
    required property string why
    required property string pics
    // the pictures it was sent with: [{path, name}]
    readonly property var shots: {
        if (role !== "you" || pics === "")
            return [];
        try {
            const p = JSON.parse(pics);
            return Array.isArray(p) ? p.filter(s => typeof s?.path === "string" && s.path.startsWith("/")) : [];
        } catch (err) {
            return [];
        }
    }
    readonly property bool writing: row.pane.talk.busy && row.pane.talk.live === index
    // (which call it is, for wholeRows: its index moves when
    // old rows are let go of, and is another row's in the next
    // conversation)
    readonly property string callKey: row.pane.talk.key + ":" + (ref !== "" ? ref : String(at))
    // Where in the row a height of it is, said so that it is the same words
    // in a row laid out at another width (TalkView `spot`), and back: a
    // place in the words, or a share of the height for a row of a tool's
    function spotAt(y: real): var {
        const words = role === "you" ? said : role === "claude" ? reply : null;
        if (words === null)
            return {
                share: height > 0 ? y / height : 0
            };
        // (its heading, and the room under it, are the same everywhere)
        if (y < words.y)
            return {
                head: y
            };
        if (y > words.y + words.height)
            return {
                foot: height - y
            };
        if (role === "claude")
            return {
                words: reply.spotAt(y - reply.y)
            };
        const at = said.positionAt(0, y - said.y);
        return {
            at: at,
            into: y - said.y - said.positionToRectangle(at).y
        };
    }
    function heightOf(spot: var): real {
        if (spot.head !== undefined)
            return spot.head;
        if (spot.foot !== undefined)
            return height - spot.foot;
        if (spot.at !== undefined && role === "you")
            return said.y + said.positionToRectangle(Math.min(spot.at, said.length)).y + spot.into;
        if (spot.words && role === "claude")
            return reply.y + Math.max(0, reply.heightOf(spot.words));
        return (spot.share ?? 0) * height;
    }
    // focus mode: the first row of this row's stretch
    // of tool calls (-1: shown as it always is), and
    // whether this row draws the stretch's summary
    readonly property int stretch: row.pane.focusing && role === "tool" ? (row.pane.stretches.of[index] ?? -1) : -1
    readonly property bool heads: stretch >= 0 && stretch === index
    readonly property bool opened: stretch >= 0 && row.pane.opened[row.pane.stretchKey(stretch)] === true
    // a failed or refused call, and Claude's
    // questions, show in a folded stretch too
    readonly property bool loose: outcome === "err" || outcome === "denied" || tag === "AskUserQuestion" || tag === "ExitPlanMode"
    readonly property bool single: role === "tool" && (stretch < 0 || opened || loose)
    // (a call folded into the summary takes no room: a
    // row not visible is no height)
    readonly property real foldRoom: heads ? fold.height + (single ? Tokens.s(8) : 0) : 0

    // (said in so many words: `visible` is false too while
    // the view is still making the row, not yet in it, and a
    // row of no height then would have it make every row)
    readonly property bool shows: role !== "tool" || heads || single

    // (held by the view for another row: it keeps its place and
    // its old row's words until then, and is no row on show)
    property bool pooled: false

    visible: shows && !pooled
    width: row.view.columnWidth
    // (the room under it is its own: a row folded away takes
    // none, where a ListView's spacing would still be there)
    height: shows ? rowBody.height + Tokens.s(12) : 0

    // Given to another row as it scrolls out of sight (the
    // view reuses its rows): a selection in it, and what
    // its keys were showing, go with the row it was
    ListView.onPooled: {
        pooled = true;
        copied.stop();
        if (reply.selectedText !== "")
            reply.deselect();
        if (row.pane.chosenRow === index) {
            row.pane.chosenEdit = null;
            row.pane.chosenRow = -1;
            row.pane.choosing = false;
        }
    }
    ListView.onReused: {
        pooled = false;
        laidOut();
    }
    Component.onCompleted: laidOut()

    // Its height, now and not at the next frame: a Column or a Row places
    // what is in it only as the frame is drawn, and until then the row is
    // as tall as the one it was before. The view puts it in its place by
    // that height, and once it was put right every row under it moved:
    // scrolled up, the conversation slid back down as fast as it came.
    function laidOut(): void {
        if (role === "tool") {
            toolHead.forceLayout();
            toolRow.forceLayout();
        } else if (role === "claude") {
            reply.forceLayout();
        } else if (role === "you") {
            shotRow.forceLayout();
        }
    }

    // (the view sets its rows' x itself: the row's words are
    // moved over to the column inside it)
    Item {
        id: rowBody

        objectName: "talkRow"
        x: row.view.columnX
        width: parent.width
        height: row.role === "tool" ? row.foldRoom + (row.single ? toolRow.height : 0) : row.role === "note" ? noteRow.height : row.role === "claude" ? reply.y + reply.height : said.y + said.height

        // what you said stands out a little from the replies:
        // a faint wash of its own colour behind it
        Rectangle {
            objectName: "youTint"
            visible: row.role === "you"
            anchors.fill: parent
            anchors.topMargin: -Tokens.s(3)
            anchors.bottomMargin: -Tokens.s(3)
            color: Colours.alpha(Colours.coolant, 0.08)
        }
        // ---- you, and Claude ----
        Rectangle {
            visible: row.role === "you" || row.role === "claude"
            width: Tokens.s(2)
            height: parent.height
            color: row.role === "you" ? Colours.coolant : Colours.peach
            opacity: 0.8
        }
        Txt {
            id: who

            objectName: "who"
            visible: row.role === "you" || row.role === "claude"
            x: Tokens.s(10)
            // (an update: the word on how a turn is
            // going that the CLI marks as one, in a
            // colour of its own. No foreign text is in
            // it: the speaker is one of the shell's names)
            readonly property bool isUpdate: row.role === "claude" && row.tag === "update"
            textFormat: isUpdate ? Text.StyledText : Text.PlainText
            text: row.role === "you" ? "YOU" : row.pane.talk.speaker + (isUpdate ? ` · <font color="${Colours.cyan}">UPDATE</font>` : "")
            label: true
            color: row.role === "you" ? Colours.coolant : Colours.peach
            font.pixelSize: Tokens.font.tiny
        }
        // when it was said (none for a conversation kept
        // from before messages were timed)
        Txt {
            visible: who.visible && row.at > 0
            anchors.left: who.right
            anchors.leftMargin: Tokens.s(8)
            anchors.baseline: who.baseline
            text: row.at > 0 ? row.pane.saidAt(row.at) : ""
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny

            Pick {
                pane: row.pane
            }
        }
        // passes the reply (or what is selected in it) on
        // to another code tab
        Icon {
            objectName: "passKey"
            visible: row.role === "claude" && !row.writing && rowHover.hovered
            anchors.right: copyKey.left
            anchors.rightMargin: Tokens.s(14)
            anchors.verticalCenter: who.verticalCenter
            text: "forward"
            size: 16
            color: passArea.containsMouse ? Colours.bright : Colours.text

            MouseArea {
                id: passArea

                anchors.fill: parent
                anchors.margins: -Tokens.s(7)
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Sounds.play("tick");
                    row.pane.passReply(row.index);
                }
            }
            SetTip {
                want: passArea.containsMouse && !passArea.pressed
                text: "Pass on to another " + (Assistant.allClaude ? "Claude Code" : "code") + " tab: the reply, or what is selected in it"
            }
        }
        // copies the reply (or what you asked; toolCopy, what a tool did)
        Icon {
            id: copyKey

            objectName: "copyKey"
            visible: who.visible && !row.writing && (rowHover.hovered || copied.running)
            anchors.right: parent.right
            anchors.verticalCenter: who.verticalCenter
            text: copied.running ? "check" : "content_copy"
            size: 16
            color: copyArea.containsMouse ? Colours.bright : Colours.text

            MouseArea {
                id: copyArea

                anchors.fill: parent
                anchors.margins: -Tokens.s(7)
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Sounds.play("copy");
                    Quickshell.execDetached(["wl-copy", "--", row.body]);
                    copied.restart();
                    row.pane.engage();
                }
            }
            Timer {
                id: copied

                interval: 1200
            }
        }
        // The pictures a message was sent with, over its
        // words: a row of thumbnails in cut-corner frames,
        // each opened larger over the pane by a click
        // (pane.lightbox). Read from the file at its path
        // (a picture pasted in is kept in the cache for
        // it): one that has gone since is a GONE tile.
        Flow {
            id: shotRow

            objectName: "shotRow"
            visible: row.shots.length > 0
            x: Tokens.s(10)
            y: who.height + Tokens.s(6)
            width: parent.width - x
            height: visible ? implicitHeight : 0
            spacing: Tokens.s(6)

            Repeater {
                model: row.shots

                Item {
                    id: shot

                    required property var modelData
                    // (read by checks/check_assistant_shots.py)
                    readonly property int status: thumb.status
                    readonly property bool gone: thumb.status === Image.Error || thumb.status === Image.Null
                    readonly property bool hot: shotArea.containsMouse && !gone

                    objectName: "shotTile"
                    width: Tokens.s(104)
                    height: Tokens.s(72)

                    // (inset past the cut, so the picture's own
                    // square corners stay inside the frame)
                    Image {
                        id: thumb

                        objectName: "shotThumb"
                        anchors.fill: parent
                        anchors.margins: Tokens.s(5)
                        visible: status === Image.Ready
                        source: row.pane.fileUrl(shot.modelData.path)
                        sourceSize.width: Tokens.s(208)
                        sourceSize.height: Tokens.s(144)
                        asynchronous: true
                        cache: false
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                    }
                    // (scan lines over the picture: a feed on
                    // a monitor of the board)
                    Column {
                        anchors.fill: thumb
                        visible: thumb.visible
                        clip: true

                        Repeater {
                            model: Math.ceil(thumb.height / Tokens.s(3))

                            Item {
                                width: thumb.width
                                height: Tokens.s(3)

                                Rectangle {
                                    width: parent.width
                                    height: 1
                                    color: Colours.alpha(Colours.base, 0.18)
                                }
                            }
                        }
                    }
                    // gone (or not a picture after all)
                    Column {
                        visible: shot.gone
                        anchors.centerIn: parent
                        spacing: Tokens.s(2)

                        Icon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "hide_image"
                            size: 16
                            color: Colours.engraving
                        }
                        Txt {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "GONE"
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    CutBox {
                        anchors.fill: parent
                        tl: Tokens.s(8)
                        br: Tokens.s(8)
                        tr: 0
                        bl: 0
                        color: shot.gone ? Colours.alpha(Colours.engraving, 0.08) : "transparent"
                        borderColor: shot.gone ? Colours.edgeStrong : shot.hot ? Colours.coolant : Colours.alpha(Colours.coolant, 0.55)
                        borderWidth: shot.hot ? 2 : 1
                    }
                    MouseArea {
                        id: shotArea

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: shot.gone ? Qt.ArrowCursor : Qt.PointingHandCursor
                        onClicked: {
                            if (shot.gone)
                                return;
                            Sounds.play("tick");
                            row.pane.openShot(shot.modelData);
                        }
                    }
                    SetTip {
                        want: shotArea.containsMouse
                        text: shot.gone ? shot.modelData.name + ": the file has gone" : shot.modelData.name
                    }
                }
            }
        }
        // your own words, as typed (a TextEdit that can't be
        // typed in, here and for Claude's below: the
        // mouse selects in it and Ctrl+C copies)
        TextEdit {
            id: said

            visible: row.role === "you"
            x: Tokens.s(10)
            y: who.height + Tokens.s(4) + (shotRow.visible ? shotRow.height + Tokens.s(8) : 0)
            width: parent.width - x
            textFormat: TextEdit.PlainText
            text: row.role === "you" ? row.body : ""
            wrapMode: TextEdit.Wrap
            color: Zoom.ink(said, Colours.bright)
            font.family: row.pane.messageFace
            font.pixelSize: row.pane.messagePx
            font.weight: Font.Medium
            renderType: Zoom.renderType(said)
            readOnly: true
            selectByMouse: true
            selectionColor: Colours.alpha(Colours.coolant, 0.35)
            selectedTextColor: Colours.bright

            PlainLinks {
                id: saidLinks
            }
            TapHandler {
                onTapped: point => {
                    row.pane.tapped(said);
                    const link = saidLinks.at(point.position.x, point.position.y);
                    if (link !== "")
                        Files.follow(link);
                }
            }
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: point => {
                    const link = saidLinks.at(point.position.x, point.position.y);
                    if (link !== "")
                        row.pane.linkAsked(link, said, point.position);
                }
            }
        }
        // Claude's, a paragraph or a block of code at a time
        Markdown {
            id: reply

            visible: row.role === "claude"
            x: Tokens.s(10)
            y: who.height + Tokens.s(4)
            width: parent.width - x
            text: row.role === "claude" ? row.body + (row.writing ? " ▍" : "") : ""
            face: row.pane.messageFace
            px: row.pane.messagePx
            codeFace: row.pane.codeFace
            codePx: row.pane.codePx
            paths: Config.assistant.fileLinks
            // (paths relative to a code tab's folder; the CLAUDE
            // tab has none of its own)
            folder: row.pane.talk.tools ? row.pane.talk.directory : ""
            scroller: row.view
            onTapped: words => row.pane.tapped(words)
            onChosen: words => row.pane.chose(words, row.index)
            onAsked: (link, words, at) => row.pane.linkAsked(link, words, at)
            onCopied: row.pane.engage()
            keeps: true
            ticks: row.pane.ticks[row.callKey] ?? ({})
            onTicked: (box, on) => {
                row.pane.tick(row.callKey, box, on);
                row.pane.engage();
            }
        }

        // ---- a stretch of tool calls, in focus mode ----
        // One row for the stretch: a lamp, how many calls,
        // what they did in a line, and the key that opens
        // it to the calls themselves. A click anywhere on
        // it opens or folds it.
        Item {
            id: fold

            readonly property int last: row.heads ? (row.pane.stretches.last[row.index] ?? row.index) : row.index
            readonly property bool live: row.pane.talk.busy && last === row.pane.talk.log.count - 1

            objectName: "toolFold"
            visible: row.heads
            width: parent.width
            height: visible ? Math.max(foldSaid.implicitHeight, Tokens.s(18)) + Tokens.s(8) : 0

            Rectangle {
                anchors.fill: parent
                color: Colours.alpha(Colours.uranium, foldArea.containsMouse ? 0.1 : 0.05)
            }
            Rectangle {
                width: Tokens.s(2)
                height: parent.height
                color: Colours.uranium
                opacity: 0.7
            }
            Pip {
                id: foldPip

                x: Tokens.s(10)
                anchors.verticalCenter: foldCount.verticalCenter
                blink: fold.live
                color: fold.live ? Colours.hazard : Colours.uranium
            }
            Txt {
                id: foldCount

                anchors.left: foldPip.right
                anchors.leftMargin: Tokens.s(8)
                anchors.baseline: foldSaid.baseline
                text: "TOOLS ×" + (fold.last - row.index + 1)
                label: true
                color: Colours.label
                font.family: row.pane.commandFace
                font.pixelSize: Tokens.font.tiny
            }
            Txt {
                id: foldSaid

                objectName: "toolFoldSaid"
                anchors.left: foldCount.right
                anchors.leftMargin: Tokens.s(8)
                anchors.right: foldKey.left
                anchors.rightMargin: Tokens.s(8)
                y: Tokens.s(4)
                text: row.heads ? (row.pane.stretches.said[row.index] ?? "") : ""
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                color: Colours.engraving
                font.family: row.pane.summaryFace
                font.pixelSize: row.pane.summaryPx
            }
            Icon {
                id: foldKey

                anchors.right: parent.right
                anchors.rightMargin: Tokens.s(4)
                anchors.verticalCenter: foldCount.verticalCenter
                text: row.opened ? "unfold_less" : "unfold_more"
                size: 16
                color: foldArea.containsMouse ? Colours.bright : Colours.text
            }
            MouseArea {
                id: foldArea

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Sounds.play("tab");
                    // (the view stays where it is as the
                    // stretch opens, as a tool row's own
                    // key leaves it)
                    row.view.letGo();
                    row.view.stick = false;
                    row.pane.toggleStretch(row.stretch);
                    row.view.forceLayout();
                    row.view.returnToBounds();
                    row.view.stick = row.view.atEnd();
                }
            }
        }

        // ---- a tool at work ----
        // A tool's row: its lamp and name, then what the
        // call is for where Claude says so with it (a Bash
        // command's description), at the size of the
        // conversation, and the command itself under that
        // in the smaller print of commands; with nothing
        // said of what it is for, the command beside the
        // name as it always was. Two lines of the command
        // at the most, until the key at the row's end
        // lays the whole of it out (`whole`).
        Column {
            id: toolRow

            objectName: "toolRow"
            readonly property bool whole: row.pane.wholeRows[row.callKey] === true
            readonly property bool said: row.why !== ""
            // the command goes under the name, the
            // row's whole width, when something is said
            // beside the name, when it is laid out whole,
            // and when the name (an MCP tool's is long)
            // leaves it less than half the row
            readonly property bool under: toolRow.said || toolRow.whole || toolName.x + toolName.width > toolRow.width / 2
            readonly property bool cut: (toolWhy.visible && toolWhy.truncated) || (toolBeside.visible && toolBeside.truncated) || (toolUnder.visible && toolUnder.truncated) || (row.single && !toolRow.whole && row.body.length > toolRow.most * 3)
            // The command as the row lays it out: on one line and no more of
            // it than two lines can hold (a script is thousands of
            // characters, and Qt lays out all it is given, shown or not:
            // it was most of what a step of a scroll cost), or the whole of
            // it; nothing for a call folded away.
            readonly property int most: Math.ceil(row.view.columnWidth / Math.max(1, row.pane.commandPx)) * 8
            readonly property string brief: !row.single || row.body === "" ? "" : row.body.slice(0, most * 3).replace(/\s+/g, " ").slice(0, most)
            // (room for the keys, whether they are there or not: the room
            // only while there is one would make the words narrower for
            // being cut, which is what cuts them, and lay them out again
            // under the pointer)
            readonly property real keyRoom: toolMore.width + (row.body !== "" ? toolCopy.width + Tokens.s(12) : 0) + Tokens.s(10)

            visible: row.single
            x: Tokens.s(10)
            y: row.foldRoom
            width: parent.width - x
            spacing: Tokens.s(2)

            Row {
                id: toolHead

                width: parent.width - toolRow.keyRoom
                spacing: Tokens.s(8)

                Pip {
                    anchors.verticalCenter: toolName.verticalCenter
                    blink: row.outcome === "run"
                    color: row.outcome === "ok" ? Colours.uranium : row.outcome === "run" ? Colours.hazard : row.outcome === "denied" ? Colours.engraving : Colours.accent
                }
                Txt {
                    id: toolName

                    objectName: "toolName"
                    anchors.baseline: toolRow.said ? toolWhy.baseline : undefined
                    // (clear of the row's keys: a connector's tool is as
                    // long as its server's name and its own)
                    width: Math.min(implicitWidth, toolHead.width - x)
                    elide: Text.ElideMiddle
                    text: row.tag + (row.outcome === "denied" ? " · REFUSED" : row.outcome === "err" ? " · FAILED" : "")
                    label: true
                    color: Colours.label
                    font.family: row.pane.commandFace
                    font.pixelSize: Tokens.font.tiny

                    Pick {
                        pane: row.pane
                    }
                }
                Txt {
                    id: toolWhy

                    objectName: "toolWhy"
                    visible: toolRow.said
                    width: Math.max(0, toolHead.width - x)
                    text: row.single ? row.why : ""
                    elide: Text.ElideRight
                    maximumLineCount: toolRow.whole ? 1000 : 2
                    wrapMode: Text.Wrap
                    color: Colours.label
                    font.family: row.pane.messageFace
                    font.pixelSize: row.pane.messagePx

                    Pick {
                        pane: row.pane
                    }
                }
                Txt {
                    id: toolBeside

                    objectName: "toolBeside"
                    visible: !toolRow.under
                    width: Math.max(0, toolHead.width - x)
                    // (each branch's words only on its
                    // own kind of row: one not shown still
                    // lays out what it is given, and a
                    // reply's body changes at every flush)
                    text: toolRow.under ? "" : toolRow.brief
                    elide: Text.ElideRight
                    maximumLineCount: 2
                    wrapMode: Text.WrapAnywhere
                    verticalAlignment: Text.AlignTop
                    color: Colours.engraving
                    font.family: row.pane.commandFace
                    font.pixelSize: row.pane.commandPx

                    Pick {
                        pane: row.pane
                    }
                }
            }
            Txt {
                id: toolUnder

                objectName: "toolUnder"
                visible: toolRow.under && row.body !== ""
                x: toolName.x
                width: Math.max(0, toolRow.width - x - toolRow.keyRoom)
                text: !row.single || !toolRow.under ? "" : toolRow.whole ? row.body : toolRow.brief
                elide: Text.ElideRight
                maximumLineCount: toolRow.whole ? 100000 : 2
                wrapMode: Text.WrapAnywhere
                color: Colours.engraving
                font.family: row.pane.commandFace
                font.pixelSize: row.pane.commandPx

                Pick {
                    pane: row.pane
                }
            }
        }
        // copies what the tool was given, all of it however much the row
        // shows: a command to run, a path
        Icon {
            id: toolCopy

            objectName: "toolCopy"
            visible: row.single && row.body !== "" && (rowHover.hovered || copied.running)
            anchors.right: parent.right
            anchors.rightMargin: toolMore.visible ? toolMore.width + Tokens.s(12) : 0
            y: toolMore.y
            text: copied.running ? "check" : "content_copy"
            size: 16
            color: toolCopyArea.containsMouse ? Colours.bright : Colours.text

            MouseArea {
                id: toolCopyArea

                anchors.fill: parent
                anchors.margins: -Tokens.s(6)
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Sounds.play("copy");
                    Quickshell.execDetached(["wl-copy", "--", row.body]);
                    copied.restart();
                    row.pane.engage();
                }
            }
            SetTip {
                want: toolCopyArea.containsMouse && !copied.running
                text: row.tag === "Bash" ? "Copy the command" : row.body.startsWith("/") ? "Copy the path" : "Copy this"
            }
        }
        // the whole of a tool's command, and back to its
        // first two lines: there only while there is more
        // of it than the row shows
        Icon {
            id: toolMore

            objectName: "toolMore"
            visible: row.single && (toolRow.whole || toolRow.cut)
            anchors.right: parent.right
            y: row.foldRoom + Tokens.s(1)
            text: toolRow.whole ? "unfold_less" : "unfold_more"
            size: 16
            color: toolMoreArea.containsMouse ? Colours.bright : Colours.text

            MouseArea {
                id: toolMoreArea

                anchors.fill: parent
                anchors.margins: -Tokens.s(7)
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Sounds.play("tab");
                    // (the view stays where it is as the
                    // row grows: it is not a reply coming
                    // in, to be followed to its end)
                    row.view.letGo();
                    row.view.stick = false;
                    row.pane.toggleWhole(row.callKey);
                    // (laid out now and not at the next
                    // frame: what follows reads the
                    // conversation's new height)
                    toolHead.forceLayout();
                    toolRow.forceLayout();
                    row.view.forceLayout();
                    row.view.returnToBounds();
                    row.view.stick = row.view.atEnd();
                }
            }
        }

        // ---- a word from the panel ----
        Txt {
            id: noteRow

            visible: row.role === "note"
            x: Tokens.s(10)
            width: parent.width - x
            text: row.role === "note" ? row.body : ""
            label: true
            wrapMode: Text.Wrap
            maximumLineCount: 4
            elide: Text.ElideRight
            // (a switch of the model, the mode or ultracode: a step
            // brighter, it is looked for)
            color: row.tag !== "" ? Colours.label : Colours.engraving
            font.family: row.pane.summaryFace
            font.pixelSize: row.pane.summaryPx

            Pick {
                pane: row.pane
            }
        }

        HoverHandler {
            id: rowHover
        }
    }
}
