// modules/diff/DiffRow.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// One row of the channel check (DiffPane.qml): a line of each side, or in
// the unified view one line of either, with its number, its tint (red
// taken out, green put in) and the changed words lit inside it. The text
// is plain and in the fixed font, so a mark is placed by its column.
Item {
    id: row

    required property string kind
    required property int leftNo
    required property int rightNo
    required property string leftText
    required property string rightText
    required property var leftMarks
    required property var rightMarks

    property real gutter: 0
    property real charWidth: 1
    property real hx: 0
    property bool unified: false

    readonly property bool heading: kind === "file" || kind === "note"

    component Side: Item {
        id: side

        // "a" (taken out) or "b" (put in)
        property bool isA: true
        property int no: 0
        property string text: ""
        property var marks: []
        // what this side of the row is: "same", "out", "in" or "none"
        property string tone: "same"

        clip: true

        Rectangle {
            anchors.fill: parent
            color: side.tone === "out" ? Colours.alpha(Colours.accent, 0.13) : side.tone === "in" ? Colours.alpha(Colours.uranium, 0.11) : side.tone === "none" ? Colours.alpha(Colours.surface0, 0.7) : "transparent"
        }
        // its line number, and an edge lamp on a changed line
        Rectangle {
            visible: side.tone === "out" || side.tone === "in"
            width: Tokens.t(2)
            height: parent.height
            color: side.tone === "out" ? Colours.accent : Colours.uranium
        }
        Txt {
            x: Tokens.t(4)
            width: row.gutter - Tokens.t(12)
            height: parent.height
            horizontalAlignment: Text.AlignRight
            text: side.no > 0 ? side.no : ""
            color: side.tone === "same" ? Colours.engraving : side.tone === "out" ? Colours.accent : Colours.uranium
            font.family: Tokens.font.fixed
            font.pixelSize: Tokens.font.small
        }
        Item {
            id: line

            x: row.gutter
            width: parent.width - row.gutter
            height: parent.height
            clip: true

            Repeater {
                model: side.marks ? side.marks.length / 2 : 0

                Rectangle {
                    required property int index

                    x: side.marks[index * 2] * row.charWidth - row.hx
                    width: side.marks[index * 2 + 1] * row.charWidth
                    height: line.height
                    color: side.isA ? Colours.alpha(Colours.accent, 0.42) : Colours.alpha(Colours.uranium, 0.36)
                }
            }
            Txt {
                x: -row.hx
                height: parent.height
                text: side.text
                color: side.tone === "same" ? Colours.subtext1 : Colours.bright
                font.family: Tokens.font.fixed
                font.pixelSize: Tokens.font.small
                font.weight: Font.Normal
            }
        }
    }

    // a file's title, or a note on it (binary, a mode changed)
    Rectangle {
        visible: row.heading
        anchors.fill: parent
        color: row.kind === "file" ? Colours.alpha(Colours.ion, 0.18) : "transparent"

        Txt {
            x: Tokens.t(10)
            width: parent.width - Tokens.t(20)
            height: parent.height
            elide: Text.ElideMiddle
            text: row.kind === "file" ? (row.leftText || "(none)") + "   →   " + (row.rightText || "(none)") : row.leftText
            color: row.kind === "file" ? Colours.ion : Colours.label
            font.family: Tokens.font.fixed
            font.pixelSize: Tokens.font.small
        }
    }

    // two sides
    Side {
        visible: !row.heading && !row.unified
        width: Math.floor(row.width / 2) - Tokens.t(1)
        height: parent.height
        isA: true
        no: row.leftNo
        text: row.leftText
        marks: row.leftMarks
        tone: row.kind === "same" ? "same" : row.kind === "add" ? "none" : "out"
    }
    Rectangle {
        visible: !row.heading && !row.unified
        x: Math.floor(row.width / 2) - Tokens.t(1)
        width: Tokens.t(2)
        height: parent.height
        color: Colours.edgeStrong
    }
    Side {
        visible: !row.heading && !row.unified
        x: Math.floor(row.width / 2) + Tokens.t(1)
        width: row.width - x
        height: parent.height
        isA: false
        no: row.rightNo
        text: row.rightText
        marks: row.rightMarks
        tone: row.kind === "same" ? "same" : row.kind === "del" ? "none" : "in"
    }

    // one column: a removed line or an added one, the old number before
    // the new
    Txt {
        visible: !row.heading && row.unified
        width: row.gutter - Tokens.t(8)
        height: parent.height
        horizontalAlignment: Text.AlignRight
        text: row.leftNo > 0 ? row.leftNo : ""
        color: Colours.engraving
        font.family: Tokens.font.fixed
        font.pixelSize: Tokens.font.small
    }
    Side {
        visible: !row.heading && row.unified
        x: row.gutter
        width: row.width - x
        height: parent.height
        isA: row.kind !== "add"
        no: row.rightNo
        text: row.kind === "add" ? row.rightText : row.leftText
        marks: row.kind === "add" ? row.rightMarks : row.leftMarks
        tone: row.kind === "same" ? "same" : row.kind === "add" ? "in" : "out"
    }
}
