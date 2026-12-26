// modules/settings/RecordsEditor.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// A list of objects edited as rows of fields, one field to a column
// (calendar.subscriptions: name, URL, colour), so nobody types JSON. A
// column: { k, l: its heading, hint, kind: "colour" for a swatch and a
// field that takes #rrggbb, pick: what the file picker is asked for, where
// it may be a file }. Keys a row has that no column shows are kept.
Item {
    id: root

    property var records: []
    property var columns: []
    property bool locked: false
    signal picked(var records)

    // the row whose colour swatches are open, or -1
    property int palette: -1
    readonly property var swatches: ["#4fd8c4", "#5fa8ff", "#a98bff", "#ff7ab8", "#ff6b5b", "#ffb347", "#f2d25c", "#8fd16a", "#c8ced6"]
    readonly property real gap: Tokens.t(4)
    readonly property real tools: Tokens.t(26) * 3 + gap * 3
    readonly property real colourWidth: Tokens.t(110)
    readonly property int wide: columns.filter(c => c.kind !== "colour").length
    readonly property real wideWidth: wide ? Math.max(Tokens.t(60), (width - tools - columns.filter(c => c.kind === "colour").length * (colourWidth + gap)) / wide - gap) : 0

    function widthOf(c: var): real {
        return c.kind === "colour" ? colourWidth : wideWidth;
    }
    function copy(): var {
        return records.map(r => Object.assign({}, r));
    }
    function put(row: int, k: string, v: string): void {
        const next = copy();
        if (v === "")
            delete next[row][k];
        else
            next[row][k] = v;
        picked(next);
    }
    function add(): void {
        const next = copy();
        const r = {};
        for (const c of columns)
            if (c.kind === "colour")
                r[c.k] = swatches[records.length % swatches.length];
        next.push(r);
        picked(next);
    }
    function remove(row: int): void {
        const next = copy();
        next.splice(row, 1);
        palette = -1;
        picked(next);
    }
    function move(row: int, by: int): void {
        const to = row + by;
        if (to < 0 || to >= records.length)
            return;
        const next = copy();
        next.splice(to, 0, next.splice(row, 1)[0]);
        palette = -1;
        picked(next);
    }
    function valid(c: string): bool {
        return /^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(c);
    }

    implicitWidth: Tokens.t(460)
    implicitHeight: body.implicitHeight
    opacity: enabled ? 1 : 0.45

    Column {
        id: body

        width: parent.width
        spacing: root.gap

        // the headings
        Row {
            visible: root.records.length > 0
            spacing: root.gap

            Repeater {
                model: root.columns

                Txt {
                    required property var modelData

                    width: root.widthOf(modelData)
                    text: modelData.l
                    label: true
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: 1.2
                    elide: Text.ElideRight
                }
            }
        }

        Txt {
            visible: root.records.length === 0
            text: "none"
            color: Colours.label
            font.pixelSize: Tokens.font.small
            font.italic: true
        }

        Repeater {
            model: root.records

            Column {
                id: rec

                required property var modelData
                required property int index

                width: body.width
                spacing: root.gap

                Row {
                    spacing: root.gap

                    Repeater {
                        model: root.columns

                        Item {
                            id: cell

                            required property var modelData
                            readonly property bool colour: modelData.kind === "colour"
                            readonly property string held: String(rec.modelData?.[modelData.k] ?? "")

                            width: root.widthOf(modelData)
                            implicitHeight: field.implicitHeight
                            height: implicitHeight

                            // the colour: a click opens the swatches
                            Rectangle {
                                id: swatch

                                visible: cell.colour
                                width: cell.colour ? field.height : 0
                                height: field.height
                                color: root.valid(cell.held) ? cell.held : "transparent"
                                border.width: 1
                                border.color: root.palette === rec.index ? Colours.coolant : Colours.edge

                                MouseArea {
                                    anchors.fill: parent
                                    enabled: !root.locked
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Sounds.play("tab");
                                        root.palette = root.palette === rec.index ? -1 : rec.index;
                                    }
                                }
                            }
                            SetField {
                                id: field

                                x: cell.colour ? swatch.width + root.gap : 0
                                width: cell.width - x - (browse.visible ? browse.width + root.gap : 0)
                                enabled: !root.locked
                                hint: cell.modelData.hint ?? cell.modelData.l.toLowerCase()
                                value: cell.held
                                // a colour that isn't #rrggbb isn't set
                                onPicked: text => {
                                    const t = text.trim();
                                    if (cell.colour && t !== "" && !root.valid(t))
                                        sync();
                                    else
                                        root.put(rec.index, cell.modelData.k, t);
                                }
                            }
                            BrowseKey {
                                id: browse

                                visible: !!cell.modelData.pick
                                enabled: !root.locked
                                anchors.right: parent.right
                                height: field.height
                                want: Object.assign({
                                    caller: "settings:" + cell.modelData.k,
                                    path: cell.held
                                }, cell.modelData.pick ?? {})
                                onGot: answer => root.put(rec.index, cell.modelData.k, FilePicker.tilde(answer.path))
                            }
                        }
                    }

                    SetToolButton {
                        glyph: "arrow_upward"
                        tip: "Move this row up"
                        enabled: !root.locked && rec.index > 0
                        onClicked: root.move(rec.index, -1)
                    }
                    SetToolButton {
                        glyph: "arrow_downward"
                        tip: "Move this row down"
                        enabled: !root.locked && rec.index < root.records.length - 1
                        onClicked: root.move(rec.index, 1)
                    }
                    SetToolButton {
                        glyph: "delete"
                        tone: Colours.accent
                        tip: "Take this row out"
                        enabled: !root.locked
                        onClicked: root.remove(rec.index)
                    }
                }

                // the swatches, under their row while open
                Flow {
                    visible: root.palette === rec.index
                    width: parent.width
                    spacing: root.gap

                    Repeater {
                        model: root.palette === rec.index ? root.swatches : []

                        Rectangle {
                            id: chip

                            required property string modelData

                            width: Tokens.t(22)
                            height: Tokens.t(22)
                            color: modelData
                            border.width: 1
                            border.color: chipHover.hovered ? Colours.bright : Colours.edge

                            HoverHandler {
                                id: chipHover
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play("tick");
                                    const c = root.columns.find(c => c.kind === "colour");
                                    if (c)
                                        root.put(rec.index, c.k, chip.modelData);
                                    root.palette = -1;
                                }
                            }
                        }
                    }
                }
            }
        }

        SetButton {
            text: "Add"
            glyph: "add"
            enabled: !root.locked
            tip: "Add a row to fill in"
            onClicked: root.add()
        }
    }
}
