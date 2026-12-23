// modules/editor/VimLine.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// Vim's command line (editor.vim), under the text: the : line and the
// / and ? searches as they are typed, with the caret where the keys put
// it, and for a search how many matches the pattern has. It is drawn
// only: the keys stay with the text, and VimKeys.js edits the line
// (CodeBuffer's vimState.line says what it holds).
Item {
    id: bar

    // the CodeBuffer shown, or null
    property var buffer: null

    readonly property var line: buffer?.vimState.line ?? null
    readonly property bool search: !!line && line.type !== ":"

    implicitHeight: line ? Math.max(Tokens.t(26), text.implicitHeight + Tokens.t(8)) + Tokens.t(10) : 0
    visible: !!line
    clip: true

    Rectangle {
        anchors.fill: parent
        color: Colours.surface0
    }
    Rectangle {
        width: parent.width
        height: 1
        color: Colours.edge
    }

    Row {
        id: row

        x: Tokens.t(8)
        y: Tokens.t(5)
        height: parent.height - Tokens.t(10)
        spacing: Tokens.t(6)

        Icon {
            id: mark

            anchors.verticalCenter: parent.verticalCenter
            text: bar.search ? "search" : "terminal"
            size: Tokens.ti(15)
            color: Colours.coolant
        }
        Rectangle {
            id: field

            width: bar.width - Tokens.t(16) - mark.width - row.spacing - (count.visible ? count.width + row.spacing : 0)
            height: parent.height
            color: Colours.display
            border.width: 1
            border.color: Colours.coolant
            clip: true

            Txt {
                id: text

                objectName: "vimLineText"
                x: Tokens.t(8) - Math.max(0, caret.at - (field.width - Tokens.t(24)))
                anchors.verticalCenter: parent.verticalCenter
                text: bar.line ? bar.line.type + bar.line.text : ""
                color: Colours.displayText
                // (the caret's metrics are in text.font)
                font.family: Procedures.face
                font.pixelSize: Tokens.font.small
            }
            // where the next key goes
            Rectangle {
                id: caret

                objectName: "vimLineCaret"
                // (the font is read for the binding to follow a change of it)
                readonly property real at: (metrics.font, metrics.advanceWidth(bar.line ? bar.line.type + bar.line.text.slice(0, bar.line.at) : ""))

                x: text.x + at
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(2, Tokens.t(2))
                height: text.implicitHeight
                color: Colours.displayCoolant
            }
            FontMetrics {
                id: metrics

                font: text.font
            }
        }
        Txt {
            id: count

            anchors.verticalCenter: parent.verticalCenter
            visible: bar.search && !!bar.buffer && bar.line.text !== ""
            text: !bar.buffer ? "" : bar.buffer.doc.matchCount === 0 ? "NO MATCH" : bar.buffer.doc.matchCount + (bar.buffer.doc.matchCount === 1 ? " MATCH" : " MATCHES")
            label: true
            font.pixelSize: Tokens.font.tiny
            color: !bar.buffer || bar.buffer.doc.matchCount === 0 ? Colours.hazard : Colours.label
        }
    }
}
