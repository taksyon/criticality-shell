// modules/assistant/PaneHeader.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The assistant pane's header, its name, how much of the plan is used and
// its keys:
// [lock] ASSISTANT ............ 5H · 7D [past] [new] [more]
// (in a low pane, the tabs in the name's place: PaneTabs)
// (the rest of the header's keys are behind the more key: HeadMenu)
Item {
    id: header

    required property PaneState pane
    // the row of tabs, which goes up into the header in a low pane
    required property Item tabs
    readonly property alias lockKey: lockKey
    readonly property alias usage: usage
    readonly property alias headKeys: headKeys

    width: parent.width
    // (as tall as its keys)
    height: Tokens.s(26)

    Rectangle {
        width: Tokens.s(3)
        height: parent.height
        color: Colours.peach
    }
    // the lock: a latching key that keeps the plate out (the
    // window is a window: it stays where it is put)
    Key {
        id: lockKey

        objectName: "lockKey"
        visible: !header.pane.windowed
        x: Tokens.s(10)
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -1
        width: Tokens.s(26)
        height: Tokens.s(26)
        cut: Tokens.s(4)
        strong: true
        latch: true
        lit: header.pane.locked
        icon: header.pane.locked ? "lock" : "lock_open"
        iconSize: 15
        onClicked: {
            header.pane.locked = !header.pane.locked;
            header.pane.engage();
        }

        SetTip {
            want: lockKey.hovered && !lockKey.pressed
            text: header.pane.locked ? "Locked out: a click elsewhere only takes the keyboard away" : "Lock the plate out"
        }
    }
    Txt {
        objectName: "headTitle"
        visible: !header.tabs.inHead
        x: lockKey.visible ? lockKey.x + lockKey.width + Tokens.s(10) : Tokens.s(12)
        width: Math.max(0, usage.x - x - Tokens.s(8))
        elide: Text.ElideRight
        anchors.verticalCenter: parent.verticalCenter
        text: "ASSISTANT"
        color: Colours.text
        font.pixelSize: Tokens.font.body
        font.letterSpacing: Tokens.font.trackingWide
    }
    // how much of the plan's five hours and week is used, each in the
    // colour of whether it will last at this pace (Assistant.pace):
    // teal, green, amber, red. One whose time to start over is past
    // is not shown: nothing is known of the new one yet.
    Row {
        id: usage

        // now, for the pace: looked at again each minute it is on
        // show, and at each word on the use
        property real at: Date.now()
        readonly property var hues: [Colours.coolant, Colours.uranium, Colours.hazard, Colours.accent]
        readonly property bool has5h: Assistant.used5h >= 0 && !(Assistant.resets5h > 0 && Assistant.resets5h * 1000 <= at)
        readonly property bool has7d: Assistant.used7d >= 0 && !(Assistant.resets7d > 0 && Assistant.resets7d * 1000 <= at)
        readonly property bool hasOwn: Assistant.usedOwn >= 0 && !(Assistant.resetsOwn > 0 && Assistant.resetsOwn * 1000 <= at)

        function hue(used: real, level: int): color {
            return level >= 0 ? hues[level] : used >= 0.9 ? Colours.accent : Colours.engraving;
        }
        function tip(used: real, resets: real, span: real, since: real, name: string): string {
            const level = Assistant.pace(used, resets, span, at, since);
            let t = `${Math.round(used * 100)}% of ${name} allowance is used.`;
            if (level < 0)
                return t;
            t += ` It starts over in ${Time.duration(Math.max(0, resets - at / 1000))}.`;
            if (used >= 1)
                return t;
            const end = Math.round(Assistant.paceEnd(used, resets, span, at, since) * 100);
            return t + ` At this pace it comes to ${end}% by then: ` + ["there is no way it runs out.", "it should last.", "more likely than not it runs out first.", "it will very likely run out first."][level];
        }

        anchors.right: headKeys.left
        anchors.rightMargin: Tokens.s(10)
        anchors.verticalCenter: parent.verticalCenter
        // (on show while there is a figure at all, so that the clock
        // below runs until the last of them is out of date)
        visible: Assistant.used5h >= 0 || Assistant.used7d >= 0 || Assistant.usedOwn >= 0
        spacing: Tokens.s(5)

        Timer {
            interval: 60000
            repeat: true
            triggeredOnStart: true
            running: usage.visible
            onTriggered: usage.at = Date.now()
        }
        Connections {
            target: Assistant

            function onUsedAtChanged(): void {
                usage.at = Date.now();
            }
        }
        Txt {
            id: usage5h

            objectName: "usage5h"
            visible: usage.has5h
            text: `5H ${Math.round(Assistant.used5h * 100)}%`
            label: true
            color: usage.hue(Assistant.used5h, Assistant.pace(Assistant.used5h, Assistant.resets5h, 5 * 3600, usage.at, Assistant.since5h))
            font.pixelSize: Tokens.font.tiny

            HoverHandler {
                id: over5h
            }
            SetTip {
                want: over5h.hovered
                text: usage.tip(Assistant.used5h, Assistant.resets5h, 5 * 3600, Assistant.since5h, "the five hours'")
            }
        }
        Txt {
            visible: usage5h.visible && usage7d.visible
            text: "·"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            id: usage7d

            objectName: "usage7d"
            visible: usage.has7d
            text: `7D ${Math.round(Assistant.used7d * 100)}%`
            label: true
            color: usage.hue(Assistant.used7d, Assistant.pace(Assistant.used7d, Assistant.resets7d, 7 * 86400, usage.at, Assistant.since7d))
            font.pixelSize: Tokens.font.tiny

            HoverHandler {
                id: over7d
            }
            SetTip {
                want: over7d.hovered
                text: usage.tip(Assistant.used7d, Assistant.resets7d, 7 * 86400, Assistant.since7d, "the week's")
            }
        }
        Txt {
            visible: (usage5h.visible || usage7d.visible) && usageOwn.visible
            text: "·"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
        // a weekly limit of a model's own, fuller than the whole
        // week's: named after the model once a request on it counted
        // toward it
        Txt {
            id: usageOwn

            // (the rig reads it here)
            readonly property string tip: usage.tip(Assistant.usedOwn, Assistant.resetsOwn, 7 * 86400, Assistant.sinceOwn, Assistant.ownName ? `${Assistant.ownName}'s own weekly` : "a separate weekly") + " The whole week's is a separate figure (7D), the one the plan's page shows."

            objectName: "usageOwn"
            visible: usage.hasOwn
            text: `${Assistant.ownName || "LIMIT"} ${Math.round(Assistant.usedOwn * 100)}%`
            label: true
            color: usage.hue(Assistant.usedOwn, Assistant.pace(Assistant.usedOwn, Assistant.resetsOwn, 7 * 86400, usage.at, Assistant.sinceOwn))
            font.pixelSize: Tokens.font.tiny

            HoverHandler {
                id: overOwn
            }
            SetTip {
                want: overOwn.hovered
                text: usageOwn.tip
            }
        }
    }
    Row {
        id: headKeys

        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -1
        spacing: Tokens.s(6)

        // this tab's past conversations
        Key {
            objectName: "historyKey"
            width: Tokens.s(30)
            height: Tokens.s(26)
            cut: Tokens.s(4)
            strong: true
            icon: "history"
            iconSize: 17
            latch: true
            lit: header.pane.sheet === "history"
            lamp: Colours.peach
            onClicked: header.pane.toggleSheet("history")
        }
        // a new conversation on this tab (this one is kept, under
        // the history key)
        Key {
            objectName: "newKey"
            width: Tokens.s(30)
            height: Tokens.s(26)
            cut: Tokens.s(4)
            strong: true
            icon: "add_comment"
            iconSize: 16
            enabled: header.pane.talk.log.count > 0
            onClicked: {
                header.pane.talk.reset();
                header.pane.sheet = "";
                header.pane.engage();
            }
        }
        // the rest of the header's keys, on a small plate under it
        // (headMenu; Ctrl+O from the box)
        Key {
            id: moreKey

            objectName: "headMoreKey"
            width: Tokens.s(26)
            height: Tokens.s(26)
            cut: Tokens.s(4)
            strong: true
            icon: "arrow_drop_down"
            iconSize: 20
            latch: true
            lit: header.pane.headOpen
            lamp: Colours.peach
            onClicked: header.pane.toggleHead()

            SetTip {
                want: moreKey.hovered && !moreKey.pressed && !header.pane.headOpen
                text: (header.pane.talk.tools ? "Focus mode, " : "") + (header.pane.windowed ? "back onto the plate" : "out into a window") + " (Ctrl+O)"
            }
        }
    }
}
