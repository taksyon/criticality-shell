// modules/editor/EditorPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import Quickshell.Io
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.files
import qs.modules.settings

// PROCEDURES: the text editor itself (EditorDepot keeps the one there is;
// the window and the bench show it).
//
//   header     the core in the corner and the menu key, which slides the
//              menu bar out to its right: FILE, EDIT, VIEW and HELP, each
//              dropping down (new, save, format, find, the tree, the vty,
//              the faults...); the name and the project folder at the
//              right
//   tree       the project folder down the left (FileTree.qml), with
//              square tabs over it for the search and for git
//              (SideTabs.qml); drag its edge to size it
//   tabs       the open files (TabStrip.qml), over the text of the one
//              shown (CodeBuffer.qml), with find (FindBar.qml), the fault
//              list (FaultList.qml) and the status strip (StatusStrip.qml)
//   vty        a shell along the bottom, in the project folder: Fuel
//              handling's docked terminal, kept running while it is down
//   prompt     its questions (PromptStrip.qml)
//
// Keys (from the text, the tree, or the keys): Ctrl+S save, Ctrl+Shift+S
// save as, Ctrl+Shift+O open a file (both in the file picker), Ctrl+N new
// file, Ctrl+O the tree, Ctrl+W close, Ctrl+Tab and
// Ctrl+PgDn/PgUp the next and previous tab, Ctrl+B the tree out or away,
// Ctrl+F find, Ctrl+H replace, Ctrl+G go to a line, F3 the next match,
// Ctrl+Shift+I format, Ctrl+Shift+M the faults, F8 the next fault (and
// its card: the hover card says the faults at a place before the word),
// Alt+Left back from a definition, Escape puts away what is up. From
// anywhere in it, the vty too: F4 or Ctrl+` the vty, Ctrl+Shift+E the
// tree, Ctrl+Shift+F the search across the folder (SearchPanel),
// Ctrl+Shift+G git (GitPanel), Ctrl+1 the text.
//
// editor.vim: Vim's keys in the text (CodeBuffer, VimKeys.js) and the tree;
// what they ask of the editor (:w, :q, :e, gt, gd, Ctrl+O...) comes to
// vimAction(). The keys go with the pointer: into the left column, the text
// (each pane of a split) or the vty as it comes in there, the part that has
// them lit along its edge, unless something half typed holds them (keysHeld).
// editor.engine: the files open in nvim, Vim or a command of
// the user's own instead, in a terminal tab (TermBuffer.qml) after the
// buffers' tabs; nvim takes every file into the one it runs. It has all the
// keys but F4/Ctrl+`, Ctrl+Shift+E, F and G, Ctrl+1 and Ctrl+Tab/
// Ctrl+Shift+Tab (Ctrl+PgDn/PgUp): the vty, the left column, back to it,
// the tabs.
// A picture (an image file) opens in a tab of its own too, among those
// (PictureBuffer.qml), whatever the engine; an SVG as its text, and drawn
// with the key a Markdown file is laid out with.
FocusScope {
    id: pane

    // the window shortcuts are on (the seat it sits in says)
    property bool keysOn: true
    // room round the edges
    property real margin: Tokens.t(14)
    // the same at the right of all under the header (EditorSeat)
    property real edge: margin
    // Zoomed by itself (EditorSeat, paneZoom), what is on it draws its text
    // from outlines, as on a plate a pinch magnifies (Zoom.framedLens)
    readonly property QtObject framedLens: QtObject {
        readonly property real power: pane.scale
        readonly property bool on: power !== 1
        onOnChanged: Zoom.framed += on ? 1 : -1
    }

    // the CodeBuffers open, in tab order, and the one shown
    property var buffers: []
    property int current: -1
    // (the second view of the file, when the keys are in its pane: see view)
    readonly property var buffer: current >= 0 && current < buffers.length ? (viewHere && view && view.original === buffers[current] ? view : buffers[current]) : null
    // editor.engine's tabs (TermBuffer: nvim, Vim or a command in a
    // terminal) and the pictures' (PictureBuffer), after the buffers in the
    // tab strip, and the one shown (-1: a buffer is, or nothing)
    property var terms: []
    property int termShown: -1
    readonly property var term: termShown >= 0 && termShown < terms.length ? terms[termShown] : null
    // the buffer that was shown before one of those: it is come back to
    // with its split as it was
    property var behind: null
    // every tab, and the one shown, as the tab strip has them
    readonly property var tabList: buffers.concat(terms)

    // The split: a second file beside (or below) the one with the keys.
    // `buffer` is always the focused pane's, so the tabs, the status
    // strip, find, the language server and saving follow the keys; `twin`
    // is the other pane's file, and `twinFirst` puts it left (or above).
    // One QTextDocument cannot be laid out by two TextEdits, so one file in
    // both panes is its tab's CodeBuffer and `view`, a second CodeBuffer of
    // it (CodeBuffer.original, not a tab), with its own cursor, selection
    // and scroll over the one text and the one undo history; `viewHere`
    // says the keys are in the view's pane. The view lives only while both
    // panes show the file: when one pane goes or takes another file, it
    // goes, the file's buffer taking its place (and its look) if its pane
    // stays.
    property string splitDir: ""
    property var twin: null
    property bool twinFirst: false
    property var view: null
    property bool viewHere: false
    readonly property bool splitShown: splitDir !== "" && !!twin && !!buffer && twin !== buffer && !term
    readonly property int tabShown: termShown >= 0 ? buffers.length + termShown : current
    // the engine's program wasn't found: said once
    property bool engineWarned: false

    property bool treeShown: Config.editor.tree
    // what the left column shows, by the square tabs at its head
    // (SideTabs): "tree" (the file tree), "search" (SearchPanel, across the
    // project folder's files) or "git" (GitPanel, its repository)
    property string side: "tree"
    property real treeWidth: Tokens.t(280)
    // the width it was dragged to in a window too narrow to give it
    // treeWidth, or dragged past what such a window gives it by itself
    // (body.treeSoft): that window's own, and treeWidth is left for a
    // wider one. 0: none, the tree gives way there by itself
    property real treeWidthNarrow: 0
    // the tree's edge is being dragged: the text keeps the width it is laid
    // out at till it is let go of (CodeBuffer.laidWidth)
    readonly property bool edging: splitter.pressed
    property bool faultsShown: false

    // the buffer whose completion list is up, and what it was asked from
    property var completing: null
    property var completionAll: []
    property int completionFrom: 0
    // the server's list was cut short (isIncomplete): it is asked again as
    // the word grows; where it was last asked
    property bool completionIncomplete: false
    property int completionAsked: -1
    // the hover card: asked at (buffer, position), from the keys or the pointer
    property var hoverBuffer: null
    property int hoverPos: -1
    property bool hoverKeyed: false
    property point hoverPoint
    // the faults on it (their places in the buffer's `faults`), and the
    // line when it is up for a gutter mark (-1: for a place in the text)
    property var hoverFaults: []
    property int hoverLine: -1
    // the languages whose missing server a card has named: once each, kept
    // with the session
    property var hinted: []
    // back from a definition (and with the vim keys, from any jump):
    // [{path, pos}]; and forward again, after going back
    property var history: []
    property var future: []
    // :set number and :set wrap (the vim keys), over the config for the
    // session: {number, wrap}
    property var options: ({})
    // a question asked (PromptStrip): what, about what, of which buffer
    property string asking: ""
    property var askPaths: []
    property var askBuffer: null
    // a SAVE in the close question: close once it is saved
    property var closeAfterSave: null
    // the session has been read in; changes are kept from then on
    property bool restored: false

    // its parts, for the hosts (and tests) to reach
    readonly property alias fileTree: tree
    readonly property alias finder: findBar
    readonly property alias trustLine: trustLine
    readonly property alias vty: dock
    readonly property alias hoverCard: card
    // the cards over it, for words of its own
    readonly property alias hoverStack: deeper
    readonly property bool cardPointed: card.visible && (card.hovered || deeper.hovered)
    readonly property alias completions: completion
    readonly property alias questions: prompt

    // the code's colours, on the display glass (the assistant's inks: the
    // glass is dark in every scheme, so the light schemes' darker inks give
    // way to brighter ones there)
    readonly property var ink: ({
            text: String(Colours.displayText),
            keyword: String(Colours.isLight ? "#c99bff" : Colours.mauve),
            string: String(Colours.displayUranium),
            number: String(Colours.isLight ? "#ffa66b" : Colours.peach),
            comment: String(Colours.displayLabel),
            fn: String(Colours.isLight ? "#7cb4ff" : Colours.blue),
            type: String(Colours.displayHazard),
            key: String(Colours.displayCoolant),
            meta: String(Colours.isLight ? "#ff8fc7" : Colours.pink)
        })
    // KSyntaxHighlighting's text styles, in those inks; and the marks
    readonly property var styles: ({
            Keyword: {
                colour: ink.keyword,
                bold: true
            },
            ControlFlow: {
                colour: ink.keyword,
                bold: true
            },
            Function: ink.fn,
            BuiltIn: ink.fn,
            Extension: ink.fn,
            DataType: ink.type,
            String: ink.string,
            VerbatimString: ink.string,
            SpecialString: ink.string,
            Char: ink.string,
            SpecialChar: ink.number,
            DecVal: ink.number,
            BaseN: ink.number,
            Float: ink.number,
            Constant: ink.number,
            Comment: {
                colour: ink.comment,
                italic: true
            },
            Documentation: {
                colour: ink.comment,
                italic: true
            },
            CommentVar: ink.key,
            Preprocessor: ink.meta,
            Import: ink.meta,
            Attribute: ink.meta,
            Annotation: ink.meta,
            Variable: ink.key,
            Information: ink.key,
            RegionMarker: ink.comment,
            Operator: ink.text,
            Others: ink.text,
            Alert: String(Colours.displayAccent),
            Error: String(Colours.displayAccent),
            Warning: String(Colours.displayHazard),
            error: String(Colours.displayAccent),
            warning: String(Colours.displayHazard),
            info: String(Colours.displayBlue),
            hint: String(Colours.displayLabel),
            match: String(Colours.alpha(Colours.displayUranium, 0.35))
        })

    // the paths with unsaved edits, as a set (for the tree's dots)
    readonly property var dirty: {
        const m = {};
        for (const b of buffers)
            if (b.dirty)
                m[b.path] = true;
        for (const t of terms) {
            for (const f of t.files)
                if (f.modified)
                    m[f.path] = true;
            if (t.dirty && t.files.length === 0)
                m[t.path] = true;
        }
        return m;
    }
    onDirtyChanged: share()
    onBuffersChanged: {
        share();
        keep();
    }
    onTermsChanged: {
        share();
        keep();
    }
    onCurrentChanged: {
        if (completing)
            closeCompletion();
        closePlaces();
        closeHover();
        keep();
    }
    onTreeShownChanged: {
        keep();
        // (not as the last session comes back)
        if (restored && visible)
            Sounds.move(treeShown ? Sounds.pick("tree-out", "tray-out") : Sounds.pick("tree-in", "tray-in"), 0.6);
    }
    onTreeWidthChanged: keep()
    onTreeWidthNarrowChanged: keep()
    // (nothing is kept on the way, all of it once the edge is let go of)
    onEdgingChanged: {
        if (edging)
            keepTimer.stop();
        else
            keep();
    }

    // ---- opening and closing -------------------------------------------------
    function base(p: string): string {
        return p.slice(p.lastIndexOf("/") + 1);
    }
    // a file (at a 0-based line, -1 for none) or a folder: Procedures.open
    // has made it the project folder already
    function open(path: string, line: int, column: int): void {
        const info = CodeFiles.probe(path);
        if (info.dir) {
            side = "tree";
            treeShown = true;
            if (Procedures.seat)
                Qt.callLater(tree.focusView);
            return;
        }
        if (pictured(path)) {
            showPicture(path);
            FilePicker.opened("editor", path);
            return;
        }
        // editor.engine: in nvim (or Vim, or a command) instead
        const outside = engineCommand();
        if (outside) {
            openOutside(outside, path, line);
            if (info.exists)
                FilePicker.opened("editor", path);
            return;
        }
        let i = buffers.findIndex(b => b.path === path);
        if (i < 0) {
            const b = bufferMaker.createObject(page, {
                pane: pane,
                path: path
            });
            if (!b.load()) {
                Toasts.show("Can't open " + base(path), refusal(b), "block", "warn", -1, Procedures.toastFrom);
                b.destroy();
                return;
            }
            buffers = buffers.concat([b]);
            i = buffers.length - 1;
            // (the text read in leaves the TextEdit's cursor at its end)
            if (line < 0)
                b.edit.cursorPosition = 0;
        }
        FilePicker.opened("editor", path);
        // (one of the last session's, not read in yet: at that line when
        // it is)
        const late = buffers[i].late;
        if (late && line >= 0)
            buffers[i].late = {
                line: line,
                column: column
            };
        select(i);
        // (the focused pane's view of it: the file's own, or a second one)
        if (line >= 0 && !late) {
            const b = buffer;
            Qt.callLater(() => b.goTo(line, column));
        }
    }
    function refusal(b: var): string {
        return {
            large: "Bigger than " + Config.editor.maxFileMiB + " MiB (editor.maxFileMiB)",
            binary: "Not text",
            unreadable: "It can't be read",
            special: "Not a plain file: a device, a pipe or a socket",
            missing: "It isn't there"
        }[b.doc.error] ?? b.doc.error;
    }

    // ---- the last session's files, read in after the window is up -----------
    // restore() makes a tab for each file and reads none: a tab costs a few
    // milliseconds, its text read in, coloured and laid out a tenth of a
    // second or more for a long file, and all of them were once waited for
    // before the window was asked for at all. So the window comes with its
    // tabs and no text; a frame later the file shown is read in (and the
    // other pane's), and after that the ones behind other tabs, one at a
    // time. `filling` is 2 until the first, 1 until the last is in, 0 from
    // then on.
    // A tab shown meanwhile is read in as it is shown (bufferMaker).
    property int filling: 0
    // the shell came back with the editor's window open: what the recovery
    // copies hold is kept without a question (EditorDepot.cameBack)
    property bool keepBack: false

    // a late file's text; false when it can't be read any more (it is said,
    // and the tab goes)
    function fill(b: var): bool {
        const late = b?.late;
        if (!late)
            return true;
        b.late = null;
        if (!b.load()) {
            Toasts.show("Can't open " + base(b.path), refusal(b), "block", "warn", -1, Procedures.toastFrom);
            closeBuffer(buffers.indexOf(b), true);
            return false;
        }
        if (keepBack && b.doc.recovered)
            b.doc.keepRecovered();
        // (the text read in leaves the TextEdit's cursor at its end)
        if (late.line < 0)
            b.edit.cursorPosition = 0;
        else
            Qt.callLater(() => b.goTo(late.line, late.column));
        return true;
    }
    function fillNext(): void {
        if (filling === 2) {
            filling = 1;
            fill(buffers[current]);
            if (twin)
                fill(twin);
            // (not where the keys are someone else's: beside a conversation
            // whose box has them, the text come late would take them away)
            if (Procedures.seat && keysOn)
                Qt.callLater(focusEditor);
            fillTimer.interval = 60;
            fillTimer.restart();
            return;
        }
        if (filling !== 1)
            return;
        // one at a time, the keys and the pointer served in between: a
        // long file holds the shell for as long as it takes to read in
        const next = buffers.find(b => b.late);
        if (next)
            fill(next);
        if (buffers.some(b => b.late)) {
            fillTimer.restart();
            return;
        }
        filling = 0;
        restored = true;
        keep();
    }
    // (the frame the window comes with: the file shown is read in after it)
    Connections {
        target: pane.filling === 2 ? pane.Window.window : null

        function onFrameSwapped(): void {
            pane.fillNext();
        }
    }
    // the files behind other tabs, a moment apart; and the first step by
    // the clock where no frame comes (the editor has no host, or its
    // window is not drawn)
    Timer {
        id: fillTimer

        interval: 250
        onTriggered: pane.fillNext()
    }
    // a new file, made at once (empty) so the tree shows it
    function newFile(path: string): void {
        if (CodeFiles.probe(path).exists) {
            open(path, -1, 0);
            return;
        }
        const b = bufferMaker.createObject(page, {
            pane: pane,
            path: path
        });
        if (!b.doc.saveAs(path, false)) {
            b.destroy();
            return;
        }
        buffers = buffers.concat([b]);
        select(buffers.length - 1);
    }
    function select(i: int): void {
        if (i < 0 || i >= buffers.length)
            return;
        const back = buffers.indexOf(behind);
        if (back >= 0)
            current = back;
        behind = null;
        termShown = -1;
        take(i);
        const b = buffer;
        tree.reveal(b.path);
        if (Procedures.seat)
            Qt.callLater(() => {
                if (b === pane.buffer)
                    b.focusText();
            });
    }
    function cycle(by: int): void {
        const n = tabList.length;
        if (n > 0)
            pickTab(((tabShown < 0 ? 0 : tabShown) + by + n) % n);
    }
    // a tab of the strip's: a buffer, or after them an engine's tab
    function pickTab(i: int): void {
        if (i < buffers.length)
            select(i);
        else
            showTerm(terms[i - buffers.length]);
    }
    function closeTab(i: int): void {
        // the file in both panes: the focused pane goes, the file stays
        if (i < buffers.length && view && buffers[i] === view.original && splitShown)
            closePane();
        else if (i < buffers.length)
            closeBuffer(i, false);
        else if (terms[i - buffers.length])
            terms[i - buffers.length].close(false);
    }
    // close a tab; one with unsaved edits asks first, unless `force`
    function closeBuffer(i: int, force: bool): void {
        const b = buffers[i];
        if (!b)
            return;
        if (b.dirty && !force) {
            ask("close", [b.path], b);
            return;
        }
        if (view && view.original === b)
            dropView(false);
        if (completing === b)
            closeCompletion();
        if (hoverBuffer === b)
            closeHover();
        if (placing === b)
            closePlaces();
        // a discard: no recovery copy is left to be offered
        if (b.dirty)
            b.doc.discardRecovery();
        // a pane's file goes, and with it the split: the other pane's
        // stays, with the keys if they were in the pane that went
        const heir = splitDir !== "" && b === buffer ? twin : null;
        if (splitDir !== "" && (b === buffer || b === twin || b === behind)) {
            splitDir = "";
            twin = null;
        }
        const was = current;
        buffers = buffers.filter(x => x !== b);
        if (i < was)
            current = was - 1;
        else if (was >= buffers.length)
            current = buffers.length - 1;
        else
            current = was;
        if (heir && buffers.indexOf(heir) >= 0)
            current = buffers.indexOf(heir);
        if (asking !== "" && askBuffer === b)
            unask();
        b.destroy();
        if (buffer)
            select(current);
        else if (term)
            showTerm(term);
        else if (terms.length > 0)
            showTerm(terms[terms.length - 1]);
        else if (Procedures.seat)
            Qt.callLater(focusSide);
    }
    // where the keys go when the pane comes up, or a prompt goes
    function focusEditor(): void {
        // (a name taken is being asked about, over it all)
        if (clash.item?.open) {
            clash.item.takeKeys();
            return;
        }
        if (asking !== "")
            prompt.ready();
        else if (term)
            term.focusText();
        else if (buffer)
            buffer.focusText();
        else
            focusSide();
    }
    // the keys to the left column, whichever it shows
    function focusSide(): void {
        if (side === "search")
            searchPanel.focusField();
        else if (side === "git")
            gitPanel.focusField();
        else
            tree.focusView();
    }
    // What has the keys, and what had them before the clash prompt or the
    // tree's job line took them: those two give them back. (Both are there
    // only while the editor is a process of its own.)
    readonly property Item keysAt: Role.app ? Window.activeFocusItem : null
    property Item keysBefore: null
    onKeysAtChanged: if (!passing(keysAt))
        keysBefore = keysAt
    function within(top: var, item: var): bool {
        for (let i = item; i; i = i.parent)
            if (i === top)
                return true;
        return false;
    }
    // nothing to go back to: one of the two, or no more than a scope they
    // are in
    function passing(item: var): bool {
        return !item || within(clash, item) || within(jobStrip, item) || within(item, clash);
    }
    function giveKeysBack(): void {
        // (still being asked, or something else has taken the keys)
        if (clash.item?.open || !passing(keysAt))
            return;
        const to = keysBefore;
        if (to && tree.visible && tree.resume(to))
            return;
        // (gone since: its tab closed, say)
        if (to?.visible)
            to.forceActiveFocus();
        else
            focusEditor();
    }

    // ---- the keys go with the pointer (HoverFocus in each part) ---------------
    // What has the keys in this window (null while the window has none
    // itself), what had them last, which is where they come back to, and the
    // part of the editor that is in: "side" (the left column), "text", "vty",
    // or "" for none of them.
    readonly property Item keysNow: Window.activeFocusItem
    property Item keysLast: null
    readonly property string keysIn: !keysLast ? "" : within(treeColumn, keysLast) ? "side" : within(dock, keysLast) ? "vty" : within(page, keysLast) ? "text" : ""
    // The pointer takes the keys nowhere: they are in something half typed (a
    // prompt, find, a path or a name looked for in the tree, a commit's
    // message, Vim's command line, a command begun), or in a menu; what is up
    // over the text is for the word there; a selection was dragged out of a
    // part (strayed); or the seat's other half has the keys (Claude's box),
    // which only a press takes from it.
    readonly property bool keysHeld: !keysOn || asking !== "" || clash.item?.open === true || strayed !== null || cardPointed || (keysIn === "side" && (tree.typing || gitPanel.writing)) || (keysIn === "text" && (!!completing || !!placing || !!buffer?.vimState.line || (buffer?.vimState.pending ?? "") !== "")) || (keysLast !== null && (within(findBar, keysLast) || !(within(pane, keysLast) || within(keysLast, pane))))
    // The part a selection is dragged out of, or was: the keys stay with it,
    // to copy it, till the pointer is back or in a third part.
    property Item strayed: null

    function hovers(): var {
        return [sideHover, vtyHover].concat(buffers.map(b => b.hoverFocus), terms.map(t => t.hoverFocus), view ? [view.hoverFocus] : []);
    }
    // the pointer came into a part, or left it
    function crossed(part: Item, inside: bool): void {
        if (strayed !== null && inside === (part === strayed))
            strayed = null;
    }
    // Sent on by a key or a click, with the pointer at rest: they stay where
    // they were sent till it goes over an edge again. (Not as the window gets
    // the keys: the part the pointer comes in over has them then.)
    property bool hadKeys: false
    onKeysNowChanged: {
        if (keysNow && hadKeys)
            for (const h of hovers())
                if (h.hovered)
                    h.said = true;
        hadKeys = !!keysNow;
        if (keysNow)
            keysLast = keysNow;
    }

    // the tree out with the keys, in place of the search if that was there
    function showTree(): void {
        side = "tree";
        treeShown = true;
        tree.focusView();
    }
    function focusedBuffer(b: var): void {
        if (b === buffer)
            return;
        if (view && b === twin) {
            swapView();
            return;
        }
        const i = buffers.indexOf(b);
        if (i >= 0)
            take(i);
    }
    // the file to the focused pane: the other pane's own file moves the
    // keys over there, its pane and all
    function take(i: int): void {
        const b = buffers[i];
        if (view) {
            // the file both panes show: the keys stay where they are
            if (b === view.original) {
                current = i;
                return;
            }
            // another one into the focused pane: the other pane keeps
            // the file, as it showed it
            dropView(twin === view);
        }
        if (splitDir !== "" && b === twin && b !== buffer) {
            twin = buffer;
            twinFirst = !twinFirst;
        }
        current = i;
    }

    // ---- the split ----------------------------------------------------------------
    // the next tab (or the one before) beside this one; with a path, that
    // file. With one file open, or the path its own, the file is in both
    // panes (splitSame).
    function splitWith(dir: string, path: string): string {
        if (term || !buffer)
            return "Nothing to split";
        // (a picture has all of the page)
        if (path !== "" && pictured(path)) {
            open(path, -1, 0);
            return "";
        }
        if (splitShown && path === "") {
            splitDir = dir;
            keep();
            return "";
        }
        const was = buffer;
        const into = path !== "" ? null : (buffers[current + 1] ?? buffers[current - 1] ?? null);
        if ((path === "" && !into) || (path !== "" && path === buffer.path))
            return splitSame(dir, false);
        twin = was;
        twinFirst = true;
        splitDir = dir;
        if (into)
            select(buffers.indexOf(into));
        else
            open(path, -1, 0);
        // (it didn't open: open() said why)
        if (buffer === was) {
            unsplit();
            return "";
        }
        Sounds.play("tick");
        keep();
        return "";
    }
    // a file (the tree's menu) beside the one with the keys, or in the
    // split's other pane; with nothing open to be beside, by itself
    function openBeside(path: string): void {
        const why = buffer ? splitWith(splitShown ? splitDir : "beside", path) : (open(path, -1, 0), "");
        if (why !== "")
            Toasts.show("Procedures", why, "vertical_split", "info", 2500, Procedures.toastFrom);
    }
    // a file's folder with the file marked, or a folder, in the file manager
    // files.folders names. (An app's process has none: the core is asked.)
    function showOutside(path: string, dir: bool): void {
        if (Role.app)
            CoreLink.tell("reveal", {
                path: path,
                dir: dir
            });
        else if (dir)
            Files.openFolder(path);
        else
            Files.reveal(path);
    }
    // The focused file in both panes, as Vim's :vsplit with no file: a
    // second view of it comes in beside (or below) with the keys, where
    // the first is in it. Already so: turned that way.
    function splitSame(dir: string, quiet: bool): string {
        if (term || !buffer)
            return "Nothing to split";
        if (view) {
            splitDir = dir;
            keep();
            return "";
        }
        // (a split of two files: the other one stays a tab)
        const s = buffer;
        const v = bufferMaker.createObject(page, {
            pane: pane,
            original: s,
            path: s.path
        });
        v.lookLike(s);
        view = v;
        viewHere = true;
        twin = s;
        twinFirst = true;
        splitDir = dir;
        if (!quiet)
            Sounds.play("tick");
        keep();
        if (Procedures.seat)
            Qt.callLater(() => {
                if (v === pane.buffer)
                    v.focusText();
            });
        return "";
    }
    // the keys to the other view of the file both panes show
    function swapView(): void {
        if (completing)
            closeCompletion();
        closePlaces();
        closeHover();
        const was = buffer;
        viewHere = !viewHere;
        twin = was;
        twinFirst = !twinFirst;
        keep();
    }
    // The second view goes. keepView: its pane stays, the file's own buffer
    // taking its cursor, selection and scroll there.
    function dropView(keepView: bool): void {
        const v = view;
        if (!v)
            return;
        const s = v.original;
        if (keepView && s) {
            s.rendered = v.rendered;
            if (v.paged)
                s.sheet.goTo(v.sheet.share);
            s.lookLike(v);
        }
        if (completing === v)
            closeCompletion();
        if (hoverBuffer === v)
            closeHover();
        if (placing === v)
            closePlaces();
        if (pasteTo === v)
            pasteTo = s;
        if (menuBuffer === v)
            menuBuffer = null;
        if (askBuffer === v)
            askBuffer = s;
        if (twin === v)
            twin = s;
        view = null;
        viewHere = false;
        v.destroy();
    }
    // the focused pane goes: the other keeps its file, as it showed it, and
    // takes the keys
    function closePane(): void {
        if (!splitShown)
            return;
        if (view) {
            dropView(twin === view);
            unsplit();
            return;
        }
        const heir = twin;
        unsplit();
        select(buffers.indexOf(heir));
    }
    // the tab of a buffer's file (a second view's is its original's)
    function tabOf(b: var): int {
        return b ? buffers.indexOf(b.file) : -1;
    }
    // Ctrl+\ and Ctrl+Shift+\: on, turned the other way, or off
    function toggleSplit(dir: string): void {
        if (splitShown && splitDir === dir)
            unsplit();
        else
            splitWith(dir, "");
    }
    // back to one pane, the focused one's file
    function unsplit(): void {
        if (splitDir === "")
            return;
        // (the focused pane's look of the file stays)
        dropView(viewHere);
        splitDir = "";
        twin = null;
        keep();
        if (buffer && Procedures.seat)
            Qt.callLater(() => buffer.focusText());
    }
    // the keys to the other pane
    function otherPane(): void {
        if (!splitShown)
            return;
        if (!view) {
            select(buffers.indexOf(twin));
            return;
        }
        swapView();
        const b = buffer;
        if (Procedures.seat)
            Qt.callLater(() => {
                if (b === pane.buffer)
                    b.focusText();
            });
    }
    // Ctrl+W and a letter, in Vim's keys: the panes, then the tree and vty
    function windowKey(b: var, what: string): string {
        const beside = splitDir === "beside";
        // the other pane lies that way from the focused one
        const toward = {
            left: beside && twinFirst,
            right: beside && !twinFirst,
            up: !beside && twinFirst,
            down: !beside && !twinFirst
        };
        switch (what) {
        case "beside":
        case "below":
            // (Vim's Ctrl+W v: the file in both panes)
            return splitShown ? splitWith(what, "") : splitSame(what, false);
        case "only":
            unsplit();
            return "";
        case "next":
            if (splitShown)
                otherPane();
            else
                showTree();
            return "";
        case "close":
        case "closeNow":
            if (!splitShown)
                return vimAction(b, what, null);
            closePane();
            return "";
        }
        if (splitShown && toward[what])
            otherPane();
        else if (what === "left")
            showTree();
        else if (what === "down") {
            dock.open = true;
            Qt.callLater(dock.grabKeys);
        }
        return "";
    }

    // ---- editor.engine: nvim, Vim or a command, in a terminal tab ----------------
    // [the program as found on PATH, its arguments] and the kind ("nvim",
    // "vim", "command"); null for the built-in editor, and for a program
    // that isn't installed (said once: the built-in editor instead)
    function engineCommand(): var {
        const e = String(Config.editor.engine ?? "builtin").trim();
        if (e === "" || e === "builtin")
            return null;
        const words = (e.match(/"[^"]*"|'[^']*'|\S+/g) ?? []).map(w => /^(["']).*\1$/.test(w) ? w.slice(1, -1) : w);
        const found = words.length > 0 ? CodeFiles.which(Procedures.expand(words[0])) : "";
        if (!found) {
            if (!engineWarned) {
                engineWarned = true;
                Toasts.show("Procedures", (words[0] ?? e) + " isn't installed (editor.engine): files open in the built-in editor", "terminal", "warn", -1, Procedures.toastFrom);
            }
            return null;
        }
        const name = base(words[0]);
        return {
            command: [found].concat(words.slice(1)),
            kind: name === "nvim" ? "nvim" : name === "vim" || name === "vi" ? "vim" : "command"
        };
    }
    // a file in the engine: into the nvim running (its --remote), or the
    // tab it is already open in, or a new tab
    function openOutside(engine: var, path: string, line: int): void {
        if (engine.kind === "nvim") {
            const t = terms.find(x => x.kind === "nvim" && !x.over);
            if (t && t.take(path, line)) {
                showTerm(t);
                return;
            }
        } else {
            const t = terms.find(x => x.path === path && !x.over && x.kind !== "picture");
            if (t) {
                showTerm(t);
                return;
            }
        }
        const t = termMaker.createObject(page, {
            pane: pane,
            command: engine.command,
            kind: engine.kind,
            path: path,
            line: line,
            socket: engine.kind === "nvim" ? (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/criticality-nvim-" + Date.now().toString(36) + "-" + terms.length + ".sock" : ""
        });
        t.ended.connect(() => pane.termEnded(t));
        terms = terms.concat([t]);
        showTerm(t);
        // started once the page has given it its size (the screen's
        // columns and rows are taken from it)
        Qt.callLater(t.begin);
    }
    // ---- pictures, in tabs of their own ------------------------------------------
    // what Qt's image readers in the package take (no HEIC or AVIF there)
    readonly property list<string> pictureKinds: ["png", "jpg", "jpeg", "gif", "webp", "svg", "svgz", "bmp", "tif", "tiff", "ico", "pbm", "pgm", "ppm"]
    // a file to be looked at, not read: an image by its name, and no text
    // (which an SVG is)
    function pictured(path: string): bool {
        const name = base(path), dot = name.lastIndexOf(".");
        return dot >= 0 && pictureKinds.includes(name.slice(dot + 1).toLowerCase()) && CodeFiles.probe(path).reason === "binary";
    }
    function showPicture(path: string): void {
        let t = terms.find(x => x.kind === "picture" && x.path === path);
        if (!t) {
            t = pictureMaker.createObject(page, {
                pane: pane,
                path: path
            });
            const made = t;
            t.ended.connect(() => pane.termEnded(made));
            terms = terms.concat([t]);
        }
        showTerm(t);
        tree.reveal(path);
    }
    function showTerm(t: var): void {
        const i = terms.indexOf(t);
        if (i < 0)
            return;
        if (current >= 0)
            behind = buffers[current];
        if (completing)
            closeCompletion();
        closePlaces();
        closeHover();
        if (findBar.mode !== "")
            findBar.close();
        current = -1;
        termShown = i;
        if (Procedures.seat && !t.screen.activeFocus)
            Qt.callLater(() => t.focusText());
    }
    // its title said something new: the tab, the unsaved count, the session
    function termHeard(t: var): void {
        share();
        keep();
        if (t === term)
            tree.reveal(t.path);
    }
    // the program ended: its tab goes, the one before it shown
    function termEnded(t: var): void {
        const i = terms.indexOf(t);
        if (i < 0)
            return;
        const shown = term;
        if (asking !== "" && askBuffer === t)
            unask();
        terms = terms.filter(x => x !== t);
        if (shown === t) {
            termShown = -1;
            if (terms.length > 0)
                showTerm(terms[Math.max(0, i - 1)]);
            else if (buffers.length > 0)
                select(buffers.includes(behind) ? buffers.indexOf(behind) : buffers.length - 1);
            else if (Procedures.seat)
                Qt.callLater(focusSide);
        } else
            termShown = terms.indexOf(shown);
        t.destroy();
    }

    // ---- saving --------------------------------------------------------------
    // ms a save waits for its format
    readonly property int formatBudget: 4000
    function save(b: var): void {
        // (a second view's file is its original's: saved once, from there)
        b = b ? b.file : null;
        if (!b)
            return;
        // editor.formatOnSave: the format first, then the write whatever
        // came of it (CodeBuffer's onFormatted). It gets formatBudget ms,
        // one already going included; a read-only buffer, one past the
        // size the servers take, and one with nothing to format it are
        // written as they are
        if (Config.editor.formatOnSave && b.doc.status === "ready" && !b.edit.readOnly && b.assist.canFormat && b.assist.formatsUnasked()) {
            b.savePending = true;
            b.assist.format(b.edit.cursorPosition, formatBudget);
            return;
        }
        b.write();
    }
    // every file of these folders with edits (a drive is to go out). An
    // engine's tab is its own program's to save
    function saveIn(folders: var): void {
        for (const b of buffers)
            if (b.dirty && folders.some(at => Procedures.inside(b.path, at)))
                save(b);
    }
    // the vty's shell, at its prompt in one of these folders, ended
    function leaveVty(folders: var): void {
        if (!dock.busy() && folders.some(at => Procedures.inside(dock.directory, at)))
            dock.hangUp();
    }
    // a save that didn't happen: a SAVE in the close question is off
    function saveFailed(b: var): void {
        if (closeAfterSave === b)
            closeAfterSave = null;
    }
    function wasSaved(b: var): void {
        Sounds.play("tick");
        gitPanel.work.touch();
        if (closeAfterSave === b) {
            closeAfterSave = null;
            closeBuffer(buffers.indexOf(b), true);
        }
        share();
        keep();
    }
    function format(b: var): void {
        b = b ? b.file : null;
        if (b && !b.edit.readOnly && b.assist.canFormat && !b.assist.formatting)
            b.assist.format(b.edit.cursorPosition);
    }

    // ---- open files follow Fuel handling's renames and moves -------------------
    Connections {
        target: Files

        function onFinished(words: string, cmd: var, code: int): void {
            if (code === 0)
                for (const [from, to] of Files.moves(cmd))
                    pane.follow(from, to);
            gitPanel.work.touch();
        }
    }
    function follow(from: string, to: string): void {
        // only a move that happened (mv -n says 0 for one it skipped)
        if (CodeFiles.probe(from).exists || !CodeFiles.probe(to).exists)
            return;
        for (const b of buffers) {
            let to2 = "";
            if (b.path === from)
                to2 = to;
            else if (b.path.startsWith(from + "/"))
                to2 = to + b.path.slice(from.length);
            if (to2 !== "")
                relocate(b, to2);
        }
        for (const t of terms) {
            if (t.kind !== "picture")
                continue;
            if (t.path === from)
                t.path = to;
            else if (t.path.startsWith(from + "/"))
                t.path = to + t.path.slice(from.length);
        }
        share();
        keep();
    }
    // the buffer's file is somewhere else now: the buffer goes with it,
    // its text, unsaved edits, undo and recovery copy kept
    function relocate(b: var, to: string): void {
        if (b.doc.moved(to))
            b.path = to;
    }

    // ---- find --------------------------------------------------------------
    function find(mode: string): void {
        if (!buffer)
            return;
        plain();
        const e = buffer.edit;
        const sel = e.selectedText;
        findBar.open(mode, sel.indexOf("\n") < 0 && sel.indexOf("\u2029") < 0 ? sel : "");
    }

    // ---- a Markdown file's page in place of its text (CodeBuffer.rendered) ----
    // (and an SVG, as saved, drawn in a tab beside its text's)
    readonly property bool drawable: !term && (buffer?.path ?? "").toLowerCase().endsWith(".svg")
    readonly property bool canRender: term ? term.written === true : drawable || (buffer?.markdown ?? false)
    readonly property bool rendering: term ? canRender : paged
    function toggleRendered(): void {
        if (!canRender)
            return;
        if (term)
            open(term.path, -1, 0);
        else if (drawable)
            showPicture(buffer.path);
        else
            buffer.rendered = !buffer.rendered;
    }
    // what goes by the text itself (find, a fault, a definition) shows it
    function plain(): void {
        if (buffer?.rendered)
            buffer.rendered = false;
    }
    // (find goes by the text: it is put away as the page comes over it, by
    // the key or with another tab)
    readonly property bool paged: buffer?.paged ?? false
    onPagedChanged: Qt.callLater(noFind)
    function noFind(): void {
        if (paged && findBar.mode !== "")
            findBar.close();
    }

    // ---- the text's own menu: a right click in the text, or the Menu key ----
    // A click on the selection keeps it, so the rows act on what was
    // picked; a click anywhere else puts the cursor there first, as most
    // editors do, so a paste lands where the pointer was.
    property var menuBuffer: null
    // (for the rig, as textMenu)
    property alias searchPanel: searchPanel
    property alias gitPanel: gitPanel
    // (for the rig: a popup is not under the pane, so root.find misses it)
    property alias textMenu: textMenu
    function textMenuAt(b: var, at: point, keyed: bool): void {
        const e = b.edit;
        if (!keyed) {
            const pos = e.positionAt(at.x, at.y);
            if (e.selectionStart === e.selectionEnd || pos < e.selectionStart || pos > e.selectionEnd)
                e.cursorPosition = pos;
        }
        closePlaces();
        closeHover();
        menuBuffer = b;
        textMenu.popup(e, at.x, at.y);
    }
    // what a row of the text's menu does: what the key written on it does
    function textDo(b: var, what: string): void {
        if (!b)
            return;
        const e = b.edit;
        const s = e.selectionStart, end = e.selectionEnd;
        if (what === "cut" || what === "copy") {
            pane.copyText(e.selectedText);
            if (what === "cut" && !e.readOnly)
                e.remove(s, end);
        } else if (what === "paste")
            pasteInto(b);
        else if (what === "all")
            e.selectAll();
        else if (what === "comment" || what === "indent" || what === "outdent") {
            const r = what === "comment" ? b.doc.toggleComment(s, end) : b.doc.indent(s, end, what === "outdent");
            if (s !== end)
                e.select(r.start, r.end);
            else
                e.cursorPosition = r.end;
        } else if (what === "definition")
            b.assist.definition(s);
        else if (what === "hover")
            pane.hoverAt(b, s, true);
    }
    Menu {
        id: textMenu

        readonly property var b: pane.menuBuffer
        readonly property bool picked: !!b && b.edit.selectionStart !== b.edit.selectionEnd
        readonly property bool writable: !!b && !b.edit.readOnly

        objectName: "editorTextMenu"
        // (room for "Search the folder for it" beside its key)
        implicitWidth: Tokens.t(330)

        Act {
            text: "Cut"
            keys: "Ctrl+X"
            glyph: "content_cut"
            enabled: textMenu.picked && textMenu.writable
            onTriggered: pane.textDo(textMenu.b, "cut")
        }
        Act {
            text: "Copy"
            keys: "Ctrl+C"
            glyph: "content_copy"
            enabled: textMenu.picked
            onTriggered: pane.textDo(textMenu.b, "copy")
        }
        Act {
            text: "Paste"
            keys: "Ctrl+V"
            glyph: "content_paste"
            enabled: textMenu.writable
            onTriggered: pane.textDo(textMenu.b, "paste")
        }
        Act {
            text: "Select all"
            keys: "Ctrl+A"
            glyph: "select_all"
            onTriggered: pane.textDo(textMenu.b, "all")
        }
        SetMenuSeparator {}
        Act {
            text: textMenu.picked ? "Find it in the file" : "Find in the file"
            keys: "Ctrl+F"
            glyph: "search"
            onTriggered: pane.menuThen = () => pane.find("find")
        }
        Act {
            text: "Replace"
            keys: "Ctrl+H"
            glyph: "find_replace"
            enabled: textMenu.writable
            onTriggered: pane.menuThen = () => pane.find("replace")
        }
        Act {
            text: textMenu.picked ? "Search the folder for it" : "Search the folder"
            keys: "Ctrl+Shift+F"
            glyph: "manage_search"
            onTriggered: pane.menuThen = () => pane.searchFolder()
        }
        SetMenuSeparator {}
        Act {
            text: "Comment the lines"
            keys: "Ctrl+/"
            glyph: "code"
            enabled: textMenu.writable
            onTriggered: pane.textDo(textMenu.b, "comment")
        }
        Act {
            text: "Indent"
            keys: "Tab"
            glyph: "format_indent_increase"
            enabled: textMenu.writable
            onTriggered: pane.textDo(textMenu.b, "indent")
        }
        Act {
            text: "Outdent"
            keys: "Shift+Tab"
            glyph: "format_indent_decrease"
            enabled: textMenu.writable
            onTriggered: pane.textDo(textMenu.b, "outdent")
        }
        Act {
            text: "Format"
            keys: "Ctrl+Shift+I"
            glyph: "format_align_left"
            enabled: !!textMenu.b && textMenu.writable && textMenu.b.assist.canFormat && !textMenu.b.assist.formatting
            onTriggered: pane.format(textMenu.b)
        }
        SetMenuSeparator {}
        Act {
            text: "Go to the definition"
            keys: "F12"
            glyph: "north_east"
            enabled: !!textMenu.b && textMenu.b.assist.connected
            onTriggered: pane.textDo(textMenu.b, "definition")
        }
        Act {
            text: "Back"
            keys: "Alt+Left"
            glyph: "arrow_back"
            enabled: pane.history.length > 0
            onTriggered: pane.menuThen = () => {
                pane.focusEditor();
                pane.goBack();
            }
        }
        Act {
            text: "What is this"
            keys: "Ctrl+I"
            glyph: "info"
            onTriggered: pane.menuThen = () => {
                pane.focusEditor();
                pane.textDo(textMenu.b, "hover");
            }
        }
    }

    // ---- search across the folder's files (SearchPanel) ---------------------
    // the left column turns to the search, the selection (one line of it)
    // filling the query
    function searchFolder(): void {
        const sel = buffer ? buffer.edit.selectedText : "";
        side = "search";
        treeShown = true;
        Qt.callLater(() => searchPanel.open(sel.indexOf("\n") < 0 && sel.indexOf("\u2029") < 0 ? sel : ""));
    }

    // git: the branch, what changed, a commit (GitPanel)
    function showGit(): void {
        side = "git";
        treeShown = true;
        Qt.callLater(gitPanel.focusField);
    }
    // a tab at the column's head
    function showSide(key: string): void {
        if (key === "search")
            searchFolder();
        else if (key === "git")
            showGit();
        else
            showTree();
    }

    // ---- faults ------------------------------------------------------------
    function nextFault(back: bool): void {
        if (!buffer)
            return;
        const list = buffer.assist.diagnostics;
        if (list.length === 0)
            return;
        const at = buffer.doc.lineColumn(buffer.edit.cursorPosition);
        const after = d => d.line > at.line || (d.line === at.line && d.column > at.column);
        const before = d => d.line < at.line || (d.line === at.line && d.column < at.column);
        let d = back ? list.slice().reverse().find(before) : list.find(after);
        if (!d)
            d = back ? list[list.length - 1] : list[0];
        buffer.goTo(d.line, d.column);
        // and what it says, on a card over it (once the text has moved)
        const b = buffer;
        Qt.callLater(() => {
            if (b === pane.buffer)
                pane.hoverAt(b, b.edit.cursorPosition, true);
        });
    }

    // ---- completion ----------------------------------------------------------
    function showCompletions(b: var, pos: int, items: var, incomplete: bool): void {
        if (b !== buffer || items.length === 0) {
            if (completing === b && items.length === 0)
                closeCompletion();
            return;
        }
        completionAll = items;
        completionIncomplete = incomplete;
        completionAsked = pos;
        completionFrom = b.doc.wordAt(pos).start;
        completing = b;
        refilter();
    }
    function refilter(): void {
        const b = completing;
        if (!b)
            return;
        const pos = b.edit.cursorPosition;
        if (pos < completionFrom) {
            closeCompletion();
            return;
        }
        const typed = b.edit.getText(completionFrom, pos);
        if (/[^\w$]/.test(typed)) {
            closeCompletion();
            return;
        }
        const q = typed.toLowerCase();
        // a list cut short may hold more for the longer word: ask again
        // (the answer replaces it); until it comes, the narrowed old one
        if (completionIncomplete && pos !== completionAsked && q !== "") {
            completionAsked = pos;
            b.assist.complete(pos);
        }
        const key = it => (it.filterText || it.label || "").toLowerCase();
        let list = q === "" ? completionAll : completionAll.filter(it => key(it).startsWith(q));
        if (list.length === 0 && q !== "")
            list = completionAll.filter(it => key(it).includes(q));
        if (list.length === 0) {
            // nothing here, but the server's next answer may have it
            if (completionIncomplete && completionAsked === pos)
                completion.items = [];
            else
                closeCompletion();
            return;
        }
        completion.items = list.slice(0, 500);
        placeCompletion();
    }
    function placeCompletion(): void {
        const b = completing;
        if (!b)
            return;
        const r = b.edit.positionToRectangle(completionFrom);
        const p = b.edit.mapToItem(page, r.x, r.y);
        const below = p.y + r.height + Tokens.t(2);
        completion.x = Math.max(0, Math.min(page.width - completion.width, p.x - Tokens.t(30)));
        completion.y = below + completion.height <= page.height ? below : Math.max(0, p.y - completion.height - Tokens.t(2));
    }
    function completionKeys(e: var): bool {
        const k = e.key;
        // waiting on the server with nothing to show: the keys are the text's
        if (completion.items.length === 0)
            return k === Qt.Key_Escape ? (closeCompletion(), true) : false;
        if (k === Qt.Key_Down)
            completion.move(1);
        else if (k === Qt.Key_Up)
            completion.move(-1);
        else if (k === Qt.Key_PageDown)
            completion.move(9);
        else if (k === Qt.Key_PageUp)
            completion.move(-9);
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Tab) && e.modifiers === Qt.NoModifier)
            acceptCompletion(completion.index);
        else if (k === Qt.Key_Escape)
            closeCompletion();
        else
            return false;
        return true;
    }
    function acceptCompletion(i: int): void {
        const b = completing;
        const item = completion.items[i];
        closeCompletion();
        if (b && item) {
            b.edit.cursorPosition = b.assist.accept(item, b.edit.cursorPosition);
            b.focusText();
        }
    }
    function closeCompletion(): void {
        if (completing)
            completing.assist.cancel();
        completing = null;
        completionAsked = -1;
        completion.items = [];
    }
    function cursorMoved(b: var): void {
        if (completing === b)
            Qt.callLater(refilter);
        if (hoverBuffer === b && hoverKeyed)
            closeHover();
        if (placing === b)
            closePlaces();
        keepCursor.restart();
    }

    // ---- hover ---------------------------------------------------------------
    // What is at `pos`: the faults whose squiggle is there, at once, and
    // what the server and the shell's own docs say of it when that comes
    // (showHover). `keyed`: asked with a key, at the cursor, where a fault
    // ending there counts too; asked again there, the card turns a page.
    function hoverAt(b: var, pos: int, keyed: bool): void {
        // (the pointer resting: not over the list of definitions)
        if (placing) {
            if (!keyed)
                return;
            closePlaces();
        }
        if (keyed && card.visible && hoverKeyed && hoverBuffer === b && hoverPos === pos && hoverLine < 0) {
            card.page();
            return;
        }
        if (hoverBuffer && hoverBuffer !== b)
            hoverBuffer.cardFault = -1;
        // (a card on its way out for the place left doesn't take this one)
        hoverAway.stop();
        // (nor does a pointer that came to rest just before the key)
        if (keyed)
            b.pointerSpent();
        hoverBuffer = b;
        hoverPos = pos;
        hoverKeyed = keyed;
        hoverLine = -1;
        let faults = b.faultsUnder(pos);
        if (faults.length === 0 && keyed)
            faults = b.faultsUnder(pos - 1);
        hoverFaults = faults;
        b.cardFault = keyed && faults.length > 0 ? faults[0] : -1;
        if (faults.length > 0)
            present(b, pos, null);
        b.assist.hover(pos, keyed);
    }
    // the faults a line's gutter mark stands for (the pointer rested on it)
    function faultsAtLine(b: var, line: int): void {
        const faults = b.faultsOnLine(line);
        if (b !== buffer || faults.length === 0)
            return;
        closeHover();
        hoverBuffer = b;
        hoverPos = b.doc.positionOf(line, 0);
        hoverKeyed = false;
        hoverLine = line;
        hoverFaults = faults;
        // its squiggle lit with the mark
        b.cardFault = faults[0];
        present(b, hoverPos, null);
    }
    // what is known of `pos` (CodeAssist's `hovered`; there may be more to
    // come). A card with nothing to say is only for a key's asking.
    function showHover(b: var, pos: int, answer: var): void {
        if (b !== buffer || b !== hoverBuffer || pos !== hoverPos || hoverLine >= 0)
            return;
        const note = hoverNote(b, answer);
        if (answer.text === "" && note === "" && hoverFaults.length === 0 && !(hoverKeyed && answer.waits !== "")) {
            card.visible = false;
            deeper.clear();
            return;
        }
        present(b, pos, answer, note);
    }
    // under the words: the server that would say more when it is not
    // installed, and where it is had (once for a language, and whenever a
    // key asks for what only it knows); to a key, that there is nothing
    function hoverNote(b: var, answer: var): string {
        if (answer.waits !== "" || !answer.word)
            return "";
        const id = b.doc.languageId;
        const s = Procedures.servers.statusFor(id, b.path);
        const silent = answer.text === "" && hoverFaults.length === 0;
        if (s.state === "missing" && (!hinted.includes(id) || hoverKeyed && silent)) {
            if (!hinted.includes(id)) {
                hinted = hinted.concat([id]);
                keep();
            }
            const where = Procedures.servers.packageFor(id);
            return (b.doc.language || id) + "'s language server, " + s.serverName + ", would say more, but isn't installed." + (where !== "" ? "\n" + where : "");
        }
        return silent && hoverKeyed ? "Nothing is known about this one" : "";
    }
    function present(b: var, pos: int, answer: var, note = ""): void {
        const r = b.edit.positionToRectangle(pos);
        const p = b.edit.mapToItem(page, r.x, r.y);
        hoverPoint = Qt.point(p.x, p.y);
        card.faults = hoverFaults.map(i => b.faults[i]).filter(d => !!d);
        card.lang = b.doc.languageId;
        card.folder = Procedures.dirOf(b.path);
        card.markdown = answer?.markdown ?? false;
        card.source = answer?.source ?? "";
        card.waits = answer?.waits ?? "";
        card.note = note;
        // (other words: the cards over it stand at none of them)
        if (card.text !== (answer?.text ?? ""))
            deeper.clear();
        card.about = answer?.about ?? ({});
        card.text = answer?.text ?? "";
        Qt.callLater(placeHover);
        card.visible = true;
    }
    // the room over the line and under it: a card is never taller than the
    // larger, so it does not cover the word it is about
    readonly property real hoverLineHeight: buffer ? buffer.edit.cursorRectangle.height : Tokens.t(18)
    readonly property real hoverOver: hoverPoint.y - Tokens.t(4)
    readonly property real hoverUnder: page.height - hoverPoint.y - hoverLineHeight - Tokens.t(4)
    // over the line if there is room, else under it; never off the page
    function placeHover(): void {
        const p = hoverPoint;
        card.x = Math.max(0, Math.min(page.width - card.width, p.x - Tokens.t(16)));
        card.y = card.height <= hoverOver || hoverOver >= hoverUnder ? Math.max(0, hoverOver - card.height) : Math.max(0, Math.min(page.height - card.height, p.y + hoverLineHeight + Tokens.t(4)));
    }
    // the card is up for this fault of this buffer (asked by the pointer)
    function showsFault(b: var, fault: int): bool {
        return fault >= 0 && card.visible && hoverBuffer === b && !hoverKeyed && hoverLine < 0 && hoverFaults.includes(fault);
    }
    // the pointer moved over the text (on the fault `hot`, -1 for none):
    // off what the card is for, the card goes, unless the pointer goes onto
    // it
    function pointerAt(b: var, p: point, inside: bool, hot: int): void {
        if (hoverKeyed || hoverBuffer !== b)
            return;
        // asked, and no card yet: the pointer gone from the word, an answer
        // that comes late is for nobody
        if (!card.visible) {
            const r = b.edit.positionToRectangle(hoverPos);
            if (!inside || Math.abs(p.y - r.y - r.height / 2) > r.height || Math.abs(p.x - r.x) > Tokens.t(120))
                closeHover();
            return;
        }
        if (inside && hoverLine < 0 && hot >= 0 && hoverFaults.includes(hot)) {
            hoverAway.stop();
            return;
        }
        const q = b.edit.mapToItem(page, p.x, p.y);
        const lineH = b.edit.cursorRectangle.height;
        if (!inside || hoverLine >= 0 || Math.abs(q.y - hoverPoint.y - lineH / 2) > lineH || Math.abs(q.x - hoverPoint.x) > Tokens.t(120))
            hoverAway.restart();
        else
            hoverAway.stop();
    }
    // the pointer left the gutter mark its card is up for
    function pointerOff(b: var): void {
        if (card.visible && hoverBuffer === b && hoverLine >= 0)
            hoverAway.restart();
    }
    // the text scrolled under the card, or its faults are other ones now
    function scrolled(b: var): void {
        if (hoverBuffer === b && card.visible)
            closeHover();
        if (placing === b)
            closePlaces();
    }
    // A server sends its list again whenever it likes (clangd after its
    // preamble, rust-analyzer after cargo check), most often the same
    // faults: the card stays for whatever is still at its place, and goes
    // only when nothing is
    function faultsMoved(b: var): void {
        if (hoverBuffer !== b || hoverFaults.length === 0)
            return;
        let faults = hoverLine >= 0 ? b.faultsOnLine(hoverLine) : b.faultsUnder(hoverPos);
        if (faults.length === 0 && hoverKeyed && hoverLine < 0)
            faults = b.faultsUnder(hoverPos - 1);
        if (faults.length === 0) {
            closeHover();
            return;
        }
        hoverFaults = faults;
        if (hoverLine >= 0) {
            b.cardFault = faults[0];
            b.hotLine = hoverLine;
        } else if (hoverKeyed)
            b.cardFault = faults[0];
        else
            b.pointFault = faults[0];
        card.faults = faults.map(i => b.faults[i]).filter(d => !!d);
    }
    // a link of the card's clicked: a web page (Links), a place in
    // a file in the editor (jdtls names one so), a folder in the tree;
    // anything else is a server's own and leads nowhere. Nothing is run for
    // one: a file is read into a tab, never handed to an application.
    function followDoc(link: string): void {
        if (Links.web(link)) {
            closeHover();
            Links.follow(link);
            return;
        }
        const m = /^file:\/\/(\/[^#?]*)(?:#L?(\d+))?/i.exec(link);
        if (!m)
            return;
        let path = m[1];
        try {
            path = decodeURIComponent(path);
        } catch (e) {
            // (a % that is only a %: as it is written)
        }
        closeHover();
        if (CodeFiles.probe(path).dir)
            Procedures.open(path, -1, 0);
        else
            jump(path, Math.max(0, parseInt(m[2] ?? "1") - 1), 0);
    }
    function closeHover(): void {
        hoverBuffer?.assist.cancelHover();
        card.visible = false;
        deeper.clear();
        hoverAway.stop();
        if (hoverBuffer)
            hoverBuffer.cardFault = -1;
        hoverBuffer = null;
        hoverPos = -1;
        hoverLine = -1;
        hoverFaults = [];
    }

    // ---- go to definition, and back ------------------------------------------
    function jump(path: string, line: int, column: int): void {
        if (buffer)
            history = history.concat([
                {
                    path: buffer.path,
                    pos: buffer.edit.cursorPosition
                }
            ]).slice(-50);
        // (a new way: what was gone back from is behind no more)
        future = [];
        open(path, line, column);
    }
    // Several definitions of the name asked about (a declaration and its
    // body, an overload each): a list at the cursor to pick from, over
    // the buffer it was asked in (null: none is up)
    property var placing: null
    // (for the rig, as completions)
    readonly property alias places: places
    function showPlaces(b: var, list: var): void {
        if (b !== buffer || list.length === 0)
            return;
        if (completing)
            closeCompletion();
        closeHover();
        places.items = list.map(p => ({
                    label: (Procedures.inside(p.path, Procedures.root) ? p.path.slice(Procedures.root.replace(/\/$/, "").length + 1) : Procedures.tilde(p.path)) + ":" + (p.line + 1),
                    detail: p.text,
                    kind: 17,
                    at: p
                }));
        placing = b;
        placePlaces();
    }
    function placePlaces(): void {
        const b = placing;
        if (!b)
            return;
        const r = b.edit.cursorRectangle;
        const p = b.edit.mapToItem(page, r.x, r.y);
        const below = p.y + r.height + Tokens.t(2);
        places.x = Math.max(0, Math.min(page.width - places.width, p.x - Tokens.t(30)));
        places.y = below + places.height <= page.height ? below : Math.max(0, p.y - places.height - Tokens.t(2));
    }
    // the list's keys; any other puts it away and does what it does
    function placeKeys(e: var): bool {
        const k = e.key;
        if (k === Qt.Key_Down)
            places.move(1);
        else if (k === Qt.Key_Up)
            places.move(-1);
        else if (k === Qt.Key_PageDown)
            places.move(9);
        else if (k === Qt.Key_PageUp)
            places.move(-9);
        else if (k === Qt.Key_Return || k === Qt.Key_Enter)
            takePlace(places.index);
        else if (k === Qt.Key_Escape)
            closePlaces();
        else {
            // (one that does nothing here, a modifier or a lock or a media
            // key, leaves it; one that moves the cursor is cursorMoved's)
            const held = [Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta].includes(k);
            if (!held && (e.text !== "" || e.modifiers !== Qt.NoModifier || k >= Qt.Key_F1 && k <= Qt.Key_F12))
                closePlaces();
            return false;
        }
        return true;
    }
    function takePlace(i: int): void {
        const at = places.items[i]?.at;
        const b = placing;
        closePlaces();
        if (!at)
            return;
        b?.focusText();
        jump(at.path, at.line, at.column);
    }
    function closePlaces(): void {
        placing = null;
        places.items = [];
    }
    // no definition came: that there is none, or what is in the way of
    // asking for it
    function noDefinition(b: var): void {
        const s = Procedures.servers.statusFor(b.doc.languageId, b.path);
        const lang = b.doc.language || "this file";
        let why = "No definition found there";
        if (!Config.editor.lsp)
            why = "Only a language server knows, and they are off (editor.lsp)";
        else if (b.doc.languageId === "" || s.state === "none")
            why = "Only a language server knows, and there is none for " + lang;
        else if (s.state === "held")
            why = s.serverName + " would know, but is held: this folder isn't trusted";
        else if (s.state === "missing")
            why = s.serverName + " would know, but isn't installed";
        else if (s.state === "starting" || s.state === "idle")
            why = s.serverName + " is still starting";
        else if (s.state !== "ready")
            why = s.serverName + " isn't running (its lamp starts it again)";
        else if (!b.assist.client?.canDefinition)
            why = s.serverName + " doesn't look up definitions";
        Toasts.show("Procedures", why, "search_off", "info", s.state === "ready" ? 2500 : 5000);
    }
    function goBack(): void {
        // (a place on the cursor's own line is where it already is)
        while (history.length > 0 && same(history[history.length - 1]))
            history = history.slice(0, -1);
        if (history.length === 0)
            return;
        const h = history[history.length - 1];
        history = history.slice(0, -1);
        if (buffer)
            future = future.concat([here()]).slice(-50);
        goPlace(h);
    }
    function goForward(): void {
        while (future.length > 0 && same(future[future.length - 1]))
            future = future.slice(0, -1);
        if (future.length === 0)
            return;
        const h = future[future.length - 1];
        future = future.slice(0, -1);
        if (buffer)
            history = history.concat([here()]).slice(-50);
        goPlace(h);
    }
    function here(): var {
        return {
            path: buffer.path,
            pos: buffer.edit.cursorPosition
        };
    }
    function same(h: var): bool {
        return !!buffer && h.path === buffer.path && buffer.doc.lineColumn(Math.min(h.pos, buffer.edit.length)).line === buffer.line;
    }
    function goPlace(h: var): void {
        open(h.path, -1, 0);
        const b = buffer && buffer.path === h.path ? buffer : buffers.find(x => x.path === h.path);
        if (b) {
            b.rendered = false;
            b.edit.cursorPosition = Math.min(h.pos, b.edit.length);
            Qt.callLater(b.centre);
        }
    }
    // a place left by a jump (the vim keys' G, /, %...): Ctrl+O comes back
    function pushJump(b: var, pos: int): void {
        const h = {
            path: b.path,
            pos: pos
        };
        const last = history[history.length - 1];
        if (last && last.path === h.path && b.doc.lineColumn(Math.min(last.pos, b.edit.length)).line === b.doc.lineColumn(Math.min(pos, b.edit.length)).line)
            return;
        history = history.concat([h]).slice(-100);
        future = [];
    }

    // ---- the clipboard: wl-copy and wl-paste, in the window and on the bench ---
    function copyText(t: string): void {
        if (t === "")
            return;
        copier.createObject(pane, {
            text: t.replace(/\u2029/g, "\n")
        });
    }
    property var pasteTo: null
    function pasteInto(b: var): void {
        if (paster.running)
            return;
        pasteTo = b;
        paster.running = true;
    }
    function pasted(t: string): void {
        const b = pasteTo;
        pasteTo = null;
        if (!b || t === "")
            return;
        t = t.replace(/\r\n?/g, "\n");
        const e = b.edit;
        const s = e.selectionStart, end = e.selectionEnd;
        if (s === end)
            e.insert(s, t);
        else {
            const a = b.doc.lineColumn(s), z = b.doc.lineColumn(end);
            b.doc.applyEdits([
                {
                    line: a.line,
                    column: a.column,
                    endLine: z.line,
                    endColumn: z.column,
                    text: t
                }
            ], s);
        }
        e.cursorPosition = s + t.length;
    }
    Component {
        id: copier

        Process {
            id: copy

            property string text

            command: ["wl-copy"]
            stdinEnabled: true
            running: true
            onStarted: {
                write(text);
                stdinEnabled = false;
            }
            onExited: copy.destroy()
        }
    }
    Process {
        id: paster

        command: ["wl-paste", "--no-newline"]
        stdout: StdioCollector {
            onStreamFinished: pane.pasted(text)
        }
    }
    // the clipboard's text to a function (the vim keys' "+ register); ""
    // when there is none
    property var readers: []
    function readClipboard(then: var): void {
        readers = readers.concat([then]);
        if (!reader.running)
            reader.running = true;
    }
    Process {
        id: reader

        command: ["wl-paste", "--no-newline"]
        stdout: StdioCollector {
            onStreamFinished: {
                const wait = pane.readers;
                pane.readers = [];
                const t = text.replace(/\r\n?/g, "\n");
                for (const then of wait)
                    then(t);
            }
        }
    }

    // ---- questions -----------------------------------------------------------
    function ask(what: string, paths: var, b: var): void {
        if (completing)
            closeCompletion();
        closeHover();
        asking = what;
        askPaths = paths ?? [];
        askBuffer = b ?? buffer;
        Qt.callLater(prompt.ready);
        Sounds.play("tick");
    }
    function unask(): void {
        asking = "";
        focusEditor();
    }
    // asked of the file picker (services/FilePicker.qml): files or the
    // project folder to open, and the name to save a file under
    // (`from`: the folder the picker opens on whatever it opened on last;
    // without it that one, or the folder the tree's keys are on)
    function pickOpen(folder: bool, from = ""): void {
        FilePicker.ask({
            caller: folder ? "editor:folder" : "editor",
            owner: pane,
            mode: folder ? "folder" : "many",
            title: folder ? "Open a folder" : "Open files",
            folder: from,
            start: tree.here
        }, answer => {
            for (const p of answer.ok ? answer.paths : [])
                Procedures.open(p, -1, 0);
        });
    }
    // a workspace: its file made, or one opened; and a folder put in it
    readonly property var workspaceKinds: [
        {
            name: "Workspaces",
            kinds: ["procedure"]
        }
    ]
    function pickWorkspace(fresh: bool): void {
        FilePicker.ask({
            caller: "editor:workspace",
            owner: pane,
            mode: fresh ? "save" : "open",
            title: fresh ? "Make a workspace" : "Open a workspace",
            name: fresh ? "workspace.procedure" : undefined,
            filters: workspaceKinds,
            // (it goes beside its folders, not in one)
            start: Procedures.root
        }, answer => {
            if (!answer.ok)
                return;
            if (fresh)
                Procedures.newWorkspace(answer.path, answer.replace);
            else
                Procedures.open(answer.path, -1, 0);
        });
    }
    function pickFolder(): void {
        FilePicker.ask({
            caller: "editor:folder",
            owner: pane,
            mode: "folder",
            title: "Add a folder to " + Procedures.workspaceName,
            start: tree.here
        }, answer => {
            if (answer.ok)
                addFolder(answer.path);
        });
    }
    // it comes in open, with the keys on it
    function addFolder(path: string): bool {
        if (!Procedures.addFolder(path))
            return false;
        path = Procedures.expand(path);
        const e = Object.assign({}, tree.expanded);
        e[path] = true;
        tree.expanded = e;
        tree.revealing = path;
        showTree();
        return true;
    }
    function saveAs(b: var): void {
        // (an engine's tab saves by its own commands)
        if (!b?.doc)
            return;
        FilePicker.ask({
            caller: "editor",
            owner: b,
            mode: "save",
            title: "Save " + (b.name || "untitled") + " as",
            path: b.path || Procedures.root.replace(/\/$/, "") + "/untitled"
        }, answer => {
            if (!answer.ok)
                return;
            // over a file open in a tab of its own, two tabs would hold one
            // file and the last saved win (by whatever path: through a
            // linked folder it is the same file)
            if (answer.path !== b.path && buffers.some(o => o !== b && Files.ops.sameFile(o.path, answer.path)))
                Toasts.show("Can't save as " + base(answer.path), "It is open in another tab", "block", "warn", -1, Procedures.toastFrom);
            else
                b.doc.saveAs(answer.path, answer.replace);
            focusEditor();
        });
    }
    function answered(what: string, choice: string, text: string): void {
        const b = what === "disk" || what === "recovered" ? buffer : askBuffer;
        const dir = askPaths[0] ?? Procedures.root;
        if (what === "rename")
            Files.rename(askPaths[0], text);
        else if (what === "newfile")
            newFile(text.startsWith("/") || text.startsWith("~") ? Procedures.expand(text) : dir.replace(/\/$/, "") + "/" + text);
        else if (what === "mkdir")
            Files.mkdir(dir, text);
        else if (what === "delete")
            Files.remove(askPaths);
        else if (what === "close" && b && b.external) {
            // an engine's tab: nvim writes, or quits without
            asking = "";
            b.answer(choice);
            focusEditor();
            return;
        } else if (what === "close" && b) {
            if (choice === "save") {
                closeAfterSave = b;
                save(b);
            } else if (choice === "discard") {
                asking = "";
                closeBuffer(buffers.indexOf(b), true);
                return;
            }
        } else if (what === "disk" && b) {
            if (choice === "reload")
                b.doc.reload();
            else
                b.doc.keepMine();
        } else if (what === "recovered" && b) {
            if (choice === "keep")
                b.doc.keepRecovered();
            else
                b.doc.discardRecovery();
        }
        if (asking === what)
            unask();
        else
            focusEditor();
    }

    // ---- the vim keys' commands -----------------------------------------------
    // what VimKeys.js asks of the editor (see EX and NORMAL there): :w, :q,
    // :e, gt, gd, K, ]d, Ctrl+O, :set ... A message for the status strip,
    // or ""; for "get", an option's value.
    function where(arg: string, b: var): string {
        const p = Procedures.expand(arg);
        return p.startsWith("/") ? p : (Procedures.root || Procedures.dirOf(b.path)).replace(/\/$/, "") + "/" + p;
    }
    function vimAction(b: var, name: string, arg: var): var {
        const i = tabOf(b);
        const unsaved = "E37: No write since last change (add ! to override)";
        switch (name) {
        case "save":
            if (b.edit.readOnly)
                return "E45: The file is read only";
            save(b);
            return "\"" + b.name + "\" written";
        case "saveAs":
            {
                const to = where(arg, b);
                if (CodeFiles.probe(to).exists && to !== b.path)
                    return "E13: File exists: " + Procedures.tilde(to);
                return b.doc.saveAs(to, false) ? "\"" + base(to) + "\" written" : "E212: Can't open file for writing";
            }
        case "saveAll":
            for (const x of buffers)
                if (x.dirty && !x.edit.readOnly)
                    save(x);
            return "";
        case "close":
            if (b.dirty)
                return unsaved;
            closeBuffer(i, false);
            return "";
        case "closeNow":
            closeBuffer(i, true);
            return "";
        case "quitAll":
        case "quitAllNow":
            if (name === "quitAll" && buffers.some(x => x.dirty))
                return "E37: " + buffers.filter(x => x.dirty).length + " file(s) not written (add ! to override)";
            for (let k = buffers.length - 1; k >= 0; k--)
                closeBuffer(k, true);
            return "";
        case "saveClose":
            // the file in both panes: written, and this pane closed
            if (view && splitShown) {
                if (b.dirty && b.edit.readOnly)
                    return "E45: The file is read only";
                if (b.dirty)
                    save(b);
                closePane();
                return "";
            }
            if (!b.dirty && b.doc.status === "ready") {
                closeBuffer(i, false);
                return "";
            }
            if (b.edit.readOnly)
                return "E45: The file is read only";
            closeAfterSave = b.file;
            save(b);
            return "";
        case "revert":
            if (b.doc.status === "ready")
                b.doc.reload();
            return "";
        case "name":
            return Procedures.inside(b.path, Procedures.root) && b.path !== Procedures.root ? b.path.slice(Procedures.root.replace(/\/$/, "").length + 1) : Procedures.tilde(b.path);
        case "edit":
            Procedures.open(where(arg, b), -1, 0);
            return "";
        case "split":
            // (:vsplit with no file, as Vim: the file in both panes)
            if (arg.path === "")
                return splitShown ? splitWith(arg.dir, "") : splitSame(arg.dir, false);
            return splitWith(arg.dir, where(arg.path, b));
        case "window":
            return windowKey(b, arg);
        case "tab":
            select(Math.max(0, Math.min(buffers.length - 1, arg - 1)));
            return "";
        case "tabNext":
            cycle(1);
            return "";
        case "tabPrev":
            cycle(-1);
            return "";
        case "format":
            if (!b.assist.canFormat)
                return "No formatter for this file";
            format(b);
            return "";
        case "term":
            toggleVty();
            if (dock.open)
                Qt.callLater(dock.grabKeys);
            return "";
        case "tree":
            toggleTree();
            return "";
        case "focusTree":
            showTree();
            return "";
        case "focusTerm":
            dock.open = true;
            Qt.callLater(dock.grabKeys);
            return "";
        case "definition":
            b.assist.definition(arg);
            return "";
        case "hover":
        case "faultCard":
            hoverAt(b, arg, true);
            return "";
        case "faultNext":
        case "faultPrev":
            if (b.assist.diagnostics.length === 0)
                return "No faults";
            nextFault(name === "faultPrev");
            return "";
        case "jumpBack":
            goBack();
            return "";
        case "jumpForward":
            goForward();
            return "";
        case "pushJump":
            pushJump(b, arg);
            return "";
        case "closePopups":
            if (completing)
                closeCompletion();
            closeHover();
            return "";
        case "completeNext":
        case "completePrev":
            if (completing === b && completion.items.length > 0)
                completion.move(name === "completeNext" ? 1 : -1);
            else if (b.assist.connected)
                b.assist.complete(b.edit.cursorPosition);
            return "";
        case "get":
            if (arg === "number")
                return options.number ?? Config.editor.lineNumbers;
            if (arg === "wrap")
                return options.wrap ?? Config.editor.wrap;
            if (arg === "tabWidth")
                return b.doc.tabWidth;
            if (arg === "expandTab")
                return b.doc.insertSpaces;
            return "";
        case "set":
            if (arg.name === "number" || arg.name === "wrap") {
                const o = Object.assign({}, options);
                o[arg.name] = arg.value;
                options = o;
            } else if (arg.name === "tabWidth")
                b.doc.tabWidth = Math.max(1, Math.min(16, arg.value));
            else if (arg.name === "expandTab")
                b.doc.insertSpaces = arg.value;
            return "";
        }
        return "";
    }

    // ---- keys -----------------------------------------------------------------
    // what goes up and down, out and away
    function toggleTree(): void {
        treeShown = !treeShown;
        if (treeShown)
            focusSide();
        else if (buffer || term || asking !== "")
            focusEditor();
        else
            nobody.forceActiveFocus();
    }
    function toggleVty(): void {
        dock.open = !dock.open;
        keep();
    }
    // Escape: the topmost thing up goes; false when nothing was
    function putAway(): bool {
        if (completing)
            closeCompletion();
        else if (placing)
            closePlaces();
        else if (deeper.depth > 0)
            deeper.back();
        else if (card.visible)
            closeHover();
        else if (findBar.mode !== "")
            findBar.close();
        else if (asking !== "")
            unask();
        else
            return false;
        return true;
    }
    // the editor's own keys, from wherever the keys are in it; false for
    // the item they are in to have
    function commonKeys(e: var): bool {
        const ctrl = (e.modifiers & Qt.ControlModifier) !== 0;
        const shift = (e.modifiers & Qt.ShiftModifier) !== 0;
        const alt = (e.modifiers & Qt.AltModifier) !== 0;
        const k = e.key;
        if (ctrl && !alt) {
            if (k === Qt.Key_S) {
                if (shift)
                    saveAs(buffer);
                else
                    save(buffer);
            } else if (k === Qt.Key_N)
                ask(shift ? "mkdir" : "newfile", [tree.here]);
            else if (k === Qt.Key_O)
                shift ? pickOpen(false) : showTree();
            else if (k === Qt.Key_W && !shift)
                closeTab(tabShown);
            else if (k === Qt.Key_Tab || k === Qt.Key_Backtab)
                cycle(shift || k === Qt.Key_Backtab ? -1 : 1);
            else if (k === Qt.Key_PageDown)
                cycle(1);
            else if (k === Qt.Key_PageUp)
                cycle(-1);
            else if (k === Qt.Key_B && !shift)
                toggleTree();
            else if (k === Qt.Key_F && !shift)
                find("find");
            else if (k === Qt.Key_H && !shift)
                find("replace");
            else if (k === Qt.Key_G && !shift)
                find("line");
            else if (k === Qt.Key_I && shift)
                format(buffer);
            else if (k === Qt.Key_M && shift)
                faultsShown = !faultsShown;
            else if (k === Qt.Key_Equal || k === Qt.Key_Plus)
                Procedures.seat?.zoomBy(1);
            else if (k === Qt.Key_Minus || k === Qt.Key_Underscore)
                Procedures.seat?.zoomBy(-1);
            else if (k === Qt.Key_0 && !shift)
                Procedures.seat?.zoomBy(0);
            else if (k === Qt.Key_Backslash || k === Qt.Key_Bar)
                toggleSplit(shift || k === Qt.Key_Bar ? "below" : "beside");
            else
                return false;
        } else if (k === Qt.Key_F6 && !ctrl && !alt)
            otherPane();
        else if (k === Qt.Key_F3 && !ctrl && !alt) {
            plain();
            findBar.next(shift);
        } else if (k === Qt.Key_F8 && !ctrl && !alt)
            nextFault(shift);
        else if (k === Qt.Key_F12 && !ctrl && !alt && !shift && !buffer?.paged)
            buffer?.assist.definition(buffer.edit.cursorPosition);
        else if (alt && !ctrl && k === Qt.Key_Left)
            goBack();
        else if (alt && !ctrl && k === Qt.Key_Right)
            goForward();
        else if (k === Qt.Key_Escape && !ctrl && !alt)
            return putAway();
        else
            return false;
        return true;
    }

    Keys.onPressed: event => {
        if (pane.commonKeys(event))
            event.accepted = true;
    }

    Shortcut {
        sequences: ["F4", "Ctrl+`"]
        enabled: pane.keysOn && pane.visible
        onActivated: pane.toggleVty()
    }
    Shortcut {
        sequence: "Ctrl+Shift+E"
        enabled: pane.keysOn && pane.visible
        onActivated: pane.showTree()
    }
    Shortcut {
        sequence: "Ctrl+Shift+F"
        enabled: pane.keysOn && pane.visible
        onActivated: pane.searchFolder()
    }
    Shortcut {
        sequence: "Ctrl+Shift+G"
        enabled: pane.keysOn && pane.visible
        onActivated: pane.showGit()
    }
    // (a paste in the vty, and in nvim's tab)
    Shortcut {
        sequence: "Ctrl+Shift+V"
        enabled: pane.keysOn && pane.visible && pane.canRender && pane.keysIn !== "vty"
        onActivated: pane.toggleRendered()
    }
    Shortcut {
        sequence: "Ctrl+1"
        enabled: pane.keysOn && pane.visible
        onActivated: {
            if (pane.term)
                pane.term.focusText();
            else if (pane.buffer)
                pane.buffer.focusText();
        }
    }
    // the tabs, past nvim (or Vim...) when it has the keys: everything
    // else is its own
    Shortcut {
        sequences: ["Ctrl+Tab", "Ctrl+PgDown"]
        enabled: pane.keysOn && pane.visible && !!pane.term && pane.term.screen.activeFocus
        onActivated: pane.cycle(1)
    }
    Shortcut {
        sequences: ["Ctrl+Shift+Tab", "Ctrl+Backtab", "Ctrl+PgUp"]
        enabled: pane.keysOn && pane.visible && !!pane.term && pane.term.screen.activeFocus
        onActivated: pane.cycle(-1)
    }

    // something runs in it that would end with the editor: a program in the
    // vty (a shell at its prompt is none) or an engine's tab
    function busy(): bool {
        return dock.busy() || terms.some(t => !t.over && t.kind !== "picture");
    }

    // ---- the session ----------------------------------------------------------
    function share(): void {
        Procedures.unsaved = buffers.filter(b => b.dirty).length + terms.reduce((n, t) => n + t.modified, 0);
        Procedures.openFiles = buffers.map(b => ({
                    path: b.path,
                    modified: b.dirty
                })).concat(termFiles().filter(f => !f.picture || !buffers.some(b => b.path === f.path)));
    }
    // the files open in the engine's tabs: nvim's own list, or the one
    // each tab was opened on; and the pictures
    function termFiles(): var {
        let out = [];
        for (const t of terms)
            out = out.concat(t.files.length > 0 ? t.files : t.path !== "" ? [
                {
                    path: t.path,
                    line: -1,
                    modified: t.dirty,
                    picture: t.kind === "picture"
                }
            ] : []);
        return out;
    }
    function keep(): void {
        if (restored && !edging)
            keepTimer.restart();
    }
    Timer {
        id: keepTimer

        interval: 400
        onTriggered: pane.remember()
    }
    // the files open, and new ones not on disk yet (fresh: their text
    // comes back from the recovery copy)
    function remember(): void {
        Procedures.remember({
            root: Procedures.root,
            rootChosen: Procedures.rootChosen,
            workspace: Procedures.workspace,
            files: pane.buffers.filter(b => b.path !== "" && (b.doc.status === "ready" || b.doc.status === "empty")).map(b => ({
                        path: b.path,
                        line: b.line,
                        column: b.column,
                        fresh: b.doc.status === "empty"
                    })).concat(pane.termFiles().map(f => ({
                        path: f.path,
                        line: f.line,
                        column: 0,
                        fresh: false,
                        picture: f.picture === true
                    }))),
            active: (pane.term ?? pane.buffer)?.path ?? "",
            // (viewKeys: one file in both panes, the keys in its second
            // view's pane, not its own buffer's)
            split: pane.splitShown ? {
                dir: pane.splitDir,
                other: pane.twin.path,
                otherFirst: pane.twinFirst,
                viewKeys: !!pane.view && pane.viewHere
            } : null,
            tree: pane.treeShown,
            vty: dock.open,
            treeWidth: pane.treeWidth,
            treeWidthNarrow: pane.treeWidthNarrow,
            vtyHeight: dock.dockHeight,
            expanded: Object.keys(tree.expanded),
            hinted: pane.hinted
        });
    }
    // the workspace's folder that the file shown is in is the one worked in
    readonly property string shownPath: (term ?? buffer)?.path ?? ""
    onShownPathChanged: Procedures.follow(shownPath)
    // where the cursor is, now and then
    Timer {
        id: keepCursor

        interval: 3000
        onTriggered: pane.keep()
    }
    Connections {
        target: Procedures

        function onRootChanged(): void {
            pane.keep();
        }
        function onWorkspaceChanged(): void {
            pane.keep();
        }
        // its folders open in the tree, and the tree out with the keys
        function onWorkspaceOpened(): void {
            const e = Object.assign({}, tree.expanded);
            for (const f of Procedures.folders)
                e[f] = true;
            tree.expanded = e;
            if (!pane.restored)
                return;
            pane.side = "tree";
            pane.treeShown = true;
            if (Procedures.seat)
                Qt.callLater(tree.focusView);
        }
        // the shell, or the editor's process, is to end: the edits not in
        // their recovery copies yet, and the session as it is now
        function onSettling(): void {
            for (const b of pane.buffers)
                b.doc.settle();
            keepTimer.stop();
            if (pane.restored)
                pane.remember();
        }
    }
    // the last session back (or the config's first look)
    function restore(s: var): void {
        if (s) {
            if (s.root && CodeFiles.probe(s.root).dir) {
                Procedures.root = s.root;
                Procedures.rootChosen = s.rootChosen === true;
            }
            // (gone, or no workspace any more: the folder worked in alone;
            // a broken one is said)
            if (typeof s.workspace === "string" && s.workspace !== "" && CodeFiles.probe(s.workspace).exists) {
                const at = Procedures.root;
                if (Procedures.openWorkspace(s.workspace) && Procedures.folders.includes(at))
                    Procedures.workIn(at);
            }
            treeShown = s.tree ?? Config.editor.tree;
            if (s.treeWidth > 0)
                treeWidth = s.treeWidth;
            if (s.treeWidthNarrow > 0)
                treeWidthNarrow = s.treeWidthNarrow;
            if (s.vtyHeight > 0)
                dock.dockHeight = s.vtyHeight;
            if (Array.isArray(s.expanded)) {
                const e = {};
                for (const p of s.expanded)
                    e[p] = true;
                tree.expanded = e;
            }
            // (none is read in as it is shown here: see fill)
            filling = 2;
            for (const f of s.files ?? [])
                if (f.picture === true) {
                    if (f.path && CodeFiles.probe(f.path).exists)
                        showPicture(f.path);
                } else
                // (one deleted meanwhile, with edits here: as a new file)
                if (f.path && (f.fresh === true || CodeFiles.probe(f.path).exists || CodeFiles.hasCopy(Procedures.backupDir, f.path))) {
                    // in an engine of the user's: as it always was. Else
                    // its tab now and its text after the window (fill)
                    if (engineCommand())
                        open(f.path, f.line ?? -1, f.column ?? 0);
                    else if (!buffers.some(b => b.path === f.path))
                        buffers = buffers.concat([bufferMaker.createObject(page, {
                                pane: pane,
                                path: f.path,
                                late: {
                                    line: f.line ?? -1,
                                    column: f.column ?? 0
                                }
                            })]);
                }
            // (no text was opened, which once left the last one shown)
            if (termShown < 0 && buffers.length > 0)
                select(buffers.length - 1);
            // the tab shown, by its path (an index from an older session)
            const active = typeof s.active === "string" ? buffers.findIndex(b => b.path === s.active) : s.active;
            if (active >= 0 && active < buffers.length)
                select(active);
            else if (typeof s.active === "string" && s.active !== "") {
                // a picture, or in nvim: the file shown there again
                const p = terms.find(x => x.kind === "picture" && x.path === s.active);
                const t = terms.find(x => x.kind === "nvim");
                if (p)
                    showTerm(p);
                else if (t && t.take(s.active, -1))
                    showTerm(t);
            }
            // the split, if both its files came back
            const other = s.split ? buffers.find(b => b.path === s.split.other) : null;
            if (other && buffer && (s.split.dir === "beside" || s.split.dir === "below")) {
                // (one file in both panes: its second view again, the keys
                // where they were, in the view's pane when a session has no
                // word on it)
                if (other === buffer) {
                    splitSame(s.split.dir, true);
                    if (s.split.viewKeys === false) {
                        swapView();
                        if (Procedures.seat)
                            Qt.callLater(() => pane.focusEditor());
                    }
                } else {
                    twin = other;
                    splitDir = s.split.dir;
                }
                twinFirst = s.split.otherFirst === true;
            }
            dock.open = s.vty === true;
        } else {
            treeShown = Config.editor.tree;
            dock.open = Config.editor.vty;
        }
        if (!Procedures.root)
            Procedures.root = Procedures.startDir();
        // (kept with editor.restore off too)
        const told = Procedures.session()?.hinted;
        hinted = Array.isArray(told) ? told : [];
        // (the session is not kept again until its files are all in: one
        // written before would have lost the ones still to come)
        if (buffers.some(b => b.late)) {
            filling = 2;
            fillTimer.interval = 250;
            fillTimer.restart();
        } else {
            filling = 0;
            restored = true;
        }
    }

    // ---- the header --------------------------------------------------------------
    component Menu: SetMenu {
        glyphs: true
        // (a menu opens over the window, outside its zoom, and goes with
        // the rest of the editor's text all the same)
        scale: Zoom.factor("editor")
        transformOrigin: T.Popup.TopLeft
        implicitWidth: Tokens.t(290)
        // the keys back to the text (or wherever they were) as it goes,
        // unless what was taken sends them somewhere of its own (menuThen)
        onClosed: Qt.callLater(() => {
            if (pane.menuOpen())
                return;
            const then = pane.menuThen;
            pane.menuThen = null;
            if (then)
                then();
            else
                pane.focusEditor();
        })
    }
    // What a row that sends the keys somewhere (find, the search, the
    // tree) does, kept until its menu has gone: done as the row is taken,
    // the menu's going would put the keys back in the text after it.
    property var menuThen: null
    function menuOpen(): bool {
        for (let i = 0; i < menuBar.count; i++)
            if (menuBar.menuAt(i)?.visible)
                return true;
        return false;
    }
    // the menu bar out beside the menu key
    property alias menuOut: header.menuOut
    // the menus go back in once one of their rows is taken
    function menuTaken(): void {
        menuOut = false;
    }
    function openManual(anchor: string): void {
        menuOut = false;
        Links.follow(manualUrl + "#" + anchor);
    }

    // (the parts are PaneHeader's; the line under the name is the project
    // folder, peach while anything is unsaved, and the bar beside them while
    // the file shown is)
    PaneHeader {
        id: header

        x: pane.margin
        y: pane.margin
        width: parent.width - pane.margin * 2
        height: implicitHeight
        keyName: "editorMenuKey"
        title: "PROCEDURES"
        context: (Procedures.workspace !== "" ? Procedures.workspaceName + "  ·  " : "") + Procedures.tilde(Procedures.root)
        line: Procedures.unsaved > 0 ? Procedures.unsaved + " UNSAVED" : ""
        lineTone: Procedures.unsaved > 0 ? Colours.peach : Colours.coolant
        tone: (pane.term ?? pane.buffer)?.dirty ? Colours.peach : Colours.coolant

        SetMenuBar {
            id: menuBar

            objectName: "editorMenuBar"
            width: implicitWidth
            background: null

            Menu {
                title: "File"

                Act {
                    text: "New file"
                    keys: "Ctrl+N"
                    glyph: "note_add"
                    onTriggered: {
                        pane.menuTaken();
                        pane.ask("newfile", [tree.here], null);
                    }
                }
                Act {
                    text: "New folder"
                    keys: "Ctrl+Shift+N"
                    glyph: "create_new_folder"
                    onTriggered: {
                        pane.menuTaken();
                        pane.ask("mkdir", [tree.here], null);
                    }
                }
                Act {
                    text: "Open from the tree"
                    keys: "Ctrl+O"
                    glyph: "folder_open"
                    onTriggered: {
                        pane.menuTaken();
                        pane.menuThen = () => pane.showTree();
                    }
                }
                Act {
                    text: "Open files…"
                    keys: "Ctrl+Shift+O"
                    glyph: "file_open"
                    onTriggered: {
                        pane.menuTaken();
                        pane.pickOpen(false);
                    }
                }
                Act {
                    text: "Open a folder…"
                    glyph: "drive_folder_upload"
                    onTriggered: {
                        pane.menuTaken();
                        pane.pickOpen(true);
                    }
                }
                SetMenuSeparator {}
                Act {
                    text: "New workspace…"
                    glyph: "workspaces"
                    onTriggered: {
                        pane.menuTaken();
                        pane.pickWorkspace(true);
                    }
                }
                Act {
                    text: "Open a workspace…"
                    glyph: "folder_special"
                    onTriggered: {
                        pane.menuTaken();
                        pane.pickWorkspace(false);
                    }
                }
                Act {
                    text: "Add a folder to it…"
                    glyph: "create_new_folder"
                    enabled: Procedures.workspace !== ""
                    onTriggered: {
                        pane.menuTaken();
                        pane.pickFolder();
                    }
                }
                Act {
                    text: enabled ? "Take " + pane.base(Procedures.root) + " out of it" : "Take a folder out of it"
                    glyph: "folder_off"
                    enabled: Procedures.folders.includes(Procedures.root)
                    onTriggered: {
                        pane.menuTaken();
                        Procedures.removeFolder(Procedures.root);
                    }
                }
                Act {
                    text: "Close the workspace"
                    glyph: "close"
                    enabled: Procedures.workspace !== ""
                    onTriggered: {
                        pane.menuTaken();
                        Procedures.leaveWorkspace();
                    }
                }
                SetMenuSeparator {}
                Act {
                    text: "Save"
                    keys: "Ctrl+S"
                    glyph: "save"
                    tone: !!pane.buffer && pane.buffer.dirty ? Colours.peach : undefined
                    enabled: !!pane.buffer
                    onTriggered: {
                        pane.menuTaken();
                        pane.save(pane.buffer);
                    }
                }
                Act {
                    text: "Save as…"
                    keys: "Ctrl+Shift+S"
                    glyph: "save_as"
                    enabled: !!pane.buffer
                    onTriggered: {
                        pane.menuTaken();
                        pane.saveAs(pane.buffer);
                    }
                }
                SetMenuSeparator {}
                Act {
                    text: "Close the tab"
                    keys: "Ctrl+W"
                    glyph: "tab_close"
                    enabled: pane.tabShown >= 0
                    onTriggered: {
                        pane.menuTaken();
                        pane.closeTab(pane.tabShown);
                    }
                }
            }
            Menu {
                title: "Edit"

                Act {
                    text: "Find"
                    keys: "Ctrl+F"
                    glyph: "search"
                    enabled: !!pane.buffer
                    onTriggered: {
                        pane.menuTaken();
                        pane.menuThen = () => pane.find("find");
                    }
                }
                Act {
                    text: "Replace"
                    keys: "Ctrl+H"
                    glyph: "find_replace"
                    enabled: !!pane.buffer
                    onTriggered: {
                        pane.menuTaken();
                        pane.menuThen = () => pane.find("replace");
                    }
                }
                Act {
                    text: "Search the folder"
                    keys: "Ctrl+Shift+F"
                    glyph: "manage_search"
                    onTriggered: {
                        pane.menuTaken();
                        pane.menuThen = () => pane.searchFolder();
                    }
                }
                Act {
                    text: "Go to a line"
                    keys: "Ctrl+G"
                    glyph: "format_list_numbered"
                    enabled: !!pane.buffer
                    onTriggered: {
                        pane.menuTaken();
                        pane.menuThen = () => pane.find("line");
                    }
                }
                SetMenuSeparator {}
                Act {
                    text: "Format"
                    keys: "Ctrl+Shift+I"
                    glyph: "format_align_left"
                    enabled: !!pane.buffer && pane.buffer.assist.canFormat && !pane.buffer.assist.formatting
                    onTriggered: {
                        pane.menuTaken();
                        pane.format(pane.buffer);
                    }
                }
                // editor.formatOnSave, flipped here and kept in shell.json
                Act {
                    text: "Format on save"
                    checkable: true
                    checked: Config.editor.formatOnSave
                    onTriggered: {
                        pane.menuTaken();
                        Procedures.toggleFormatOnSave();
                        checked = Qt.binding(() => Config.editor.formatOnSave);
                    }
                }
            }
            Menu {
                title: "View"

                Act {
                    text: "File tree"
                    keys: "Ctrl+B"
                    checkable: true
                    checked: pane.treeShown
                    onTriggered: {
                        pane.menuTaken();
                        pane.toggleTree();
                        checked = Qt.binding(() => pane.treeShown);
                    }
                }
                Act {
                    text: "Git"
                    keys: "Ctrl+Shift+G"
                    glyph: "account_tree"
                    onTriggered: {
                        pane.menuTaken();
                        pane.menuThen = () => pane.showGit();
                    }
                }
                Act {
                    text: "Terminal (VTY)"
                    keys: "F4"
                    checkable: true
                    checked: dock.open
                    onTriggered: {
                        pane.menuTaken();
                        pane.toggleVty();
                        checked = Qt.binding(() => dock.open);
                    }
                }
                Act {
                    readonly property int count: pane.buffer ? pane.buffer.assist.errors + pane.buffer.assist.warnings : 0

                    text: count > 0 ? "Faults (" + count + ")" : "Faults"
                    keys: "Ctrl+Shift+M"
                    checkable: true
                    checked: pane.faultsShown
                    onTriggered: {
                        pane.menuTaken();
                        pane.faultsShown = !pane.faultsShown;
                        checked = Qt.binding(() => pane.faultsShown);
                    }
                }
                Act {
                    text: pane.drawable || pane.term ? "SVG drawn" : "Markdown laid out"
                    keys: "Ctrl+Shift+V"
                    checkable: true
                    checked: pane.rendering
                    enabled: pane.canRender
                    onTriggered: {
                        pane.menuTaken();
                        pane.toggleRendered();
                        checked = Qt.binding(() => pane.rendering);
                    }
                }
                SetMenuSeparator {}
                Act {
                    text: pane.splitShown && pane.splitDir === "beside" ? "Close the split" : "Split beside"
                    keys: "Ctrl+\\"
                    glyph: "vertical_split"
                    enabled: !pane.term && pane.buffers.length > 0
                    onTriggered: {
                        pane.menuTaken();
                        pane.menuThen = () => pane.toggleSplit("beside");
                    }
                }
                Act {
                    text: pane.splitShown && pane.splitDir === "below" ? "Close the split" : "Split below"
                    keys: "Ctrl+Shift+\\"
                    glyph: "horizontal_split"
                    enabled: !pane.term && pane.buffers.length > 0
                    onTriggered: {
                        pane.menuTaken();
                        pane.menuThen = () => pane.toggleSplit("below");
                    }
                }
                Act {
                    text: pane.view ? "One pane again" : "This file in both panes"
                    glyph: "splitscreen"
                    enabled: !pane.term && !!pane.buffer
                    onTriggered: {
                        pane.menuTaken();
                        pane.menuThen = () => pane.view ? pane.unsplit() : pane.splitSame(pane.splitShown ? pane.splitDir : "beside", false);
                    }
                }
                Act {
                    text: "The other pane"
                    keys: "F6"
                    glyph: "swap_horiz"
                    enabled: pane.splitShown
                    onTriggered: {
                        pane.menuTaken();
                        pane.menuThen = () => pane.otherPane();
                    }
                }
                SetMenuSeparator {}
                Act {
                    text: "Larger text"
                    keys: "Ctrl+="
                    glyph: "zoom_in"
                    onTriggered: Procedures.seat?.zoomBy(1)
                }
                Act {
                    text: "Smaller text"
                    keys: "Ctrl+-"
                    glyph: "zoom_out"
                    onTriggered: Procedures.seat?.zoomBy(-1)
                }
                Act {
                    text: "Text at its usual size"
                    keys: "Ctrl+0"
                    glyph: "fit_screen"
                    onTriggered: Procedures.seat?.zoomBy(0)
                }
            }
            Menu {
                title: "Help"

                Act {
                    text: "The editor's manual"
                    glyph: "menu_book"
                    onTriggered: pane.openManual("procedures-text-editor")
                }
                Act {
                    text: "Its Vim keys"
                    glyph: "keyboard"
                    onTriggered: pane.openManual("vim-keys")
                }
            }
        }
    }
    // the manual, online (the package doesn't carry it)
    readonly property string manualUrl: "https://github.com/taksyon/criticality-shell/blob/main/docs/manual.md"

    // ---- the body: tree | tabs, text, faults, status --------------------------------
    Item {
        id: body

        objectName: "editorBody"
        // the least the text keeps beside the tree, however far its edge
        // is dragged or the window narrowed
        readonly property real textLeast: Tokens.t(280)
        // the widest the tree can be dragged here: all but that and the edge
        // between them (no share of the body: in a narrow window, a tiled
        // one, the tree may be the wider of the two)
        readonly property real treeMost: Math.max(Tokens.t(150), width - Tokens.t(10) - textLeast)
        // the widest it is by itself, with nothing dragged at this size:
        // never more than 45% of the body, and on a narrow one (a tiled
        // window, the bench on a small screen) it gives way so the text
        // keeps t(520)
        readonly property real treeSoft: Math.min(width * 0.45, width - Tokens.t(520))
        // this body has a width of its own (pane.treeWidthNarrow): it is
        // too narrow for the one dragged in a wider window, or was dragged
        // past what it gives by itself
        readonly property bool treeOwn: pane.treeWidthNarrow > 0 && (pane.treeWidth > treeSoft || pane.treeWidthNarrow > treeSoft)
        // the tree's width: as dragged here, up to treeMost; else as
        // dragged where there was room (pane.treeWidth, which is kept, so
        // the tree is that wide again once the window has the room), up to
        // treeSoft. Never under t(150), what its tabs and the key to fold
        // it take
        readonly property real treeRoom: Math.max(Tokens.t(150), treeOwn ? Math.min(pane.treeWidthNarrow, treeMost) : Math.min(pane.treeWidth, treeSoft))
        // the tree out and at rest: only then is the text beside it laid
        // out narrow. While it slides (and with it away) the text keeps
        // the whole width and is only moved along, its far edge cut off:
        // laying a file out again (and its gutter, its marks, a vty's
        // rows) at every frame of the slide made a large window crawl.
        // (Dragged, it is at rest: its width comes a moment after treeRoom,
        // and the text went to the whole width and back at every step.)
        readonly property bool narrow: pane.treeShown && (pane.edging || treeColumn.width >= treeRoom)

        clip: !narrow && treeColumn.width > 0
        x: pane.margin
        y: header.y + header.height + Tokens.t(10)
        width: parent.width - pane.margin - pane.edge
        height: Math.max(0, parent.height - y - dock.height - prompt.height - pane.margin)

        Item {
            id: treeColumn

            // on its way out or in
            property bool sliding: false
            readonly property real goal: pane.treeShown ? body.treeRoom : 0

            width: goal
            height: parent.height
            clip: true
            visible: width > 0
            onWidthChanged: if (width === goal)
                sliding = false

            Connections {
                target: pane

                function onTreeShownChanged(): void {
                    treeColumn.sliding = treeColumn.width !== (pane.treeShown ? body.treeRoom : 0);
                }
            }
            Behavior on width {
                enabled: !splitter.pressed
                NumberAnimation {
                    duration: Tokens.anim.normal
                    easing.type: Easing.OutCubic
                }
            }

            // what is on it comes out with its edge, and goes back with it
            // (the width of the window changing it stays where it is)
            Item {
                id: sideSled

                objectName: "editorSideSled"
                x: treeColumn.sliding ? treeColumn.width - width : 0
                width: body.treeRoom
                height: parent.height

                Rectangle {
                    width: body.treeRoom
                    height: parent.height
                    color: Colours.display
                    border.color: Colours.displayEdge
                    border.width: 1
                }
                SideTabs {
                    id: sideTabs

                    x: 1
                    y: 1
                    width: body.treeRoom - 2
                    height: implicitHeight
                    shown: pane.side
                    tabs: [
                        {
                            key: "tree",
                            glyph: "folder_open",
                            tip: "The file tree (Ctrl+Shift+E)"
                        },
                        {
                            key: "search",
                            glyph: "manage_search",
                            tip: "Search the folder (Ctrl+Shift+F)"
                        },
                        {
                            key: "git",
                            glyph: "account_tree",
                            tip: "Git: what changed, commit, sync (Ctrl+Shift+G)"
                        }
                    ]
                    onPicked: key => pane.showSide(key)
                    onFolded: pane.toggleTree()
                }
                FileTree {
                    id: tree

                    objectName: "editorTree"
                    visible: pane.side === "tree"
                    x: 1
                    y: sideTabs.y + sideTabs.height
                    width: body.treeRoom - 2
                    height: jobStrip.y - y
                    pane: pane
                    root: Procedures.root || Files.home
                    roots: Procedures.workspace !== "" ? Procedures.folders : null
                    active: (pane.term ?? pane.buffer)?.path ?? ""
                    dirty: pane.dirty
                    // (a workspace file opens the workspace)
                    onOpenFile: path => Procedures.isWorkspace(path) ? Procedures.open(path, -1, 0) : pane.open(path, -1, 0)
                    onAsk: (what, paths) => pane.ask(what, paths, null)
                    onExpandedChanged: pane.keep()
                }
                FolderPick {
                    id: folderPick

                    visible: pane.side !== "tree" && Procedures.folders.length > 1
                    x: 1
                    y: tree.y
                    width: body.treeRoom - 2
                    height: implicitHeight
                }
                SearchPanel {
                    id: searchPanel

                    visible: pane.side === "search"
                    x: 1
                    y: folderPick.y + folderPick.height
                    width: body.treeRoom - 2
                    height: jobStrip.y - y
                    pane: pane
                    root: Procedures.root || Files.home
                    onOpenAt: (path, line, column) => pane.open(path, line, column)
                }
                GitPanel {
                    id: gitPanel

                    visible: pane.side === "git"
                    x: 1
                    y: searchPanel.y
                    width: body.treeRoom - 2
                    height: searchPanel.height
                    pane: pane
                    root: Procedures.root || Files.home
                    onOpenFile: path => pane.open(path, -1, 0)
                }
                JobStrip {
                    id: jobStrip

                    objectName: "editorJobs"
                    x: 1
                    y: parent.height - 1 - height
                    width: body.treeRoom - 2
                    onDone: pane.giveKeysBack()
                }
                FocusEdge {
                    objectName: "editorSideEdge"
                    on: pane.keysNow !== null && pane.keysIn === "side"
                    tone: Colours.displayCoolant
                }
            }
            HoverFocus {
                id: sideHover

                when: !pane.keysHeld
                onEntered: if (!pane.within(treeColumn, pane.keysNow))
                    pane.focusSide()
                onHoveredChanged: pane.crossed(treeColumn, hovered)
            }
        }
        // drag for a wider tree
        Item {
            id: split

            x: treeColumn.width
            width: pane.treeShown ? Tokens.t(10) : 0
            height: parent.height

            Rectangle {
                anchors.centerIn: parent
                width: Tokens.t(2)
                height: Tokens.t(48)
                visible: pane.treeShown
                color: splitter.pressed ? Colours.coolant : splitter.containsMouse ? Colours.edgeStrong : Colours.edge
            }
            MouseArea {
                id: splitter

                property real fromX
                property real fromW
                // pane.treeWidth as the drag began
                property real kept

                anchors.fill: parent
                enabled: pane.treeShown
                hoverEnabled: true
                cursorShape: Qt.SizeHorCursor
                onPressed: mouse => {
                    Sounds.play("tick");
                    // (on the pane, not the window, which is not at its
                    // scale while it is zoomed)
                    fromX = mapToItem(pane, mouse.x, mouse.y).x;
                    fromW = treeColumn.width;
                    kept = pane.treeWidth;
                }
                onPositionChanged: mouse => {
                    if (!pressed)
                        return;
                    const w = Math.max(Tokens.t(160), Math.min(body.treeMost, fromW + mapToItem(pane, mouse.x, mouse.y).x - fromX));
                    if (kept > body.treeSoft || w > body.treeSoft) {
                        // a width for a body as narrow as this one. One
                        // dragged where there was more room is not lost by
                        // it; a lesser one goes up with it
                        pane.treeWidthNarrow = w;
                        pane.treeWidth = Math.max(kept, w);
                    } else {
                        pane.treeWidth = w;
                        if (pane.treeWidthNarrow > body.treeSoft)
                            pane.treeWidthNarrow = 0;
                    }
                }
            }
        }

        Item {
            id: main

            x: split.x + split.width
            width: body.narrow ? parent.width - x : parent.width
            height: parent.height
            // in a window of its own this reaches the window's right edge:
            // what is lit here (the tab shown, the key to the page, the bar
            // on a pane of the split) ends a pixel short of it, as
            // FocusEdge's line does and for its reason
            readonly property real inEdge: pane.edge === 0 ? 1 : 0

            // the left column folded away stands here: its key out again
            SideCell {
                id: sideKey

                objectName: "editorSideOut"
                visible: !pane.treeShown
                glyph: "left_panel_open"
                tip: "The file tree, the search and git, out again (Ctrl+B)"
                onClicked: pane.toggleTree()
            }
            TabStrip {
                id: tabs

                x: sideKey.visible ? sideKey.width + Tokens.t(6) : 0
                width: parent.width - x - (pageKey.visible ? pageKey.width + Tokens.t(6) : 0) - main.inEdge
                height: implicitHeight
                buffers: pane.tabList
                current: pane.tabShown
                // (none for one file in both panes: its tab is lit)
                second: pane.splitShown && !pane.view ? pane.buffers.indexOf(pane.twin) : -1
                onPicked: i => pane.pickTab(i)
                onClosing: i => pane.closeTab(i)
            }
            SideCell {
                id: pageKey

                objectName: "editorRender"
                visible: pane.canRender
                x: parent.width - width - main.inEdge
                glyph: pane.drawable || pane.term ? "image" : "menu_book"
                lit: pane.rendering
                tip: lit ? "The text again (Ctrl+Shift+V)" : pane.drawable ? "Drawn, as it is saved (Ctrl+Shift+V)" : "Laid out to be read (Ctrl+Shift+V)"
                onClicked: pane.toggleRendered()
            }
            FindBar {
                id: findBar

                y: tabs.height
                width: parent.width
                height: implicitHeight
                pane: pane
                buffer: pane.buffer
            }
            TrustLine {
                id: trustLine

                objectName: "editorTrustLine"
                y: findBar.y + findBar.height
                width: parent.width
                height: implicitHeight
                buffer: pane.term ? null : pane.buffer
            }

            // the text: every buffer is here, the one shown visible
            Item {
                id: page

                y: trustLine.y + trustLine.height
                width: parent.width
                height: parent.height - y - vimLine.height - faultList.height - status.height
                // a pane of the split, the gap between them its seam
                readonly property real seam: Tokens.t(10)
                readonly property size half: Qt.size(Math.floor((width - seam) / 2), Math.floor((height - seam) / 2))

                // has the keys when nothing is open and the left column, folded
                // away, may not keep them (Delete there trashes a file)
                Item {
                    id: nobody
                }

                // the split's seam, and a bar on the pane the tabs, find and
                // saving go by, dimmed while the keys are not in the text (the
                // pane that has them is lit all round: CodeBuffer)
                Rectangle {
                    z: 3
                    visible: pane.splitShown
                    x: pane.buffer?.x ?? 0
                    y: pane.buffer?.y ?? 0
                    // (the pane at the right: not onto the window's last pixel)
                    width: pane.splitDir === "beside" ? (pane.buffer?.width ?? 0) - (x + (pane.buffer?.width ?? 0) >= page.width ? main.inEdge : 0) : Tokens.t(3)
                    height: pane.splitDir === "beside" ? Tokens.t(3) : pane.buffer?.height ?? 0
                    color: Colours.alpha(Colours.coolant, pane.keysIn === "text" ? 1 : 0.4)
                }
                Rectangle {
                    objectName: "editorSplitSeam"
                    z: 3
                    visible: pane.splitShown
                    readonly property bool beside: pane.splitDir === "beside"
                    x: beside ? page.half.width + (page.seam - width) / 2 : (page.width - width) / 2
                    y: beside ? (page.height - height) / 2 : page.half.height + (page.seam - height) / 2
                    width: beside ? Tokens.t(2) : Tokens.t(48)
                    height: beside ? Tokens.t(48) : Tokens.t(2)
                    color: Colours.edge
                }

                // nothing open
                Column {
                    anchors.centerIn: parent
                    visible: pane.buffers.length === 0 && pane.terms.length === 0
                    spacing: Tokens.t(12)

                    Icon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "description"
                        size: Tokens.ti(40)
                        color: Colours.overlay0
                    }
                    Txt {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "NO PROCEDURE OPEN"
                        label: true
                        color: Colours.label
                    }
                    // (wrapped within the room: the assistant window's
                    // editor can be narrow)
                    Txt {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(implicitWidth, parent.parent.width - Tokens.t(24))
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: "Pick a file from the tree (Ctrl+O), or make one (Ctrl+N)"
                        color: Colours.overlay0
                        font.pixelSize: Tokens.font.small
                    }
                }

                CompletionList {
                    id: completion

                    z: 5
                    visible: !!pane.completing && items.length > 0
                    width: Math.min(implicitWidth, page.width)
                    height: implicitHeight
                    onChosen: i => pane.acceptCompletion(i)
                    onHeightChanged: pane.placeCompletion()
                }
                CompletionList {
                    id: places

                    objectName: "definitionList"
                    z: 5
                    visible: !!pane.placing && items.length > 0
                    width: Math.min(Tokens.t(620), page.width)
                    height: implicitHeight
                    // the line's number is at the end of its label
                    labelElide: Text.ElideMiddle
                    labelShare: 0.6
                    onChosen: i => pane.takePlace(i)
                    onHeightChanged: pane.placePlaces()
                }
                HoverCard {
                    id: card

                    z: 4
                    visible: false
                    width: implicitWidth
                    height: implicitHeight
                    ink: pane.ink
                    maxWidth: Math.max(Tokens.t(120), Math.min(Tokens.t(600), page.width))
                    maxHeight: Math.max(Tokens.t(60), Math.min(Tokens.t(360), Math.max(pane.hoverOver, pane.hoverUnder)))
                    onFollowed: link => pane.followDoc(link)
                    onWidthChanged: if (visible)
                        pane.placeHover()
                    onHeightChanged: if (visible)
                        pane.placeHover()
                    onHoveredChanged: if (!hovered && !pane.hoverKeyed)
                        hoverAway.restart()
                }
                HoverStack {
                    id: deeper

                    objectName: "hoverStack"
                    anchors.fill: parent
                    z: 4
                    base: card
                    assist: pane.hoverBuffer?.assist ?? null
                    ink: pane.ink
                    maxWidth: card.maxWidth
                    onFollowed: link => pane.followDoc(link)
                    onHoveredChanged: if (!hovered && !pane.hoverKeyed)
                        hoverAway.restart()
                }
                Timer {
                    id: hoverAway

                    interval: 500
                    onTriggered: if (!pane.cardPointed && !pane.hoverKeyed)
                        pane.closeHover()
                }
            }

            VimLine {
                id: vimLine

                y: page.y + page.height
                width: parent.width
                height: implicitHeight
                buffer: pane.buffer
            }
            FaultList {
                id: faultList

                y: vimLine.y + vimLine.height
                width: parent.width
                // never more than a third of the column: with the vty up the
                // text keeps most of what's left
                height: Math.min(implicitHeight, Math.round(parent.height / 3))
                buffer: pane.buffer
                shown: pane.faultsShown
                onPicked: fault => {
                    if (pane.buffer) {
                        pane.buffer.goTo(fault.line, fault.column);
                        pane.buffer.focusText();
                    }
                }
                onShut: {
                    pane.faultsShown = false;
                    pane.focusEditor();
                }
            }
            StatusStrip {
                id: status

                objectName: "editorStatus"
                y: parent.height - height
                width: parent.width
                // (nvim and the rest draw their own; and with no file open
                // there is nothing to say)
                height: pane.term || !pane.buffer ? 0 : implicitHeight
                visible: !pane.term && !!pane.buffer
                buffer: pane.buffer
                onFaultsClicked: pane.faultsShown = !pane.faultsShown
            }
        }
    }

    // ---- the vty ------------------------------------------------------------------
    FilesTerminal {
        id: dock

        x: pane.margin
        y: body.y + body.height
        width: parent.width - pane.margin - pane.edge
        height: implicitHeight
        keepAlive: true
        quiet: !pane.restored
        directory: (Procedures.workspace !== "" ? Procedures.vtyRoot : Procedures.root) || Files.home
        // the text keeps a few lines at least, with the find bar and the
        // faults up (on a short bench too)
        maxHeight: Math.max(minHeight, pane.height - body.y - prompt.height - pane.margin - Tokens.t(300))
        onOpenChanged: if (!open)
            pane.focusEditor()
        onDockHeightChanged: pane.keep()

        HoverFocus {
            id: vtyHover

            when: !pane.keysHeld && dock.open
            onEntered: dock.grabKeys()
            onHoveredChanged: pane.crossed(dock, hovered)
        }
        // (round the glass the screen is behind, not its name over it)
        FocusEdge {
            objectName: "editorVtyEdge"
            on: pane.keysNow !== null && pane.keysIn === "vty"
            onOnChanged: {
                let i = pane.keysLast;
                while (on && i && !(i instanceof Display))
                    i = i.parent;
                if (on)
                    parent = i ?? dock;
            }
            tone: Colours.displayCoolant
        }
    }

    // A press in a part, dragged out of it: a selection. (Known before it is
    // let go: the pointer comes into the other part at that moment.) Over all
    // of it, only watching.
    Item {
        anchors.fill: parent
        z: 1000

        PointHandler {
            id: grip

            // the part it went down in
            property Item part: null

            function partAt(): Item {
                return [pane.term, pane.buffer, pane.twin, dock, treeColumn].find(i => i?.visible && i.contains(i.mapFromItem(null, point.scenePosition))) ?? null;
            }

            acceptedButtons: Qt.LeftButton
            onActiveChanged: if (active) {
                part = partAt();
                pane.strayed = null;
            }
            onPointChanged: if (active && part !== treeColumn)
                pane.strayed = partAt() === part ? null : part
        }
    }

    // ---- the questions --------------------------------------------------------------
    PromptStrip {
        id: prompt

        x: pane.margin
        anchors.bottom: parent.bottom
        anchors.bottomMargin: pane.margin
        width: parent.width - pane.margin - pane.edge
        height: implicitHeight
        what: pane.asking !== "" ? pane.asking : pane.buffer?.doc.recovered ? "recovered" : pane.buffer?.doc.changedOnDisk ? "disk" : ""
        paths: pane.asking !== "" ? pane.askPaths : []
        buffer: pane.asking !== "" ? pane.askBuffer : pane.buffer
        onAnswered: (what, choice, text) => pane.answered(what, choice, text)
        onCancelled: pane.unask()
    }

    // a name the tree's job is about to use is taken: asked here while the
    // editor is a process of its own. (In the core it is Fuel handling's
    // window that asks, for every job.)
    Loader {
        id: clash

        objectName: "editorClash"
        anchors.fill: parent
        z: 20
        active: Role.app

        sourceComponent: ClashPrompt {
            // (not tree.activeFocus: that is true of the field a path is
            // typed in too)
            quiet: tree.listFocus ? 0 : 700
            fmt: QtObject {
                function shortDir(p: string): string {
                    return Procedures.tilde(p);
                }
                function size(n: real): string {
                    return Files.size(n);
                }
            }
            // (answered, or its job cancelled some other way)
            onOpenChanged: if (!open)
                pane.giveKeysBack()
        }
    }

    // a buffer, made by open()
    Component {
        id: bufferMaker

        CodeBuffer {
            id: made

            // 0 the whole page, 1 the first pane of a split, 2 the second;
            // -1 not shown
            readonly property int slot: !pane.splitShown ? (pane.buffer === made ? 0 : -1) : made === pane.buffer ? (pane.twinFirst ? 2 : 1) : made === pane.twin ? (pane.twinFirst ? 1 : 2) : -1
            readonly property bool beside: pane.splitDir === "beside"

            x: slot === 2 && beside ? parent.width - width : 0
            y: slot === 2 && !beside ? parent.height - height : 0
            width: slot > 0 && beside ? page.half.width : parent.width
            height: slot > 0 && !beside ? page.half.height : parent.height
            visible: slot >= 0
            shown: slot >= 0
            // one of the last session's, picked before its turn came
            onShownChanged: if (shown && late && pane.filling < 2)
                pane.fill(made)
        }
    }
    // an engine's tab, made by openOutside()
    Component {
        id: termMaker

        TermBuffer {
            id: madeTerm

            anchors.fill: parent
            visible: pane.term === madeTerm
        }
    }
    // a picture's tab, made by showPicture()
    Component {
        id: pictureMaker

        PictureBuffer {
            id: madePicture

            anchors.fill: parent
            visible: pane.term === madePicture
        }
    }
}
