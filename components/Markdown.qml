// components/Markdown.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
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
// out, and asks Qt's own parser rather than a pattern what is a picture;
// MarkdownBlocks (C++) cuts the text into its parts.
// A link opens only when it is http or https, or (with `paths`) a path
// known to be there (PathLinks): xdg-open's, or at its line in the
// shell's editor for a text file given one. Headings, lists, links,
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
    // make the paths in the words links, once each is known to be there
    // (absolute, ~/ and, with `folder`, relative ones; in code only a path
    // that is the whole of it)
    property bool paths: false

    // a press on words that can be selected, and a change to what is
    // selected in them (`words` is the TextEdit)
    signal tapped(TextEdit words)
    signal chosen(TextEdit words)
    // a right click on a link in `words`, at a point of them: the menu for
    // it is the host's (the assistant's LinkMenu)
    signal asked(string link, TextEdit words, point at)
    // the copy key on a block of code was clicked
    signal copied

    function u(n: real): real {
        return form ? Tokens.t(n) : Tokens.s(n);
    }

    spacing: u(8)

    // a link clicked (Files.follow says where each kind goes)
    function follow(link: string): void {
        linkTip.words = null;
        Files.follow(link);
    }
    // a right click at x, y of `words`: a link there is asked about
    function ask(words: TextEdit, at: point): void {
        const link = words.linkAt(at.x, at.y);
        if (link === "")
            return;
        linkTip.words = null;
        asked(link, words, at);
    }
    // Where in the words a height of this column is: the part, the first
    // character of the line there and how far down into that line, which
    // is the same line whatever width the words are laid out at. And back:
    // the height such a place is at. null and -1 with no words there.
    function spotAt(y: real): var {
        for (let i = 0; i < parts.count; i++) {
            const p = parts.itemAt(i);
            if (!p?.item || (y >= p.y + p.height && i < parts.count - 1))
                continue;
            const lines = p.item.lines;
            const down = lines.mapFromItem(root, 0, y).y;
            const at = lines.positionAt(0, Math.max(0, down));
            return {
                part: i,
                at: at,
                into: down - lines.positionToRectangle(at).y
            };
        }
        return null;
    }
    function heightOf(spot: var): real {
        forceLayout();
        const lines = parts.itemAt(spot.part)?.item?.lines;
        if (!lines)
            return -1;
        return lines.mapToItem(root, 0, lines.positionToRectangle(Math.min(spot.at, lines.length)).y + spot.into).y;
    }
    // what the tip over a link says: where it leads, whole
    function tipOf(link: string): string {
        const to = PathLinks.target(link);
        return to.path ? to.path + (to.line > 0 ? ":" + to.line : "") : link;
    }
    // the pointer came onto a link in `words` (or off one: ""); the
    // words' `pointer` is where it is on them
    function point(words: Item, link: string): void {
        if (link === "") {
            if (linkTip.words === words)
                linkTip.words = null;
            return;
        }
        linkTip.text = tipOf(link);
        linkTip.words = words;
    }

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

    // The parts (MarkdownBlocks, C++: each paragraph, each block of code,
    // with `html` the paragraphs a tag is open across run together) are
    // changed in place, field by field: a reply being written changes only
    // its last paragraph at each flush, and only that is cut again, so the
    // paragraphs above it keep what was made of them (their words laid
    // out, coloured and drawn) however long the reply is. With `html`, a
    // paragraph about to change or go is emptied first, so it gives back
    // what it drew of the page's pictures before any other takes.
    MarkdownBlocks {
        id: kept

        objectName: "markdownBlocks"
        text: root.text
        html: root.html
        budget: pictureBudget
    }

    // (what the page's paragraphs may draw between them, with `html`)
    PictureBudget {
        id: pictureBudget

        objectName: "pictureBudget"
    }

    Repeater {
        id: parts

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
            readonly property TextEdit lines: prose
            objectName: "replyProse"
            width: root.width
            textFormat: TextEdit.MarkdownText
            // (its words come from MarkdownInk below, never through
            // `text`: Qt's own way in takes HTML and fetches pictures)
            wrapMode: prose.part?.long ? TextEdit.WrapAnywhere : TextEdit.Wrap
            color: Zoom.ink(prose, root.ink)
            palette.link: root.elementInk.link
            font.family: root.face
            font.pixelSize: root.px
            font.weight: Font.Medium
            renderType: Zoom.renderType(prose)
            readOnly: true
            selectByMouse: true
            selectionColor: root.selection
            selectedTextColor: root.ink
            onLinkActivated: link => root.follow(link)
            readonly property point pointer: proseHover.point.position
            onHoveredLinkChanged: root.point(prose, hoveredLink)
            onSelectedTextChanged: root.chosen(prose)

            TapHandler {
                onTapped: root.tapped(prose)
            }
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: point => root.ask(prose, point.position)
            }
            HoverHandler {
                id: proseHover

                cursorShape: prose.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
            }
            MarkdownInk {
                objectName: "markdownInk"
                document: prose.textDocument
                colours: root.elementInk
                markdown: prose.part?.text ?? ""
                budget: pictureBudget
                html: root.html
                folder: root.folder
                paths: root.paths
            }
        }
    }

    // code, on glass, with a key to copy it
    Component {
        id: codePart

        Display {
            id: glass

            readonly property Item part: parent
            readonly property TextEdit lines: codeText
            width: root.width
            implicitHeight: codeText.height + padY * 2
            padX: root.u(10)
            padY: root.u(8)

            // (a block that is nothing but a path there is a link to it)
            PathLink {
                id: lone

                active: root.paths
                text: glass.part?.text ?? ""
                folder: root.folder
            }

            TextEdit {
                id: codeText

                objectName: "replyCode"
                width: parent.width - root.u(18)
                textFormat: TextEdit.RichText
                text: !glass.part ? "" : lone.href !== "" ? "<div style=\"white-space:pre-wrap\"><a href=\"" + lone.href + "\">" + Highlight.esc(glass.part.text.trim()) + "</a></div>" : Highlight.html(glass.part.text, glass.part.lang, root.codeInk)
                wrapMode: TextEdit.WrapAnywhere
                color: Zoom.ink(codeText, Colours.displayText)
                font.family: root.codeFace
                font.pixelSize: root.codePx
                renderType: Zoom.renderType(codeText)
                readOnly: true
                selectByMouse: true
                selectionColor: Colours.alpha(Colours.displayCoolant, 0.35)
                selectedTextColor: Colours.displayText
                palette.link: Colours.displayCoolant
                onLinkActivated: link => root.follow(link)
                readonly property point pointer: codeHover.point.position
                onHoveredLinkChanged: root.point(codeText, hoveredLink)
                onSelectedTextChanged: root.chosen(codeText)

                TapHandler {
                    onTapped: root.tapped(codeText)
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: point => root.ask(codeText, point.position)
                }
                HoverHandler {
                    id: codeHover

                    cursorShape: codeText.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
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
    // where the link under the pointer leads, whole (a path is often cut
    // short in the words, or relative)
    T.ToolTip {
        id: linkTip

        objectName: "linkTip"
        // the words the link is in (the tip is theirs while it is up)
        property Item words: null

        parent: words
        visible: words !== null && text !== ""
        // under the pointer's tip, clear of it (a tip under the pointer
        // takes the click meant for the link)
        x: Math.max(0, (words?.pointer.x ?? 0) - root.u(8))
        y: (words?.pointer.y ?? 0) + root.u(22)
        // (no timeout: it stays while the pointer is on the link)
        delay: 450
        padding: root.u(6)
        leftPadding: root.u(8)
        rightPadding: root.u(8)
        implicitWidth: Math.min(root.u(520), tipText.implicitWidth + leftPadding + rightPadding + 1)
        implicitHeight: tipText.implicitHeight + topPadding + bottomPadding
        // (closed by the code, never by a press: a popup that closes on one
        // takes that press, and the click on the link under it was lost)
        closePolicy: T.Popup.NoAutoClose

        contentItem: Txt {
            id: tipText

            text: linkTip.text
            color: Colours.text
            font.pixelSize: Tokens.font.tiny
            wrapMode: Text.WrapAnywhere
        }
        background: Rectangle {
            color: Colours.surfaceContainerHigh
            border.width: 1
            border.color: Colours.edgeStrong

            Rectangle {
                width: 2
                height: parent.height
                color: Colours.coolant
            }
        }
    }
}
