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
// changed, added to or taken out.
Item {
    id: root

    property var map: ({})
    property string keyLabel: "Key"
    property string valueLabel: "Value"
    property bool locked: false
    // values are objects, shown and typed as JSON (idle.hosts)
    property bool json: false
    function show(v: var): string {
        return json && v !== null && typeof v === "object" ? JSON.stringify(v) : String(v);
    }
    signal picked(var map)

    readonly property var keys: Object.keys(map)
    property int current: -1
    readonly property real rowHeight: Tokens.t(24)

    function put(k: string, v: string): void {
        if (k === "")
            return;
        const next = Object.assign({}, map);
        if (json) {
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
        current = -1;
        picked(next);
    }
    function pick(row: int): void {
        current = row;
        if (row < 0 || row >= keys.length)
            return;
        keyField.text = keys[row];
        valueField.text = show(map[keys[row]]);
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
        height: Math.max(1, Math.min(6, root.keys.length)) * root.rowHeight + 2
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
                rows: root.keys.map(k => ({
                            k: k,
                            v: root.show(root.map[k])
                        }))
            }

            Keys.onUpPressed: root.pick(Math.max(0, root.current - 1))
            Keys.onDownPressed: root.pick(Math.min(root.keys.length - 1, root.current + 1))
            Keys.onDeletePressed: if (!root.locked && root.current >= 0)
                root.remove(root.keys[root.current])

            T.ScrollBar.vertical: SetScrollBar {}

            delegate: Rectangle {
                id: cell

                required property string display
                required property int row
                required property int column
                readonly property bool on: row === root.current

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
                    text: cell.display
                    color: cell.column === 0 ? Colours.displayLabel : Colours.displayText
                    font.pixelSize: Tokens.font.small
                    elide: Text.ElideRight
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

            scratch: true
            width: Math.round((parent.width - setKey.width - dropKey.width - parent.spacing * 3) * 0.38)
            hint: root.keyLabel.toLowerCase()
            enabled: !root.locked
        }
        SetField {
            id: valueField

            scratch: true
            width: parent.width - keyField.width - setKey.width - dropKey.width - parent.spacing * 3
            hint: root.valueLabel.toLowerCase()
            enabled: !root.locked
            onAccepted: setKey.clicked()
        }
        SetButton {
            id: setKey

            text: "Set"
            glyph: "add"
            enabled: !root.locked && keyField.text !== ""
            tip: "Add this row, or change the one with that " + root.keyLabel.toLowerCase()
            onClicked: root.put(keyField.text, valueField.text)
        }
        SetToolButton {
            id: dropKey

            glyph: "delete"
            tone: Colours.accent
            tip: "Take the picked row out (Delete)"
            enabled: !root.locked && root.current >= 0
            onClicked: root.remove(root.keys[root.current])
        }
    }
}
