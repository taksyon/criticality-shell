// modules/settings/MapEditor.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as C
import QtQuick.Templates as T
import Qt.labs.qmlmodels
import qs.config
import qs.services
import qs.components

// A table of names to words (tools.keyNames): a table view under a header,
// the picked row highlighted and loaded into the fields below, where it is
// changed, added to or taken out. With `names`, every key there can be is a
// row, one with no value of its own showing its usual one (sounds.own).
Item {
    id: root

    property var map: ({})
    property string keyLabel: "Key"
    property string valueLabel: "Value"
    property bool locked: false
    // the keys there can be: each a row, whether it has a value or not, and
    // no other is taken. `usual(key)` is what stands without a value, and
    // `without` the words where nothing does. (Asked for a row as it comes
    // into view, not for them all.)
    property var names: []
    property var usual: null
    property string without: ""
    readonly property bool whole: names.length > 0
    // values are objects, shown and typed as JSON (idle.hosts)
    property bool json: false
    function show(v: var): string {
        return json && v !== null && typeof v === "object" ? JSON.stringify(v) : String(v);
    }
    signal picked(var map)

    // (a key of the map that is no name any more is a row all the same. As
    // one string: the rows, and where they are scrolled to, stay as they are
    // while only values change.)
    readonly property string others: whole ? Object.keys(map).filter(k => !names.includes(k)).join("\n") : ""
    readonly property var keys: whole ? names.concat(others === "" ? [] : others.split("\n")) : Object.keys(map)
    property int current: -1
    readonly property real rowHeight: Tokens.t(24)

    function put(k: string, v: string): void {
        if (k === "")
            return;
        if (whole && !keys.includes(k))
            return;
        const next = Object.assign({}, map);
        if (whole && (v.trim() === "" || v.trim() === standing(k))) {
            // (its usual one is no choice)
            delete next[k];
        } else if (json) {
            // what doesn't parse isn't set
            try {
                next[k] = JSON.parse(v);
            } catch (e) {
                return;
            }
        } else {
            next[k] = v;
        }
        picked(next);
    }
    function remove(k: string): void {
        const next = Object.assign({}, map);
        delete next[k];
        if (whole)
            valueField.text = standing(k);
        else
            current = -1;
        picked(next);
    }
    function standing(k: string): string {
        return usual ? usual(k) : "";
    }
    function has(k: string): bool {
        return map[k] !== undefined;
    }
    function pick(row: int): void {
        current = row;
        if (row < 0 || row >= keys.length)
            return;
        // (stepped to with the arrows, it may be out of view)
        table.positionViewAtRow(row, TableView.Contain);
        keyField.text = keys[row];
        valueField.text = has(keys[row]) ? show(map[keys[row]]) : standing(keys[row]);
    }
    // a name being typed: its row brought into view, and picked once whole
    function find(text: string): void {
        const i = whole && text !== "" ? keys.findIndex(k => k.startsWith(text)) : -1;
        if (i < 0)
            return;
        // (the last of them are not brought to the top: no further than the end)
        table.contentY = Math.max(0, Math.min(i, keys.length - Math.floor(table.height / rowHeight)) * rowHeight);
        if (keys[i] === text)
            pick(i);
    }

    implicitWidth: Tokens.t(300)
    implicitHeight: header.height + frame.height + Tokens.t(5) + editor.height
    opacity: enabled ? 1 : 0.45

    C.HorizontalHeaderView {
        id: header

        width: parent.width
        syncView: table
        clip: true
        interactive: false
        model: [root.keyLabel, root.valueLabel]

        delegate: Rectangle {
            id: section

            required property string modelData
            required property int index

            implicitHeight: Tokens.t(22)
            implicitWidth: Tokens.t(40)
            color: Colours.surface0
            border.width: 1
            border.color: Colours.edge

            Txt {
                x: Tokens.t(8)
                height: parent.height
                text: section.modelData
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: 1.2
            }
        }
    }

    Rectangle {
        id: frame

        y: header.height
        width: parent.width
        height: Math.max(1, Math.min(root.whole ? 8 : 6, root.keys.length)) * root.rowHeight + 2
        color: Colours.display
        border.width: 1
        border.color: table.activeFocus ? Colours.coolant : Colours.displayEdge

        Txt {
            visible: root.keys.length === 0
            x: Tokens.t(8)
            height: parent.height
            text: "empty"
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.small
            font.italic: true
        }

        TableView {
            id: table

            objectName: "mapTable"
            anchors.fill: parent
            anchors.margins: 1
            clip: true
            activeFocusOnTab: true
            boundsBehavior: Flickable.StopAtBounds
            columnWidthProvider: column => column === 0 ? Math.round(width * 0.38) : width - Math.round(width * 0.38)
            rowHeightProvider: () => root.rowHeight
            onWidthChanged: forceLayout()
            model: TableModel {
                TableModelColumn {
                    display: "k"
                }
                TableModelColumn {
                    display: "v"
                }
                // (both the key: a cell looks its value up. A row with less
                // in it than there are columns is refused.)
                rows: root.keys.map(k => ({
                            k: k,
                            v: k
                        }))
            }

            Keys.onUpPressed: root.pick(Math.max(0, root.current - 1))
            Keys.onDownPressed: root.pick(Math.min(root.keys.length - 1, root.current + 1))
            Keys.onDeletePressed: if (!root.locked && root.current >= 0 && root.has(root.keys[root.current]))
                root.remove(root.keys[root.current])

            T.ScrollBar.vertical: SetScrollBar {}

            delegate: Rectangle {
                id: cell

                required property string display
                required property int row
                required property int column
                readonly property bool on: row === root.current
                // (a value of its own, or its usual one)
                readonly property bool given: root.has(display)
                readonly property string value: column === 0 ? display : given ? root.show(root.map[display]) : root.standing(display)

                color: on ? (table.activeFocus ? Colours.mix(Colours.display, Colours.displayCoolant, 0.32) : Colours.displayGrid) : "transparent"

                Rectangle {
                    visible: cell.on && cell.column === 0
                    width: 2
                    height: parent.height
                    color: Colours.displayCoolant
                }
                Txt {
                    x: Tokens.t(8)
                    width: parent.width - Tokens.t(12)
                    height: parent.height
                    text: cell.value || root.without
                    color: !root.whole ? (cell.column === 0 ? Colours.displayLabel : Colours.displayText) : cell.column === 0 ? Colours.displayText : cell.given ? Colours.displayCoolant : Colours.displayLabel
                    font.pixelSize: Tokens.font.small
                    font.italic: cell.value === "" && root.whole
                    // (a path keeps its end)
                    elide: root.whole ? Text.ElideMiddle : Text.ElideRight
                }
                MouseArea {
                    anchors.fill: parent
                    onPressed: {
                        Sounds.play("tick");
                        table.forceActiveFocus();
                        root.pick(cell.row);
                    }
                }
            }

            Coast {
                target: table
            }
        }
    }

    Row {
        id: editor

        y: header.height + frame.height + Tokens.t(5)
        width: parent.width
        spacing: Tokens.t(4)

        SetField {
            id: keyField

            objectName: "mapKey"
            scratch: true
            width: Math.round((parent.width - setKey.width - dropKey.width - parent.spacing * 3) * 0.38)
            hint: root.keyLabel.toLowerCase()
            enabled: !root.locked
            onTextEdited: root.find(text)
        }
        SetField {
            id: valueField

            objectName: "mapValue"
            scratch: true
            width: parent.width - keyField.width - setKey.width - dropKey.width - parent.spacing * 3
            hint: root.valueLabel.toLowerCase()
            enabled: !root.locked
            onAccepted: setKey.clicked()
        }
        SetButton {
            id: setKey

            objectName: "mapSet"
            text: "Set"
            glyph: "add"
            enabled: !root.locked && keyField.text !== "" && (!root.whole || root.keys.includes(keyField.text))
            tip: root.whole ? "Give the " + root.keyLabel.toLowerCase() + " this " + root.valueLabel.toLowerCase() : "Add this row, or change the one with that " + root.keyLabel.toLowerCase()
            onClicked: root.put(keyField.text, valueField.text)
        }
        SetToolButton {
            id: dropKey

            objectName: "mapDrop"
            glyph: "delete"
            tone: Colours.accent
            tip: root.whole ? "Back to its usual " + root.valueLabel.toLowerCase() + " (Delete)" : "Take the picked row out (Delete)"
            enabled: !root.locked && root.current >= 0 && root.has(root.keys[root.current] ?? "")
            onClicked: root.remove(root.keys[root.current])
        }
    }
}
