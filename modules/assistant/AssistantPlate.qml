// modules/assistant/AssistantPlate.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components

// The assistant: a tall plate driven out of the right side of the frame,
// with Claude on it (services/Assistant.qml, through the Claude Code CLI
// and its sign-in). Two tabs, each a conversation of its own:
//
//   CLAUDE        no tools: it can't read a file or run a command
//   CLAUDE CODE   Claude Code, working in assistant.directory; it asks
//                 leave on the plate before a command or a write
//
// Opened with criticality:assistant, `ipc call assistant toggle` or the lit
// slot in the frame. Enter sends, Shift+Enter starts a new line; Escape
// clears what is typed, then puts the plate away, and so does a click
// elsewhere. The lock key in the header keeps it out through both; a click
// elsewhere then only takes the keyboard away, and a click on the plate
// brings it back. Ctrl+N starts the conversation afresh, Ctrl+Tab changes
// tab, Ctrl+C stops a reply. While leave is asked, Enter gives it and
// Escape refuses.
Item {
    id: root

    required property real thickness
    // laid out for the right frame and shown mirrored in the left one (a
    // bar on the right): the window flips this whole item, and what is
    // read on the plate is flipped back
    property bool mirrored: false

    property bool isOpen: false
    readonly property alias hitbox: clipper
    readonly property alias handle: handle
    readonly property alias tag: tag
    // held out by the lock key
    property bool locked: false
    // it has the keyboard: always while unlocked, and while locked until
    // a click elsewhere
    property bool engaged: true
    readonly property bool wantsKeyboard: isOpen && (!locked || engaged)
    // where the slot in the frame starts (the window sets it)
    property real handleY: height * 0.27
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    readonly property real frameEdge: width - thickness

    // 0 in the frame .. 1 out; driven by `Drive`, never bound
    property real reveal: 0
    // wide enough for a line of prose and most lines of code, and never
    // more than half the screen
    readonly property real bodyWidth: Math.min(Tokens.s(Math.max(320, Config.assistant.width)), (width - thickness * 2) * 0.5) + gap * 2
    readonly property real bodyHeight: Math.max(Tokens.s(260), Math.min(Tokens.s(860), height - thickness * 2 - gusset * 2 - Tokens.s(48)))
    // level with its slot, as far as the frame allows
    readonly property real plateY: Math.max(thickness + Tokens.s(8), Math.min(height - thickness - Tokens.s(8) - bodyHeight - gusset * 2, handle.y + handle.height / 2 - bodyHeight / 2 - gusset))

    // "chat" or "code"
    property string tab: "chat"
    readonly property var talk: Assistant.channel(tab)
    readonly property bool ready: Assistant.installed && Assistant.signedIn

    function open(which = ""): void {
        if (!Config.assistant.enabled)
            return;
        if (which === "chat" || which === "code")
            tab = which;
        Assistant.check();
        isOpen = true;
        engage();
    }

    // `force`: close even when locked (its own shortcut, slot or IPC,
    // fullscreen)
    function close(force = false): void {
        if (locked && !force) {
            engaged = false;
            return;
        }
        locked = false;
        isOpen = false;
    }

    function toggle(which = ""): void {
        if (isOpen && (which === "" || which === tab))
            close(true);
        else
            open(which);
    }

    function engage(): void {
        engaged = true;
        entry.forceActiveFocus();
    }

    function send(): void {
        if (!ready) {
            Assistant.check();
            return;
        }
        if (talk.send(entry.text)) {
            entry.clear();
            view.stick = true;
        }
    }

    // What Claude wrote, made safe to lay out as Markdown: outside code,
    // a `<` is spelt out so no HTML is taken as HTML, and a picture
    // becomes its link, so nothing is fetched from wherever a reply says.
    function safe(md: string): string {
        return md.split(/(```[\s\S]*?(?:```|$)|`[^`\n]*`)/).map((part, i) => i % 2 ? part : part.replace(/</g, "&lt;").replace(/!\[/g, "[")).join("");
    }

    // a small lamp: steady, or blinking while something is under way
    component Pip: Rectangle {
        id: pip

        property bool blink: false

        width: Tokens.s(6)
        height: Tokens.s(6)

        SequentialAnimation on opacity {
            running: pip.blink && pip.visible
            loops: Animation.Infinite
            alwaysRunToEnd: true

            NumberAnimation {
                to: 0.25
                duration: 450
            }
            NumberAnimation {
                to: 1
                duration: 450
            }
        }
    }

    // A reply, cut where it is laid out apart: each paragraph (Text gives
    // Markdown's no room between them), and each fenced block of code,
    // which goes on glass as written. [{code, text}]
    function parts(md: string): var {
        const out = [];
        const prose = t => {
            for (const p of t.split(/\n[ \t]*\n/))
                if (p.trim() !== "")
                    out.push({
                        code: false,
                        text: p.replace(/^\n+|\s+$/g, "")
                    });
        };
        // a fence at the start of a line, to its end or the reply's so far
        const fence = /(^|\n)[ \t]*```[^\n`]*\n([\s\S]*?)(?:\n[ \t]*```[ \t]*(?=\n|$)|$)/g;
        let at = 0;
        let m;
        while ((m = fence.exec(md)) !== null) {
            prose(md.slice(at, m.index));
            out.push({
                code: true,
                text: m[2]
            });
            at = fence.lastIndex;
        }
        prose(md.slice(at));
        return out;
    }

    Drive {
        target: root
        open: root.isOpen
        stroke: Tokens.anim.osdStroke
        soundOut: "panel-out"
        soundIn: "panel-in"
        kick: kick
        axis: "x"
        outward: -1
    }

    Item {
        id: clipper

        x: root.frameEdge + 1 - width
        y: root.plateY
        width: (root.bodyWidth + 2) * root.reveal
        height: root.bodyHeight + root.gusset * 2
        clip: true
        visible: root.reveal > 0

        Item {
            id: drawer

            x: root.frameEdge - root.bodyWidth * root.reveal - clipper.x
            width: root.bodyWidth
            height: parent.height

            transform: Translate {
                id: kick
            }

            // keeps the frame's own column the frame's colour while the
            // plate knocks at its end stop (only over an opaque frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                x: root.frameEdge - clipper.x - drawer.x - kick.x
                width: 1
                height: parent.height
                color: Colours.frame
            }

            MachinedPlate {
                edge: "right"
                along: root.bodyHeight
                out: root.bodyWidth
                gusset: root.gusset
                cutStart: Tokens.s(18)
                cutEnd: Tokens.s(10)
                notchAt: 0.2
                accent: Colours.peach
            }

            // a click on the plate gives a locked assistant the keyboard back
            MouseArea {
                anchors.fill: parent
                onPressed: root.engage()
            }

            Item {
                id: content

                // (the window lays this module out mirrored, for the left
                // frame: what is read stays the right way round)
                transform: Scale {
                    origin.x: content.width / 2
                    xScale: root.mirrored ? -1 : 1
                }

                x: root.gap
                y: root.gusset + root.gap
                width: root.bodyWidth - root.gap * 2
                height: root.bodyHeight - root.gap * 2

                // ASSISTANT ............................ [new] [lock]
                Item {
                    id: header

                    width: parent.width
                    height: Tokens.s(22)

                    Rectangle {
                        width: Tokens.s(3)
                        height: parent.height
                        color: Colours.peach
                    }
                    Txt {
                        x: Tokens.s(12)
                        width: Math.max(0, usage.x - x - Tokens.s(8))
                        elide: Text.ElideRight
                        anchors.verticalCenter: parent.verticalCenter
                        text: "ASSISTANT"
                        color: Colours.text
                        font.pixelSize: Tokens.font.body
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    // how much of the plan's five hours and week is used
                    Txt {
                        id: usage

                        anchors.right: freshKey.left
                        anchors.rightMargin: Tokens.s(10)
                        anchors.verticalCenter: parent.verticalCenter
                        visible: Assistant.used5h >= 0
                        text: `5H ${Math.round(Assistant.used5h * 100)}%` + (Assistant.used7d >= 0 ? ` · 7D ${Math.round(Assistant.used7d * 100)}%` : "")
                        label: true
                        color: Math.max(Assistant.used5h, Assistant.used7d) >= 0.9 ? Colours.accent : Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    // a new conversation on this tab
                    Key {
                        id: freshKey

                        anchors.right: lockKey.left
                        anchors.rightMargin: Tokens.s(6)
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -1
                        width: Tokens.s(26)
                        height: Tokens.s(22)
                        cut: Tokens.s(4)
                        icon: "add_comment"
                        iconSize: 13
                        enabled: root.talk.log.count > 0
                        onClicked: {
                            root.talk.reset();
                            root.engage();
                        }
                    }
                    // the lock: a latching key that keeps the plate out
                    Key {
                        id: lockKey

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -1
                        width: Tokens.s(22)
                        height: Tokens.s(22)
                        cut: Tokens.s(4)
                        latch: true
                        lit: root.locked
                        icon: root.locked ? "lock" : "lock_open"
                        iconSize: 12
                        onClicked: {
                            root.locked = !root.locked;
                            root.engage();
                        }
                    }
                }

                Row {
                    id: tabs

                    y: header.height + Tokens.s(10)
                    width: parent.width
                    spacing: Tokens.s(8)

                    Repeater {
                        model: [
                            {
                                key: "chat",
                                name: "CLAUDE",
                                icon: "forum"
                            },
                            {
                                key: "code",
                                name: "CLAUDE CODE",
                                icon: "terminal"
                            }
                        ]

                        Key {
                            id: tabKey

                            required property var modelData
                            readonly property var its: Assistant.channel(modelData.key)

                            width: (tabs.width - tabs.spacing) / 2
                            height: Tokens.s(34)
                            text: modelData.name
                            icon: modelData.icon
                            iconSize: 14
                            fontSize: Tokens.font.tiny
                            latch: true
                            // its lamp runs while it works, on either tab
                            led: true
                            lit: root.tab === modelData.key
                            lamp: its.ask !== null ? Colours.accent : its.busy ? Colours.hazard : Colours.peach
                            onClicked: {
                                root.tab = modelData.key;
                                view.stick = true;
                                root.engage();
                            }
                        }
                    }
                }

                // what has been said
                Item {
                    id: listBox

                    y: tabs.y + tabs.height + Tokens.s(12)
                    width: parent.width
                    height: Math.max(0, foot.y - y - Tokens.s(10))

                    Flickable {
                        id: view

                        // at the end, and kept there as the reply grows
                        property bool stick: true
                        property bool moving_: false

                        function toEnd(): void {
                            moving_ = true;
                            contentY = Math.max(0, contentHeight - height);
                            moving_ = false;
                        }

                        anchors.fill: parent
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        contentWidth: width
                        contentHeight: rows.height
                        onContentYChanged: if (!moving_)
                            stick = contentY >= contentHeight - height - Tokens.s(8)
                        onContentHeightChanged: if (stick)
                            toEnd()
                        onHeightChanged: if (stick)
                            toEnd()

                        Column {
                            id: rows

                            width: view.width - Tokens.s(8)
                            spacing: Tokens.s(12)

                            Repeater {
                                model: root.talk.log

                                Item {
                                    id: row

                                    required property int index
                                    required property string role
                                    required property string body
                                    required property string tag
                                    required property string outcome
                                    readonly property bool writing: root.talk.busy && root.talk.live === index

                                    width: rows.width
                                    height: role === "tool" ? toolRow.height : role === "note" ? noteRow.height : role === "claude" ? reply.y + reply.height : said.y + said.height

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

                                        visible: row.role === "you" || row.role === "claude"
                                        x: Tokens.s(10)
                                        text: row.role === "you" ? "YOU" : "CLAUDE"
                                        label: true
                                        color: row.role === "you" ? Colours.coolant : Colours.peach
                                        font.pixelSize: Tokens.font.tiny
                                    }
                                    // copies the reply (or what you asked)
                                    Icon {
                                        visible: who.visible && !row.writing && (rowHover.hovered || copied.running)
                                        anchors.right: parent.right
                                        anchors.verticalCenter: who.verticalCenter
                                        text: copied.running ? "check" : "content_copy"
                                        size: 13
                                        color: copyArea.containsMouse ? Colours.bright : Colours.label

                                        MouseArea {
                                            id: copyArea

                                            anchors.fill: parent
                                            anchors.margins: -Tokens.s(5)
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                Quickshell.execDetached(["wl-copy", "--", row.body]);
                                                copied.restart();
                                                root.engage();
                                            }
                                        }
                                        Timer {
                                            id: copied

                                            interval: 1200
                                        }
                                    }
                                    // your own words, as typed
                                    Text {
                                        id: said

                                        visible: row.role === "you"
                                        x: Tokens.s(10)
                                        y: who.height + Tokens.s(4)
                                        width: parent.width - x
                                        textFormat: Text.PlainText
                                        text: row.role === "you" ? row.body : ""
                                        wrapMode: Text.Wrap
                                        color: Colours.bright
                                        font.family: Tokens.font.mono
                                        font.pixelSize: Tokens.font.body
                                        font.weight: Font.Medium
                                        renderType: Text.NativeRendering
                                    }
                                    // Claude's, a paragraph or a block of code at a time
                                    Column {
                                        id: reply

                                        visible: row.role === "claude"
                                        x: Tokens.s(10)
                                        y: who.height + Tokens.s(4)
                                        width: parent.width - x
                                        spacing: Tokens.s(8)

                                        Repeater {
                                            model: row.role === "claude" ? root.parts(row.body + (row.writing ? " ▍" : "")) : []

                                            Item {
                                                id: part

                                                required property var modelData

                                                width: reply.width
                                                height: modelData.code ? glass.height : prose.height

                                                Text {
                                                    id: prose

                                                    visible: !part.modelData.code
                                                    width: parent.width
                                                    textFormat: Text.MarkdownText
                                                    text: part.modelData.code ? "" : root.safe(part.modelData.text)
                                                    wrapMode: Text.Wrap
                                                    color: Colours.text
                                                    linkColor: Colours.coolant
                                                    font.family: Tokens.font.mono
                                                    font.pixelSize: Tokens.font.body
                                                    font.weight: Font.Medium
                                                    renderType: Text.NativeRendering
                                                    onLinkActivated: link => {
                                                        if (/^https?:\/\//i.test(link))
                                                            Qt.openUrlExternally(link);
                                                    }

                                                    HoverHandler {
                                                        enabled: prose.hoveredLink !== ""
                                                        cursorShape: Qt.PointingHandCursor
                                                    }
                                                }
                                                // code, on glass, with a key to copy it
                                                Display {
                                                    id: glass

                                                    visible: part.modelData.code
                                                    width: parent.width
                                                    implicitHeight: codeText.height + padY * 2
                                                    padX: Tokens.s(10)
                                                    padY: Tokens.s(8)

                                                    Text {
                                                        id: codeText

                                                        width: parent.width - Tokens.s(18)
                                                        textFormat: Text.PlainText
                                                        text: part.modelData.code ? part.modelData.text : ""
                                                        wrapMode: Text.WrapAnywhere
                                                        color: Colours.displayText
                                                        font.family: Tokens.font.mono
                                                        font.pixelSize: Tokens.font.small
                                                        renderType: Text.NativeRendering
                                                    }
                                                    Icon {
                                                        anchors.right: parent.right
                                                        text: codeCopied.running ? "check" : "content_copy"
                                                        size: 12
                                                        color: codeCopy.containsMouse ? Colours.displayText : Colours.displayLabel

                                                        MouseArea {
                                                            id: codeCopy

                                                            anchors.fill: parent
                                                            anchors.margins: -Tokens.s(5)
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: {
                                                                Quickshell.execDetached(["wl-copy", "--", part.modelData.text]);
                                                                codeCopied.restart();
                                                                root.engage();
                                                            }
                                                        }
                                                        Timer {
                                                            id: codeCopied

                                                            interval: 1200
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // ---- a tool at work ----
                                    Row {
                                        id: toolRow

                                        visible: row.role === "tool"
                                        x: Tokens.s(10)
                                        width: parent.width - x
                                        spacing: Tokens.s(8)

                                        Pip {
                                            anchors.verticalCenter: toolName.verticalCenter
                                            blink: row.outcome === "run"
                                            color: row.outcome === "ok" ? Colours.uranium : row.outcome === "run" ? Colours.hazard : row.outcome === "denied" ? Colours.engraving : Colours.accent
                                        }
                                        Txt {
                                            id: toolName

                                            text: row.tag + (row.outcome === "denied" ? " · REFUSED" : row.outcome === "err" ? " · FAILED" : "")
                                            label: true
                                            color: Colours.label
                                            font.pixelSize: Tokens.font.tiny
                                        }
                                        Txt {
                                            width: Math.max(0, toolRow.width - x)
                                            text: row.body.replace(/\s+/g, " ")
                                            elide: Text.ElideRight
                                            maximumLineCount: 2
                                            wrapMode: Text.WrapAnywhere
                                            verticalAlignment: Text.AlignTop
                                            color: Colours.engraving
                                            font.pixelSize: Tokens.font.small
                                        }
                                    }

                                    // ---- a word from the panel ----
                                    Txt {
                                        id: noteRow

                                        visible: row.role === "note"
                                        x: Tokens.s(10)
                                        width: parent.width - x
                                        text: row.body
                                        label: true
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 4
                                        elide: Text.ElideRight
                                        color: Colours.engraving
                                        font.pixelSize: Tokens.font.tiny
                                    }

                                    HoverHandler {
                                        id: rowHover
                                    }
                                }
                            }
                        }

                        Coast {
                            target: view
                        }
                    }

                    // how far down the conversation you are
                    Rectangle {
                        visible: view.contentHeight > view.height
                        x: parent.width - 2
                        y: view.visibleArea.yPosition * parent.height
                        width: 2
                        height: Math.max(Tokens.s(12), view.visibleArea.heightRatio * parent.height)
                        color: Colours.alpha(Colours.peach, 0.6)
                    }

                    // nothing said yet, or nothing to say it to
                    Column {
                        anchors.centerIn: parent
                        width: parent.width - Tokens.s(40)
                        visible: root.talk.log.count === 0
                        spacing: Tokens.s(10)

                        Icon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: !root.ready ? "link_off" : root.tab === "code" ? "terminal" : "forum"
                            size: 40
                            color: Colours.surface2
                        }
                        Txt {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            text: !Assistant.installed ? "CLAUDE CODE IS NOT INSTALLED" : !Assistant.signedIn ? "NOT SIGNED IN" : root.tab === "code" ? "CLAUDE CODE" : "CLAUDE"
                            label: true
                            font.pixelSize: Tokens.font.small
                            color: Colours.engraving
                        }
                        Txt {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            text: !Assistant.installed ? `no "${Assistant.command}" command was found` : !Assistant.signedIn ? `run "${Assistant.command} auth login" in a terminal` : root.tab === "code" ? "reads files and runs commands in " + root.talk.directory.replace(Assistant.home, "~") + ", and asks first" : "no files, no commands: only talk"
                            label: true
                            font.capitalization: Font.MixedCase
                            font.pixelSize: Tokens.font.tiny
                            color: Colours.surface2
                        }
                    }
                }

                // leave asked, the status line and what is being typed
                Column {
                    id: foot

                    y: parent.height - height
                    width: parent.width
                    spacing: Tokens.s(8)

                    // Claude Code wants to use a tool
                    Display {
                        visible: root.talk.ask !== null
                        width: parent.width
                        implicitHeight: askBody.height + padY * 2
                        padX: Tokens.s(10)
                        padY: Tokens.s(8)

                        Column {
                            id: askBody

                            width: parent.width
                            spacing: Tokens.s(8)

                            Txt {
                                width: parent.width
                                text: "LEAVE TO USE " + (root.talk.ask?.tool ?? "")
                                label: true
                                elide: Text.ElideRight
                                color: Colours.displayHazard
                                font.pixelSize: Tokens.font.tiny
                            }
                            Txt {
                                width: parent.width
                                visible: text !== ""
                                text: root.talk.ask?.summary ?? ""
                                wrapMode: Text.WrapAnywhere
                                maximumLineCount: 8
                                elide: Text.ElideRight
                                verticalAlignment: Text.AlignTop
                                color: Colours.displayText
                                font.pixelSize: Tokens.font.small
                            }
                            Row {
                                id: askKeys

                                width: parent.width
                                spacing: Tokens.s(6)

                                Key {
                                    width: (askKeys.width - askKeys.spacing * 2) / 3
                                    height: Tokens.s(32)
                                    text: "ALLOW ↵"
                                    fontSize: Tokens.font.tiny
                                    lit: true
                                    lamp: Colours.uranium
                                    onClicked: {
                                        root.talk.respond(true);
                                        root.engage();
                                    }
                                }
                                // and every later use of this tool, until
                                // the conversation is started afresh
                                Key {
                                    width: (askKeys.width - askKeys.spacing * 2) / 3
                                    height: Tokens.s(32)
                                    text: "ALWAYS"
                                    fontSize: Tokens.font.tiny
                                    onClicked: {
                                        root.talk.respond(true, true);
                                        root.engage();
                                    }
                                }
                                Key {
                                    width: (askKeys.width - askKeys.spacing * 2) / 3
                                    height: Tokens.s(32)
                                    text: "REFUSE ESC"
                                    fontSize: Tokens.font.tiny
                                    lamp: Colours.accent
                                    onClicked: {
                                        root.talk.respond(false);
                                        root.engage();
                                    }
                                }
                            }
                        }
                    }

                    Item {
                        width: parent.width
                        height: Tokens.s(14)

                        Pip {
                            id: busyLamp

                            anchors.verticalCenter: parent.verticalCenter
                            blink: root.talk.busy
                            color: !root.talk.busy ? Colours.surface2 : root.talk.ask !== null ? Colours.accent : Colours.hazard
                        }
                        Txt {
                            x: busyLamp.width + Tokens.s(8)
                            width: Math.max(0, hint.x - x - Tokens.s(8))
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            text: !Assistant.installed ? "NOT INSTALLED" : !Assistant.signedIn ? "NOT SIGNED IN" : root.talk.busy ? root.talk.status : (root.talk.model || "READY")
                            label: true
                            color: root.talk.busy ? Colours.hazard : Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                        Txt {
                            id: hint

                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.talk.busy ? "^C STOP" : "↵ SEND · ⇧↵ LINE"
                            label: true
                            color: Colours.surface2
                            font.pixelSize: Tokens.font.tiny
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: Tokens.s(8)

                        Display {
                            id: well

                            width: parent.width - sendKey.width - parent.spacing
                            implicitHeight: Math.min(Tokens.s(150), Math.max(Tokens.s(40), entry.contentHeight + padY * 2 + 2))
                            padX: Tokens.s(10)
                            padY: Tokens.s(8)

                            Flickable {
                                id: entryView

                                width: parent.width
                                height: parent.height
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                contentWidth: width
                                contentHeight: entry.contentHeight

                                TextEdit {
                                    id: entry

                                    width: entryView.width
                                    wrapMode: TextEdit.Wrap
                                    textFormat: TextEdit.PlainText
                                    color: Colours.displayText
                                    selectionColor: Colours.alpha(Colours.peach, 0.4)
                                    selectedTextColor: Colours.displayText
                                    font.family: Tokens.font.mono
                                    font.pixelSize: Tokens.font.body
                                    font.weight: Font.Medium
                                    focus: root.isOpen
                                    // keeps the cursor's line in the well
                                    onCursorRectangleChanged: {
                                        const r = cursorRectangle;
                                        if (r.y < entryView.contentY)
                                            entryView.contentY = r.y;
                                        else if (r.y + r.height > entryView.contentY + entryView.height)
                                            entryView.contentY = r.y + r.height - entryView.height;
                                    }
                                    cursorDelegate: Rectangle {
                                        width: Tokens.s(2)
                                        color: Colours.displayPeach
                                        visible: entry.activeFocus && root.engaged
                                    }

                                    Keys.onPressed: event => {
                                        const ctrl = event.modifiers & Qt.ControlModifier;
                                        const enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter;
                                        const asking = root.talk.ask !== null;
                                        if (event.key === Qt.Key_Escape) {
                                            // (locked, the last Escape only lets go of the keyboard)
                                            if (asking)
                                                root.talk.respond(false);
                                            else if (entry.text !== "")
                                                entry.clear();
                                            else
                                                root.close();
                                        } else if (enter && !(event.modifiers & Qt.ShiftModifier)) {
                                            if (asking && entry.text.trim() === "")
                                                root.talk.respond(true);
                                            else
                                                root.send();
                                        } else if (ctrl && event.key === Qt.Key_C && entry.selectedText === "") {
                                            root.talk.stop();
                                        } else if (ctrl && event.key === Qt.Key_N) {
                                            root.talk.reset();
                                        } else if (ctrl && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)) {
                                            root.tab = root.tab === "chat" ? "code" : "chat";
                                            view.stick = true;
                                        } else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
                                            const by = (event.key === Qt.Key_PageUp ? -1 : 1) * view.height * 0.8;
                                            view.contentY = Math.max(0, Math.min(Math.max(0, view.contentHeight - view.height), view.contentY + by));
                                        } else {
                                            return;
                                        }
                                        event.accepted = true;
                                    }
                                }
                            }

                            Txt {
                                visible: entry.text === "" && entry.preeditText === ""
                                text: root.tab === "code" ? "ASK CLAUDE CODE" : "ASK CLAUDE"
                                label: true
                                color: Colours.displayLabel
                                opacity: 0.6
                                font.pixelSize: Tokens.font.small
                                height: entry.cursorRectangle.height
                            }

                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.NoButton
                                cursorShape: Qt.IBeamCursor
                            }
                        }

                        // sends; while a reply is coming, stops it
                        Key {
                            id: sendKey

                            anchors.bottom: parent.bottom
                            width: Tokens.s(44)
                            height: Tokens.s(40)
                            icon: root.talk.busy ? "stop" : "arrow_upward"
                            iconSize: 18
                            lit: root.talk.busy
                            lamp: Colours.accent
                            enabled: root.talk.busy || (root.ready && entry.text.trim() !== "")
                            onClicked: {
                                if (root.talk.busy)
                                    root.talk.stop();
                                else
                                    root.send();
                                root.engage();
                            }
                        }
                    }
                }
            }
        }
    }

    // the slot in the right frame that brings it out: lit while a reply is
    // coming, flashing while leave is asked
    FrameSlot {
        id: handle

        x: root.width - width
        y: Math.max(root.thickness + Tokens.s(8), Math.min(root.handleY, root.height - root.thickness - height - Tokens.s(8)))
        thickness: root.thickness
        on: Config.assistant.enabled && Config.assistant.handle && root.thickness > 2
        lamp: Assistant.asking ? Colours.accent : Colours.peach
        lit: root.isOpen || Assistant.busy
        flashing: Assistant.asking && !root.isOpen
        onClicked: ShellState.assistantRequested(true, "")
    }
    // what the slot is, while the pointer is on it
    SlotTag {
        id: tag

        slot: handle
        icon: "forum"
        accent: handle.lamp
        suppressed: root.reveal > 0
        mirrored: root.mirrored
    }
}
