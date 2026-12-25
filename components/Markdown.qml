// components/Markdown.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Criticality
import qs.config
import qs.services
import "Highlight.js" as Highlight

// Markdown laid out to be read: the assistant's replies, the document
// reader's pages and the shift log's notes. Cut where it is laid out apart: each paragraph (Text
// gives Markdown's no room between them), and each fenced block of code,
// which goes on the display glass as written, in the colours of the
// language its fence names (Highlight.js), with a key to copy it. No
// HTML is taken as HTML, and a picture becomes its link, so nothing is
// fetched from wherever the text says: MarkdownInk (C++) lays the words
// out, and asks Qt's own parser rather than a pattern what is a picture.
// A link opens only when it is http or https. Headings, lists, links,
// quotes, tables, inline code, strong and emphasised words each take a
// colour of their own (assistant.markdown, MarkdownInk). With `html`
// (the document reader: a file the user opened) the common inline HTML of
// a Markdown file is taken as what it means and pictures are drawn from
// files on this machine, still never fetched (MarkdownHtml).
Column {
    id: root

    // the Markdown
    property string text: ""
    property string face: Tokens.font.mono
    property int px: Tokens.font.body
    property string codeFace: Tokens.font.mono
    property int codePx: Tokens.font.small
    // the colour of the words, and of what is selected
    property color ink: Colours.text
    property color selection: Colours.alpha(Colours.coolant, 0.35)
    // sizes as a form window's (Tokens.t, the text size: the shift log's
    // notes) or the frame's (Tokens.s: the assistant, the reader)
    property bool form: false
    // take inline HTML as HTML, and draw pictures from files on this
    // machine: from `folder` when their path is relative
    property bool html: false
    property string folder: ""

    // a press on words that can be selected, and a change to what is
    // selected in them (`words` is the TextEdit)
    signal tapped(TextEdit words)
    signal chosen(TextEdit words)
    // the copy key on a block of code was clicked
    signal copied

    function u(n: real): real {
        return form ? Tokens.t(n) : Tokens.s(n);
    }

    spacing: u(8)

    // the code's colours, on the display glass (dark in every scheme, so
    // the light schemes' darker inks give way to brighter ones there)
    readonly property var codeInk: ({
            text: String(Colours.displayText),
            keyword: String(Colours.isLight ? "#c99bff" : Colours.mauve),
            string: String(Colours.displayUranium),
            number: String(Colours.isLight ? "#ffa66b" : Colours.peach),
            comment: String(Colours.displayLabel),
            fn: String(Colours.isLight ? "#7cb4ff" : Colours.blue),
            type: String(Colours.displayHazard),
            key: String(Colours.displayCoolant),
            add: String(Colours.displayUranium),
            del: String(Colours.displayAccent),
            meta: String(Colours.isLight ? "#ff8fc7" : Colours.pink)
        })

    // The colour of each element: the setting's (a #rrggbb or a name of
    // the scheme's), or the scheme's own pick. Picked to read as a
    // console: cyan, magenta and amber headings, green code, amber list
    // marks, the body left in the plate's ink so it reads as before.
    // What is neither (half typed in the settings, or a word that is
    // something else of Colours) is the scheme's own pick too: taken as
    // given it would be no colour, which draws black.
    function tone(set: string, own: color): color {
        const v = String(set ?? "").trim();
        if (/^#([0-9a-f]{3}|[0-9a-f]{6})$/i.test(v))
            return v;
        const c = /^[a-z]\w*$/i.test(v) ? Colours[v] : undefined;
        return c !== undefined && c !== null && typeof c === "object" && c.r !== undefined ? c : own;
    }
    readonly property var elementInk: {
        const m = Config.assistant.markdown;
        return {
            heading1: String(tone(m.heading1, Colours.coolant)),
            heading2: String(tone(m.heading2, Colours.pink)),
            heading3: String(tone(m.heading3, Colours.hazard)),
            strong: String(tone(m.strong, Colours.bright)),
            emphasis: String(tone(m.emphasis, Colours.lavender)),
            link: String(tone(m.link, Colours.sky)),
            code: String(tone(m.code, Colours.uranium)),
            quote: String(tone(m.quote, Colours.label)),
            bullet: String(tone(m.bullet, Colours.hazard)),
            number: String(tone(m.number, Colours.hazard)),
            table: String(tone(m.table, Colours.teal))
        };
    }

    // Whether `t` holds a run of that many letters with no space in it.
    // Qt's word wrap (Wrap: at a word's edge, else anywhere) looks for the
    // edge across the whole run for every line it lays out, so one run of
    // 20,000 letters (a key, a blob, a line of minified code) stopped the
    // shell for a second, and of 50,000 for twelve: such a paragraph is
    // wrapped anywhere instead, which is what its long run got anyway.
    function unbroken(t: string, most: int): bool {
        let run = 0;
        for (let i = 0; i < t.length; i++) {
            const c = t.charCodeAt(i);
            if (c === 32 || c === 10 || c === 9 || c === 13) {
                run = 0;
            } else if (++run >= most) {
                return true;
            }
        }
        return false;
    }

    // With `html`, paragraphs as they are laid out: one an HTML comment,
    // a <div>, <p>, <center> or <table> is open at runs on into the next
    // (MarkdownInk reads tags one paragraph at a time), and one of only
    // comments and the tags round a block (a lone </details>) is none.
    // Only a count of tags, never a guard: what is code is still the
    // parser's to say. Tags in inline code are not counted (`<div>` in a
    // sentence about HTML opens nothing): a run of backticks to the next
    // run as long, as Markdown has it.
    function held(paras: var): var {
        const out = [];
        let run = "";
        let bare = "";
        const count = (t, re) => (t.match(re) || []).length;
        const code = /(^|[^`])(`+)(?!`)([\s\S]*?[^`])\2(?!`)/g;
        for (const p of paras) {
            const b = p.replace(code, "$1");
            bare = run === "" ? b : bare + "\n\n" + b;
            run = run === "" ? p : run + "\n\n" + p;
            const opened = bare.lastIndexOf("<!--") > bare.lastIndexOf("-->") || count(bare, /<(div|p|center|table)(\s[^>]*)?>/gi) > count(bare, /<\/(div|p|center|table)\s*>/gi);
            if (opened)
                continue;
            if (!/^\s*((<!--[\s\S]*?-->|<\/?(details|div|p|center|picture)(\s[^>]*)?>)\s*)*$/i.test(run))
                out.push(run);
            run = "";
        }
        if (run !== "")
            out.push(run);
        return out;
    }

    // [{code, text, lang, long}]
    function parts(md: string): var {
        const out = [];
        const prose = t => {
            for (const p of root.html ? root.held(t.split(/\n[ \t]*\n/)) : t.split(/\n[ \t]*\n/))
                if (p.trim() !== "")
                    out.push({
                        code: false,
                        text: p.replace(/^\n+|\s+$/g, ""),
                        lang: "",
                        long: root.unbroken(p, 1000)
                    });
        };
        // a fence at the start of a line, to its end or the text's so far
        const fence = /(^|\n)[ \t]*```([^\n`]*)\n([\s\S]*?)(?:\n[ \t]*```[ \t]*(?=\n|$)|$)/g;
        let at = 0;
        let m;
        while ((m = fence.exec(md)) !== null) {
            prose(md.slice(at, m.index));
            out.push({
                code: true,
                text: m[3],
                lang: m[2].trim(),
                long: false
            });
            at = fence.lastIndex;
        }
        prose(md.slice(at));
        return out;
    }

    // The parts are kept in a model changed in place, field by field: a
    // reply being written changes only its last paragraph at each flush,
    // and a fresh list would make every paragraph above it again (its
    // words laid out, coloured and drawn anew) ten times a second.
    //
    // With `html`, a paragraph about to change or go is emptied first, so
    // it gives back what it drew of the page's pictures before any other
    // takes; and once some were refused, every paragraph from the first
    // change on is laid out again, so the room goes to the first ones.
    // What nothing refused before may refuse now (an earlier paragraph
    // grown while a later one kept its share): then the paragraphs from
    // the first change are laid out once more, in order.
    function refresh(): void {
        const now = parts(text);
        const empty = (from, all) => {
            for (let i = from; i < kept.count; i++) {
                const was = kept.get(i);
                const p = now[i];
                if (!was.code && (all || !p || p.code || was.text !== p.text))
                    kept.setProperty(i, "text", "");
            }
        };
        const fill = () => {
            for (let i = 0; i < now.length; i++) {
                const p = now[i];
                if (i >= kept.count) {
                    kept.append(p);
                    continue;
                }
                const was = kept.get(i);
                // (the kind first: a part turned to code is made again as
                // code, not filled in as prose a moment)
                if (was.code !== p.code) {
                    kept.set(i, p);
                    continue;
                }
                for (const k of ["text", "lang", "long"])
                    if (was[k] !== p[k])
                        kept.setProperty(i, k, p[k]);
            }
            if (kept.count > now.length)
                kept.remove(now.length, kept.count - now.length);
        };
        let first = 0;
        const all = pictureBudget.refused > 0;
        if (html) {
            while (first < kept.count && first < now.length && kept.get(first).code === now[first].code && kept.get(first).text === now[first].text)
                first++;
            empty(first, all);
        }
        fill();
        if (html && !all && pictureBudget.refused > 0) {
            empty(first, true);
            fill();
        }
    }
    onTextChanged: refresh()
    onHtmlChanged: refresh()
    Component.onCompleted: refresh()

    ListModel {
        id: kept
    }

    // (what the page's paragraphs may draw between them, with `html`)
    PictureBudget {
        id: pictureBudget

        objectName: "pictureBudget"
    }

    Repeater {
        model: kept

        // one branch made per part: prose, or code on its glass
        Loader {
            id: part

            required property bool code
            required property string text
            required property string lang
            required property bool long

            width: root.width
            sourceComponent: code ? codePart : prosePart
        }
    }

    Component {
        id: prosePart

        TextEdit {
            id: prose

            // (the Loader the part is in, for its fields)
            readonly property Item part: parent
            objectName: "replyProse"
            width: root.width
            textFormat: TextEdit.MarkdownText
            // (its words come from MarkdownInk below, never through
            // `text`: Qt's own way in takes HTML and fetches pictures)
            wrapMode: prose.part?.long ? TextEdit.WrapAnywhere : TextEdit.Wrap
            color: root.ink
            palette.link: root.elementInk.link
            font.family: root.face
            font.pixelSize: root.px
            font.weight: Font.Medium
            renderType: TextEdit.NativeRendering
            readOnly: true
            selectByMouse: true
            selectionColor: root.selection
            selectedTextColor: root.ink
            onLinkActivated: link => {
                if (/^https?:\/\//i.test(link))
                    Qt.openUrlExternally(link);
            }
            onSelectedTextChanged: root.chosen(prose)

            TapHandler {
                onTapped: root.tapped(prose)
            }
            HoverHandler {
                enabled: prose.hoveredLink !== ""
                cursorShape: Qt.PointingHandCursor
            }
            MarkdownInk {
                objectName: "markdownInk"
                document: prose.textDocument
                colours: root.elementInk
                markdown: prose.part?.text ?? ""
                budget: pictureBudget
                html: root.html
                folder: root.folder
            }
        }
    }

    // code, on glass, with a key to copy it
    Component {
        id: codePart

        Display {
            id: glass

            readonly property Item part: parent
            width: root.width
            implicitHeight: codeText.height + padY * 2
            padX: root.u(10)
            padY: root.u(8)

            TextEdit {
                id: codeText

                objectName: "replyCode"
                width: parent.width - root.u(18)
                textFormat: TextEdit.RichText
                text: glass.part ? Highlight.html(glass.part.text, glass.part.lang, root.codeInk) : ""
                wrapMode: TextEdit.WrapAnywhere
                color: Colours.displayText
                font.family: root.codeFace
                font.pixelSize: root.codePx
                renderType: TextEdit.NativeRendering
                readOnly: true
                selectByMouse: true
                selectionColor: Colours.alpha(Colours.displayCoolant, 0.35)
                selectedTextColor: Colours.displayText
                onSelectedTextChanged: root.chosen(codeText)

                TapHandler {
                    onTapped: root.tapped(codeText)
                }
            }
            Icon {
                objectName: "codeCopy"
                anchors.right: parent.right
                text: codeCopied.running ? "check" : "content_copy"
                size: 12
                color: codeCopy.containsMouse ? Colours.displayText : Colours.displayLabel

                MouseArea {
                    id: codeCopy

                    anchors.fill: parent
                    anchors.margins: -root.u(5)
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Sounds.play("copy");
                        Quickshell.execDetached(["wl-copy", "--", glass.part?.text ?? ""]);
                        codeCopied.restart();
                        root.copied();
                    }
                }
                Timer {
                    id: codeCopied

                    interval: 1200
                }
            }
        }
    }
}
