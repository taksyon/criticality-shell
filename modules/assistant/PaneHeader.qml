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
    // how much of the plan's five hours and week is used (UsageFigures)
    Row {
        id: usage

        readonly property UsageFigures its: UsageFigures {
            shown: usage.visible
        }

        anchors.right: headKeys.left
        anchors.rightMargin: Tokens.s(10)
        anchors.verticalCenter: parent.verticalCenter
        // (on show while there is a figure at all, so that the clock of the
        // figures runs until the last of them is out of date)
        visible: !header.pane.desk && its.any
        spacing: Tokens.s(5)

        Txt {
            id: usage5h

            objectName: "usage5h"
            visible: usage.its.five.on
            text: usage.its.five.words
            label: true
            color: usage.its.five.hue
            font.pixelSize: Tokens.font.tiny

            HoverHandler {
                id: over5h
            }
            SetTip {
                want: over5h.hovered
                text: usage.its.five.tip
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
            visible: usage.its.week.on
            text: usage.its.week.words
            label: true
            color: usage.its.week.hue
            font.pixelSize: Tokens.font.tiny

            HoverHandler {
                id: over7d
            }
            SetTip {
                want: over7d.hovered
                text: usage.its.week.tip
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
            readonly property string tip: usage.its.own.tip

            objectName: "usageOwn"
            visible: usage.its.own.on
            text: usage.its.own.words
            label: true
            color: usage.its.own.hue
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
            onClicked: header.pane.startAfresh()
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
