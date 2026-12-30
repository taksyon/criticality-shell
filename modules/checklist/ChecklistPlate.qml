// modules/checklist/ChecklistPlate.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components

// The checklist: things to do or to try, ticked off one by one, on a plate
// driven out of the tool edge of the frame from a lit slot below the
// chronometer's. The list is kept by services/Checklist.qml, which a
// script or the assistant fills over IPC (`checklist add`) as well as the
// line typed here, so it is where what is to be tried by hand after a
// change waits.
//
// A click on a line ticks it, and again takes the tick off; the mark at
// its end, under the pointer, takes the line off the list. Items that name
// a group stand under its heading. The line at the foot adds an item
// (Enter), under the heading before a colon if it is written "group: the
// item" with a group there already is. CLEAR TICKED takes off what is
// done. Escape empties the line, then puts the plate away; the lock key in
// the header keeps it out, as on the calculator, which is how it stays
// beside what is being tried.
SlotDrawer {
    id: root

    key: "checklist"
    sound: "checklist"
    accent: Colours.uranium
    icon: "checklist"
    keysTo: entry
    onSlotClicked: ShellState.checklistRequested(true)

    bodyWidth: Tokens.s(340)

    // The list is as tall as its lines, up to what the frame has room for
    // beside the rest of the plate (and no taller than reads well).
    readonly property real listRoom: height - thickness * 2 - Tokens.s(16) - gusset * 2 - gap * 2 - Tokens.s(22) - Tokens.s(20) - entryGlass.height - foot.height
    readonly property real listHeight: Math.max(Tokens.s(24), Math.min(Tokens.s(420), listRoom, Checklist.total === 0 ? nothing.implicitHeight : lines.height))

    // The line typed: "group: the item" goes under that group if there is
    // one of that name already (whatever its case), and is otherwise an
    // item with a colon in it.
    function enter(): void {
        const typed = entry.text.trim();
        if (typed === "")
            return;
        const cut = typed.indexOf(":");
        const named = cut > 0 ? typed.slice(0, cut).trim().toLowerCase() : "";
        const group = named === "" ? undefined : Checklist.grouped.find(g => g.group !== "" && g.group.toLowerCase() === named);
        const rest = group ? typed.slice(cut + 1).trim() : "";
        const id = rest !== "" ? Checklist.add(rest, group.group) : Checklist.add(typed, "");
        if (id === "")
            return;
        entry.text = "";
        Sounds.play("tick");
        wanted = id;
    }

    // the id of a line just typed in, until the list has shown it
    property string wanted: ""
    function reach(): void {
        const id = wanted;
        wanted = "";
        for (const row of lines.children) {
            if (row.modelData !== id)
                continue;
            if (row.y < view.contentY)
                view.contentY = row.y;
            else if (row.y + row.height > view.contentY + view.height)
                view.contentY = Math.max(0, Math.min(view.contentHeight, row.y + row.height) - view.height);
            return;
        }
    }

    header: [
        Txt {
            id: title

            x: Tokens.s(12)
            anchors.verticalCenter: parent.verticalCenter
            text: "CHECKLIST"
            color: Colours.text
            font.pixelSize: Tokens.font.body
            font.letterSpacing: Tokens.font.trackingWide
        },
        // how many are ticked, of how many
        Txt {
            objectName: "checklistCount"
            anchors.right: root.lockKey.left
            anchors.rightMargin: Tokens.s(8)
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(0, root.lockKey.x - Tokens.s(8) - title.x - title.width - Tokens.s(8)))
            elide: Text.ElideRight
            text: Checklist.total === 0 ? "" : Checklist.ticked + " OF " + Checklist.total
            color: Checklist.total > 0 && Checklist.left === 0 ? Colours.uranium : Colours.label
            font.pixelSize: Tokens.font.small
            font.letterSpacing: Tokens.font.tracking
        }
    ]

    body: [
        // ---- the list
        Display {
            width: parent.width
            implicitHeight: root.listHeight + padY * 2
            padX: Tokens.s(8)
            padY: Tokens.s(6)

            Txt {
                id: nothing

                objectName: "checklistEmpty"
                visible: Checklist.total === 0
                width: parent.width
                text: Checklist.refusal !== "" ? Checklist.refusal : "Nothing on the list. Type a line below and press Enter."
                color: Colours.displayLabel
                font.pixelSize: Tokens.font.small
                wrapMode: Text.Wrap
            }
            // (a Flickable over a Column, not a ListView: the plate is as
            // tall as its lines, and only a Column knows how tall they all
            // are before it has room for them)
            Flickable {
                id: view

                objectName: "checklistView"
                visible: Checklist.total > 0
                width: parent.width
                height: parent.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                contentHeight: lines.height

                Column {
                    id: lines

                    width: view.width
                    // a line typed in is brought into view once it has
                    // its place
                    onHeightChanged: if (root.wanted !== "")
                        Qt.callLater(root.reach)

                    Repeater {
                        // (keeps a line that is still there: a plain
                        // list as the model makes every line anew at
                        // each tick)
                        model: ScriptModel {
                            values: Checklist.rows
                        }

                        delegate: Item {
                            id: line

                            required property string modelData
                            readonly property bool heading: modelData.startsWith("#")
                            readonly property var held: heading ? null : Checklist.byId[modelData] ?? null
                            readonly property bool done: held?.done ?? false

                            objectName: heading ? "checklistHeading" : "checklistLine"
                            // (clear of the scroll mark)
                            width: lines.width - Tokens.s(6)
                            height: heading ? group.implicitHeight + Tokens.s(12) : Math.max(box.height, words.implicitHeight) + Tokens.s(8)

                            // ---- a group's heading, over a rule
                            Txt {
                                id: group

                                visible: line.heading
                                width: parent.width
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: Tokens.s(4)
                                text: line.heading ? line.modelData.slice(1) : ""
                                color: Colours.displayCoolant
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: Tokens.font.tracking
                                font.capitalization: Font.AllUppercase
                                wrapMode: Text.Wrap
                            }
                            Rectangle {
                                visible: line.heading
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: Tokens.s(2)
                                width: parent.width
                                height: 1
                                color: Colours.displayGrid
                            }

                            // ---- an item: its box, its words, and the mark that
                            // takes it off
                            MouseArea {
                                id: press

                                anchors.fill: parent
                                visible: !line.heading
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: root.grabbed()
                                onClicked: {
                                    Sounds.play("tick");
                                    Checklist.setDone(line.modelData, !line.done);
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    visible: press.containsMouse
                                    color: Colours.alpha(Colours.displayText, 0.06)
                                }
                                Rectangle {
                                    id: box

                                    x: Tokens.s(2)
                                    y: Tokens.s(4) + Math.max(0, (words.firstLine - height) / 2)
                                    width: Tokens.s(14)
                                    height: Tokens.s(14)
                                    color: line.done ? Colours.alpha(Colours.displayUranium, 0.18) : "transparent"
                                    border.width: 1
                                    border.color: line.done ? Colours.displayUranium : press.containsMouse ? Colours.displayText : Colours.displayLabel

                                    Icon {
                                        anchors.centerIn: parent
                                        visible: line.done
                                        text: "check"
                                        size: 13
                                        color: Colours.displayUranium
                                    }
                                }
                                Txt {
                                    id: words

                                    // the height of one line of it, for the box
                                    readonly property real firstLine: lineCount > 0 ? implicitHeight / lineCount : implicitHeight

                                    objectName: "checklistWords"
                                    x: box.x + box.width + Tokens.s(8)
                                    y: Tokens.s(4)
                                    width: parent.width - x - off.width - Tokens.s(6)
                                    text: line.held?.text ?? ""
                                    color: line.done ? Colours.displayLabel : Colours.displayText
                                    font.pixelSize: Tokens.font.small
                                    font.strikeout: line.done
                                    verticalAlignment: Text.AlignTop
                                    wrapMode: Text.Wrap
                                }
                                Key {
                                    id: off

                                    objectName: "checklistOff"
                                    anchors.right: parent.right
                                    anchors.rightMargin: Tokens.s(2)
                                    y: Tokens.s(2)
                                    width: Tokens.s(20)
                                    height: Tokens.s(20)
                                    cut: Tokens.s(3)
                                    visible: press.containsMouse || hovered
                                    icon: "close"
                                    iconSize: 12
                                    tip: "Take it off the list"
                                    onClicked: {
                                        Checklist.remove(line.modelData);
                                        root.engage();
                                    }
                                }
                            }
                        }
                    }
                }

                Coast {
                    target: view
                }
            }
            // how far down the list is, where it is longer than its glass
            Rectangle {
                visible: view.visible && view.contentHeight > view.height + 1
                anchors.right: parent.right
                y: view.visibleArea.yPosition * view.height
                width: 2
                height: Math.max(Tokens.s(12), view.visibleArea.heightRatio * view.height)
                color: Colours.displayLabel
            }
        },

        // ---- the line a new item is typed on
        Display {
            id: entryGlass

            width: parent.width
            implicitHeight: entry.implicitHeight + padY * 2
            padX: Tokens.s(8)
            padY: Tokens.s(6)
            field: entry

            TextInput {
                id: entry

                TextScroll {}

                Keys.forwardTo: [entryVim]

                VimField {
                    id: entryVim

                    out: root.isOpen
                }

                objectName: "checklistEntry"
                width: parent.width
                color: Colours.displayText
                selectionColor: Colours.alpha(Colours.displayUranium, 0.4)
                selectedTextColor: Colours.displayText
                font.family: Tokens.font.mono
                font.pixelSize: Tokens.font.small
                maximumLength: Checklist.longest
                clip: true

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.enter();
                    } else if (event.key === Qt.Key_Escape) {
                        if (entry.text !== "")
                            entry.text = "";
                        else
                            root.close();
                    } else {
                        return;
                    }
                    event.accepted = true;
                }

                Txt {
                    visible: entry.text.length === 0 && !entry.preeditText
                    width: parent.width
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Add an item"
                    color: Colours.displayLabel
                    font.pixelSize: Tokens.font.small
                    font.italic: true
                    elide: Text.ElideRight
                }
            }
        },

        // ---- what is left to do, and the key that takes off what is done
        Item {
            id: foot

            width: parent.width
            height: clearKey.height

            Txt {
                objectName: "checklistLeft"
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, clearKey.x - Tokens.s(8))
                elide: Text.ElideRight
                text: Checklist.total === 0 ? "" : Checklist.left === 0 ? "ALL DONE" : Checklist.left + " LEFT"
                color: Checklist.total > 0 && Checklist.left === 0 ? Colours.uranium : Colours.label
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: Tokens.font.tracking
            }
            Key {
                id: clearKey

                objectName: "checklistClear"
                anchors.right: parent.right
                height: Tokens.s(30)
                text: "CLEAR TICKED"
                fontSize: Tokens.font.tiny
                enabled: Checklist.ticked > 0
                onClicked: {
                    Checklist.clear(false);
                    root.engage();
                }
            }
        }
    ]
}
