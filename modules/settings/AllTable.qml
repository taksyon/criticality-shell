// modules/settings/AllTable.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as C
import QtQuick.Templates as T
import Qt.labs.qmlmodels
import qs.config
import qs.services
import qs.components

// Every setting in one table view: its key, its value, its default and the
// page it lives on. One this machine has a value of its own for has its
// key in teal, and the filter finds those by "host". Click a header section to sort by it (again for the
// other way); the picked row is highlighted, and a double click (or Enter)
// goes to its control.
Item {
    id: root

    required property var store
    required property var schema
    // only keys, names and values holding this
    property string filter: ""
    // only the ones off their default
    property bool changedOnly: false
    signal chosen(string key)

    // the keys: whether the table has them, and given to it (the window's
    // HoverFocus does, as the pointer comes in)
    readonly property bool hasKeys: table.activeFocus
    function takeKeys(): void {
        table.forceActiveFocus();
    }

    property int sortColumn: 0
    property bool descending: false
    property int current: -1
    readonly property var titles: ["Setting", "Value", "Default", "Page"]
    readonly property var shares: [0.34, 0.26, 0.2, 0.2]

    readonly property var rows: {
        store.rev;
        const q = filter.toLowerCase();
        const out = [];
        for (const fd of schema.fields) {
            const row = {
                key: fd.k,
                value: JSON.stringify(store.value(fd.k)),
                def: JSON.stringify(fd.d),
                page: schema.sections[fd.section].title + " · " + fd.group,
                changed: !store.isDefault(fd.k),
                hosted: store.hosted(fd.k)
            };
            if (changedOnly && !row.changed)
                continue;
            if (q && !(row.key + " " + fd.label + " " + row.value + " " + row.page + (row.hosted ? " host " + store.host : "")).toLowerCase().includes(q))
                continue;
            out.push(row);
        }
        const by = ["key", "value", "def", "page"][sortColumn];
        out.sort((a, b) => a[by].localeCompare(b[by]) * (descending ? -1 : 1));
        return out;
    }
    onRowsChanged: current = Math.min(current, rows.length - 1)

    function sortBy(column: int): void {
        if (sortColumn === column)
            descending = !descending;
        else {
            sortColumn = column;
            descending = false;
        }
    }
    function pick(row: int): void {
        current = Math.max(0, Math.min(rows.length - 1, row));
        table.positionViewAtRow(current, TableView.Contain);
    }

    C.HorizontalHeaderView {
        id: header

        // (a table view too: sized as the table is, below)
        syncView: table
        clip: true
        interactive: false
        model: root.titles

        delegate: Rectangle {
            id: section

            required property string modelData
            required property int index

            implicitHeight: Tokens.t(24)
            implicitWidth: Tokens.t(40)
            color: press.pressed ? Colours.surface1 : press.containsMouse ? Colours.surfaceContainerHigh : Colours.surface0
            border.width: 1
            border.color: Colours.edge

            Txt {
                x: Tokens.t(8)
                height: parent.height
                text: section.modelData
                label: true
                color: root.sortColumn === section.index ? Colours.coolant : Colours.label
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: 1.2
            }
            Icon {
                visible: root.sortColumn === section.index
                anchors.right: parent.right
                anchors.rightMargin: Tokens.t(6)
                anchors.verticalCenter: parent.verticalCenter
                text: root.descending ? "arrow_drop_down" : "arrow_drop_up"
                size: Tokens.ti(16)
                color: Colours.coolant
            }
            MouseArea {
                id: press

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Sounds.play("tab");
                    root.sortBy(section.index);
                }
            }
        }
    }

    Rectangle {
        anchors.fill: table
        anchors.margins: -1
        color: Colours.display
        border.width: 1
        border.color: table.activeFocus ? Colours.coolant : Colours.displayEdge
    }

    Txt {
        visible: root.rows.length === 0
        anchors.centerIn: table
        text: root.changedOnly && !root.filter ? "Every setting is at its default" : "No setting matches"
        color: Colours.displayLabel
        font.pixelSize: Tokens.font.small
    }

    TableView {
        id: table

        objectName: "allTableView"
        x: 1
        y: header.height + 1
        clip: true
        activeFocusOnTab: true
        boundsBehavior: Flickable.StopAtBounds
        columnWidthProvider: column => column < 3 ? Math.round(width * root.shares[column]) : width - root.shares.slice(0, 3).reduce((a, s) => a + Math.round(width * s), 0)
        rowHeightProvider: () => Tokens.t(22)
        onWidthChanged: forceLayout()

        // Its size follows the window only while it is on show, and its
        // header's with it. Under a page of settings it would still hold
        // a screenful of cells and lay every one of them out again at
        // each step of a resize of the window, and the header would make
        // its sections anew: a quarter of what a step cost. Hidden, they
        // keep the size they had (none, until first shown) and the table
        // where it was scrolled to
        Binding {
            target: table
            property: "width"
            value: root.width - 2
            when: root.visible
            restoreMode: Binding.RestoreNone
        }
        Binding {
            target: header
            property: "width"
            value: root.width
            when: root.visible
            restoreMode: Binding.RestoreNone
        }
        Binding {
            target: table
            property: "height"
            value: root.height - table.y - 1
            when: root.visible
            restoreMode: Binding.RestoreNone
        }
        model: TableModel {
            TableModelColumn {
                display: "key"
            }
            TableModelColumn {
                display: "value"
            }
            TableModelColumn {
                display: "def"
            }
            TableModelColumn {
                display: "page"
            }
            rows: root.rows
        }

        Keys.onUpPressed: root.pick(root.current - 1)
        Keys.onDownPressed: root.pick(root.current + 1)
        Keys.onReturnPressed: if (root.current >= 0)
            root.chosen(root.rows[root.current].key)

        T.ScrollBar.vertical: SetScrollBar {}

        delegate: Rectangle {
            id: cell

            required property string display
            required property int row
            required property int column
            readonly property bool on: row === root.current
            readonly property bool changed: root.rows[row]?.changed ?? false
            readonly property bool hosted: root.rows[row]?.hosted ?? false

            color: on ? (table.activeFocus ? Colours.mix(Colours.display, Colours.displayCoolant, 0.32) : Colours.displayGrid) : row % 2 ? Qt.rgba(1, 1, 1, 0.018) : "transparent"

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
                color: cell.column === 1 && cell.changed ? Colours.displayHazard : cell.column === 0 ? (cell.hosted ? Colours.displayCoolant : Colours.displayText) : Colours.displayLabel
                font.pixelSize: Tokens.font.tiny
                elide: Text.ElideRight
            }
            MouseArea {
                anchors.fill: parent
                onPressed: {
                    Sounds.play("tick");
                    table.forceActiveFocus();
                    root.current = cell.row;
                }
                onDoubleClicked: root.chosen(root.rows[cell.row].key)
            }
        }

        Coast {
            target: table
        }
    }

    FocusEdge {
        objectName: "tableEdge"
        anchors.fill: table
        anchors.margins: -1
        on: root.hasKeys
        tone: Colours.displayCoolant
    }
}
