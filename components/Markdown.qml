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
// One selection runs over all of it, from any part to any other, though each
// part is a TextEdit of its own: the mouse is read here (Picker) and each
// part told what of it is selected. Ctrl+C copies it as plain text, Ctrl+A
// takes the whole.
// The boxes of a task list ("- [ ] ") are pressed to tick them. The host is
// told which, and writes it into the text where that is the user's to change
// (`keeps`, MarkdownTasks); else the tick is for the eye alone.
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

    // what of it is selected, as plain text: the parts' own with a line
    // between them ("": nothing). Only read it; deselect() lets go of it.
    property string selectedText: ""
    // the view it scrolls in, for a selection dragged past its top or its
    // end to bring more of this into it: a Flickable, or one with a
    // nudge(by) of its own
    property Flickable scroller: null

    // a click on the words, and a change to what is selected in them
    // (`words` is this)
    signal tapped(Item words)
    signal chosen(Item words)
    // a right click on a link in `words`, at a point of them: the menu for
    // it is the host's (the assistant's LinkMenu)
    signal asked(string link, TextEdit words, point at)
    // the copy key on a block of code was clicked
    signal copied

    // A box of a task list was pressed: which, counted from 0 down the whole
    // text, and what it is now.
    signal ticked(int box, bool on)
    // The host keeps what is pressed: it gives the text with that box ticked
    //   onTicked: (box, on) => note = MarkdownTasks.toggled(note, box, on)
    // (with `html` a fourth argument, true), or gives `ticks` back with it.
    // Without, `ticks` are for the eye: here until the text is another.
    property bool keeps: false
    // boxes shown otherwise than the text says: {box: on}
    property var ticks: ({})

    onTextChanged: if (!keeps && Object.keys(ticks).length > 0)
        ticks = ({})

    // the number of box `k` of some words down the whole text
    function boxNumber(words: TextEdit, k: int): int {
        let n = k;
        for (let i = 0; i < parts.count && wordsOf(i) !== words; i++)
            n += wordsOf(i)?.tasks?.length ?? 0;
        return n;
    }
    function tick(box: int, on: bool): void {
        Sounds.play("tick");
        if (!keeps)
            ticks = Object.assign({}, ticks, {
                [box]: on
            });
        ticked(box, on);
    }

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
    // ---- selecting ----

    // where the mouse took hold: the part, and the stretch of it that stays
    // selected however the drag goes (a word or a paragraph where it was
    // clicked twice or three times, else nothing), `by` which it goes on
    property var hold: null
    // the pointer in the window while a button is down on the words, else null
    property var grip: null
    // it has moved further than a click does
    property bool dragged: false
    // the last press, to count clicks by: {words, x, y, at, n}
    property var pressed: null
    // the parts are being told what is selected in them
    property bool telling: false

    // (a part's TextEdit, or null)
    function wordsOf(i: int): Item {
        return parts.itemAt(i)?.item?.lines ?? null;
    }
    function partOf(words: TextEdit): int {
        for (let i = 0; i < parts.count; i++)
            if (wordsOf(i) === words)
                return i;
        return -1;
    }
    // the place in the words nearest a point of this: {part, at}
    function placeAt(p: point): var {
        let i = -1;
        for (let k = 0; k < parts.count; k++) {
            if (!wordsOf(k))
                continue;
            i = k;
            const part = parts.itemAt(k);
            if (p.y < part.y + part.height)
                break;
        }
        if (i < 0)
            return null;
        const words = wordsOf(i);
        const at = words.mapFromItem(root, p.x, p.y);
        return {
            part: i,
            at: at.y < 0 ? 0 : at.y >= words.height ? words.length : words.positionAt(at.x, at.y)
        };
    }
    // the word or the paragraph at a place in some words, or the place
    function stretch(words: TextEdit, at: int, by: string): var {
        if (by === "word") {
            words.cursorPosition = at;
            words.selectWord();
            return {
                from: words.selectionStart,
                to: words.selectionEnd
            };
        }
        if (by === "")
            return {
                from: at,
                to: at
            };
        const all = words.getText(0, words.length);
        const next = all.slice(at).search(/[\n\u2029]/);
        return {
            from: Math.max(all.lastIndexOf("\u2029", at - 1), all.lastIndexOf("\n", at - 1)) + 1,
            to: next < 0 ? words.length : at + next
        };
    }
    // Select from one place to another, whole parts between them.
    function select(from: var, to: var): void {
        telling = true;
        for (let i = 0; i < parts.count; i++) {
            const words = wordsOf(i);
            if (!words)
                continue;
            if (i >= from.part && i <= to.part)
                words.select(i === from.part ? Math.min(from.at, words.length) : 0, i === to.part ? Math.min(to.at, words.length) : words.length);
            else if (words.selectedText !== "")
                words.deselect();
        }
        telling = false;
        gather();
    }
    function selectAll(): void {
        select({
            part: 0,
            at: 0
        }, {
            part: parts.count - 1,
            at: Infinity
        });
    }
    function deselect(): void {
        select({
            part: 0,
            at: 0
        }, {
            part: -1,
            at: 0
        });
    }
    // from what was taken hold of to where the pointer is
    function reachTo(p: point): void {
        const to = placeAt(p);
        if (hold === null || to === null)
            return;
        telling = true;
        const s = stretch(wordsOf(to.part), to.at, hold.by);
        telling = false;
        const before = to.part < hold.part || (to.part === hold.part && s.from < hold.from);
        const after = to.part > hold.part || (to.part === hold.part && s.to > hold.to);
        select({
            part: before ? to.part : hold.part,
            at: before ? s.from : hold.from
        }, {
            part: after ? to.part : hold.part,
            at: after ? s.to : hold.to
        });
    }
    // What the parts have selected, as words: a paragraph's end inside one
    // is U+2029, a line's U+2028, and Markdown's hard spaces are spaces.
    function gather(): void {
        const said = [];
        for (let i = 0; i < parts.count; i++) {
            const t = wordsOf(i)?.selectedText ?? "";
            if (t !== "")
                said.push(t.replace(/[\u2028\u2029]/g, "\n").replace(/\u00a0/g, " ").replace(/\ufffc/g, ""));
        }
        const all = said.join("\n\n");
        if (all === selectedText)
            return;
        selectedText = all;
        chosen(root);
    }
    // One part's selection changed by itself (its words written on, the
    // keyboard gone elsewhere, a selection made in it alone): the others let
    // go of theirs, so there is never half of one left standing.
    function changed(words: TextEdit): void {
        if (telling)
            return;
        telling = true;
        for (let i = 0; i < parts.count; i++) {
            const other = wordsOf(i);
            if (other && other !== words && other.selectedText !== "")
                other.deselect();
        }
        telling = false;
        gather();
    }
    // where the selection begins and ends in another item: the left and top
    // of its first letter and the foot of its last, or null
    function spanIn(item: Item): var {
        let first = null, last = null;
        for (let i = 0; i < parts.count; i++) {
            const words = wordsOf(i);
            if (words && words.selectedText !== "") {
                first = first ?? words;
                last = words;
            }
        }
        if (first === null)
            return null;
        const a = first.positionToRectangle(first.selectionStart), b = last.positionToRectangle(last.selectionEnd);
        const p = first.mapToItem(item, a.x, a.y), q = last.mapToItem(item, b.x, b.y + b.height);
        return {
            x: p.x,
            top: p.y,
            bottom: q.y
        };
    }

    // the mouse on some words (Picker)
    function press(words: TextEdit, m: var): void {
        const at = Date.now();
        const again = pressed !== null && pressed.words === words && at - pressed.at < Application.styleHints.mouseDoubleClickInterval && Math.abs(pressed.x - m.x) + Math.abs(pressed.y - m.y) < u(6);
        pressed = {
            words: words,
            x: m.x,
            y: m.y,
            at: at,
            n: again ? pressed.n % 3 + 1 : 1
        };
        dragged = false;
        grip = words.mapToItem(null, m.x, m.y);
        // (Shift: on from where the selection there is was begun. Asked
        // before the keyboard moves: a part it leaves lets go of all of it)
        const on = (m.modifiers & Qt.ShiftModifier) && hold !== null && selectedText !== "";
        words.forceActiveFocus(Qt.MouseFocusReason);
        if (!on) {
            const by = ["", "word", "paragraph"][pressed.n - 1];
            const part = partOf(words);
            telling = true;
            const s = stretch(words, words.positionAt(m.x, m.y), by);
            telling = false;
            hold = {
                part: part,
                from: s.from,
                to: s.to,
                by: by
            };
        }
        reachTo(words.mapToItem(root, m.x, m.y));
    }
    function drag(words: TextEdit, m: var): void {
        if (grip === null)
            return;
        grip = words.mapToItem(null, m.x, m.y);
        if (Math.abs(m.x - pressed.x) + Math.abs(m.y - pressed.y) > Application.styleHints.startDragDistance)
            dragged = true;
        reachTo(words.mapToItem(root, m.x, m.y));
    }
    function release(words: TextEdit, m: var): void {
        if (grip === null)
            return;
        grip = null;
        if (selectedText !== "") {
            // (what a middle click pastes)
            Quickshell.execDetached(["wl-copy", "--primary", "--", selectedText]);
            // (taken hold of right at a part's end: the keyboard to one that
            // has some of it, which lets go of it all as it loses it)
            for (let i = 0; i < parts.count && words.selectedText === ""; i++)
                if (wordsOf(i)?.selectedText) {
                    wordsOf(i).forceActiveFocus(Qt.MouseFocusReason);
                    break;
                }
        }
        if (dragged)
            return;
        const link = selectedText === "" ? words.linkAt(m.x, m.y) : "";
        tapped(root);
        if (link !== "")
            follow(link);
    }
    // the keys of words that have the keyboard
    function key(event: var): void {
        if (event.matches(StandardKey.SelectAll))
            selectAll();
        else if (event.matches(StandardKey.Copy) && selectedText !== "")
            Quickshell.execDetached(["wl-copy", "--", selectedText]);
        else
            return;
        event.accepted = true;
    }
    // While it is dragged: more of this brought into the view with the
    // pointer over its top or under its end, no further than there is any,
    // and the selection kept to the pointer as the words move under it (the
    // wheel turned meanwhile).
    Timer {
        interval: 33
        repeat: true
        running: root.dragged && root.grip !== null
        onTriggered: {
            const v = root.scroller;
            if (v) {
                const y = v.mapFromItem(null, root.grip.x, root.grip.y).y;
                const over = y < 0 ? y : Math.max(0, y - v.height);
                const top = root.mapToItem(v, 0, 0).y;
                const left = over < 0 ? Math.max(0, -top) : Math.max(0, top + root.height - v.height);
                const by = Math.sign(over) * Math.min(left, root.u(40), Math.abs(over) / 3 + root.u(2));
                if (by !== 0 && typeof v.nudge === "function")
                    v.nudge(by);
                else if (by !== 0)
                    v.contentY = Math.max(v.originY, Math.min(v.originY + v.contentHeight - v.height, v.contentY + by));
            }
            root.reachTo(root.mapFromItem(null, root.grip.x, root.grip.y));
        }
    }

    // The mouse on a part's words. A finger scrolls what they are in, as it
    // does from any other place.
    component Picker: MouseArea {
        id: picker

        required property Item its
        readonly property TextEdit words: parent as TextEdit

        anchors.fill: parent
        onPressed: m => {
            preventStealing = m.source === Qt.MouseEventNotSynthesized;
            its.press(words, m);
        }
        onPositionChanged: m => {
            if (preventStealing)
                its.drag(words, m);
        }
        onReleased: m => its.release(words, m)
        onCanceled: its.grip = null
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
        // (what was selected in it went with it)
        onItemRemoved: if (root.selectedText !== "")
            Qt.callLater(root.gather)

        // one branch made per part: prose, or code on its glass
        Loader {
            id: part

            required property bool code
            required property string text
            required property string lang
            required property bool long

            width: root.width
            sourceComponent: code ? codePart : prosePart
            onLoaded: if (root.selectedText !== "")
                Qt.callLater(root.gather)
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
            // (by the Picker)
            selectByMouse: false
            selectionColor: root.selection
            selectedTextColor: root.ink
            Keys.onPressed: event => root.key(event)
            readonly property point pointer: proseHover.point.position
            onHoveredLinkChanged: root.point(prose, hoveredLink)
            onSelectedTextChanged: root.changed(prose)

            Picker {
                its: root
            }
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: point => root.ask(prose, point.position)
            }
            HoverHandler {
                id: proseHover

                cursorShape: prose.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
            }
            readonly property var tasks: ink.tasks

            // The boxes of a task list, over the room of the list's mark.
            // (no hint: a box beside its words is ticked, as anywhere)
            Repeater {
                model: ink.tasks.length

                Rectangle {
                    id: box

                    required property int index
                    readonly property var task: ink.tasks[index] ?? null
                    readonly property bool on: (Object.keys(root.ticks).length > 0 ? root.ticks[root.boxNumber(prose, index)] : undefined) ?? task?.on ?? false
                    // the item's first letter (looked for again when the
                    // words are laid out anew)
                    readonly property rect head: {
                        const laid = [prose.width, prose.contentHeight, root.px];
                        return laid && prose.positionToRectangle(task?.at ?? 0);
                    }

                    // (no hint: as above)
                    objectName: "taskBox"
                    visible: (task?.at ?? -1) >= 0
                    width: Math.round(root.px * 0.95)
                    height: width
                    x: Math.round(head.x - width - root.px * 0.55)
                    y: Math.round(head.y + (head.height - height) / 2)
                    color: on ? Colours.uranium : Colours.alpha(root.elementInk.bullet, boxArea.containsMouse ? 0.3 : 0)
                    border.width: Math.max(1, Math.round(root.px / 14))
                    border.color: on ? Colours.uranium : root.elementInk.bullet

                    Icon {
                        anchors.centerIn: parent
                        visible: box.on
                        text: "check"
                        font.pixelSize: box.width
                        color: Colours.inkOn(Colours.uranium)
                    }
                    MouseArea {
                        id: boxArea

                        anchors.fill: parent
                        anchors.margins: -root.u(4)
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.tick(root.boxNumber(prose, box.index), !box.on)
                    }
                }
            }
            MarkdownInk {
                id: ink

                objectName: "markdownInk"
                document: prose.textDocument
                boxes: true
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
                selectByMouse: false
                selectionColor: Colours.alpha(Colours.displayCoolant, 0.35)
                selectedTextColor: Colours.displayText
                palette.link: Colours.displayCoolant
                Keys.onPressed: event => root.key(event)
                readonly property point pointer: codeHover.point.position
                onHoveredLinkChanged: root.point(codeText, hoveredLink)
                onSelectedTextChanged: root.changed(codeText)

                Picker {
                    its: root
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
