// modules/editor/CodeBuffer.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import Criticality
import qs.config
import qs.services
import qs.components
import "VimKeys.js" as VimKeys

// One open file in the editor (EditorPane makes one per tab): the text on
// display glass, with the line numbers and fault marks down its gutter.
//
// A QML TextEdit does the typing, the selection, input methods and undo;
// its CodeDocument (the plugin) reads and writes the file, colours the
// syntax, keeps recovery copies and does the editing the keys below ask
// for, each one undo step; its CodeAssist talks to the language's server
// (faults, completion, hover, definition) and formats. CodeMarks, under the
// text, draws the faults' squiggles and the find matches. The fault under
// the pointer (in the text, or its mark in the gutter) is lit, and after a
// short rest the pane's card says what it is.
//
// Keys here (the rest go to the pane): Enter indents the new line, Tab and
// Shift+Tab indent and outdent (the lines of a selection), Backspace in
// leading spaces goes back a whole stop, Ctrl+/ comments lines,
// Ctrl+Space completes, Ctrl+I shows what is under the cursor, F12 or
// Ctrl+click goes to the definition, Ctrl+C/X/V copy, cut and paste
// through the Wayland clipboard (wl-copy, wl-paste). A right click, the
// Menu key or Shift+F10 opens the text's menu (EditorPane's textMenu).
//
// With editor.vim the keys go through Vim's modes first (VimKeys.js, `vim`
// here): normal mode takes every key, insert mode hands back what Vim
// doesn't use and the keys above go on as before. The cursor is a block
// outside insert mode; `vimState` is what the status strip and the
// command line (VimLine.qml) show. Every Vim change is one step on the
// TextEdit's own undo stack (CodeDocument.replaceRange).
//
// A second view of a file (the split showing one file in both panes) is a
// CodeBuffer with `original` set to the file's own: its own TextEdit,
// cursor, selection, scroll and Vim mode, over the original's text
// (CodeDocument.original carries each change across). Saving, the undo
// history and the language server are the original's: `assist` is its, and
// undo() and redo() step through its stack.
Item {
    id: buffer

    required property Item pane
    // the file; before a new file's first save, where it is to go
    property string path: ""
    // the file's own buffer, when this is a second view of it (not a tab)
    property Item original: null
    // the buffer that is the file's: the original, or this one
    readonly property Item file: original ?? buffer
    readonly property alias doc: doc
    // (a second view asks the original's server: the text is the same)
    readonly property CodeAssist assist: original ? original.assist : ownAssist
    readonly property alias edit: edit
    readonly property alias flick: flick
    readonly property alias hoverFocus: hoverFocus
    readonly property string name: path.slice(path.lastIndexOf("/") + 1)
    readonly property bool dirty: doc.modified
    // the cursor, 0-based
    readonly property var at: (doc.revision, doc.lineColumn(edit.cursorPosition))
    readonly property int line: at.line ?? 0
    readonly property int column: at.column ?? 0
    // A Markdown file laid out to be read, in place of its text (Ctrl+Shift+V,
    // MarkdownPage.qml): each view of a file by itself, so that one pane of a
    // split can show the page of what is typed in the other. A file too long
    // to be laid out in a moment has none.
    readonly property bool markdown: doc.languageId === "markdown" && edit.length < 200000
    property bool rendered: false
    readonly property bool paged: rendered && markdown
    readonly property alias sheet: sheet.item
    onPagedChanged: {
        const had = pane.keysLast !== null && pane.within(buffer, pane.keysLast);
        if (paged) {
            pane.closeHover();
            sheet.active = true;
            sheet.item.goTo(flick.contentHeight > flick.height ? flick.contentY / (flick.contentHeight - flick.height) : 0);
        } else if (sheet.item) {
            flick.contentY = Math.round(Math.max(0, flick.contentHeight - flick.height) * sheet.item.share);
            sheet.active = false;
        }
        // (after the bindings: the text is hidden until then, and takes
        // none; unless they were sent on meanwhile, to find's field say)
        if (had)
            Qt.callLater(() => {
                if (!pane.keysLast || pane.within(buffer, pane.keysLast))
                    buffer.focusText();
            });
    }
    // a save is waiting for the format before it (editor.formatOnSave)
    property bool savePending: false
    // and is written anyway if the format never comes back (CodeAssist
    // gives it the pane's budget; this is past that, in case)
    Timer {
        interval: buffer.pane ? buffer.pane.formatBudget + 2000 : 6000
        running: buffer.savePending
        onTriggered: {
            buffer.savePending = false;
            buffer.write();
        }
    }
    // the code's size: editor.fontSize at the text size (Ctrl+= zooms the
    // whole editor: EditorSeat)
    readonly property int codePx: Math.max(6, Math.round(Config.editor.fontSize * Tokens.font.scale))
    // (advanceWidth() is a call, not a property: the font is read for the
    // binding to follow a change of face or size)
    readonly property real charWidth: (fm.font, fm.advanceWidth(" "))
    // (:set wrap and :set number, with the vim keys, hold for the session)
    readonly property bool wrap: pane.options.wrap ?? Config.editor.wrap
    // The width the text is laid out at: the view's, but kept at its last
    // while the seat's window is being resized (EditorSeat.host, the
    // ReflowHold over the glass), so the text re-wraps once when the size
    // rests and not at every step. Without windows.holdTextOnResize, or
    // on the bench, it is the view's width directly. A drag of the tree's
    // edge holds it everywhere, setting or not, till the edge is let go
    // of; a file not shown waits till it is shown (`waiting`), or letting
    // go would lay out every open file at once.
    readonly property real laidWidth: reflow.laidWidth
    // it is in a pane, not behind another tab
    property bool shown: true
    // a file of the last session whose text is still to be read in
    // (EditorPane.fill): where its cursor goes then, {line, column}
    property var late: null
    property bool waiting: false
    readonly property bool edging: pane.edging
    onEdgingChanged: if (edging)
        waiting = !shown
    onShownChanged: waiting = edging && !shown

    // a second view's file is where the original's is, renamed or saved as
    Binding {
        when: !!buffer.original
        target: buffer
        property: "path"
        value: buffer.original?.path ?? ""
    }
    // a server's answer goes to the view of the file it was asked from:
    // this one, or the second view of it the pane has (`asking` is the
    // pane's focused buffer, or the one its card is up over)
    function answerer(asking: var): Item {
        return asking && asking.original === buffer ? asking : buffer;
    }
    // the cursor, the selection and the scroll of another view of the
    // file: the one going, its pane staying
    function lookLike(other: Item): void {
        const a = other.edit.selectionStart, z = other.edit.selectionEnd, c = other.edit.cursorPosition;
        if (a === z)
            edit.cursorPosition = c;
        else if (c === a)
            edit.select(z, a);
        else
            edit.select(a, z);
        const x = other.flick.contentX, y = other.flick.contentY;
        Qt.callLater(() => {
            flick.contentX = x;
            flick.contentY = y;
        });
    }
    // a step back or forward through the file's history; a second view's
    // own stack is kept empty, so it steps through the original's
    function undo(): void {
        if (!original) {
            edit.undo();
            return;
        }
        const p = doc.undo();
        if (p >= 0)
            edit.cursorPosition = p;
    }
    function redo(): void {
        if (!original) {
            if (edit.canRedo)
                edit.redo();
            return;
        }
        const p = doc.redo();
        if (p >= 0)
            edit.cursorPosition = p;
    }

    // the file in, or a new file for one that isn't there (the first save
    // makes it; until then its recovery copy keeps what is typed). False
    // when it can't be opened (doc.error says why).
    function load(): bool {
        const info = CodeFiles.probe(path);
        if (!info.exists)
            return doc.create(path);
        return doc.load(path);
    }
    function focusText(): void {
        if (paged && sheet.item)
            sheet.item.forceActiveFocus();
        else
            edit.forceActiveFocus();
    }
    // the cursor to a line and column (0-based), the line a third of the
    // way down the view
    function goTo(line: int, column: int): void {
        rendered = false;
        edit.cursorPosition = doc.positionOf(Math.max(0, line), Math.max(0, column));
        centre();
    }
    function centre(): void {
        const r = edit.cursorRectangle;
        flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, r.y - flick.height / 3));
    }
    function ensureVisible(): void {
        const r = edit.cursorRectangle;
        if (r.y < flick.contentY)
            flick.contentY = Math.max(0, r.y - Tokens.t(2));
        else if (r.y + r.height > flick.contentY + flick.height)
            flick.contentY = r.y + r.height - flick.height + Tokens.t(2);
        if (!wrap) {
            const margin = charWidth * 4;
            if (r.x < flick.contentX + margin)
                flick.contentX = Math.max(0, r.x - margin);
            else if (r.x + margin > flick.contentX + flick.width)
                flick.contentX = Math.min(Math.max(0, flick.contentWidth - flick.width), r.x + margin - flick.width);
        }
    }
    // ---- whole lines, by their numbers -------------------------------------
    // A press on a line's number selects the line, a drag on to others all of
    // them, up or down, line breaks and all. The cursor goes with the
    // pointer, so the view follows it past the top or the foot. With Shift
    // they are added to what was selected (`linesHeld`: the line pressed and
    // that selection, or the cursor).
    property var linesHeld: null

    function holdLines(line: int, adding: bool): void {
        linesHeld = {
            line: line,
            start: adding ? edit.selectionStart : edit.length,
            end: adding ? edit.selectionEnd : 0
        };
        pickLines(line);
    }
    function pickLines(to: int): void {
        const held = linesHeld;
        if (!held)
            return;
        const up = to < held.line;
        const last = doc.lineSpan(up ? held.line : to);
        const start = Math.min(held.start, doc.lineSpan(up ? to : held.line).start);
        if (vim && !vim.line && !vim.inserting()) {
            // (a place on the last line, not its end: whole lines are V's)
            const foot = Math.max(last.start, held.end > held.start ? held.end - 1 : held.end);
            vimBusy = true;
            try {
                vim.selectLines(up ? foot : start, up ? start : foot);
            } finally {
                vimBusy = false;
            }
            vimShow();
            return;
        }
        const end = Math.max(held.end, Math.min(last.end + 1, edit.length));
        edit.select(up ? end : start, up ? start : end);
    }
    // write it out: a new file is made where `path` says
    function write(): bool {
        if (original)
            return original.write();
        if (doc.status === "empty")
            return doc.saveAs(path, false);
        return doc.save();
    }

    // ---- the fault under the pointer --------------------------------------------
    // the document's faults (read once a change, not once a pointer move)
    readonly property var faults: doc.diagnostics
    // the fault lit in the text (its place in `faults`): the one the
    // pointer is on, else the one a card asked for by a key is up for; -1
    // for none
    property int pointFault: -1
    property int cardFault: -1
    readonly property int hotFault: pointFault >= 0 ? pointFault : cardFault
    // the gutter line whose mark the pointer is on; -1 for none
    property int hotLine: -1
    onFaultsChanged: {
        pointFault = -1;
        cardFault = -1;
        hotLine = -1;
        pane.faultsMoved(buffer);
    }

    // the position of the character under a point of the text, -1 when the
    // point is on none (past a line's end, under the last line)
    function charAt(p: point): int {
        const pos = edit.positionAt(p.x, p.y);
        const r = edit.positionToRectangle(pos);
        if (p.y < r.y - 2 || p.y > r.y + r.height + 2)
            return -1;
        // (positionAt gives the nearest gap between characters)
        if (p.x >= r.x)
            return p.x - r.x <= charWidth * 1.5 ? pos : -1;
        return r.x - p.x <= charWidth * 1.5 ? pos - 1 : -1;
    }
    // what the resting pointer was about to ask is not asked: a key did
    function pointerSpent(): void {
        dwell.stop();
    }
    // the faults whose squiggle is under a position (their places in
    // `faults`, the worst first): the range as CodeMarks draws it, an empty
    // one on the character there, or on the last of the line
    function faultsUnder(pos: int): var {
        if (pos < 0 || faults.length === 0)
            return [];
        const lc = doc.lineColumn(pos);
        const span = doc.lineSpan(lc.line);
        const length = span.end - span.start;
        const out = [];
        for (let i = 0; i < faults.length; i++) {
            const d = faults[i];
            if (lc.line < d.line || lc.line > d.endLine)
                continue;
            let s = d.line === lc.line ? Math.max(0, Math.min(length, d.column)) : 0;
            let e = d.endLine === lc.line ? Math.max(0, Math.min(length, d.endColumn)) : length;
            if (e <= s) {
                if (s < length)
                    e = s + 1;
                else if (length > 0) {
                    s = length - 1;
                    e = length;
                } else
                    continue;
            }
            if (lc.column >= s && lc.column < e)
                out.push(i);
        }
        return out.sort((a, b) => faults[a].severity - faults[b].severity);
    }
    // the faults a line's gutter mark stands for: the ones starting on it
    // first, then those running over it
    function faultsOnLine(line: int): var {
        const from = [], over = [];
        for (let i = 0; i < faults.length; i++) {
            const d = faults[i];
            if (d.line === line)
                from.push(i);
            else if (d.line < line && d.endLine >= line && line <= d.line + 200)
                over.push(i);
        }
        const worst = (a, b) => faults[a].severity - faults[b].severity;
        return from.sort(worst).concat(over.sort(worst));
    }

    // ---- vim keys (editor.vim) ------------------------------------------------
    // the keys' state, or null without editor.vim
    property var vim: null
    // what the strip and the command line show: the mode's name, the keys
    // of a command being typed, a recording, the : / ? line ({type, text,
    // at}), a message (bad: an error), and where Vim's cursor is
    property var vimState: ({
            mode: "",
            pending: "",
            recording: "",
            line: null,
            message: "",
            bad: false,
            pos: 0
        })
    // the cursor is a block: Vim, out of insert and replace mode
    readonly property bool vimBlock: vim !== null && vimState.mode !== "INSERT" && vimState.mode !== "REPLACE"
    // Vim moves the cursor itself: not to be read back as a click
    property bool vimBusy: false
    readonly property bool vimWanted: Config.editor.vim
    onVimWantedChanged: vimSetup()
    readonly property var vimMaps: Config.editor.vimMaps
    onVimMapsChanged: if (vim)
        vim.setMaps(vimMaps)

    function vimSetup(): void {
        if (vimWanted && !vim) {
            vim = VimKeys.create(vimHost());
            vim.setMaps(vimMaps);
            vim.sync();
            vimShow();
        } else if (!vimWanted && vim) {
            edit.overwriteMode = false;
            vim = null;
            vimState = {
                mode: "",
                pending: "",
                recording: "",
                line: null,
                message: "",
                bad: false,
                pos: 0
            };
        }
    }
    function vimShow(): void {
        if (!vim)
            return;
        const l = vim.line;
        vimState = {
            mode: vim.modeName(),
            pending: vim.pending(),
            recording: vim.recordingName(),
            line: l ? {
                type: l.type,
                text: l.text,
                at: l.at
            } : null,
            message: vim.message,
            bad: vim.messageBad,
            pos: vim.pos
        };
    }
    // a key by its Vim name through the modes; true when Vim took it
    function vimFeed(name: string): bool {
        vimBusy = true;
        let taken = false;
        try {
            taken = vim.feed(name);
        } finally {
            vimBusy = false;
        }
        vimShow();
        return taken;
    }
    // the text and the editor, for VimKeys.js (positions are offsets)
    function vimHost(): var {
        let cached = "";
        let rev = -1;
        const lineHeight = () => Math.max(1, edit.cursorRectangle.height);
        return {
            text: () => {
                if (rev !== doc.revision) {
                    cached = doc.text();
                    rev = doc.revision;
                }
                return cached;
            },
            readOnly: () => edit.readOnly,
            cursor: () => edit.cursorPosition,
            setCursor: p => {
                edit.cursorPosition = Math.max(0, Math.min(edit.length, p));
            },
            selection: () => ({
                        start: edit.selectionStart,
                        end: edit.selectionEnd
                    }),
            select: (a, c) => {
                const n = edit.length;
                edit.select(Math.max(0, Math.min(n, a)), Math.max(0, Math.min(n, c)));
            },
            replace: (s, e, t) => {
                doc.replaceRange(s, e, t);
            },
            undoSteps: () => doc.undoSteps(),
            redoSteps: () => doc.redoSteps(),
            undo: () => buffer.undo(),
            redo: () => buffer.redo(),
            setClipboard: t => pane.copyText(t),
            getClipboard: then => pane.readClipboard(text => {
                    vimBusy = true;
                    try {
                        then(text);
                    } finally {
                        vimBusy = false;
                    }
                    vimShow();
                }),
            indentUnit: () => doc.indentUnit,
            view: () => {
                const h = lineHeight();
                const top = edit.positionAt(0, flick.contentY + edit.topPadding);
                const bottom = edit.positionAt(0, Math.max(flick.contentY, flick.contentY + flick.height - h));
                return {
                    top: top,
                    bottom: Math.max(top, bottom),
                    rows: Math.max(1, Math.floor(flick.height / h))
                };
            },
            scrollLines: n => {
                const h = lineHeight();
                flick.contentY = Math.max(0, Math.min(Math.max(0, flick.contentHeight - flick.height), flick.contentY + n * h));
            },
            scrollTo: (pos, how) => {
                const r = edit.positionToRectangle(pos);
                const most = Math.max(0, flick.contentHeight - flick.height);
                if (how === "top")
                    flick.contentY = Math.max(0, Math.min(most, r.y - edit.topPadding));
                else if (how === "centre")
                    flick.contentY = Math.max(0, Math.min(most, r.y + r.height / 2 - flick.height / 2));
                else if (how === "bottom")
                    flick.contentY = Math.max(0, Math.min(most, r.y + r.height - flick.height + edit.bottomPadding));
                else
                    buffer.ensureVisible();
            },
            setOverwrite: on => {
                edit.overwriteMode = on;
            },
            highlight: (pattern, cs) => doc.setFind(pattern, cs, true, false),
            comment: (s, e) => doc.toggleComment(s, e),
            action: (name, arg) => pane.vimAction(buffer, name, arg) ?? "",
            changed: () => {},
            timer: ms => {
                if (ms > 0) {
                    vimTimer.interval = ms;
                    vimTimer.restart();
                } else
                    vimTimer.stop();
            }
        };
    }
    Timer {
        id: vimTimer

        // a map's keys, held for its next one: on as themselves
        onTriggered: if (buffer.vim) {
            buffer.vimBusy = true;
            try {
                buffer.vim.timeout();
            } finally {
                buffer.vimBusy = false;
            }
            buffer.vimShow();
        }
    }
    // the keys through Vim; true when they are dealt with, false for the
    // text's own keys below (insert mode only)
    function vimKeys(e: var): bool {
        const name = VimKeys.keyName(Qt, e);
        if (name === "")
            return false;
        const inserting = vim.inserting();
        // the completion list: Ctrl+Y takes, Ctrl+E shuts, Escape shuts it
        // and leaves insert mode
        if (pane.completing === buffer && inserting) {
            if (name === "<C-y>" && completionTake())
                return true;
            if (name === "<C-e>") {
                pane.closeCompletion();
                return true;
            }
            if (name === "<Esc>" || name === "<C-[>" || name === "<C-c>")
                pane.closeCompletion();
            else if (pane.completionKeys(e))
                return true;
        }
        if (vimFeed(name))
            return true;
        if (inserting && vim.inserting())
            return false;
        // normal and visual mode: what Vim leaves is the editor's (Escape
        // putting things away, Ctrl+S, F8...), never typed into the text
        pane.commonKeys(e);
        return true;
    }
    function completionTake(): bool {
        if (pane.completions.items.length === 0)
            return false;
        pane.acceptCompletion(pane.completions.index);
        return true;
    }
    // the cursor or the selection moved by the pointer (or the pane)
    function vimSync(): void {
        if (vim && !vimBusy) {
            vim.sync();
            vimShow();
        }
    }
    Component.onCompleted: vimSetup()

    // ---- keys --------------------------------------------------------------
    // the text's own keys; false for the pane to try
    function keys(e: var): bool {
        const ctrl = (e.modifiers & Qt.ControlModifier) !== 0;
        const shift = (e.modifiers & Qt.ShiftModifier) !== 0;
        const alt = (e.modifiers & Qt.AltModifier) !== 0;
        const k = e.key;
        const selStart = edit.selectionStart, selEnd = edit.selectionEnd;
        const picked = selStart !== selEnd;

        // the text's menu at the cursor (ahead of Vim, which takes every key)
        if (k === Qt.Key_Menu || shift && !ctrl && !alt && k === Qt.Key_F10) {
            const r = edit.cursorRectangle;
            pane.textMenuAt(buffer, Qt.point(r.x, r.y + r.height), true);
            return true;
        }
        if (pane.placing === buffer && pane.placeKeys(e))
            return true;
        if (vim && vimKeys(e))
            return true;
        if (pane.completing === buffer && pane.completionKeys(e))
            return true;
        // read only: the keys that edit do nothing (a cut only copies)
        if (edit.readOnly) {
            if (ctrl && !alt && !shift && k === Qt.Key_X) {
                if (picked)
                    pane.copyText(edit.selectedText);
                return true;
            }
            const plain = !ctrl && !alt;
            if (plain && [Qt.Key_Return, Qt.Key_Enter, Qt.Key_Tab, Qt.Key_Backtab, Qt.Key_Backspace].includes(k))
                return true;
            if (ctrl && !alt && (k === Qt.Key_Slash || k === Qt.Key_Question || k === Qt.Key_V && !shift))
                return true;
        }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            if (ctrl || alt)
                return false;
            edit.cursorPosition = doc.newline(selStart, selEnd);
        } else if (k === Qt.Key_Tab && !ctrl && !alt) {
            const r = doc.indent(selStart, selEnd, false);
            if (r.start === r.end)
                edit.cursorPosition = r.end;
            else
                edit.select(r.start, r.end);
        } else if (k === Qt.Key_Backtab && !ctrl && !alt) {
            const r = doc.indent(selStart, selEnd, true);
            if (r.start === r.end)
                edit.cursorPosition = r.end;
            else
                edit.select(r.start, r.end);
        } else if (k === Qt.Key_Backspace && !ctrl && !alt && !shift && !picked) {
            const p = doc.smartBackspace(edit.cursorPosition);
            if (p < 0)
                return false;
            edit.cursorPosition = p;
        } else if (ctrl && !alt && (k === Qt.Key_Slash || k === Qt.Key_Question)) {
            const r = doc.toggleComment(selStart, selEnd);
            if (picked)
                edit.select(r.start, r.end);
            else
                edit.cursorPosition = r.end;
        } else if (original && ctrl && !alt && !shift && k === Qt.Key_Z) {
            buffer.undo();
        } else if (ctrl && !alt && (k === Qt.Key_Y && !shift || k === Qt.Key_Z && shift)) {
            // redo by both names, whatever the platform theme says
            buffer.redo();
        } else if (ctrl && !shift && k === Qt.Key_C) {
            if (picked)
                pane.copyText(edit.selectedText);
        } else if (ctrl && !shift && k === Qt.Key_X) {
            if (picked) {
                pane.copyText(edit.selectedText);
                edit.remove(selStart, selEnd);
            }
        } else if (ctrl && !shift && k === Qt.Key_V) {
            pane.pasteInto(buffer);
        } else if (ctrl && !shift && k === Qt.Key_Space) {
            buffer.assist.complete(edit.cursorPosition);
        } else if (ctrl && !shift && k === Qt.Key_I) {
            // (not on to the end, which puts the card away)
            pane.hoverAt(buffer, edit.cursorPosition, true);
            return true;
        } else {
            // typed: the server's trigger characters open completion, and an
            // open list follows the word
            const ch = e.text;
            if (ch.length === 1 && !ctrl && !alt && ch >= " ")
                Qt.callLater(() => buffer.typed(ch));
            return false;
        }
        pane.closeHover();
        return true;
    }
    function typed(ch: string): void {
        pane.closeHover();
        if (pane.completing === buffer)
            pane.refilter();
        else if (buffer.assist.connected && buffer.assist.triggers(ch))
            buffer.assist.complete(edit.cursorPosition);
    }

    // ---- the file ------------------------------------------------------------
    // (before the TextEdit: it holds the TextEdit's document)
    CodeDocument {
        id: doc

        textDocument: edit.textDocument
        original: buffer.original ? buffer.original.doc : null
        styles: buffer.pane.styles
        tabWidth: Config.editor.tabWidth
        insertSpaces: Config.editor.insertSpaces
        detectIndent: Config.editor.detectIndent
        highlight: Config.editor.highlight
        // (what is on show is coloured first: a long file's colours come in
        // slices)
        viewTop: flick.contentY - edit.topPadding
        viewHeight: flick.height
        maxBytes: Math.max(1, Config.editor.maxFileMiB) * 1048576
        backupDir: Procedures.backupDir

        onFailed: message => {
            buffer.pane.saveFailed(buffer);
            Toasts.show("Procedures", message, "error", "error", -1, Procedures.toastFrom);
        }
        onSaved: savedPath => {
            buffer.path = savedPath;
            buffer.pane.wasSaved(buffer);
        }
        onReloaded: buffer.ensureVisible()
        onContentsChange: (position, removed, added) => {
            if (buffer.vim)
                buffer.vim.textChanged(position, removed, added);
        }
    }
    // (a second view's stays idle: the server has the file open once, from
    // the original)
    CodeAssist {
        id: ownAssist

        document: buffer.original ? null : doc
        client: !buffer.original && Config.editor.lsp && doc.status === "ready" && doc.languageId !== "" ? (Procedures.servers.revision, Procedures.servers.clientFor(doc.languageId, doc.path)) : null
        docsFolder: Quickshell.shellDir + "/assets/docs"
        pythonHelper: Quickshell.shellDir + "/modules/editor/python_docs.py"
        formatter: !buffer.original && doc.languageId !== "" ? (Procedures.servers.revision, Procedures.servers.formatterFor(doc.languageId)) : ""

        onCompletions: (pos, items, incomplete) => buffer.pane.showCompletions(buffer.answerer(buffer.pane.buffer), pos, items, incomplete)
        onHovered: (pos, answer) => buffer.pane.showHover(buffer.answerer(buffer.pane.hoverBuffer), pos, answer)
        onLocated: (path, line, column) => buffer.pane.jump(path, line, column)
        onPlaces: list => buffer.pane.showPlaces(buffer.answerer(buffer.pane.buffer), list)
        onNotFound: buffer.pane.noDefinition(buffer)
        // the view stays on the text it showed: where the cursor's line
        // stood in it as the formatted text went in, it stands after
        // (lines above may have come or gone)
        property real anchor: NaN
        onReplacing: anchor = edit.cursorRectangle.y - flick.contentY
        onFormatted: (ok, message, cursor) => {
            if (cursor >= 0) {
                edit.cursorPosition = cursor;
                if (!isNaN(anchor))
                    flick.contentY = Math.max(0, Math.min(Math.max(0, flick.contentHeight - flick.height), edit.cursorRectangle.y - anchor));
            }
            anchor = NaN;
            // before a save it is no error: the file is written as it was
            if (!ok && message && buffer.savePending)
                Toasts.show("Saved unformatted: " + buffer.name, message, "format_align_left", "warn", 7000, Procedures.toastFrom);
            else if (!ok && message)
                Toasts.show("Couldn't format " + buffer.name, message, "error", "error", -1, Procedures.toastFrom);
            if (buffer.savePending) {
                buffer.savePending = false;
                buffer.write();
            }
        }
    }
    FontMetrics {
        id: fm

        font: edit.font
    }

    // ---- the glass -------------------------------------------------------------
    Display {
        id: glass

        anchors.fill: parent
        padding: 1

        Item {
            id: face

            width: glass.width - 2
            height: glass.height - 2
            visible: !buffer.paged

            CodeGutter {
                id: gutter

                objectName: "gutter"

                x: Tokens.t(4)
                width: implicitWidth
                height: parent.height
                textureSize: Zoom.texture(gutter)
                document: doc
                contentY: flick.contentY
                topPadding: edit.topPadding
                font: edit.font
                numberScale: 0.8
                currentLine: buffer.line
                numbers: buffer.pane.options.number ?? Config.editor.lineNumbers
                // the cursor's line number, the others, the cursor line's tint
                textColour: Colours.displayText
                dimColour: Colours.alpha(Colours.displayLabel, 0.7)
                currentColour: Colours.alpha(Colours.displayGrid, 0.9)
                errorColour: Colours.displayAccent
                warningColour: Colours.displayHazard
                infoColour: Colours.displayBlue
                hotLine: buffer.hotLine
                // a fault's mark under the pointer: lit at once, its card
                // after a short rest
                HoverHandler {
                    id: gutterHover

                    onPointChanged: {
                        if (!hovered)
                            return;
                        const line = gutter.lineAt(point.position.y);
                        const marked = doc.faultAt(line) > 0 ? line : -1;
                        if (marked === buffer.hotLine)
                            return;
                        buffer.hotLine = marked;
                        if (marked >= 0)
                            gutterDwell.restart();
                        else {
                            gutterDwell.stop();
                            buffer.pane.pointerOff(buffer);
                        }
                    }
                    onHoveredChanged: if (!hovered) {
                        gutterDwell.stop();
                        buffer.hotLine = -1;
                        buffer.pane.pointerOff(buffer);
                    }
                }
                Timer {
                    id: gutterDwell

                    interval: 300
                    onTriggered: if (buffer.hotLine >= 0)
                        buffer.pane.faultsAtLine(buffer, buffer.hotLine)
                }
                onLineClicked: (line, modifiers) => {
                    buffer.holdLines(line, (modifiers & Qt.ShiftModifier) !== 0);
                    buffer.focusText();
                }
                onLineDragged: line => buffer.pickLines(line)
            }
            Rectangle {
                id: rule

                x: gutter.x + gutter.width + Tokens.t(3)
                width: 1
                height: parent.height
                color: Colours.displayEdge
            }

            // the cursor's line, faintly lit, under the marks and the text
            Item {
                x: flick.x
                y: flick.y
                width: flick.width
                height: flick.height
                clip: true

                Rectangle {
                    y: edit.cursorRectangle.y - flick.contentY
                    width: parent.width
                    height: edit.cursorRectangle.height
                    visible: edit.selectionStart === edit.selectionEnd
                    color: Colours.alpha(Colours.displayGrid, 0.9)
                }
            }

            // the squiggles and the find boxes, under the text
            CodeMarks {
                x: flick.x
                y: flick.y
                width: flick.width
                height: flick.height
                document: doc
                contentX: flick.contentX
                contentY: flick.contentY
                leftPadding: edit.leftPadding
                topPadding: edit.topPadding
                hot: buffer.hotFault
            }

            Flickable {
                id: flick

                x: rule.x + 1
                width: parent.width - x
                height: parent.height
                clip: true
                contentWidth: buffer.wrap ? width : Math.max(width, edit.implicitWidth + buffer.charWidth * 2)
                contentHeight: Math.max(height, edit.implicitHeight + height / 2)
                flickableDirection: buffer.wrap ? Flickable.VerticalFlick : Flickable.AutoFlickDirection
                boundsBehavior: Flickable.StopAtBounds
                pixelAligned: true
                // the card is for a place in the text: it goes as that moves
                onContentYChanged: buffer.pane.scrolled(buffer)
                onContentXChanged: buffer.pane.scrolled(buffer)

                T.ScrollBar.vertical: T.ScrollBar {
                    objectName: "codeBar"
                    width: Tokens.t(7)
                    // (a long file in a low window: still enough to see)
                    minimumSize: Math.min(1, Tokens.t(24) / Math.max(1, height))
                    visible: size < 1
                    contentItem: Rectangle {
                        implicitWidth: Tokens.t(7)
                        color: Colours.alpha(Colours.displayLabel, 0.5)
                    }
                }
                T.ScrollBar.horizontal: T.ScrollBar {
                    height: Tokens.t(7)
                    minimumSize: Math.min(1, Tokens.t(24) / Math.max(1, width))
                    visible: !buffer.wrap && size < 1
                    contentItem: Rectangle {
                        implicitHeight: Tokens.t(7)
                        color: Colours.alpha(Colours.displayLabel, 0.5)
                    }
                }

                Coast {
                    target: flick
                }

                TextEdit {
                    id: edit

                    width: buffer.wrap ? buffer.laidWidth : Math.max(buffer.laidWidth, implicitWidth)
                    leftPadding: Tokens.t(6)
                    rightPadding: Tokens.t(6)
                    topPadding: Tokens.t(4)
                    bottomPadding: Tokens.t(4)
                    textFormat: TextEdit.PlainText
                    // a link into the Nix store, say: shown, not typed in
                    readOnly: doc.readOnly
                    wrapMode: buffer.wrap ? TextEdit.Wrap : TextEdit.NoWrap
                    // (the gutter and `fm`, so charWidth, are in edit.font)
                    font.family: Procedures.face
                    font.pixelSize: buffer.codePx
                    font.weight: Font.Normal
                    color: Zoom.ink(edit, Colours.displayText)
                    selectionColor: Colours.alpha(Colours.displayCoolant, 0.35)
                    selectedTextColor: Colours.displayText
                    cursorDelegate: Rectangle {
                        width: Math.max(2, Tokens.t(2))
                        color: Colours.displayCoolant
                        visible: edit.activeFocus && blink.on && !buffer.vimBlock

                        QtObject {
                            id: blink

                            property bool on: true
                        }
                        Timer {
                            interval: 530
                            repeat: true
                            running: edit.activeFocus
                            onRunningChanged: blink.on = true
                            onTriggered: blink.on = !blink.on
                        }
                        Connections {
                            target: edit

                            function onCursorPositionChanged(): void {
                                blink.on = true;
                            }
                        }
                    }
                    tabStopDistance: Math.max(1, doc.tabWidth) * buffer.charWidth
                    persistentSelection: true
                    selectByMouse: true
                    // (dense text from outlines would take gigabytes: a
                    // little soft while zoomed instead)
                    renderType: doc.dense ? TextEdit.NativeRendering : Zoom.renderType(edit)

                    Keys.onPressed: event => {
                        if (buffer.keys(event) || buffer.pane.commonKeys(event))
                            event.accepted = true;
                    }
                    onCursorRectangleChanged: buffer.ensureVisible()
                    onCursorPositionChanged: {
                        buffer.vimSync();
                        buffer.pane.cursorMoved(buffer);
                    }
                    onActiveFocusChanged: if (activeFocus)
                        buffer.pane.focusedBuffer(buffer)

                    // the pointer resting on a word: what it is. On a
                    // fault's squiggle the fault is lit at once and its
                    // card comes sooner (it needs no answer from a server).
                    HoverHandler {
                        id: hover

                        // where the pointer last was (-1: not on the text)
                        property point last: Qt.point(-1, -1)

                        // a hand with Ctrl held: a click goes to the definition
                        cursorShape: (point.modifiers & Qt.ControlModifier) && buffer.assist.connected ? Qt.PointingHandCursor : Qt.IBeamCursor
                        onPointChanged: {
                            if (!hovered)
                                return;
                            // (the window says where the pointer is again
                            // with every frame it draws, the cursor's
                            // blink too: only a move counts, or the rest
                            // would never be long enough)
                            const at = point.position;
                            if (at.x === last.x && at.y === last.y)
                                return;
                            last = at;
                            const under = buffer.faultsUnder(buffer.charAt(point.position));
                            const hot = under.length > 0 ? under[0] : -1;
                            buffer.pointFault = hot;
                            dwell.interval = hot >= 0 ? 240 : 480;
                            dwell.restart();
                            buffer.pane.pointerAt(buffer, point.position, true, hot);
                        }
                        onHoveredChanged: if (!hovered) {
                            dwell.stop();
                            last = Qt.point(-1, -1);
                            buffer.pointFault = -1;
                            buffer.pane.pointerAt(buffer, Qt.point(0, 0), false, -1);
                        }
                    }
                    Timer {
                        id: dwell

                        interval: 480
                        onTriggered: {
                            // over the text itself, not the space after a line
                            const pos = buffer.charAt(hover.point.position);
                            // (along one squiggle the card stays as it is)
                            if (pos >= 0 && !buffer.pane.showsFault(buffer, buffer.pointFault))
                                buffer.pane.hoverAt(buffer, pos, false);
                        }
                    }
                    // Vim's block cursor, on the character it is on (in
                    // visual mode the TextEdit's own is at the selection's
                    // far end), as wide as it is laid out (a proportional
                    // face's W, a tab), a space at a line's end; hollow
                    // while the keys are elsewhere
                    Rectangle {
                        readonly property rect at: (doc.revision, edit.width, edit.font, buffer.codePx, edit.positionToRectangle(buffer.vimState.pos))
                        readonly property rect next: (doc.revision, edit.width, edit.font, buffer.codePx, edit.positionToRectangle(buffer.vimState.pos + 1))

                        objectName: "vimBlock"
                        visible: buffer.vimBlock
                        x: at.x
                        y: at.y
                        width: Math.max(2, next.y === at.y && next.x > at.x ? next.x - at.x : buffer.charWidth)
                        height: at.height
                        color: edit.activeFocus ? Colours.alpha(Colours.displayCoolant, 0.55) : "transparent"
                        border.width: edit.activeFocus ? 0 : 1
                        border.color: Colours.displayCoolant
                    }
                    // a right click: the text's menu (EditorPane.textMenuAt)
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: (point, button) => buffer.pane.textMenuAt(buffer, point.position, false)
                    }
                    // Ctrl+click: to the definition
                    TapHandler {
                        acceptedModifiers: Qt.ControlModifier
                        acceptedButtons: Qt.LeftButton
                        onTapped: (point, button) => {
                            Sounds.play("tick");
                            // (the cursor goes along: Alt+Left comes back here)
                            edit.cursorPosition = edit.positionAt(point.position.x, point.position.y);
                            buffer.assist.definition(edit.cursorPosition);
                        }
                    }
                }
            }
        }

        Loader {
            id: sheet

            active: false
            width: face.width
            height: face.height
            sourceComponent: MarkdownPage {
                buffer: buffer
                onActiveFocusChanged: if (activeFocus)
                    buffer.pane.focusedBuffer(buffer)
            }
        }

        // the text's width held while the seat's window is resized, and
        // the glass as it was fading into the text laid out again
        ReflowHold {
            id: reflow

            objectName: "codeHold"
            width: face.width
            height: face.height
            host: Procedures.seat?.host ?? null
            gripped: buffer.edging || buffer.waiting
            target: face
            ground: Colours.display
            liveWidth: flick.width
        }
    }

    // the keys as the pointer comes in, and the light while they are here
    HoverFocus {
        id: hoverFocus

        when: !buffer.pane.keysHeld
        onEntered: buffer.focusText()
        onHoveredChanged: buffer.pane.crossed(buffer, hovered)
    }
    FocusEdge {
        objectName: "editorTextEdge"
        on: edit.activeFocus || (sheet.item?.activeFocus ?? false)
        tone: Colours.displayCoolant
    }
}
