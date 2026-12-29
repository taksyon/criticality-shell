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
//
// The pointer resting on a word of its code asks what that is (`rested`):
// HoverStack brings a card for it.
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
    // `word`: {code, pos, lang, kind, plain} as CodeWithin takes it, and
    // where it stands: `item`, a rectangle in that
    signal rested(var word, Item item, rect at)

    // The pointer resting on a piece of text (as CodeBuffer's: only a move
    // counts, and a scroll under a pointer that lies still is none)
    component Rest: HoverHandler {
        id: rest

        property point last: Qt.point(-1, -1)
        readonly property Timer dwell: Timer {
            interval: 600
            onTriggered: rest.settled(rest.point.position)
        }

        signal settled(point at)

        onPointChanged: {
            const at = point.scenePosition;
            if (!hovered || at.x === last.x && at.y === last.y)
                return;
            last = at;
            dwell.restart();
        }
        onHoveredChanged: if (!hovered) {
            dwell.stop();
            last = Qt.point(-1, -1);
        }
    }
    // the character of `edit` that is under a point, -1 for none
    function under(edit: TextEdit, at: point): int {
        const pos = edit.positionAt(at.x, at.y);
        // (positionAt gives the nearest gap between characters)
        for (const p of [pos, pos - 1]) {
            if (p < 0 || p >= edit.length)
                continue;
            const r = edit.positionToRectangle(p), next = edit.positionToRectangle(p + 1);
            if (at.y >= r.y && at.y <= r.y + r.height && at.x >= r.x && (next.y !== r.y || at.x < next.x))
                return next.y === r.y ? p : -1;
        }
        return -1;
    }
    // it rests on `at` of `edit`: the word there, `code` being the text from
    // `start` on that is code
    function restOn(edit: TextEdit, at: int, code: string, start: int, lang: string, kind: string): void {
        // (as VimKeys' words: Qt's engine matches nothing by \p{L})
        const word = /[\w$\u00c0-\uffff]/;
        let from = at - start, to = from;
        if (from < 0 || !word.test(code[from] ?? ""))
            return;
        while (from > 0 && word.test(code[from - 1]))
            from--;
        while (to < code.length && word.test(code[to]))
            to++;
        const a = edit.positionToRectangle(start + from), z = edit.positionToRectangle(start + to);
        doc.rested({
            code: code,
            pos: at - start,
            lang: lang,
            kind: kind,
            plain: !doc.markdown
        }, edit, Qt.rect(a.x, a.y, z.y === a.y ? z.x - a.x : edit.width - a.x, a.height));
    }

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
            required property int index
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

            Rest {
                cursorShape: doc.leads(prose.hoveredLink) ? Qt.PointingHandCursor : Qt.ArrowCursor
                onSettled: at => {
                    const pos = doc.under(prose, at);
                    const code = pos < 0 ? null : ink.codeAt(pos);
                    if (code?.text)
                        doc.restOn(prose, pos, code.text, code.start, doc.lang, "inline");
                }
            }
            MarkdownInk {
                id: ink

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

            // (a TextEdit, which knows the letter under the pointer)
            TextEdit {
                id: words

                readonly property real wide: natural.implicitWidth
                readonly property string written: glass.written
                readonly property var cut: DocLinks.split(glass.written)

                objectName: "wordCode"
                width: parent.width
                textFormat: TextEdit.RichText
                text: DocLinks.join(Highlight.html(cut.text, glass.part?.lang || doc.lang, doc.ink), cut.links, String(Colours.displayCoolant))
                wrapMode: TextEdit.Wrap
                readOnly: true
                activeFocusOnPress: false
                selectByMouse: false
                font.family: Procedures.face
                font.pixelSize: Tokens.font.small
                color: Zoom.ink(words, Colours.displayText)
                renderType: Zoom.renderType(words)
                onLinkActivated: link => doc.followed(link)

                Rest {
                    cursorShape: doc.leads(words.hoveredLink) ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onSettled: at => {
                        const pos = doc.under(words, at), first = glass.part?.index === 0;
                        // (further down, a block that names no language may
                        // be a program's output)
                        const lang = glass.part?.lang || (first ? doc.lang : "");
                        // (its line breaks are the document's own, at which
                        // no comment would end)
                        const code = words.getText(0, words.length).replace(/[\u2028\u2029]/g, "\n").replace(/\u00a0/g, " ");
                        if (pos >= 0 && lang !== "")
                            doc.restOn(words, pos, code, 0, lang, first ? "head" : "block");
                    }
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
