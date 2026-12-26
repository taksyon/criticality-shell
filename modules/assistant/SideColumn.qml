// modules/assistant/SideColumn.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The left column of the assistant's desk: a new conversation, the tabs
// open with what each is doing (SideTab), the past conversations by day
// with a search line (PastList), and at its foot how much of the plan is
// used, on rods. In a window too low for the past ones, a line stands for
// them that brings them up in the conversation's place, and the tabs scroll
// if they must. Its key at the top (or Ctrl+B) folds it to a rail of keys
// (SideRail).
Item {
    id: side

    required property PaneState pane

    readonly property real pad: Tokens.s(10)
    // from the head to the plan's figures, and whether the past
    // conversations have room there under the tabs
    readonly property real tabsAt: head.y + head.height + Tokens.s(8)
    readonly property real room: foot.y - Tokens.s(6) - tabsAt
    readonly property bool pastFits: room >= open.height + pastHead.height + Tokens.s(4) + past.least
    onPastFitsChanged: if (!pastFits && past.line.focus && !side.pane.entry.focus)
        side.pane.entry.forceActiveFocus()
    // (from its search line, or a tab's name: the box has its own)
    Keys.onPressed: event => {
        if (event.key !== Qt.Key_B || !(event.modifiers & Qt.ControlModifier))
            return;
        side.pane.foldSide();
        event.accepted = true;
    }

    objectName: "sideColumn"

    CutBox {
        anchors.fill: parent
        tl: Tokens.s(12)
        br: Tokens.s(12)
        color: Colours.plate
        borderColor: Colours.edge
    }
    // the lit seam at the head of the plate, as on the menus that rise
    Rectangle {
        x: Tokens.s(16)
        y: 1
        width: Tokens.s(46)
        height: Tokens.s(2)
        color: Colours.peach
    }

    Item {
        id: head

        x: side.pad
        y: side.pad
        width: parent.width - side.pad * 2
        height: Tokens.s(28)

        Txt {
            x: Tokens.s(4)
            width: foldKey.x - x - Tokens.s(6)
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: "ASSISTANT"
            color: Colours.text
            font.pixelSize: Tokens.font.body
            font.letterSpacing: Tokens.font.trackingWide
        }
        Key {
            id: foldKey

            objectName: "sideFold"
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Tokens.s(30)
            height: Tokens.s(26)
            cut: Tokens.s(4)
            strong: true
            icon: "left_panel_close"
            iconSize: 16
            onClicked: side.pane.foldSide()

            SetTip {
                want: foldKey.hovered && !foldKey.pressed
                text: "Fold this column away (Ctrl+B)"
            }
        }
    }

    // the tabs, which scroll in a window too low for all of them
    Flickable {
        id: tabs

        objectName: "sideTabs"
        x: side.pad
        y: side.tabsAt
        width: parent.width - side.pad * 2
        height: side.pastFits ? open.height : Math.max(0, Math.min(open.height, side.room - pastKey.height))
        contentHeight: open.height
        interactive: contentHeight > height
        clip: interactive
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: open

            width: tabs.width
            spacing: Tokens.s(2)

            Key {
                id: newKey

                objectName: "newKey"
                width: parent.width
                height: Tokens.s(32)
                cut: Tokens.s(5)
                strong: true
                icon: "add_comment"
                iconSize: 15
                text: "NEW CONVERSATION"
                fontSize: Tokens.font.tiny
                enabled: side.pane.talk.log.count > 0
                onClicked: side.pane.startAfresh()

                SetTip {
                    want: newKey.hovered && !newKey.pressed
                    text: "Begin afresh on " + side.pane.talk.name + " (Ctrl+N): this one goes to the past ones"
                }
            }
            DeskHead {
                width: parent.width
                height: implicitHeight + Tokens.s(4)
                text: side.pane.nameSaid !== "" ? "NOT NAMED · " + side.pane.nameSaid.toUpperCase() : "OPEN"
            }
            Repeater {
                // (the tabs themselves, not rows made of them: a row made again
                // at each line a tab at work says would be a step of the shell)
                model: Assistant.channels.filter(c => c.opened)

                SideTab {
                    required property var modelData

                    pane: side.pane
                    its: modelData
                    short: side.pane.low
                    width: open.width
                }
            }
            // another code tab, while there is room for one
            Line {
                objectName: "sideAdd"
                visible: side.pane.codeTabs.length < Assistant.pool.length
                width: parent.width
                icon: "add"
                text: "NEW CLAUDE CODE TAB"
                onPicked: side.pane.goToTab(Assistant.openTab())
            }
        }

        Coast {
            target: tabs
        }
    }

    DeskHead {
        id: pastHead

        visible: side.pastFits
        x: side.pad
        y: tabs.y + tabs.height + Tokens.s(2)
        width: parent.width - side.pad * 2
        height: implicitHeight + Tokens.s(6)
        text: "PAST · " + (side.pane.talk.tools ? "CLAUDE CODE" : "CLAUDE")
    }
    PastList {
        id: past

        pane: side.pane
        visible: side.pastFits
        x: side.pad
        y: pastHead.y + pastHead.height + Tokens.s(2)
        width: parent.width - side.pad * 2
        height: Math.max(0, side.tabsAt + side.room - y)
    }
    // the past ones, where there is no room for their list
    Line {
        id: pastKey

        objectName: "historyKey"
        visible: !side.pastFits
        x: side.pad
        y: tabs.y + tabs.height
        width: parent.width - side.pad * 2
        icon: "history"
        text: "PAST CONVERSATIONS"
        lit: side.pane.sheet === "history"
        onPicked: side.pane.toggleSheet("history")
    }
    Connections {
        target: side.pane

        function onSearchAsked(): void {
            if (!side.pastFits) {
                side.pane.toggleSheet("history");
                return;
            }
            past.line.forceActiveFocus();
            past.line.selectAll();
        }
    }

    UsageRods {
        id: foot

        pane: side.pane
        x: side.pad
        y: parent.height - height - side.pad
        width: parent.width - side.pad * 2
    }

    // a line that does something: a glyph and its words
    component Line: Item {
        id: line

        property string icon
        property string text
        property bool lit: false
        signal picked

        height: Tokens.s(28)

        Rectangle {
            anchors.fill: parent
            visible: area.containsMouse || line.lit
            color: Colours.alpha(Colours.peach, line.lit ? 0.14 : 0.07)
        }
        Icon {
            x: Tokens.s(5)
            anchors.verticalCenter: parent.verticalCenter
            text: line.icon
            size: 14
            color: words.color
        }
        Txt {
            id: words

            x: Tokens.s(24)
            width: parent.width - x
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: line.text
            label: true
            color: area.containsMouse || line.lit ? Colours.bright : Colours.label
            font.pixelSize: Tokens.font.tiny
        }
        MouseArea {
            id: area

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                Sounds.play("tick");
                line.picked();
            }
        }
    }
}
