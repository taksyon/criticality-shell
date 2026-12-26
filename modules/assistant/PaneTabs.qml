// modules/assistant/PaneTabs.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The assistant pane's tabs: CLAUDE, the Claude Code tabs (one key for
// them all, with the list of them under it) and the editor's key.
Row {
    id: tabs

    required property PaneState pane
    required property PaneHeader header

    // On a narrow plate (or at a big text size) the EDITOR key
    // keeps only its glyph (1), then the tabs lose theirs (2),
    // and then the code key's name loses its CLAUDE (3: CODE 2),
    // so the tabs' names are read whole, clear of the code key's
    // caret, for as long as they can be.
    readonly property real caretRoom: Tokens.s(20)
    readonly property real nameRoom: Math.ceil(tabWide.implicitWidth) + Tokens.s(14) + caretRoom
    readonly property real benchFull: Math.ceil(benchWide.implicitWidth) + Tokens.s(40)
    readonly property real benchSmall: Tokens.s(42)
    // the two tab keys' (CLAUDE and the code tabs')
    readonly property real keyWidth: (width - spacing - (benchKey.visible ? benchKey.width + spacing : 0)) / 2
    readonly property int tight: {
        // a tab key's room to spare beside the longest name, with a
        // bench key `w` wide beside them (0: none)
        const room = w => (width - spacing - (w > 0 ? w + spacing : 0)) / 2 - nameRoom - Tokens.s(8);
        if (!tabs.pane.benchOn)
            return room(0) >= Tokens.s(22) ? 0 : room(0) >= 0 ? 2 : 3;
        return room(benchFull) >= Tokens.s(22) ? 0 : room(benchSmall) >= Tokens.s(22) ? 1 : room(benchSmall) >= 0 ? 2 : 3;
    }

    // In a low pane the tabs are up in the header, in the place of
    // its name, where the longest name, short of its CLAUDE, can still be
    // read whole beside the plan's use and the header's keys (a row of
    // their own is a line or two less to read); narrower, they keep a
    // row.
    readonly property real shortRoom: Math.ceil(tabShort.implicitWidth) + Tokens.s(14) + caretRoom
    readonly property real headFrom: tabs.header.lockKey.visible ? tabs.header.lockKey.x + tabs.header.lockKey.width + Tokens.s(8) : Tokens.s(10)
    readonly property real headRoom: (tabs.header.usage.visible ? tabs.header.usage.x : tabs.header.headKeys.x) - Tokens.s(10) - headFrom
    readonly property bool inHead: tabs.pane.low && headRoom >= shortRoom * 2 + spacing + (tabs.pane.benchOn ? benchSmall + spacing : 0)
    readonly property real tall: inHead ? Tokens.s(26) : tabs.pane.low ? Tokens.s(28) : Tokens.s(38)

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
        text: tabs.pane.codeTabs.reduce((a, c) => c.title.length > a.length ? c.title : a, "CLAUDE CODE 5")
        label: true
        font.pixelSize: Tokens.font.small
        font.weight: Font.Bold
    }
    Txt {
        id: tabShort

        visible: false
        text: tabs.pane.codeTabs.map(c => c.label === "" ? c.title.replace("CLAUDE ", "") : c.title).reduce((a, t) => t.length > a.length ? t : a, "CLAUDE")
        label: true
        font.pixelSize: Tokens.font.small
        font.weight: Font.Bold
    }
    Txt {
        id: benchWide

        visible: false
        text: "EDITOR"
        label: true
        font.pixelSize: Tokens.font.small
        font.weight: Font.Bold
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
        text: "CLAUDE"
        icon: tabs.tight > 1 ? "" : "forum"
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
        text: tabs.tight > 2 && its.label === "" ? its.title.replace("CLAUDE ", "") : its.title
        rightRoom: tabs.caretRoom
        icon: tabs.tight > 1 ? "" : "terminal"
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
    // the text editor out from under the plate's free edge
    // (the bench), and back: beside the tabs, so it is there
    // on either; lit while the bench is out
    Key {
        id: benchKey

        objectName: "benchKey"
        visible: tabs.pane.benchOn
        width: tabs.tight > 0 ? tabs.benchSmall : Math.max(implicitWidth, tabs.benchFull)
        height: tabs.tall
        cut: tabs.pane.low ? Tokens.s(4) : Tokens.s(6)
        strong: true
        text: tabs.tight > 0 ? "" : "EDITOR"
        icon: "edit_note"
        iconSize: 18
        fontSize: Tokens.font.small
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
}
