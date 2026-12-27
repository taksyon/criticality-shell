// modules/settings/ListEditor.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A list of words (or whole numbers): a list view with the picked row
// highlighted, keys to take it out or move it, and a line to add another.
// A row is edited where it stands unless the list only takes `options`.
Item {
    id: root

    property var items: []
    // what may be added; empty: anything typed. With `loose` they are only
    // offered ({ v, l } as SetCombo has them), and anything typed will do
    property var options: []
    property bool loose: false
    property bool ordered: true
    property bool numeric: false
    property real min: 0
    property real max: 100
    property string hint: ""
    property bool locked: false
    signal picked(var items)

    readonly property bool fixed: options.length > 0 && !loose
    readonly property real rowHeight: Tokens.t(24)

    // (null: numbers are wanted and this is none, a minus sign alone)
    function cast(text: string): var {
        if (!numeric)
            return text;
        const n = parseInt(text);
        return isNaN(n) ? null : Math.max(min, Math.min(max, n));
    }
    function add(text: string): void {
        const v = cast(text);
        if (text === "" || v === null || ((fixed || loose) && items.includes(text)))
            return;
        picked([...items, v]);
        list.currentIndex = items.length;
    }
    function remove(i: int): void {
        if (i < 0 || i >= items.length)
            return;
        picked(items.filter((_, n) => n !== i));
    }
    function move(i: int, by: int): void {
        const to = i + by;
        if (i < 0 || to < 0 || to >= items.length)
            return;
        const next = items.slice();
        next.splice(to, 0, next.splice(i, 1)[0]);
        picked(next);
        list.currentIndex = to;
    }
    function change(i: int, text: string): void {
        if (String(items[i]) === text)
            return;
        if (text === "") {
            remove(i);
            return;
        }
        const v = cast(text);
        if (v === null || v === items[i])
            return;
        const next = items.slice();
        next[i] = v;
        picked(next);
    }

    implicitWidth: Tokens.t(300)
    implicitHeight: frame.height + Tokens.t(5) + adder.height
    opacity: enabled ? 1 : 0.45

    Rectangle {
        id: frame

        width: parent.width
        height: Math.max(1, Math.min(6, root.items.length)) * root.rowHeight + 2
        color: Colours.display
        border.width: 1
        border.color: list.activeFocus ? Colours.coolant : Colours.displayEdge

        Txt {
            visible: root.items.length === 0
            x: Tokens.t(8)
            height: parent.height
            text: "empty"
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.small
            font.italic: true
        }

        ListView {
            id: list

            anchors.fill: parent
            anchors.margins: 1
            model: root.items
            clip: true
            focus: true
            activeFocusOnTab: true
            keyNavigationEnabled: true
            boundsBehavior: Flickable.StopAtBounds
            highlightMoveDuration: 0
            highlight: Rectangle {
                color: list.activeFocus ? Colours.mix(Colours.display, Colours.displayCoolant, 0.32) : Colours.displayGrid

                Rectangle {
                    width: 2
                    height: parent.height
                    color: Colours.displayCoolant
                }
            }

            Keys.onDeletePressed: if (!root.locked)
                root.remove(currentIndex)
            Keys.onPressed: event => {
                if (root.locked || !root.ordered || !(event.modifiers & Qt.AltModifier))
                    return;
                if (event.key === Qt.Key_Up)
                    root.move(currentIndex, -1);
                else if (event.key === Qt.Key_Down)
                    root.move(currentIndex, 1);
                else
                    return;
                event.accepted = true;
            }

            T.ScrollBar.vertical: SetScrollBar {}

            delegate: Item {
                id: row

                required property var modelData
                required property int index
                readonly property bool current: ListView.isCurrentItem

                width: list.width
                height: root.rowHeight

                MouseArea {
                    anchors.fill: parent
                    onPressed: {
                        Sounds.play("tick");
                        list.currentIndex = row.index;
                        list.forceActiveFocus();
                    }
                }
                Txt {
                    id: number

                    x: Tokens.t(8)
                    height: parent.height
                    text: String(row.index + 1).padStart(2, "0")
                    color: row.current ? Colours.displayCoolant : Colours.displayLabel
                    font.pixelSize: Tokens.font.tiny
                }
                TextInput {
                    id: word
                    TextScroll {}

                    Keys.forwardTo: [wordVim]

                    VimField {
                        id: wordVim

                        px: n => Tokens.t(n)
                    }

                    anchors.left: number.right
                    anchors.leftMargin: Tokens.t(10)
                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.t(12)
                    height: parent.height
                    text: String(row.modelData)
                    readOnly: root.fixed || root.locked
                    activeFocusOnTab: false
                    validator: root.numeric ? numbers : null
                    color: Colours.displayText
                    selectionColor: Colours.coolant
                    selectedTextColor: Colours.crust
                    selectByMouse: !readOnly
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.small
                    renderType: Zoom.renderType(word)
                    clip: true
                    onActiveFocusChanged: {
                        if (activeFocus)
                            list.currentIndex = row.index;
                        else if (root.numeric && (!acceptableInput || root.cast(text) === row.modelData))
                            // (a number cleared or out of range is not set,
                            // and 05 is 5: the row shows the one it has)
                            text = String(row.modelData);
                    }
                    onEditingFinished: root.change(row.index, text)
                    Keys.onEscapePressed: {
                        text = String(row.modelData);
                        list.forceActiveFocus();
                    }
                }
            }

            Coast {
                target: list
            }
        }
    }

    IntValidator {
        id: numbers

        bottom: root.min
        top: root.max
    }

    Row {
        id: adder

        y: frame.height + Tokens.t(5)
        width: parent.width
        spacing: Tokens.t(4)

        Loader {
            id: entry

            width: parent.width - addKey.width - tools.width - parent.spacing * 2
            sourceComponent: root.fixed ? choice : root.loose ? offered : typed
        }
        SetButton {
            id: addKey

            objectName: "listAdd"
            text: "Add"
            glyph: "add"
            enabled: !root.locked
            tip: "Add it to the end of the list"
            onClicked: {
                if (root.fixed) {
                    root.add(entry.item.pending);
                } else if (root.loose) {
                    entry.item.give();
                } else {
                    root.add(entry.item.text);
                    entry.item.text = "";
                }
            }
        }
        Row {
            id: tools

            SetToolButton {
                visible: root.ordered
                glyph: "arrow_upward"
                tip: "Move the picked row up (Alt+Up)"
                enabled: !root.locked && list.currentIndex > 0
                onClicked: root.move(list.currentIndex, -1)
            }
            SetToolButton {
                visible: root.ordered
                glyph: "arrow_downward"
                tip: "Move the picked row down (Alt+Down)"
                enabled: !root.locked && list.currentIndex >= 0 && list.currentIndex < root.items.length - 1
                onClicked: root.move(list.currentIndex, 1)
            }
            SetToolButton {
                glyph: "delete"
                tone: Colours.accent
                tip: "Take the picked row out (Delete)"
                enabled: !root.locked && list.currentIndex >= 0 && root.items.length > 0
                onClicked: root.remove(list.currentIndex)
            }
        }
    }

    Component {
        id: typed

        SetField {
            scratch: true
            hint: root.hint || (root.numeric ? "a number" : "add an entry")
            validator: root.numeric ? numbers : null
            enabled: !root.locked
            // Enter adds; leaving the field with something typed doesn't
            onAccepted: {
                root.add(text);
                text = "";
            }
        }
    }
    Component {
        id: offered

        SetCombo {
            property string pending: ""

            function give(): void {
                take();
                root.add(pending);
                pending = "";
            }

            objectName: "listOffered"
            free: true
            hint: root.hint
            options: root.options.filter(o => !root.items.includes(o.v))
            value: pending
            enabled: !root.locked
            onPicked: v => pending = v
            // (Enter adds, as in the plain line)
            onAccepted: give()
        }
    }
    Component {
        id: choice

        SetCombo {
            property var pending: rest[0] ?? ""
            readonly property var rest: root.options.filter(o => !root.items.includes(o))

            options: rest
            value: pending
            enabled: !root.locked && rest.length > 0
            onPicked: v => pending = v
            onRestChanged: pending = rest[0] ?? ""
        }
    }
}
