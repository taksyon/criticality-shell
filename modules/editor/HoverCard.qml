// modules/editor/HoverCard.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// What is under the pointer (a rest on it) or the cursor (Ctrl+I, and F8 as
// it lands on a fault): the faults there first, each with its severity's
// lamp, what it says, and who says it (the source and its code); then what
// the language server says of the word, its type and documentation.
// Markdown is laid out as Markdown, with no HTML taken as HTML and no
// picture fetched; links aren't followed. Code is in the code's face
// (Procedures.face, editor.font): a fenced block, inline code, and a word
// sent as plain text (a server's signature). Long words wrap, and a long
// card scrolls. It never takes the keys. It goes when the pointer moves off, on
// a key, when the text scrolls, or on Escape.
Item {
    id: card

    property string text: ""
    property bool markdown: false
    // [{severity (1 error .. 4 hint), message, source, code}]
    property var faults: []
    // the pointer is over the card itself
    readonly property bool hovered: over.hovered
    // the most it may take (the pane gives the room there is)
    property real maxWidth: Tokens.t(560)
    property real maxHeight: Tokens.t(320)
    readonly property real textRoom: Math.max(Tokens.t(40), maxWidth - Tokens.t(24))

    // what the server says, cut where code is laid out apart: each fenced
    // block of code, and a word sent as plain text (a signature, as a
    // server sends it), is set as written in the code's face, and the
    // Markdown between as Markdown. [{code, text}]
    readonly property var parts: text === "" ? [] : markdown ? split(text) : [
        {
            code: true,
            text: text
        }
    ]

    // (the assistant's cut: a fence at the start of a line, to its end or
    // the text's)
    function split(md: string): var {
        const out = [];
        const prose = t => {
            if (t.trim() !== "")
                out.push({
                    code: false,
                    text: t.replace(/^\n+|\s+$/g, "")
                });
        };
        const fence = /(^|\n)[ \t]*```([^\n`]*)\n([\s\S]*?)(?:\n[ \t]*```[ \t]*(?=\n|$)|$)/g;
        let at = 0;
        let m;
        while ((m = fence.exec(md)) !== null) {
            prose(md.slice(at, m.index));
            if (m[3].trim() !== "")
                out.push({
                    code: true,
                    text: m[3].replace(/\s+$/, "")
                });
            at = fence.lastIndex;
        }
        prose(md.slice(at));
        return out;
    }
    // Markdown made safe: every `<` is spelt out, in code and out of it,
    // and a picture becomes its link (every run of `!` before a `[` goes:
    // taking one `!` from `!![` left a picture, which was fetched). Inline code goes in the
    // code's face, as a span of HTML (Markdown's own code is in Qt's fixed
    // font): its text spelt out as HTML, and its Markdown marks escaped so
    // that `__init__` isn't taken as bold.
    function safe(md: string): string {
        const face = Procedures.face.replace(/['"<>&;]/g, "");
        const code = c => "<span style=\"font-family:'" + face + "'\">" + c.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/([!-%'-/:=?@[-`{-~])/g, "\\$1") + "</span>";
        return md.split(/(`[^`\n]*`)/).map((part, i) => i % 2 ? code(part.slice(1, -1)) : part.replace(/</g, "&lt;").replace(/!+\[/g, "[")).join("");
    }
    function severityName(s: int): string {
        return s === 1 ? "ERROR" : s === 2 ? "WARNING" : s === 3 ? "INFO" : "HINT";
    }
    function severityGlyph(s: int): string {
        return s === 1 ? "error" : s === 2 ? "warning" : s === 3 ? "info" : "lightbulb";
    }
    function severityColour(s: int): color {
        return s === 1 ? Colours.accent : s === 2 ? Colours.hazard : s === 3 ? Colours.blue : Colours.label;
    }

    implicitWidth: Math.min(maxWidth, col.width + Tokens.t(24))
    implicitHeight: Math.min(maxHeight, col.height + Tokens.t(16))
    onTextChanged: flick.contentY = 0
    onFaultsChanged: flick.contentY = 0

    HoverHandler {
        id: over
    }

    CutBox {
        anchors.fill: parent
        tl: Tokens.t(6)
        br: Tokens.t(6)
        color: Colours.plateRaised
        // (a fault's card wears the worst one's colour)
        borderColor: card.faults.length > 0 ? Colours.alpha(card.severityColour(Math.min(...card.faults.map(f => f.severity))), 0.7) : Colours.edgeStrong
    }

    Flickable {
        id: flick

        x: Tokens.t(12)
        y: Tokens.t(8)
        width: parent.width - Tokens.t(24)
        height: parent.height - Tokens.t(16)
        clip: true
        contentWidth: width
        contentHeight: col.height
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

        Column {
            id: col

            // as wide as its widest line, up to the room
            width: Math.min(card.textRoom, Math.max(body.visible ? body.wide : 0, faultsWide.width))
            spacing: Tokens.t(8)

            // (the faults' own widest, measured apart from `col` so its
            // width doesn't go round through them)
            Item {
                id: faultsWide

                width: {
                    let w = 0;
                    for (let i = 0; i < faultRows.count; i++)
                        w = Math.max(w, faultRows.itemAt(i)?.wide ?? 0);
                    return w;
                }
                height: 0
                visible: false
            }

            Repeater {
                id: faultRows

                model: card.faults

                Item {
                    id: fault

                    required property var modelData
                    readonly property color tone: card.severityColour(modelData.severity)
                    // what it would take on one line
                    readonly property real wide: lamp.width + Tokens.t(8) + Math.max(say.implicitWidth, who.implicitWidth)

                    objectName: "fault"
                    width: col.width
                    height: Math.max(lamp.height, words.height)

                    Icon {
                        id: lamp

                        text: card.severityGlyph(fault.modelData.severity)
                        fill: 1
                        size: Tokens.ti(15)
                        color: fault.tone
                    }
                    Column {
                        id: words

                        x: lamp.width + Tokens.t(8)
                        width: Math.max(0, parent.width - x)
                        spacing: Tokens.t(2)

                        Txt {
                            id: say

                            width: parent.width
                            text: fault.modelData.message
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            verticalAlignment: Text.AlignTop
                            font.pixelSize: Tokens.font.small
                            color: Colours.bright
                        }
                        Txt {
                            id: who

                            width: parent.width
                            text: card.severityName(fault.modelData.severity) + (fault.modelData.source ? " · " + fault.modelData.source : "") + (fault.modelData.code ? " · " + fault.modelData.code : "")
                            textFormat: Text.PlainText
                            label: true
                            // (a code is read as its server wrote it)
                            font.capitalization: Font.MixedCase
                            wrapMode: Text.Wrap
                            font.pixelSize: Tokens.font.tiny
                            color: fault.tone
                        }
                    }
                }
            }
            Rectangle {
                visible: card.faults.length > 0 && body.visible
                width: col.width
                height: 1
                color: Colours.edge
            }
            Column {
                id: body

                // the widest part on one line
                readonly property real wide: {
                    let w = 0;
                    for (let i = 0; i < bodyParts.count; i++)
                        w = Math.max(w, bodyParts.itemAt(i)?.wide ?? 0);
                    return w;
                }

                visible: card.text !== ""
                width: col.width
                spacing: Tokens.t(6)

                Repeater {
                    id: bodyParts

                    model: card.parts

                    Txt {
                        id: part

                        required property var modelData
                        // what it would take on one line (measured apart, so
                        // that its width doesn't go round through `col`)
                        readonly property real wide: natural.implicitWidth

                        objectName: modelData.code ? "wordCode" : "word"
                        width: body.width
                        text: modelData.code ? modelData.text : card.safe(modelData.text)
                        textFormat: modelData.code ? Text.PlainText : Text.MarkdownText
                        wrapMode: Text.Wrap
                        verticalAlignment: Text.AlignTop
                        font.family: modelData.code ? Procedures.face : Tokens.font.mono
                        font.pixelSize: Tokens.font.small
                        color: Colours.text
                        linkColor: Colours.coolant

                        Txt {
                            id: natural

                            visible: false
                            text: part.text
                            textFormat: part.textFormat
                            font: part.font
                        }
                    }
                }
            }
        }
    }
}
