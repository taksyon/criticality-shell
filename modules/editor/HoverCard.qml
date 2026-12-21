// modules/editor/HoverCard.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// What the language server says of the word under the pointer (a rest of
// 600 ms) or the cursor (Ctrl+I): its type, its documentation, and any
// fault there. Markdown is laid out as Markdown, with no HTML taken as
// HTML and no picture fetched; links aren't followed. It goes when the
// pointer moves off, on a key, or on Escape.
Item {
    id: card

    property string text: ""
    property bool markdown: false
    // the pointer is over the card itself
    readonly property bool hovered: over.hovered
    readonly property real maxWidth: Tokens.t(560)
    readonly property real maxHeight: Tokens.t(320)

    // Markdown made safe: outside code a `<` is spelt out, and a picture
    // becomes its link (the assistant's way)
    function safe(md: string): string {
        return md.split(/(```[\s\S]*?(?:```|$)|`[^`\n]*`)/).map((part, i) => i % 2 ? part : part.replace(/</g, "&lt;").replace(/!\[/g, "[")).join("");
    }

    implicitWidth: Math.min(maxWidth, body.implicitWidth + Tokens.t(24))
    implicitHeight: Math.min(maxHeight, body.height + Tokens.t(16))
    onTextChanged: flick.contentY = 0

    HoverHandler {
        id: over
    }

    CutBox {
        anchors.fill: parent
        tl: Tokens.t(6)
        br: Tokens.t(6)
        color: Colours.plateRaised
        borderColor: Colours.edgeStrong
    }

    Flickable {
        id: flick

        x: Tokens.t(12)
        y: Tokens.t(8)
        width: parent.width - Tokens.t(24)
        height: parent.height - Tokens.t(16)
        clip: true
        contentWidth: width
        contentHeight: body.height
        boundsBehavior: Flickable.StopAtBounds
        T.ScrollBar.vertical: T.ScrollBar {
            visible: size < 1
            width: Tokens.t(5)
            contentItem: Rectangle {
                implicitWidth: Tokens.t(5)
                color: Colours.edgeStrong
            }
        }

        Coast {
            target: flick
        }

        Txt {
            id: body

            width: Math.min(card.maxWidth - Tokens.t(24), implicitWidth)
            text: card.markdown ? card.safe(card.text) : card.text
            textFormat: card.markdown ? Text.MarkdownText : Text.PlainText
            wrapMode: Text.Wrap
            verticalAlignment: Text.AlignTop
            font.pixelSize: Tokens.font.small
            color: Colours.text
            linkColor: Colours.coolant
        }
    }
}
