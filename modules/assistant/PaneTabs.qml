// modules/assistant/PaneTabs.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The assistant pane's tabs, CLAUDE and the Claude Code tabs (one key for
// them all, with the list of them under it), between three square keys:
// [editor] CLAUDE  CLAUDE CODE [past] [new]
Row {
    id: tabs

    required property PaneState pane
    required property TalkHeader header

    // On a narrow plate (or at a big text size) the tabs lose their
    // glyphs (1), and then the code key's name loses its CLAUDE (2:
    // CODE 2), so the tabs' names are read whole, clear of the code
    // key's caret, for as long as they can be.
    readonly property real caretRoom: Tokens.s(20)
    readonly property real nameRoom: Math.ceil(tabWide.implicitWidth) + Tokens.s(14) + caretRoom
    // The keys either side of the tabs are as wide as they are tall, with
    // a glyph that fills them: what each is shows at a glance, unread.
    readonly property int squares: tabs.pane.benchOn ? 3 : 2
    readonly property int glyphSize: tabs.pane.low ? 19 : 25
    // the two tab keys' (CLAUDE and the code tabs')
    readonly property real keyWidth: (width - spacing - squares * (tall + spacing)) / 2
    readonly property int tight: {
        // a tab key's room to spare beside the longest name
        const room = keyWidth - nameRoom - Tokens.s(8);
        return room >= Tokens.s(22) ? 0 : room >= 0 ? 1 : 2;
    }

    // In a low pane the tabs are up in the header, in the place of
    // its name, where the longest name, short of its CLAUDE, can still be
    // read whole beside the plan's use and the header's keys (a row of
    // their own is a line or two less to read); narrower, they keep a
    // row.
    readonly property real shortRoom: Math.ceil(tabShort.implicitWidth) + Tokens.s(14) + caretRoom
    readonly property real headFrom: tabs.header.lockKey.visible ? tabs.header.lockKey.x + tabs.header.lockKey.width + Tokens.s(8) : Tokens.s(10)
    readonly property real headRoom: (tabs.header.usage.visible ? tabs.header.usage.x : tabs.header.headKeys.x) - Tokens.s(10) - headFrom
    readonly property bool inHead: tabs.pane.low && headRoom >= shortRoom * 2 + spacing + squares * (headTall + spacing)
    readonly property real headTall: Tokens.s(26)
    readonly property real tall: inHead ? headTall : tabs.pane.low ? Tokens.s(28) : Tokens.s(38)

    x: inHead ? headFrom : 0
    // (in the header, level with its keys)
    y: inHead ? (tabs.header.height - tall) / 2 - 1 : tabs.header.height + (tabs.pane.low ? Tokens.s(6) : Tokens.s(10))
    width: inHead ? headRoom : parent.width
    spacing: tabs.pane.low ? Tokens.s(6) : Tokens.s(8)

    Txt {
        id: tabWide

        visible: false
        // (the longest the code key can read: a tab's number, or a
        // longer name you gave one)
        text: tabs.pane.codeTabs.concat([Assistant.chat]).reduce((a, c) => c.title.length > a.length ? c.title : a, "CLAUDE CODE 5")
        label: true
        font.pixelSize: Tokens.font.small
        font.weight: Font.Bold
    }
    Txt {
        id: tabShort

        visible: false
        text: tabs.pane.codeTabs.concat([Assistant.chat]).map(c => c.shortTitle).reduce((a, t) => t.length > a.length ? t : a, "CLAUDE")
        label: true
        font.pixelSize: Tokens.font.small
        font.weight: Font.Bold
    }

    component SquareKey: Key {
        width: tabs.tall
        height: tabs.tall
        cut: tabs.pane.low ? Tokens.s(4) : Tokens.s(6)
        strong: true
        iconSize: tabs.glyphSize
    }

    // the text editor out from under the plate's free edge
    // (the bench), and back: beside the tabs, so it is there
    // on either; lit while the bench is out
    SquareKey {
        id: benchKey

        objectName: "benchKey"
        visible: tabs.pane.benchOn
        icon: "edit_note"
        latch: true
        led: true
        lit: tabs.pane.benchOut
        lamp: Colours.coolant
        onClicked: tabs.pane.benchToggled()

        SetTip {
            want: benchKey.hovered && !benchKey.pressed
            text: Procedures.apart ? "PROCEDURES, the text editor, in its window" : tabs.pane.place === "window" ? (tabs.pane.benchOut ? "Put the editor away" : "PROCEDURES, the text editor, beside the conversation") : tabs.pane.benchOut ? "Put the editor back under this plate" : "PROCEDURES, the text editor, out beside this plate"
        }
    }
    // its lamp runs while it works, and is orange with a reply
    // not yet read on another tab
    Key {
        readonly property var its: Assistant.chat

        objectName: "chatKey"
        width: tabs.keyWidth
        height: tabs.tall
        cut: tabs.pane.low ? Tokens.s(4) : Tokens.s(6)
        strong: true
        text: tabs.tight > 1 ? its.shortTitle : its.title
        icon: tabs.tight > 0 ? "" : "forum"
        iconSize: 16
        fontSize: Tokens.font.small
        latch: true
        led: true
        lit: tabs.pane.tab === "chat"
        ledLit: its.ask !== null || its.busy || its.unseen
        lamp: its.ask !== null ? Colours.accent : its.busy ? Colours.hazard : Colours.peach
        onClicked: tabs.pane.goToTab("chat")
    }
    // The Claude Code tabs: named for the one on show here (or last
    // on show), its lamp for all of them. On a code tab it opens the
    // list of them (the caret); from chat it goes to that one. The
    // caret lights for the code tabs it does not name: red for one
    // asking leave, orange for a reply unread, amber for one at
    // work, so one wanting you shows while you are on another.
    Key {
        id: codeKey

        objectName: "codeKey"
        readonly property var its: Assistant.channel(tabs.pane.codeTab)
        readonly property var all: Assistant.channels.filter(c => c.tools && c.opened)
        readonly property var others: all.filter(c => c.key !== tabs.pane.codeTab)
        // what the others are at: "ask" | "unseen" | "busy" | ""
        readonly property string othersWant: others.some(c => c.ask !== null) ? "ask" : others.some(c => c.unseen) ? "unseen" : others.some(c => c.busy) ? "busy" : ""

        width: tabs.keyWidth
        height: tabs.tall
        cut: tabs.pane.low ? Tokens.s(4) : Tokens.s(6)
        strong: true
        // (only a tab's own name is shortened: one of yours is as
        // you wrote it)
        text: tabs.tight > 1 ? its.shortTitle : its.title
        rightRoom: tabs.caretRoom
        icon: tabs.tight > 0 ? "" : "terminal"
        iconSize: 16
        fontSize: Tokens.font.small
        latch: true
        led: true
        lit: tabs.pane.talk.tools
        ledLit: codeKey.all.some(c => c.ask !== null || c.busy || c.unseen)
        lamp: codeKey.all.some(c => c.ask !== null) ? Colours.accent : codeKey.all.some(c => c.busy) ? Colours.hazard : Colours.peach
        onClicked: {
            if (tabs.pane.talk.tools) {
                tabs.pane.toggleSheet("tabs");
                return;
            }
            tabs.pane.goToTab(tabs.pane.codeTab);
        }

        Icon {
            objectName: "codeCaret"
            anchors.right: parent.right
            anchors.rightMargin: Tokens.s(4)
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: Tokens.s(1)
            text: tabs.pane.sheet === "tabs" ? "arrow_drop_up" : "arrow_drop_down"
            size: 16
            fill: codeKey.othersWant !== "" ? 1 : 0
            color: codeKey.othersWant === "ask" ? Colours.accent : codeKey.othersWant === "unseen" ? Colours.peach : codeKey.othersWant === "busy" ? Colours.hazard : Colours.text
        }
    }
    // this tab's past conversations
    SquareKey {
        id: historyKey

        objectName: "historyKey"
        icon: "history"
        latch: true
        lit: tabs.pane.sheet === "history"
        lamp: Colours.peach
        onClicked: tabs.pane.toggleSheet("history")

        SetTip {
            want: historyKey.hovered && !historyKey.pressed && !historyKey.lit
            text: "Past conversations (Ctrl+H)"
        }
    }
    // A new conversation on this tab (this one is kept, under the history
    // key). The pointer is felt round the key and not by it: a key that
    // can't be pressed feels none, and its glyph wants a name then too.
    Item {
        width: newKey.width
        height: newKey.height

        SquareKey {
            id: newKey

            objectName: "newKey"
            icon: "add_comment"
            enabled: tabs.pane.talk.log.count > 0
            onClicked: tabs.pane.startAfresh()
        }
        HoverHandler {
            id: overNew
        }
        SetTip {
            want: overNew.hovered && !newKey.pressed
            text: newKey.enabled ? "New conversation (Ctrl+N): this one goes to the past ones" : "New conversation: this one has nothing in it yet"
        }
    }
}
