// modules/files/DeletePrompt.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The question fuel handling asks before it deletes for good (the Delete
// key, or Delete permanently in the menu): what would go, by name, how
// many things and how much, and that none of it reaches the trash.
//   Esc or N cancels · Tab or the arrows go between the two keys · Enter
//   takes the one lit
// CANCEL is lit as it comes up, so Enter, Space or a key pressed twice
// leaves everything where it is: deleting wants Tab and then Enter, or the
// pointer on DELETE. The panes are dimmed and deaf while it asks.
Item {
    id: root

    property bool open: false
    // what would go: [{ name, dir }]
    property var rows: []
    // where it all is, said under the names
    property string where: ""
    // counted while it is read: { items, bytes, done }, or null
    property var sum: null
    // a size, formatted the way the panes do
    required property var fmt
    // how many names are written out; the rest are counted
    readonly property int listed: 6
    // The pointer's press means nothing for the first moment: the second
    // press of a double click on the menu's row would land on a key
    property bool armed: false

    signal confirmed
    signal cancelled

    visible: open
    onVisibleChanged: if (visible)
        takeKeys()
    function takeKeys(): void {
        armed = false;
        arm.restart();
        // (as Tab would give them: the key that has them shows it)
        cancelKey.forceActiveFocus(Qt.TabFocusReason);
    }
    Timer {
        id: arm

        interval: 400
        onTriggered: root.armed = true
    }

    // every key is the question's while it is up
    Keys.onPressed: event => {
        const k = event.key;
        if (k === Qt.Key_Escape || (k === Qt.Key_N && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))))
            root.cancelled();
        else if (k === Qt.Key_Tab || k === Qt.Key_Backtab || k === Qt.Key_Left || k === Qt.Key_Right)
            (cancelKey.activeFocus ? goKey : cancelKey).forceActiveFocus(Qt.TabFocusReason);
        event.accepted = true;
    }

    Rectangle {
        anchors.fill: parent
        color: Colours.alpha(Colours.crust, 0.6)

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            onWheel: wheel => wheel.accepted = true
        }
    }
    CutBox {
        id: box

        objectName: "filesDeleteBox"
        anchors.centerIn: parent
        width: Math.min(parent.width - Tokens.t(24), Tokens.t(600))
        height: col.implicitHeight + Tokens.t(32)
        tl: Tokens.t(8)
        br: Tokens.t(8)
        color: Colours.base
        borderColor: Colours.accent

        Column {
            id: col

            x: Tokens.t(18)
            y: Tokens.t(16)
            width: parent.width - Tokens.t(36)
            spacing: Tokens.t(10)

            Txt {
                objectName: "filesDeleteHead"
                width: parent.width
                text: root.rows.length === 1 ? "DELETE THIS FOR GOOD?" : "DELETE THESE " + root.rows.length + " FOR GOOD?"
                label: true
                color: Colours.accent
                font.pixelSize: Tokens.font.small
                wrapMode: Text.Wrap
            }
            Column {
                width: parent.width
                spacing: Tokens.t(4)

                Repeater {
                    model: root.rows.slice(0, root.listed)

                    Item {
                        id: line

                        required property var modelData

                        width: parent.width
                        height: Math.max(lineTxt.implicitHeight, Tokens.t(20))

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: line.modelData.dir ? "folder" : "draft"
                            fill: line.modelData.dir ? 1 : 0
                            size: Tokens.ti(18)
                            color: line.modelData.dir ? Colours.hazard : Colours.label
                        }
                        Txt {
                            id: lineTxt

                            x: Tokens.t(28)
                            width: parent.width - x
                            anchors.verticalCenter: parent.verticalCenter
                            text: line.modelData.name
                            color: Colours.bright
                            font.pixelSize: Tokens.font.body
                            elide: Text.ElideMiddle
                        }
                    }
                }
                Txt {
                    visible: root.rows.length > root.listed
                    x: Tokens.t(28)
                    text: "and " + (root.rows.length - root.listed) + " more"
                    color: Colours.text
                    font.pixelSize: Tokens.font.small
                }
            }
            Txt {
                objectName: "filesDeleteSum"
                width: parent.width
                elide: Text.ElideMiddle
                font.pixelSize: Tokens.font.small
                color: Colours.label
                text: {
                    const s = root.sum;
                    const count = s ? s.items + (s.items === 1 ? " item · " : " items · ") + root.fmt.size(s.bytes) + (s.done ? "" : " · counting…") : "counting…";
                    return (root.where !== "" ? root.where + "  ·  " : "") + count;
                }
            }
            Txt {
                width: parent.width
                text: (root.rows.length === 1 ? "It does" : "They do") + " not go to the trash. This cannot be undone."
                color: Colours.accent
                font.pixelSize: Tokens.font.small
                wrapMode: Text.Wrap
            }
            Item {
                width: parent.width
                height: Math.max(cancelKey.height, goKey.height)

                SetButton {
                    id: goKey

                    objectName: "filesDeleteGo"
                    implicitHeight: Tokens.t(34)
                    glyph: "delete_forever"
                    tone: Colours.accent
                    text: root.rows.length === 1 ? "DELETE FOR GOOD" : "DELETE ALL " + root.rows.length + " FOR GOOD"
                    onClicked: if (root.armed)
                        root.confirmed()
                    Keys.onReturnPressed: root.confirmed()
                    Keys.onEnterPressed: root.confirmed()
                    // (here, not left to the question: a key that Tab can
                    // reach hands Tab on to the next thing in the window
                    // before anything round it hears of it)
                    Keys.onTabPressed: cancelKey.forceActiveFocus(Qt.TabFocusReason)
                    Keys.onBacktabPressed: cancelKey.forceActiveFocus(Qt.TabFocusReason)
                }
                SetButton {
                    id: cancelKey

                    objectName: "filesDeleteCancel"
                    anchors.right: parent.right
                    implicitHeight: Tokens.t(34)
                    text: "CANCEL  ESC"
                    onClicked: root.cancelled()
                    Keys.onReturnPressed: root.cancelled()
                    Keys.onEnterPressed: root.cancelled()
                    Keys.onTabPressed: goKey.forceActiveFocus(Qt.TabFocusReason)
                    Keys.onBacktabPressed: goKey.forceActiveFocus(Qt.TabFocusReason)
                }
            }
            Txt {
                width: parent.width
                text: "Enter takes the key that is lit · Tab goes to the other"
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
                wrapMode: Text.Wrap
            }
        }
    }
}
