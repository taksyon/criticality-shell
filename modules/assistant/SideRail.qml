// modules/assistant/SideRail.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The left column of the assistant's desk folded to a rail of keys: the
// column out again (where it has room), a new conversation, a key for each
// tab open with its lamp, the list of the tabs, the past conversations (in
// the conversation's place), and the plan's use in figures at the foot.
Item {
    id: rail

    required property PaneState pane
    readonly property real wide: Tokens.s(34)

    objectName: "sideRail"

    Column {
        id: keys

        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Tokens.s(6)

        Key {
            id: unfold

            objectName: "sideUnfold"
            visible: rail.pane.sideFits.over
            width: rail.wide
            height: Tokens.s(28)
            cut: Tokens.s(4)
            strong: true
            icon: "left_panel_open"
            iconSize: 16
            onClicked: rail.pane.foldSide()

            SetTip {
                want: unfold.hovered && !unfold.pressed
                text: "The tabs and past conversations in a column (Ctrl+B)"
            }
        }
        Key {
            id: newKey

            objectName: "newKey"
            width: rail.wide
            height: Tokens.s(28)
            cut: Tokens.s(4)
            strong: true
            icon: "add_comment"
            iconSize: 16
            enabled: rail.pane.talk.log.count > 0
            onClicked: rail.pane.startAfresh()

            SetTip {
                want: newKey.hovered && !newKey.pressed
                text: "Begin afresh on " + rail.pane.talk.name + " (Ctrl+N)"
            }
        }
        Rectangle {
            width: rail.wide
            height: 1
            color: Colours.edge
        }
        Repeater {
            model: Assistant.channels.filter(c => c.opened)

            Key {
                id: tab

                required property var modelData
                readonly property var its: modelData

                objectName: "railTab"
                width: rail.wide
                height: Tokens.s(30)
                cut: Tokens.s(4)
                strong: true
                icon: its.tools ? "" : "forum"
                iconSize: 16
                // (a code tab by its number, or by the first letters of a
                // name of yours)
                text: !its.tools ? "" : its.goesBy !== "" ? its.goesBy.slice(0, 2) : ">" + (Assistant.pool.indexOf(its.key) + 1)
                fontSize: Tokens.font.tiny
                latch: true
                led: true
                lit: rail.pane.tab === its.key
                ledLit: its.ask !== null || its.busy || its.lingering || its.unseen
                lamp: its.ask !== null ? Colours.accent : its.busy || its.lingering ? Colours.hazard : Colours.peach
                onClicked: rail.pane.goToTab(its.key)

                SetTip {
                    want: tab.hovered && !tab.pressed
                    text: tab.its.name + (tab.its.doing !== "idle" ? ": " + tab.its.doing : "")
                }
            }
        }
        Key {
            id: tabsKey

            objectName: "railTabs"
            width: rail.wide
            height: Tokens.s(28)
            cut: Tokens.s(4)
            strong: true
            icon: "tab"
            iconSize: 16
            latch: true
            lit: rail.pane.sheet === "tabs"
            lamp: Colours.peach
            onClicked: rail.pane.toggleSheet("tabs")

            SetTip {
                want: tabsKey.hovered && !tabsKey.pressed && !tabsKey.lit
                text: (Assistant.allClaude ? "The Claude Code tabs" : "The code tabs") + ": another, a name, a folder, or close one"
            }
        }
        Key {
            id: pastKey

            objectName: "historyKey"
            width: rail.wide
            height: Tokens.s(28)
            cut: Tokens.s(4)
            strong: true
            icon: "history"
            iconSize: 17
            latch: true
            lit: rail.pane.sheet === "history"
            lamp: Colours.peach
            onClicked: rail.pane.toggleSheet("history")

            SetTip {
                want: pastKey.hovered && !pastKey.pressed && !pastKey.lit
                text: "Past conversations (Ctrl+H)"
            }
        }
    }

    UsageFigures {
        id: figures

        shown: rail.pane.shown
    }
    Column {
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Tokens.s(6)
        // (a low window with many tabs has no room for it)
        visible: figures.any && rail.pane.talk.engine === "claude" && y > keys.height + Tokens.s(8)

        Repeater {
            model: figures.all

            Column {
                id: figure

                required property var modelData

                objectName: "usageLine"

                Txt {
                    width: rail.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: figure.modelData.name
                    label: true
                    // (a model's name fits)
                    font.letterSpacing: 0
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    width: rail.width
                    horizontalAlignment: Text.AlignHCenter
                    text: figure.modelData.share
                    color: figure.modelData.hue
                    font.pixelSize: Tokens.font.tiny
                }
                HoverHandler {
                    id: over
                }
                SetTip {
                    source: over
                    want: over.hovered
                    x: rail.width
                    y: 0
                    text: figure.modelData.tip
                }
            }
        }
    }
}
