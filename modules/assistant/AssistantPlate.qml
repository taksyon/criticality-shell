// modules/assistant/AssistantPlate.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components
import qs.modules.settings
import "Highlight.js" as Highlight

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
//
// Under the conversation, a row of keys: attach a file (a small file list
// on the plate), slash commands, the agents Claude has set going, the
// model, effort and ultracode, the permission mode, and dictation. Ctrl+V
// pastes a picture or copied files off the clipboard as attachments (words
// as words). The header has the past conversations, a new one, and the
// lock. Lists (files, commands, agents, models, history) are shown in the
// conversation's place: `sheet`.
//
// A reply finished on the other tab lights that tab's lamp orange until it
// is looked at; a reply is looked at once the plate is out on its tab with
// no list over it (`sees`). Which tab is on show is told to the service
// (`looking`), which leaves that tab out of its notifications; a clicked
// one brings its reply into view (bringIn).
//
// The EDITOR key beside the tabs, or the slot half way down the free edge
// (`benchOut`), slides the text editor out from under the plate (the
// bench: modules/editor/EditorBench.qml, which the window lays beside
// this); it goes back in when the plate goes away.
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
    onEngagedChanged: keep()
    onLockedChanged: keep()
    // the screen it is on (the window says), and whether it has looked
    // for what the shell before it left (Assistant.plateKept): out when
    // the shell restarted, it is out again at once, as it was
    property string screenName: ""
    property bool settled: false

    function keep(): void {
        if (!settled)
            return;
        if (isOpen)
            Assistant.keepPlate({
                screen: screenName,
                tab: tab,
                locked: locked,
                engaged: engaged
            });
        else
            Assistant.dropPlate(screenName);
    }

    Component.onCompleted: {
        const was = Assistant.plateKept();
        if (was && was.screen === screenName && Config.assistant.enabled) {
            if (was.tab === "chat" || was.tab === "code")
                tab = was.tab;
            locked = was.locked === true;
            // (a locked plate without the keyboard doesn't take it)
            engaged = !locked || was.engaged === true;
            Assistant.check();
            drive.instant = true;
            isOpen = true;
            drive.instant = false;
            Stacking.raise("assistant");
            if (engaged)
                entry.forceActiveFocus();
            Assistant.plateOut = was;
        }
        settled = true;
        keep();
    }
    readonly property bool wantsKeyboard: isOpen && (!locked || engaged)
    // the keys are in the box to type to Claude (the bench beside it lets
    // go of them then)
    readonly property bool typing: entry.activeFocus
    // the editor's bench is out from under the free edge (EditorBench, in
    // the window beside this): the slot on that edge, or the window's own
    // requests; it goes back in when the plate goes away (not when a
    // locked plate only lets go of the keyboard)
    property bool benchOut: false
    // the bench's key and slot are on the plate (editor.bench)
    readonly property bool benchOn: Config.editor.enabled && Config.editor.bench
    // border.tools "dark": the pointer is against this edge of the frame
    // (the window says), which wakes the slot
    property bool edgeAwake: false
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
    // a list in the conversation's place: "" | history | commands | agents
    // | model | files
    property string sheet: ""
    onTabChanged: {
        sheet = "";
        keep();
    }
    onIsOpenChanged: {
        if (!isOpen) {
            sheet = "";
            benchOut = false;
        }
        keep();
    }
    // this tab's reply is on show: it is no longer new (cleared after
    // this binding has settled, not inside it)
    readonly property bool sees: root.isOpen && root.sheet === "" && root.talk.unseen
    onSeesChanged: if (sees)
        Qt.callLater(root.seen)

    function seen(): void {
        if (root.sees)
            root.talk.unseen = false;
    }
    // the tab whose conversation is on show, for the notifications (none
    // for a tab in view)
    readonly property string looking: isOpen && sheet === "" ? tab : ""
    onLookingChanged: Assistant.look(root, looking)
    Component.onDestruction: Assistant.look(root, "")

    // a notification clicked: the row it was about, its start at the top
    // (the conversation's end if it is near there)
    function bringIn(row: int): void {
        sheet = "";
        const it = row >= 0 ? talkRows.itemAt(row) : null;
        if (!it)
            return;
        // (the rows of a tab just changed to may not be laid out yet)
        rows.forceLayout();
        view.contentY = Math.max(0, Math.min(it.y, view.contentHeight - view.height));
    }
    // now, for the agents' running times, ticking while they are shown
    property double now: Date.now()
    // ultracode asked for on the code tab, and not refused by the CLI
    readonly property bool ultraOn: root.tab === "code" && root.talk.ultracode && Assistant.ultracodeAvailable !== 0
    // the file list's directory, and what is in it (directories end in /)
    property string browseDir: ""
    property var browseList: []

    function toggleSheet(name: string): void {
        sheet = sheet === name ? "" : name;
        if (sheet === "files")
            browse(browseDir || root.talk.directory);
        if (sheet === "model" && tab === "code")
            Assistant.checkUltracode();
        now = Date.now();
        engage();
    }

    Timer {
        running: root.sheet === "agents" && root.talk.agentsRunning > 0
        interval: 1000
        repeat: true
        onTriggered: root.now = Date.now()
    }

    // a time taken, as m:ss (h:mm:ss past the hour)
    function clock(ms: real): string {
        const t = Math.max(0, Math.floor(ms / 1000));
        const h = Math.floor(t / 3600);
        const m = Math.floor(t / 60) % 60;
        const sec = String(t % 60).padStart(2, "0");
        return h > 0 ? h + ":" + String(m).padStart(2, "0") + ":" + sec : m + ":" + sec;
    }

    // the agents list: those at work, then those finished, latest first
    function agentRows(list: var): var {
        const at = list.filter(a => a.status === "run");
        const done = list.filter(a => a.status !== "run").reverse();
        let rows = [];
        if (at.length > 0)
            rows = rows.concat([
                {
                    head: true,
                    label: "AT WORK"
                }
            ], at.map(a => root.agentRow(a)));
        if (done.length > 0)
            rows = rows.concat([
                {
                    head: true,
                    label: "FINISHED"
                }
            ], done.map(a => root.agentRow(a)));
        return rows;
    }

    // an agent as a row of the agents list
    // (a running one's time ticks in the row itself, from `since`: the
    // list stays as it is from one second to the next)
    function agentRow(a: var): var {
        const took = a.status === "run" ? -1 : a.took >= 0 ? a.took : a.ended > 0 ? a.ended - a.started : -1;
        const word = ({
                run: "RUNNING",
                done: "DONE",
                failed: "FAILED",
                stopped: "STOPPED",
                ended: "ENDED"
            })[a.status] ?? a.status.toUpperCase();
        const said = [a.type + (a.kind === "workflow" ? " workflow" : "") + (a.background ? " · background" : "") + (a.depth > 1 ? " · nested" : "")];
        if (a.model !== "")
            said.push(a.model.replace(/^claude-/, ""));
        if (a.tools >= 0)
            said.push(a.tools + (a.tools === 1 ? " tool" : " tools"));
        if (a.tokens >= 0)
            said.push((a.tokens >= 1000 ? (a.tokens / 1000).toFixed(1) + "k" : a.tokens) + " tokens");
        if (a.status === "run" && a.last !== "")
            said.push(a.last + (a.doing !== "" ? ": " + a.doing : ""));
        else if (a.status !== "run" && a.summary !== "")
            said.push(a.summary.replace(/\s+/g, " "));
        return {
            label: a.description || a.type || "agent",
            detail: word + (took >= 0 ? " " + root.clock(took) : ""),
            since: a.status === "run" ? a.started : 0,
            note: said.filter(t => t.trim() !== "").join(" · "),
            icon: a.kind === "workflow" ? "account_tree" : a.background ? "schedule" : "smart_toy",
            lit: a.status === "run"
        };
    }

    function browse(dir: string): void {
        browseDir = dir.replace(/\/+$/, "") || "/";
        lister.running = false;
        lister.command = ["ls", "-1pL", "--group-directories-first", "--", browseDir];
        lister.running = true;
    }

    Process {
        id: lister

        stdout: StdioCollector {
            onStreamFinished: root.browseList = text.split("\n").filter(n => n !== "")
        }
    }

    Connections {
        target: Assistant
        enabled: root.isOpen

        function onPasteText(): void {
            entry.paste();
        }
        function onPointTo(key: string, row: int): void {
            if (key === root.tab)
                Qt.callLater(root.bringIn, row);
        }
        function onDictated(text: string): void {
            const gap = entry.cursorPosition > 0 && !/\s$/.test(entry.text.slice(0, entry.cursorPosition)) ? " " : "";
            entry.insert(entry.cursorPosition, gap + text);
            root.engage();
        }
    }

    function open(which = ""): void {
        if (!Config.assistant.enabled)
            return;
        if (which === "chat" || which === "code")
            tab = which;
        Assistant.check();
        isOpen = true;
        Stacking.raise("assistant");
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

    // the bench out or back in, by its key or the edge slot alike; back in,
    // the keys go to the box to type in again (a press on the plate is
    // asking for it, locked or not)
    function toggleBench(): void {
        benchOut = !benchOut;
        if (!benchOut)
            engage();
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

    // A list shown in the conversation's place: a title, a key to put it
    // away, and rows to pick from. items: [{head, label, detail, note,
    // since, icon, lit}] (`head`: a heading, not a choice; `note`: a
    // second, smaller line under the label; `since`: epoch ms, the time
    // from then ticking after the detail). Not `pickable`: rows only to
    // read, with no pointer over them.
    component Sheet: Item {
        id: sheetRoot

        property string title
        property var items: []
        property bool removable: false
        property bool pickable: true
        property string empty: ""
        signal picked(int index)
        signal removed(int index)

        anchors.fill: parent

        Txt {
            width: parent.width - shut.width - Tokens.s(8)
            height: shut.height
            elide: Text.ElideLeft
            text: sheetRoot.title
            label: true
            // (a path in it stays as it is spelt)
            font.capitalization: Font.MixedCase
            color: Colours.peach
            font.pixelSize: Tokens.font.tiny
        }
        Key {
            id: shut

            anchors.right: parent.right
            width: Tokens.s(26)
            height: Tokens.s(22)
            cut: Tokens.s(4)
            icon: "close"
            iconSize: 13
            onClicked: {
                root.sheet = "";
                root.engage();
            }
        }

        Flickable {
            id: sheetView

            y: shut.height + Tokens.s(8)
            width: parent.width
            height: parent.height - y
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: sheetRows.height

            Column {
                id: sheetRows

                width: sheetView.width - Tokens.s(8)

                Repeater {
                    model: sheetRoot.items

                    Item {
                        id: line

                        required property var modelData
                        required property int index
                        readonly property bool head: !!modelData.head
                        readonly property string note: String(modelData.note ?? "")
                        readonly property real noteH: line.note !== "" ? noteLine.implicitHeight + Tokens.s(2) : 0

                        width: sheetRows.width
                        height: head ? Tokens.s(30) : Math.max(Tokens.s(34), name.implicitHeight + line.noteH + Tokens.s(12))

                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: 1
                            anchors.bottomMargin: 1
                            visible: !line.head && (lineArea.containsMouse || !!line.modelData.lit)
                            color: Colours.alpha(Colours.peach, line.modelData.lit ? 0.16 : 0.08)
                        }
                        Rectangle {
                            visible: !!line.modelData.lit
                            width: Tokens.s(2)
                            height: parent.height - 2
                            y: 1
                            color: Colours.peach
                        }
                        Icon {
                            id: glyph

                            visible: !line.head && !!line.modelData.icon
                            x: Tokens.s(8)
                            anchors.verticalCenter: parent.verticalCenter
                            text: line.modelData.icon ?? ""
                            size: 14
                            color: Colours.label
                        }
                        Txt {
                            id: name

                            x: line.head ? 0 : glyph.visible ? Tokens.s(32) : Tokens.s(10)
                            width: Math.max(0, more.x - x - Tokens.s(8))
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: line.head ? Tokens.s(4) : -line.noteH / 2
                            text: line.modelData.label ?? ""
                            elide: Text.ElideRight
                            label: line.head
                            color: line.head ? Colours.engraving : line.modelData.lit ? Colours.bright : Colours.text
                            font.pixelSize: line.head ? Tokens.font.tiny : Tokens.font.small
                        }
                        Txt {
                            id: noteLine

                            visible: line.note !== "" && !line.head
                            x: name.x
                            y: name.y + name.height + Tokens.s(2)
                            width: Math.max(0, parent.width - x - Tokens.s(8))
                            text: line.note
                            elide: Text.ElideRight
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                        Txt {
                            id: more

                            x: parent.width - width - (drop.visible ? drop.width + Tokens.s(14) : Tokens.s(8))
                            anchors.verticalCenter: name.verticalCenter
                            text: (line.modelData.detail ?? "") + (line.modelData.since > 0 ? " " + root.clock(root.now - line.modelData.since) : "")
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                        MouseArea {
                            id: lineArea

                            anchors.fill: parent
                            enabled: !line.head && sheetRoot.pickable
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                sheetRoot.picked(line.index);
                                root.engage();
                            }
                        }
                        Icon {
                            id: drop

                            visible: sheetRoot.removable && !line.head && (lineArea.containsMouse || dropArea.containsMouse)
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.s(8)
                            anchors.verticalCenter: parent.verticalCenter
                            text: "delete"
                            size: 14
                            color: dropArea.containsMouse ? Colours.accent : Colours.label

                            MouseArea {
                                id: dropArea

                                anchors.fill: parent
                                anchors.margins: -Tokens.s(6)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    sheetRoot.removed(line.index);
                                    root.engage();
                                }
                            }
                        }
                    }
                }
            }

            Coast {
                target: sheetView
            }
        }

        Txt {
            anchors.centerIn: parent
            visible: sheetRoot.items.length === 0 && sheetRoot.empty !== ""
            text: sheetRoot.empty
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.small
        }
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
    // which goes on glass as written, in the colours of the language its
    // fence names (Highlight.js). [{code, text, lang}]
    // the code's colours, on the display glass (dark in every scheme, so
    // the light schemes' darker inks give way to brighter ones there)
    readonly property var ink: ({
            text: String(Colours.displayText),
            keyword: String(Colours.isLight ? "#c99bff" : Colours.mauve),
            string: String(Colours.displayUranium),
            number: String(Colours.isLight ? "#ffa66b" : Colours.peach),
            comment: String(Colours.displayLabel),
            fn: String(Colours.isLight ? "#7cb4ff" : Colours.blue),
            type: String(Colours.displayHazard),
            key: String(Colours.displayCoolant),
            add: String(Colours.displayUranium),
            del: String(Colours.displayAccent),
            meta: String(Colours.isLight ? "#ff8fc7" : Colours.pink)
        })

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
        const fence = /(^|\n)[ \t]*```([^\n`]*)\n([\s\S]*?)(?:\n[ \t]*```[ \t]*(?=\n|$)|$)/g;
        let at = 0;
        let m;
        while ((m = fence.exec(md)) !== null) {
            prose(md.slice(at, m.index));
            out.push({
                code: true,
                text: m[3],
                lang: m[2].trim()
            });
            at = fence.lastIndex;
        }
        prose(md.slice(at));
        return out;
    }

    Drive {
        id: drive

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

                        anchors.right: pastKey.left
                        anchors.rightMargin: Tokens.s(10)
                        anchors.verticalCenter: parent.verticalCenter
                        visible: Assistant.used5h >= 0
                        text: `5H ${Math.round(Assistant.used5h * 100)}%` + (Assistant.used7d >= 0 ? ` · 7D ${Math.round(Assistant.used7d * 100)}%` : "")
                        label: true
                        color: Math.max(Assistant.used5h, Assistant.used7d) >= 0.9 ? Colours.accent : Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    // this tab's past conversations
                    Key {
                        id: pastKey

                        anchors.right: freshKey.left
                        anchors.rightMargin: Tokens.s(6)
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -1
                        width: Tokens.s(26)
                        height: Tokens.s(22)
                        cut: Tokens.s(4)
                        icon: "history"
                        iconSize: 14
                        latch: true
                        lit: root.sheet === "history"
                        lamp: Colours.peach
                        onClicked: root.toggleSheet("history")
                    }
                    // a new conversation on this tab (this one is kept, under
                    // the history key)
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
                            root.sheet = "";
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

                    // On a narrow plate (or at a big text size) the EDITOR key
                    // keeps only its glyph (1), and then the tabs lose theirs
                    // (2), so the tabs' names are read whole for as long as
                    // they can be.
                    readonly property real nameRoom: Math.ceil(tabWide.implicitWidth)
                    readonly property real benchFull: Math.ceil(benchWide.implicitWidth) + Tokens.s(40)
                    readonly property real benchSmall: Tokens.s(38)
                    readonly property int tight: {
                        if (!root.benchOn)
                            return 0;
                        const room = w => (width - spacing * 2 - w) / 2 - nameRoom - Tokens.s(8);
                        return room(benchFull) >= Tokens.s(22) ? 0 : room(benchSmall) >= Tokens.s(22) ? 1 : 2;
                    }

                    y: header.height + Tokens.s(10)
                    width: parent.width
                    spacing: Tokens.s(8)

                    Txt {
                        id: tabWide

                        visible: false
                        text: "CLAUDE CODE"
                        label: true
                        font.pixelSize: Tokens.font.tiny
                        font.weight: Font.Bold
                    }
                    Txt {
                        id: benchWide

                        visible: false
                        text: "EDITOR"
                        label: true
                        font.pixelSize: Tokens.font.tiny
                        font.weight: Font.Bold
                    }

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

                            width: (tabs.width - tabs.spacing - (benchKey.visible ? benchKey.width + tabs.spacing : 0)) / 2
                            height: Tokens.s(34)
                            text: modelData.name
                            icon: tabs.tight > 1 ? "" : modelData.icon
                            iconSize: 14
                            fontSize: Tokens.font.tiny
                            latch: true
                            // its lamp runs while it works, on either tab, and
                            // is orange on the other with a reply not yet read
                            led: true
                            lit: root.tab === modelData.key
                            ledLit: its.ask !== null || its.busy || its.unseen
                            lamp: its.ask !== null ? Colours.accent : its.busy ? Colours.hazard : Colours.peach
                            onClicked: {
                                root.tab = modelData.key;
                                view.stick = true;
                                root.engage();
                            }
                        }
                    }
                    // the text editor out from under the plate's free edge
                    // (the bench), and back: beside the tabs, so it is there
                    // on either; lit while the bench is out
                    Key {
                        id: benchKey

                        objectName: "benchKey"
                        visible: root.benchOn
                        width: tabs.tight > 0 ? tabs.benchSmall : Math.max(implicitWidth, tabs.benchFull)
                        height: Tokens.s(34)
                        text: tabs.tight > 0 ? "" : "EDITOR"
                        icon: "edit_note"
                        iconSize: 16
                        fontSize: Tokens.font.tiny
                        latch: true
                        led: true
                        lit: root.benchOut
                        lamp: Colours.coolant
                        onClicked: root.toggleBench()

                        SetTip {
                            want: benchKey.hovered && !benchKey.pressed
                            text: root.benchOut ? "Put the editor back under this plate" : "PROCEDURES, the text editor, out beside this plate"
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
                        visible: root.sheet === ""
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
                                id: talkRows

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
                                                        textFormat: Text.RichText
                                                        text: part.modelData.code ? Highlight.html(part.modelData.text, part.modelData.lang, root.ink) : ""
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
                        visible: root.sheet === "" && view.contentHeight > view.height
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
                        visible: root.sheet === "" && root.talk.log.count === 0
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

                // ---- the lists that stand in for the conversation ----
                Item {
                    x: listBox.x
                    y: listBox.y
                    width: listBox.width
                    height: listBox.height

                    Sheet {
                        visible: root.sheet === "history"
                        title: (root.tab === "code" ? "CLAUDE CODE" : "CLAUDE") + " · PAST CONVERSATIONS"
                        empty: "NONE PUT AWAY YET"
                        removable: true
                        items: root.talk.archive.map(a => ({
                                    label: a.title,
                                    detail: Qt.formatDateTime(new Date(a.at), "d MMM hh:mm"),
                                    icon: "chat_bubble"
                                }))
                        onPicked: index => {
                            root.talk.resume(index);
                            root.sheet = "";
                            view.stick = true;
                        }
                        onRemoved: index => root.talk.forget(index)
                    }
                    Sheet {
                        id: commandSheet

                        readonly property var names: root.talk.commands.length > 0 ? root.talk.commands : Assistant.stockCommands

                        visible: root.sheet === "commands"
                        title: "COMMANDS"
                        items: commandSheet.names.map(c => ({
                                    label: "/" + c
                                }))
                        // into what is being typed, for anything to be added
                        onPicked: index => {
                            entry.text = "/" + commandSheet.names[index] + " ";
                            entry.cursorPosition = entry.length;
                            root.sheet = "";
                        }
                    }
                    // the agents Claude has set going: those at work first
                    Sheet {
                        id: agentSheet

                        readonly property var choices: root.agentRows(root.talk.agents)

                        visible: root.sheet === "agents"
                        title: "AGENTS · THIS CONVERSATION"
                        empty: "NO AGENTS SET GOING YET"
                        pickable: false
                        items: agentSheet.choices
                    }
                    Sheet {
                        id: modelSheet

                        readonly property var choices: [
                            {
                                head: true,
                                label: "MODEL"
                            }
                        ].concat(Assistant.models.map(m => ({
                                    label: m === "" ? "default" : m,
                                    detail: m === "" ? ((root.tab === "code" ? Config.assistant.codeModel : Config.assistant.model) || "the CLI's own") : "",
                                    lit: root.talk.pickModel === m,
                                    model: m
                                })), [
                            {
                                head: true,
                                label: "EFFORT"
                            }
                        ], Assistant.efforts.map(e => ({
                                    label: e === "" ? "default" : e,
                                    lit: root.talk.effort === e,
                                    effort: e
                                })), [
                            {
                                head: true,
                                label: "ULTRACODE"
                            }
                        ], root.tab === "code" ? [
                            {
                                label: "off",
                                lit: !root.ultraOn,
                                ultra: false
                            },
                            {
                                label: "on",
                                detail: Assistant.ultracodeAvailable !== 0 ? "workflows of subagents" : root.talk.ultracode ? "asked for, not to be had here" : "not to be had here",
                                lit: root.ultraOn,
                                ultra: true
                            }
                        ] : [
                            {
                                label: "off",
                                detail: "on the claude code tab only",
                                lit: true,
                                ultra: false
                            }
                        ])

                        visible: root.sheet === "model"
                        title: "MODEL, EFFORT AND ULTRACODE"
                        items: modelSheet.choices
                        onPicked: index => {
                            const it = modelSheet.choices[index];
                            if (it.ultra !== undefined) {
                                // (the code tab's alone: the other has no tools)
                                if (root.tab === "code" && (!it.ultra || Assistant.ultracodeAvailable !== 0))
                                    root.talk.setUltracode(it.ultra);
                                return;
                            }
                            if (it.model !== undefined) {
                                root.talk.pickModel = it.model;
                                if (root.tab === "code")
                                    Assistant.checkUltracode();
                            } else {
                                root.talk.effort = it.effort;
                            }
                            Assistant.save();
                        }
                    }
                    Sheet {
                        id: fileSheet

                        readonly property var choices: (root.browseDir === "/" ? [] : [
                                {
                                    label: "..",
                                    icon: "arrow_upward",
                                    up: true
                                }
                            ]).concat(root.browseList.map(n => ({
                                    label: n.replace(/\/$/, ""),
                                    icon: n.endsWith("/") ? "folder" : "draft",
                                    dir: n.endsWith("/")
                                })))

                        visible: root.sheet === "files"
                        title: "ATTACH · " + root.browseDir.replace(Assistant.home, "~")
                        items: fileSheet.choices
                        onPicked: index => {
                            const it = fileSheet.choices[index];
                            if (it.up) {
                                root.browse(root.browseDir.replace(/\/[^\/]*$/, "") || "/");
                            } else if (it.dir) {
                                root.browse((root.browseDir === "/" ? "" : root.browseDir) + "/" + it.label);
                            } else {
                                root.talk.attach((root.browseDir === "/" ? "" : root.browseDir) + "/" + it.label);
                                root.sheet = "";
                            }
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
                            blink: root.talk.busy || root.talk.lingering || Assistant.dictating !== ""
                            color: Assistant.dictating === "rec" ? Colours.accent : Assistant.dictating === "work" ? Colours.hazard : !root.talk.busy && !root.talk.lingering ? Colours.surface2 : root.talk.ask !== null ? Colours.accent : Colours.hazard
                        }
                        Txt {
                            x: busyLamp.width + Tokens.s(8)
                            width: Math.max(0, hint.x - x - Tokens.s(8))
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            text: Assistant.dictating === "rec" ? "LISTENING · THE MIC KEY STOPS" : Assistant.dictating === "work" ? "WRITING IT OUT" : !Assistant.installed ? "NOT INSTALLED" : !Assistant.signedIn ? "NOT SIGNED IN" : root.talk.busy ? root.talk.status : root.talk.lingering ? (root.talk.ask !== null ? "WAITING FOR LEAVE" : root.talk.agentsRunning > 0 ? "AGENTS AT WORK" : "BACKGROUND TASKS AT WORK") : root.talk.reading.length > 0 ? "READING THE FILE" : Assistant.dictationNote || "READY"
                            label: true
                            color: root.talk.busy || root.talk.lingering || Assistant.dictating !== "" ? Colours.hazard : Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                        Txt {
                            id: hint

                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.talk.busy || root.talk.lingering ? "↵ QUEUE · ^C STOP" : "↵ SEND · ⇧↵ LINE"
                            label: true
                            color: Colours.surface2
                            font.pixelSize: Tokens.font.tiny
                        }
                    }

                    // sent on while Claude was at work, and not read yet
                    Column {
                        width: parent.width
                        spacing: Tokens.s(3)
                        visible: queued.count > 0

                        Repeater {
                            id: queued

                            model: root.talk.queue.concat(root.talk.later)

                            Item {
                                id: waiting

                                required property var modelData

                                width: parent.width
                                height: Tokens.s(18)

                                Icon {
                                    id: waitingIcon

                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "schedule"
                                    size: 12
                                    color: Colours.hazard
                                }
                                Txt {
                                    x: waitingIcon.width + Tokens.s(6)
                                    width: parent.width - x
                                    anchors.verticalCenter: parent.verticalCenter
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                    text: "QUEUED · " + waiting.modelData.shown.replace(/\s+/g, " ")
                                    color: Colours.label
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                        }
                    }

                    // what goes with the next message
                    Flow {
                        width: parent.width
                        spacing: Tokens.s(6)
                        visible: root.talk.attachments.length > 0

                        Repeater {
                            model: root.talk.attachments

                            Rectangle {
                                id: chip

                                required property var modelData
                                required property int index

                                width: Math.min(parent.width, chipRow.width + Tokens.s(14))
                                height: Tokens.s(24)
                                color: Colours.alpha(Colours.peach, 0.1)
                                border.width: 1
                                border.color: Colours.alpha(Colours.peach, 0.5)

                                Row {
                                    id: chipRow

                                    x: Tokens.s(7)
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Tokens.s(6)

                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: chip.modelData.kind === "image" ? "image" : chip.modelData.kind === "pdf" ? "picture_as_pdf" : "draft"
                                        size: 12
                                        color: Colours.peach
                                    }
                                    Txt {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.min(implicitWidth, Tokens.s(200))
                                        elide: Text.ElideMiddle
                                        text: chip.modelData.name
                                        font.pixelSize: Tokens.font.tiny
                                    }
                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "close"
                                        size: 12
                                        color: chipShut.containsMouse ? Colours.accent : Colours.label

                                        MouseArea {
                                            id: chipShut

                                            anchors.fill: parent
                                            anchors.margins: -Tokens.s(5)
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                root.talk.detach(chip.index);
                                                root.engage();
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // attach · commands · agents · model and effort · mode · dictate
                    Row {
                        id: bank

                        readonly property real small: Tokens.s(38)

                        width: parent.width
                        spacing: Tokens.s(6)

                        Key {
                            width: bank.small
                            height: Tokens.s(30)
                            cut: Tokens.s(4)
                            icon: "attach_file"
                            iconSize: 15
                            latch: true
                            lit: root.sheet === "files"
                            lamp: Colours.peach
                            onClicked: root.toggleSheet("files")
                        }
                        // slash commands: Claude Code's (the other tab has none)
                        Key {
                            width: bank.small
                            height: Tokens.s(30)
                            cut: Tokens.s(4)
                            text: "/"
                            fontSize: Tokens.font.body
                            enabled: root.tab === "code"
                            latch: true
                            lit: root.sheet === "commands"
                            lamp: Colours.peach
                            onClicked: root.toggleSheet("commands")
                        }
                        // the agents Claude has set going (Claude Code's), and
                        // how many are at work
                        Key {
                            id: agentKey

                            // (as wide with a count as without: the model
                            // key beside it doesn't jump)
                            width: Math.max(agentKey.implicitWidth, Math.ceil(agentsWide.implicitWidth) + Tokens.s(16))
                            height: Tokens.s(30)
                            cut: Tokens.s(4)
                            text: root.talk.agentsRunning > 0 ? "AGENTS " + root.talk.agentsRunning : "AGENTS"
                            fontSize: Tokens.font.tiny
                            enabled: root.tab === "code"
                            latch: true
                            led: root.tab === "code"
                            ledLit: root.talk.agentsRunning > 0
                            lit: root.sheet === "agents"
                            lamp: root.sheet === "agents" ? Colours.peach : Colours.hazard
                            onClicked: root.toggleSheet("agents")

                            Txt {
                                id: agentsWide

                                visible: false
                                text: "AGENTS 99"
                                label: true
                                font.pixelSize: Tokens.font.tiny
                                font.weight: Font.Bold
                            }
                        }
                        Key {
                            width: Math.max(0, bank.width - bank.small * 3 - agentKey.width - modeKey.width - bank.spacing * 5)
                            height: Tokens.s(30)
                            cut: Tokens.s(4)
                            // (ULTRA first, where it can't be cut short)
                            text: (root.ultraOn ? "ULTRA · " : "") + (root.talk.model || "MODEL") + (root.talk.effort ? " · " + root.talk.effort : "")
                            fontSize: Tokens.font.tiny
                            latch: true
                            lit: root.sheet === "model"
                            lamp: Colours.peach
                            onClicked: root.toggleSheet("model")
                        }
                        // the permission mode: each press, the next
                        Key {
                            id: modeKey

                            readonly property var order: ["manual", "auto", "edits", "plan"]

                            width: Tokens.s(92)
                            height: Tokens.s(30)
                            cut: Tokens.s(4)
                            text: root.tab === "code" ? root.talk.mode : "NO TOOLS"
                            fontSize: Tokens.font.tiny
                            enabled: root.tab === "code"
                            led: root.tab === "code"
                            lit: root.tab === "code" && root.talk.mode !== "manual"
                            lamp: root.talk.mode === "plan" ? Colours.coolant : root.talk.mode === "auto" ? Colours.accent : Colours.hazard
                            onClicked: {
                                root.talk.setMode(order[(order.indexOf(root.talk.mode) + 1) % order.length]);
                                root.engage();
                            }
                        }
                        Key {
                            width: bank.small
                            height: Tokens.s(30)
                            cut: Tokens.s(4)
                            icon: Assistant.dictating === "rec" ? "stop" : "mic"
                            iconSize: 15
                            lit: Assistant.dictating !== ""
                            lamp: Assistant.dictating === "rec" ? Colours.accent : Colours.hazard
                            enabled: Assistant.dictating !== "work"
                            onClicked: {
                                Assistant.dictate();
                                root.engage();
                            }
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

                                    // a press in the box itself: the text takes it
                                    // (the plate's own click, under it, never sees
                                    // it), so a locked plate that had let go of the
                                    // keyboard takes it back here
                                    TapHandler {
                                        onPressedChanged: if (pressed)
                                            root.engage()
                                    }

                                    Keys.onPressed: event => {
                                        const ctrl = event.modifiers & Qt.ControlModifier;
                                        const enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter;
                                        const asking = root.talk.ask !== null;
                                        if (event.key === Qt.Key_Escape) {
                                            // (locked, the last Escape only lets go of the keyboard)
                                            if (root.sheet !== "")
                                                root.sheet = "";
                                            else if (asking)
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
                                        } else if (ctrl && event.key === Qt.Key_V) {
                                            // a picture or files become attachments;
                                            // words come back to be pasted (pasteText)
                                            root.talk.pasteClip();
                                        } else if (ctrl && event.key === Qt.Key_H) {
                                            root.toggleSheet("history");
                                        } else if (ctrl && event.key === Qt.Key_D) {
                                            Assistant.dictate();
                                        } else if (ctrl && event.key === Qt.Key_N) {
                                            root.sheet = "";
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

                        // sends; while a reply is coming, stops it, unless
                        // there is something typed: that is sent on, to
                        // wait its turn (Assistant: queue)
                        Key {
                            id: sendKey

                            readonly property bool filled: entry.text.trim() !== "" || root.talk.attachments.length > 0
                            // (after the reply, while agents work on in the
                            // background, it stops them)
                            readonly property bool stops: (root.talk.busy || root.talk.lingering) && !sendKey.filled

                            anchors.bottom: parent.bottom
                            width: Tokens.s(44)
                            height: Tokens.s(40)
                            icon: sendKey.stops ? "stop" : "arrow_upward"
                            iconSize: 18
                            lit: sendKey.stops
                            lamp: Colours.accent
                            enabled: sendKey.stops || (root.ready && sendKey.filled)
                            onClicked: {
                                if (sendKey.stops)
                                    root.talk.stop();
                                else
                                    root.send();
                                root.engage();
                            }
                        }
                    }
                }
            }

            // the slot on the free edge that slides the editor out from
            // under it (the bench: modules/editor/EditorBench.qml), and back;
            // lit while it is out. Over the plate's own click, which would
            // take the keys to the box to type in.
            FrameSlot {
                id: benchSlot

                objectName: "benchSlot"
                x: Tokens.s(2)
                y: root.gusset + root.bodyHeight / 2 - height / 2
                height: on ? Tokens.s(72) : 0
                thickness: Tokens.s(10)
                on: root.benchOn
                lamp: Colours.coolant
                // (dark: lit softly while the plate is out, which is when it
                // is there at all. Unlit at rest as the frame's own slots
                // are, it was a strip nobody could find.)
                awake: true
                lit: root.benchOut
                open: root.benchOut
                onClicked: root.toggleBench()
            }
        }
    }

    // the slot in the right frame that brings it out: lit teal while a
    // reply is coming (or agents work on), flashing while leave is asked,
    // and orange while the plate is out or a finished reply waits to be
    // read, steadily (dark too)
    FrameSlot {
        id: handle

        x: root.width - width
        y: Math.max(root.thickness + Tokens.s(8), Math.min(root.handleY, root.height - root.thickness - height - Tokens.s(8)))
        thickness: root.thickness
        // (the service bay has its key instead: border.tools "bay")
        on: Config.assistant.enabled && Config.assistant.handle && root.thickness > 2 && !FrameTools.bay
        lamp: Assistant.asking ? Colours.accent : root.isOpen || Assistant.unseen ? Colours.peach : Colours.coolant
        lit: root.isOpen || Assistant.busy || Assistant.agentsRunning > 0 || Assistant.lingering || Assistant.unseen
        open: root.isOpen
        // dark: waiting for leave is a steady light, not a flashing one;
        // so is a reply waiting to be read
        caution: Assistant.asking || Assistant.unseen
        awake: root.edgeAwake
        flashing: Assistant.asking && !root.isOpen && !FrameTools.dark
        // (onto the tab that wants looking at)
        onClicked: ShellState.assistantRequested(true, Assistant.wanted)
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
