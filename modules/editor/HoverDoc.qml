// modules/editor/HoverDoc.qml
pragma ComponentBehavior: Bound

import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components
import "../../components/Highlight.js" as Highlight
import "DocLinks.js" as DocLinks

// What a word is, on the hover card: Markdown laid out to be read in a
// small place. How it is written comes on the display glass in the code's
// face (Procedures.face, editor.font) and the text's own inks, as does
// every block of code; the words between are set in the panel's font, their
// code in the code's. No HTML is taken as HTML and no picture is fetched
// (MarkdownInk); a link clicked is handed on (`followed`). Links are those
// of the Markdown, the web addresses in its words and its code, and the paths
// in its words that are there, relative ones from `folder`. It is as wide as
// its widest line would be (`wide`), for the card to size itself by.
Column {
    id: doc

    property string text: ""
    // else it is code, as a server sends a bare signature
    property bool markdown: true
    // what a block that names no language is written in
    property string lang: ""
    // the folder of the file it is about
    property string folder: ""
    // the editor's inks (EditorPane.ink)
    property var ink: ({})
    // the widest part, each on one line
    readonly property real wide: {
        let w = 0;
        for (let i = 0; i < parts.count; i++)
            w = Math.max(w, parts.itemAt(i)?.wide ?? 0);
        return w;
    }

    signal followed(string link)

    // whether a link leads anywhere (EditorPane.followDoc): one a server
    // made for an editor of its own (command:, vscode:) does not
    function leads(link: string): bool {
        return /^(https?|file):/i.test(link);
    }

    readonly property var elements: ({
            strong: String(Colours.bright),
            emphasis: String(Colours.lavender),
            link: String(Colours.sky),
            code: String(Colours.uranium),
            quote: String(Colours.label),
            bullet: String(Colours.hazard),
            number: String(Colours.hazard),
            table: String(Colours.teal)
        })

    spacing: Tokens.t(7)

    MarkdownBlocks {
        id: blocks

        text: doc.text === "" ? "" : doc.markdown ? doc.text : "```" + doc.lang + "\n" + doc.text.replace(/```/g, "'''") + "\n```"
    }

    Repeater {
        id: parts

        model: blocks

        Loader {
            id: part

            required property bool code
            required property string text
            required property string lang
            required property bool long
            readonly property real wide: item?.wide ?? 0

            width: doc.width
            sourceComponent: code ? codePart : prosePart
        }
    }

    Component {
        id: prosePart

        TextEdit {
            id: prose

            readonly property Item part: parent
            readonly property real wide: Math.ceil(implicitWidth)

            objectName: "word"
            width: doc.width
            textFormat: TextEdit.MarkdownText
            // (its words come from MarkdownInk, never through `text`)
            wrapMode: prose.part?.long ? TextEdit.WrapAnywhere : TextEdit.Wrap
            readOnly: true
            activeFocusOnPress: false
            selectByMouse: false
            color: Zoom.ink(prose, Colours.text)
            font.family: Tokens.font.mono
            font.pixelSize: Tokens.font.small
            renderType: Zoom.renderType(prose)
            onLinkActivated: link => doc.followed(link)

            HoverHandler {
                cursorShape: doc.leads(prose.hoveredLink) ? Qt.PointingHandCursor : Qt.ArrowCursor
            }
            MarkdownInk {
                objectName: "markdownInk"
                document: prose.textDocument
                colours: doc.elements
                codeFace: Procedures.face
                paths: true
                folder: doc.folder
                markdown: DocLinks.coded(prose.part?.text ?? "")
            }
        }
    }
    Component {
        id: codePart

        Display {
            id: glass

            readonly property Item part: parent
            readonly property string written: glass.part?.text ?? ""
            // (measured apart, so that its width does not go round through
            // the card's)
            readonly property real wide: Math.ceil(natural.implicitWidth) + padX * 2

            width: doc.width
            implicitHeight: words.height + padY * 2
            padX: Tokens.t(8)
            padY: Tokens.t(5)
            cut: Tokens.t(4)

            Text {
                id: words

                readonly property real wide: natural.implicitWidth
                readonly property string written: glass.written
                readonly property var cut: DocLinks.split(glass.written)

                objectName: "wordCode"
                width: parent.width
                textFormat: Text.RichText
                text: DocLinks.join(Highlight.html(cut.text, glass.part?.lang || doc.lang, doc.ink), cut.links, String(Colours.displayCoolant))
                wrapMode: Text.Wrap
                font.family: Procedures.face
                font.pixelSize: Tokens.font.small
                color: Colours.displayText
                renderType: Zoom.renderType(words)
                onLinkActivated: link => doc.followed(link)

                HoverHandler {
                    cursorShape: doc.leads(words.hoveredLink) ? Qt.PointingHandCursor : Qt.ArrowCursor
                }
            }
            Txt {
                id: natural

                visible: false
                text: glass.written.replace(/\t/g, "    ")
                textFormat: Text.PlainText
                font: words.font
            }
        }
    }
}
