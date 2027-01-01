// modules/pick/PickCard.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The pick mode's card: what the thing held is called in the code
// (services/PickMode.qml). Its type, the file and line it is written at,
// the file its type is, its id and objectName, what it says, its size and
// place, and under those the named things it lies in, out to its window: a
// press on one steps out to it. COPY puts all of it on the clipboard as
// plain text, ORDER hangs a work order with it written in.
Item {
    id: root

    readonly property var facts: PickMode.facts
    readonly property real pad: Tokens.s(12)
    readonly property real wide: Tokens.t(430)
    // the width of the names down its left
    readonly property real named: Tokens.t(104)

    signal flip

    function where(f: var): string {
        return f?.file ? f.file + (f.line > 0 ? ":" + f.line : "") : "";
    }

    implicitWidth: wide + pad * 2
    implicitHeight: rows.implicitHeight + pad * 2

    CutBox {
        anchors.fill: parent
        tl: Tokens.s(10)
        br: Tokens.s(10)
        color: Colours.plate
        borderColor: Colours.cyan
    }

    component Fact: Row {
        id: fact

        property string name
        property string value
        // a long one runs on to more lines, not cut in its middle
        property bool wrap: false

        visible: value !== ""
        spacing: Tokens.s(8)

        Txt {
            width: root.named
            label: true
            text: fact.name
        }
        Txt {
            width: root.wide - root.named - fact.spacing
            text: fact.value
            font.pixelSize: Tokens.font.small
            elide: fact.wrap ? Text.ElideRight : Text.ElideMiddle
            wrapMode: fact.wrap ? Text.Wrap : Text.NoWrap
            maximumLineCount: fact.wrap ? 4 : 1
            verticalAlignment: Text.AlignTop
        }
    }

    // (a press on the card that no key of it takes goes nowhere)
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
    }

    Column {
        id: rows

        x: root.pad
        y: root.pad
        width: root.wide
        spacing: Tokens.s(5)

        Item {
            width: parent.width
            height: keys.implicitHeight

            Txt {
                anchors.verticalCenter: parent.verticalCenter
                panelTitle: true
                text: PickMode.copied ? "Copied" : "Pick"
                color: Colours.cyan
            }
            // (the card has no place by the thing held: this moves it to
            // the screen's other edge)
            MouseArea {
                anchors.fill: parent
                onClicked: root.flip()
            }
            Row {
                id: keys

                anchors.right: parent.right
                spacing: Tokens.s(6)

                ChipKey {
                    objectName: "pickOut"
                    text: "Out \u2191"
                    enabled: PickMode.chain.length > 0
                    opacity: enabled ? 1 : 0.4
                    onClicked: PickMode.stepOut(0)
                }
                ChipKey {
                    objectName: "pickCopy"
                    text: "Copy C"
                    onClicked: PickMode.copy()
                }
                ChipKey {
                    objectName: "pickOrder"
                    text: "Order W"
                    onClicked: PickMode.order()
                }
                ChipKey {
                    objectName: "pickLeave"
                    text: "Leave Esc"
                    onClicked: PickMode.on = false
                }
            }
        }
        Divider {
            width: parent.width
        }
        Txt {
            objectName: "pickType"
            width: parent.width
            text: (root.facts?.type ?? "") + (root.facts?.id ? "  id " + root.facts.id : "")
            color: Colours.bright
            font.pixelSize: Tokens.font.large
            elide: Text.ElideRight
        }
        Fact {
            name: "Written at"
            value: root.where(root.facts)
        }
        Fact {
            name: "Its type"
            value: root.facts?.typeFile ?? ""
        }
        Fact {
            name: "Name"
            value: root.facts?.objectName ?? ""
        }
        Fact {
            name: "Says"
            value: root.facts?.text ?? ""
        }
        Fact {
            id: heard

            readonly property var said: PickMode.sounds(root.facts, PickMode.chain.map(c => c.facts))

            objectName: "pickSounds"
            name: "Sounds"
            wrap: true
            value: said.names.join(", ") + (said.names.length > 0 && said.of ? "  (of " + said.of + ")" : "")
        }
        Fact {
            name: "Size"
            value: root.facts ? `${root.facts.width} x ${root.facts.height} at ${root.facts.x}, ${root.facts.y}` : ""
        }
        Divider {
            width: parent.width
        }
        Txt {
            label: true
            text: PickMode.chain.length > 0 ? "Inside" : "In"
        }
        Repeater {
            model: PickMode.chain

            Item {
                id: step

                required property var modelData
                required property int index

                objectName: "pickStep"
                width: rows.width
                height: stepLine.implicitHeight + Tokens.s(4)

                Rectangle {
                    anchors.fill: parent
                    visible: stepArea.containsMouse
                    color: Colours.alpha(Colours.cyan, 0.16)
                }
                Row {
                    id: stepLine

                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.s(8)

                    Txt {
                        id: stepType

                        text: step.modelData.facts.type + (step.modelData.facts.id ? "  id " + step.modelData.facts.id : "")
                        color: stepArea.containsMouse ? Colours.bright : Colours.text
                        font.pixelSize: Tokens.font.small
                    }
                    Txt {
                        width: Math.max(0, rows.width - stepType.implicitWidth - stepLine.spacing)
                        text: root.where(step.modelData.facts)
                        color: Colours.label
                        font.pixelSize: Tokens.font.small
                        elide: Text.ElideLeft
                        horizontalAlignment: Text.AlignRight
                    }
                }
                MouseArea {
                    id: stepArea

                    anchors.fill: parent
                    hoverEnabled: true
                    onContainsMouseChanged: {
                        if (containsMouse)
                            PickMode.peeked = step.modelData.item;
                        else if (PickMode.peeked === step.modelData.item)
                            PickMode.peeked = null;
                    }
                    onClicked: {
                        Sounds.play("tick");
                        PickMode.stepOut(step.index);
                    }
                }
            }
        }
        Txt {
            objectName: "pickWindow"
            text: PickMode.windowName
            color: Colours.label
            font.pixelSize: Tokens.font.small
        }
    }
}
