// modules/assistant/Sheet.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// A list shown in the conversation's place: a title, a key to put it
// away, and rows to pick from. items: [{head, label, detail, note,
// warn, since, icon, lit, kept, act, actTip}] (`head`: a heading, not a choice;
// `note`: a second, smaller line under the label, amber with `warn`;
// `since`: epoch ms, the time from then ticking after the detail;
// `kept`: no bin on it in a `removable` list; `act`: the icon of a key
// of its own on the row, `acted` when clicked, `actTip` its tooltip). Not `pickable`: rows
// only to read, with no pointer over them.
Item {
    id: sheetRoot

    required property PaneState pane

    property string title
    property var items: []
    property bool removable: false
    property bool pickable: true
    property string empty: ""
    // A row can be named when its data has `rename` (what the field
    // starts with) and a `key`: its pencil opens a field over the
    // name, Enter gives `named`, Escape leaves it, and so does the
    // message box taking the keyboard. `namingKey` is the row being
    // named, "" for none. The rows are made again whenever the list
    // changes (a tab at work changes it at every line), which would
    // make the field again in the middle of a word: so while a row is
    // named the rows on show (`shown`) are held as they were, unless
    // a row comes or goes, which puts the field away.
    property string namingKey: ""
    property var shown: []
    // on a plate of its own (the agents'): its close key says
    // `closed`, and no list in the conversation's place goes
    property bool own: false
    // how tall it would be with every row in sight
    readonly property real fullHeight: sheetView.y + (items.length > 0 ? sheetRows.height : Tokens.s(60))
    signal closed
    signal picked(int index)
    signal removed(int index)
    signal acted(int index)
    signal named(int index, string name)

    function keysOf(list: var): string {
        return list.map(i => String(i.key ?? "")).join("\n");
    }

    anchors.fill: parent
    Component.onCompleted: shown = items
    onItemsChanged: {
        if (namingKey !== "" && keysOf(items) !== keysOf(shown))
            namingKey = "";
        if (namingKey === "")
            shown = items;
    }
    onNamingKeyChanged: if (namingKey === "")
        shown = items
    onVisibleChanged: namingKey = ""

    Connections {
        target: sheetRoot.pane

        function onTypingChanged(): void {
            if (sheetRoot.pane.typing)
                sheetRoot.namingKey = "";
        }
    }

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
        width: Tokens.s(30)
        height: Tokens.s(26)
        cut: Tokens.s(4)
        strong: true
        icon: "close"
        iconSize: 16
        onClicked: {
            if (sheetRoot.own)
                sheetRoot.closed();
            else
                sheetRoot.pane.sheet = "";
            sheetRoot.pane.engage();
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
                model: sheetRoot.shown

                Item {
                    id: line

                    required property var modelData
                    required property int index
                    readonly property bool head: !!modelData.head
                    readonly property string note: String(modelData.note ?? "")
                    readonly property real noteH: line.note !== "" ? noteLine.implicitHeight + Tokens.s(2) : 0
                    readonly property bool naming: sheetRoot.namingKey !== "" && modelData.rename !== undefined && modelData.key === sheetRoot.namingKey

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
                        // (its place kept under the field)
                        opacity: line.naming ? 0 : 1
                    }
                    // the name's field, while the row is being named
                    Loader {
                        x: name.x
                        y: name.y - Tokens.s(2)
                        z: 2
                        width: name.width
                        height: name.height + Tokens.s(4)
                        active: line.naming
                        sourceComponent: Rectangle {
                            color: Colours.display
                            border.width: 1
                            border.color: Colours.peach

                            // (a press on its edge stays in it: under
                            // it the row's own click picks the tab)
                            MouseArea {
                                anchors.fill: parent
                                onPressed: mouse => {
                                    nameField.forceActiveFocus();
                                    nameField.cursorPosition = mouse.x < nameField.x ? 0 : nameField.length;
                                }
                            }
                            TextInput {
                                id: nameField

                                objectName: "sheetNameField"

                                Keys.forwardTo: [nameFieldVim]

                                VimField {
                                    id: nameFieldVim
                                }

                                anchors.fill: parent
                                anchors.leftMargin: Tokens.s(4)
                                anchors.rightMargin: Tokens.s(4)
                                verticalAlignment: TextInput.AlignVCenter
                                clip: true
                                maximumLength: Assistant.labelLength
                                color: Colours.displayText
                                selectionColor: Colours.peach
                                selectedTextColor: Colours.crust
                                selectByMouse: true
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.small
                                Component.onCompleted: {
                                    text = line.modelData.rename ?? "";
                                    forceActiveFocus();
                                    selectAll();
                                }
                                // (the list is made again by a new
                                // name, and this field with it: last)
                                onAccepted: {
                                    const i = line.index, to = text;
                                    sheetRoot.namingKey = "";
                                    sheetRoot.pane.engage();
                                    sheetRoot.named(i, to);
                                }
                                Keys.onEscapePressed: {
                                    sheetRoot.namingKey = "";
                                    sheetRoot.pane.engage();
                                }
                            }
                        }
                    }
                    // (the selecting TextEdits go over the row's own
                    // MouseArea, below: only in a list that is read,
                    // not picked from)
                    Loader {
                        parent: name
                        anchors.fill: parent
                        z: 1
                        active: !sheetRoot.pickable && !line.head
                        sourceComponent: Pick {
                            pane: sheetRoot.pane
                            of: name
                        }
                    }
                    Loader {
                        parent: noteLine
                        anchors.fill: parent
                        z: 1
                        active: !sheetRoot.pickable && noteLine.visible
                        sourceComponent: Pick {
                            pane: sheetRoot.pane
                            of: noteLine
                        }
                    }
                    Txt {
                        id: noteLine

                        visible: line.note !== "" && !line.head
                        x: name.x
                        y: name.y + name.height + Tokens.s(2)
                        // (to the pencil, which keeps its place while
                        // it is out of sight for the field)
                        width: Math.max(0, (line.modelData.rename !== undefined ? pencil.x : act.visible ? act.x : parent.width) - x - Tokens.s(8))
                        text: line.note
                        elide: Text.ElideRight
                        color: line.modelData.warn ? Colours.hazard : Colours.engraving
                        font.family: sheetRoot.pane.summaryFace
                        font.pixelSize: sheetRoot.pane.summaryPx
                    }
                    Txt {
                        id: more

                        x: line.modelData.rename !== undefined ? pencil.x - width - Tokens.s(6) : act.visible ? act.x - width - Tokens.s(6) : drop.visible ? drop.x - width - Tokens.s(6) : parent.width - width - Tokens.s(8)
                        anchors.verticalCenter: name.verticalCenter
                        text: (line.modelData.detail ?? "") + (line.modelData.since > 0 ? " " + sheetRoot.pane.clock(sheetRoot.pane.now - line.modelData.since) : "")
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
                            Sounds.play("tick");
                            sheetRoot.picked(line.index);
                            sheetRoot.pane.engage();
                        }
                    }
                    // the row's own key (`act`), left of where its bin
                    // comes
                    Icon {
                        id: act

                        objectName: "sheetAct"
                        visible: !line.head && !!line.modelData.act
                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.s(8) + (sheetRoot.removable ? drop.width + Tokens.s(12) : 0)
                        anchors.verticalCenter: parent.verticalCenter
                        text: line.modelData.act ?? ""
                        size: 14
                        color: actArea.containsMouse ? Colours.bright : Colours.label

                        MouseArea {
                            id: actArea

                            anchors.fill: parent
                            anchors.margins: -Tokens.s(6)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Sounds.play("tick");
                                sheetRoot.acted(line.index);
                                sheetRoot.pane.engage();
                            }
                        }
                        SetTip {
                            want: actArea.containsMouse && !!line.modelData.actTip
                            text: line.modelData.actTip ?? ""
                        }
                    }
                    // the row's pencil (`rename`), left of its own key:
                    // the name's field
                    Icon {
                        id: pencil

                        objectName: "sheetRename"
                        visible: !line.head && line.modelData.rename !== undefined && !line.naming
                        anchors.right: parent.right
                        anchors.rightMargin: act.anchors.rightMargin + (act.visible ? act.width + Tokens.s(12) : 0)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "edit"
                        size: 14
                        color: pencilArea.containsMouse ? Colours.bright : Colours.label

                        MouseArea {
                            id: pencilArea

                            anchors.fill: parent
                            anchors.margins: -Tokens.s(6)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            // (the plate's keyboard first: a locked
                            // plate may have let it go)
                            onClicked: {
                                Sounds.play("tick");
                                sheetRoot.pane.engage();
                                sheetRoot.namingKey = line.modelData.key ?? "";
                            }
                        }
                        SetTip {
                            want: pencilArea.containsMouse && !!line.modelData.renameTip
                            text: line.modelData.renameTip ?? ""
                        }
                    }
                    Icon {
                        id: drop

                        visible: sheetRoot.removable && !line.head && !line.modelData.kept && (lineArea.containsMouse || dropArea.containsMouse || actArea.containsMouse || pencilArea.containsMouse)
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
                                Sounds.play("dismiss");
                                sheetRoot.removed(line.index);
                                sheetRoot.pane.engage();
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
        anchors.centerIn: sheetView
        visible: sheetRoot.items.length === 0 && sheetRoot.empty !== ""
        text: sheetRoot.empty
        label: true
        color: Colours.engraving
        font.pixelSize: Tokens.font.small
    }
}
