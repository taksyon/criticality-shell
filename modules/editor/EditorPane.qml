// modules/editor/EditorPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.files

// PROCEDURES: the text editor itself (EditorDepot keeps the one there is;
// the window and the bench show it).
//
//   header     the name, the project folder, and the keys: TREE and VTY
//              (latching: out or put away), NEW, SAVE, FORMAT, FIND,
//              FAULTS
//   tree       the project folder down the left (FileTree.qml); drag its
//              edge to size it
//   tabs       the open files (TabStrip.qml), over the text of the one
//              shown (CodeBuffer.qml), with find (FindBar.qml), the fault
//              list (FaultList.qml) and the status strip (StatusStrip.qml)
//   vty        a shell along the bottom, in the project folder: Fuel
//              handling's docked terminal, kept running while it is down
//   prompt     its questions (PromptStrip.qml)
//
// Keys (from the text, the tree, or the keys): Ctrl+S save, Ctrl+Shift+S
// save as, Ctrl+N new file, Ctrl+O the tree, Ctrl+W close, Ctrl+Tab and
// Ctrl+PgDn/PgUp the next and previous tab, Ctrl+B the tree out or away,
// Ctrl+F find, Ctrl+H replace, Ctrl+G go to a line, F3 the next match,
// Ctrl+Shift+I format, Ctrl+Shift+M the faults, F8 the next fault,
// Alt+Left back from a definition, Escape puts away what is up. From
// anywhere in it, the vty too: F4 or Ctrl+` the vty, Ctrl+Shift+E the
// tree, Ctrl+1 the text.
FocusScope {
    id: pane

    // the window shortcuts are on (the seat it sits in says)
    property bool keysOn: true
    // room round the edges
    property real margin: Tokens.t(14)

    // the CodeBuffers open, in tab order, and the one shown
    property var buffers: []
    property int current: -1
    readonly property var buffer: current >= 0 && current < buffers.length ? buffers[current] : null

    property bool treeShown: Config.editor.tree
    property real treeWidth: Tokens.t(280)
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
    // back from a definition: [{path, pos}]
    property var history: []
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
    readonly property alias vty: dock
    readonly property alias hoverCard: card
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
        return m;
    }
    onDirtyChanged: share()
    onBuffersChanged: {
        share();
        keep();
    }
    onCurrentChanged: {
        if (completing)
            closeCompletion();
        closeHover();
        keep();
    }
    onTreeShownChanged: keep()
    onTreeWidthChanged: keep()

    // ---- opening and closing -------------------------------------------------
    function base(p: string): string {
        return p.slice(p.lastIndexOf("/") + 1);
    }
    // a file (at a 0-based line, -1 for none) or a folder: Procedures.open
    // has made it the project folder already
    function open(path: string, line: int, column: int): void {
        const info = CodeFiles.probe(path);
        if (info.dir) {
            treeShown = true;
            if (Procedures.seat)
                Qt.callLater(tree.focusView);
            return;
        }
        let i = buffers.findIndex(b => b.path === path);
        if (i < 0) {
            const b = bufferMaker.createObject(page, {
                pane: pane,
                path: path
            });
            if (!b.load()) {
                const why = {
                    large: "Bigger than " + Config.editor.maxFileMiB + " MiB (editor.maxFileMiB)",
                    binary: "Not text",
                    unreadable: "It can't be read",
                    missing: "It isn't there"
                }[b.doc.error] ?? b.doc.error;
                Toasts.show("Can't open " + base(path), why, "block", "warn", -1);
                b.destroy();
                return;
            }
            buffers = buffers.concat([b]);
            i = buffers.length - 1;
        }
        select(i);
        if (line >= 0) {
            const b = buffers[i];
            Qt.callLater(() => b.goTo(line, column));
        }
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
        current = i;
        const b = buffers[i];
        tree.reveal(b.path);
        if (Procedures.seat)
            Qt.callLater(() => b.focusText());
    }
    function cycle(by: int): void {
        if (buffers.length > 0)
            select((current + by + buffers.length) % buffers.length);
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
        if (completing === b)
            closeCompletion();
        if (hoverBuffer === b)
            closeHover();
        // a discard: no recovery copy is left to be offered
        if (b.dirty)
            b.doc.discardRecovery();
        const was = current;
        buffers = buffers.filter(x => x !== b);
        if (i < was)
            current = was - 1;
        else if (was >= buffers.length)
            current = buffers.length - 1;
        else
            current = was;
        if (asking !== "" && askBuffer === b)
            unask();
        b.destroy();
        if (buffer)
            select(current);
        else if (Procedures.seat)
            Qt.callLater(tree.focusView);
    }
    // where the keys go when the pane comes up, or a prompt goes
    function focusEditor(): void {
        if (asking !== "")
            prompt.ready();
        else if (buffer)
            buffer.focusText();
        else
            tree.focusView();
    }
    function focusedBuffer(b: var): void {
        if (b !== buffer) {
            const i = buffers.indexOf(b);
            if (i >= 0)
                current = i;
        }
    }

    // ---- saving --------------------------------------------------------------
    function save(b: var): void {
        if (!b)
            return;
        if (Config.editor.formatOnSave && b.doc.status === "ready" && !b.edit.readOnly && b.assist.canFormat && !b.assist.formatting) {
            b.savePending = true;
            b.assist.format(b.edit.cursorPosition);
            return;
        }
        b.write();
    }
    // a save that didn't happen: a SAVE in the close question is off
    function saveFailed(b: var): void {
        if (closeAfterSave === b)
            closeAfterSave = null;
    }
    function wasSaved(b: var): void {
        Sounds.play("tick");
        if (closeAfterSave === b) {
            closeAfterSave = null;
            closeBuffer(buffers.indexOf(b), true);
        }
        share();
        keep();
    }
    function format(b: var): void {
        if (b && !b.edit.readOnly && b.assist.canFormat && !b.assist.formatting)
            b.assist.format(b.edit.cursorPosition);
    }

    // ---- open files follow Fuel handling's renames and moves -------------------
    Connections {
        target: Files

        function onFinished(words: string, cmd: var, code: int): void {
            if (code !== 0 || !cmd || cmd[0] !== "mv")
                return;
            const args = Array.from(cmd);
            const at = args.indexOf("--");
            const t = args.indexOf("-t");
            if (t >= 0) {
                const dest = args[t + 1];
                for (const p of args.slice(at + 1))
                    pane.follow(p, dest + "/" + pane.base(p));
            } else if (args.includes("-T"))
                pane.follow(args[at + 1], args[at + 2]);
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
        const e = buffer.edit;
        const sel = e.selectedText;
        findBar.open(mode, sel.indexOf("\n") < 0 && sel.indexOf("\u2029") < 0 ? sel : "");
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
        keepCursor.restart();
    }

    // ---- hover ---------------------------------------------------------------
    // what is at `pos`: the server's word on it, and the faults there
    function hoverAt(b: var, pos: int, keyed: bool): void {
        hoverBuffer = b;
        hoverPos = pos;
        hoverKeyed = keyed;
        if (b.assist.connected)
            b.assist.hover(pos);
        else
            showHover(b, pos, "", false);
    }
    function showHover(b: var, pos: int, text: string, markdown: bool): void {
        if (b !== buffer || b !== hoverBuffer || pos !== hoverPos)
            return;
        const faults = b.faultsAt(pos);
        if (text === "" && faults === "") {
            card.visible = false;
            return;
        }
        card.markdown = markdown;
        card.text = faults === "" ? text : text === "" ? (markdown ? faults.replace(/\n/g, "  \n") : faults) : markdown ? faults.replace(/\n/g, "  \n") + "\n\n---\n\n" + text : faults + "\n\n" + text;
        const r = b.edit.positionToRectangle(pos);
        const p = b.edit.mapToItem(page, r.x, r.y);
        hoverPoint = Qt.point(p.x, p.y);
        Qt.callLater(placeHover);
        card.visible = true;
    }
    function placeHover(): void {
        const p = hoverPoint;
        const lineH = buffer ? buffer.edit.cursorRectangle.height : Tokens.t(18);
        card.x = Math.max(0, Math.min(page.width - card.width, p.x - Tokens.t(16)));
        card.y = p.y - card.height - Tokens.t(4) >= 0 ? p.y - card.height - Tokens.t(4) : Math.min(page.height - card.height, p.y + lineH + Tokens.t(4));
    }
    // the pointer moved over the text: off the word the card is for, the
    // card goes (unless the pointer goes onto it)
    function pointerAt(b: var, p: point, inside: bool): void {
        if (!card.visible || hoverKeyed || hoverBuffer !== b)
            return;
        const q = b.edit.mapToItem(page, p.x, p.y);
        const lineH = b.edit.cursorRectangle.height;
        if (!inside || Math.abs(q.y - hoverPoint.y - lineH / 2) > lineH || Math.abs(q.x - hoverPoint.x) > Tokens.t(120))
            hoverAway.restart();
    }
    function closeHover(): void {
        if (card.visible && hoverBuffer && !completing)
            hoverBuffer.assist.cancel();
        card.visible = false;
        hoverBuffer = null;
        hoverPos = -1;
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
        open(path, line, column);
    }
    function goBack(): void {
        if (history.length === 0)
            return;
        const h = history[history.length - 1];
        history = history.slice(0, -1);
        open(h.path, -1, 0);
        const b = buffers.find(x => x.path === h.path);
        if (b) {
            b.edit.cursorPosition = Math.min(h.pos, b.edit.length);
            Qt.callLater(b.centre);
        }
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
    function answered(what: string, choice: string, text: string): void {
        const b = what === "disk" || what === "recovered" ? buffer : askBuffer;
        const dir = askPaths[0] ?? Procedures.root;
        if (what === "rename")
            Files.rename(askPaths[0], text);
        else if (what === "newfile")
            newFile(text.startsWith("/") || text.startsWith("~") ? Procedures.expand(text) : dir.replace(/\/$/, "") + "/" + text);
        else if (what === "mkdir")
            Files.mkdir(dir, text);
        else if (what === "saveas" && b) {
            const from = b.path || Procedures.root + "/untitled";
            const to = text.startsWith("/") || text.startsWith("~") ? Procedures.expand(text) : from.slice(0, from.lastIndexOf("/")) + "/" + text;
            b.doc.saveAs(to, false);
        } else if (what === "delete")
            Files.remove(askPaths);
        else if (what === "close" && b) {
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

    // ---- keys -----------------------------------------------------------------
    // what goes up and down, out and away
    function toggleTree(): void {
        treeShown = !treeShown;
        Sounds.play("tick");
        if (treeShown)
            tree.focusView();
        else if (buffer)
            buffer.focusText();
    }
    function toggleVty(): void {
        dock.open = !dock.open;
        keep();
    }
    // Escape: the topmost thing up goes; false when nothing was
    function putAway(): bool {
        if (completing)
            closeCompletion();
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
                    ask("saveas", [buffer?.path ?? ""], buffer);
                else
                    save(buffer);
            } else if (k === Qt.Key_N)
                ask(shift ? "mkdir" : "newfile", [tree.here]);
            else if (k === Qt.Key_O && !shift) {
                treeShown = true;
                tree.focusView();
            } else if (k === Qt.Key_W && !shift)
                closeBuffer(current, false);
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
            else
                return false;
        } else if (k === Qt.Key_F3 && !ctrl && !alt)
            findBar.next(shift);
        else if (k === Qt.Key_F8 && !ctrl && !alt)
            nextFault(shift);
        else if (alt && !ctrl && k === Qt.Key_Left)
            goBack();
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
        onActivated: {
            pane.treeShown = true;
            tree.focusView();
        }
    }
    Shortcut {
        sequence: "Ctrl+1"
        enabled: pane.keysOn && pane.visible
        onActivated: {
            if (pane.buffer)
                pane.buffer.focusText();
        }
    }

    // ---- the session ----------------------------------------------------------
    function share(): void {
        Procedures.unsaved = buffers.filter(b => b.dirty).length;
        Procedures.openFiles = buffers.map(b => ({
                    path: b.path,
                    modified: b.dirty
                }));
    }
    function keep(): void {
        if (restored)
            keepTimer.restart();
    }
    Timer {
        id: keepTimer

        interval: 400
        // the files open, and new ones not on disk yet (fresh: their text
        // comes back from the recovery copy)
        onTriggered: Procedures.remember({
            root: Procedures.root,
            rootChosen: Procedures.rootChosen,
            files: pane.buffers.filter(b => b.path !== "" && (b.doc.status === "ready" || b.doc.status === "empty")).map(b => ({
                        path: b.path,
                        line: b.line,
                        column: b.column,
                        fresh: b.doc.status === "empty"
                    })),
            active: pane.buffer?.path ?? "",
            tree: pane.treeShown,
            vty: dock.open,
            treeWidth: pane.treeWidth,
            vtyHeight: dock.dockHeight,
            expanded: Object.keys(tree.expanded)
        })
    }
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
    }
    // the last session back (or the config's first look)
    function restore(s: var): void {
        if (s) {
            if (s.root && CodeFiles.probe(s.root).dir) {
                Procedures.root = s.root;
                Procedures.rootChosen = s.rootChosen === true;
            }
            treeShown = s.tree ?? Config.editor.tree;
            if (s.treeWidth > 0)
                treeWidth = s.treeWidth;
            if (s.vtyHeight > 0)
                dock.dockHeight = s.vtyHeight;
            if (Array.isArray(s.expanded)) {
                const e = {};
                for (const p of s.expanded)
                    e[p] = true;
                tree.expanded = e;
            }
            for (const f of s.files ?? [])
                if (f.path && (f.fresh === true || CodeFiles.probe(f.path).exists))
                    open(f.path, f.line ?? -1, f.column ?? 0);
            // the tab shown, by its path (an index from an older session)
            const active = typeof s.active === "string" ? buffers.findIndex(b => b.path === s.active) : s.active;
            if (active >= 0 && active < buffers.length)
                select(active);
            dock.open = s.vty === true;
        } else {
            treeShown = Config.editor.tree;
            dock.open = Config.editor.vty;
        }
        if (!Procedures.root)
            Procedures.root = Procedures.startDir();
        restored = true;
    }

    // ---- the header --------------------------------------------------------------
    // a header key: its legend, or only its glyph while the header is
    // too narrow for every legend (on a narrow bench)
    component HeadKey: Key {
        property string legend
        // what it says when the legends don't fit (a count)
        property string brief: ""

        text: pane.compact ? brief : legend
        fontSize: Tokens.font.tiny
        iconSize: 16
        lamp: Colours.coolant
    }
    // the header keys with their legends don't leave the title room (the
    // row's width with legends is noted while they are shown)
    property real keysFull: 0
    readonly property bool compact: keysFull > 0 && header.width - Tokens.t(14) - Tokens.t(150) - Tokens.t(16) < keysFull

    Item {
        id: header

        x: pane.margin
        y: pane.margin
        width: parent.width - pane.margin * 2
        height: Math.max(Tokens.t(44), title.implicitHeight, keys.height)

        Rectangle {
            width: Tokens.t(4)
            height: parent.height
            color: pane.buffer?.dirty ? Colours.peach : Colours.coolant
        }
        Column {
            id: title

            x: Tokens.t(14)
            width: keys.x - x - Tokens.t(16)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.t(3)

            Txt {
                text: "PROCEDURES"
                color: Colours.bright
                font.pixelSize: Tokens.font.large
                font.weight: Font.Bold
                font.letterSpacing: Tokens.font.trackingWide
            }
            Txt {
                width: parent.width
                text: Procedures.tilde(Procedures.root) + (Procedures.unsaved > 0 ? "  ·  " + Procedures.unsaved + " UNSAVED" : "")
                elide: Text.ElideMiddle
                color: Procedures.unsaved > 0 ? Colours.peach : Colours.coolant
                font.pixelSize: Tokens.font.tiny
            }
        }
        Row {
            id: keys

            onWidthChanged: if (!pane.compact)
                pane.keysFull = width
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.t(6)

            HeadKey {
                icon: "account_tree"
                legend: "TREE"
                latch: true
                lit: pane.treeShown
                led: true
                onClicked: pane.toggleTree()
            }
            HeadKey {
                icon: "terminal"
                legend: "VTY"
                latch: true
                lit: dock.open
                led: true
                lamp: Colours.uranium
                onClicked: pane.toggleVty()
            }
            Item {
                width: Tokens.t(6)
                height: 1
            }
            HeadKey {
                icon: "note_add"
                legend: "NEW"
                onClicked: pane.ask("newfile", [tree.here])
            }
            HeadKey {
                icon: "save"
                legend: "SAVE"
                enabled: !!pane.buffer
                led: true
                ledLit: !!pane.buffer && pane.buffer.dirty
                lamp: Colours.peach
                onClicked: pane.save(pane.buffer)
            }
            HeadKey {
                icon: "format_align_left"
                legend: "FORMAT"
                enabled: !!pane.buffer && pane.buffer.assist.canFormat && !pane.buffer.assist.formatting
                onClicked: pane.format(pane.buffer)
            }
            HeadKey {
                icon: "search"
                legend: "FIND"
                latch: true
                lit: findBar.mode !== ""
                enabled: !!pane.buffer
                onClicked: {
                    if (findBar.mode !== "")
                        findBar.close();
                    else
                        pane.find("find");
                }
            }
            HeadKey {
                readonly property int count: pane.buffer ? pane.buffer.assist.errors + pane.buffer.assist.warnings : 0

                icon: "report"
                legend: count > 0 ? "FAULTS " + count : "FAULTS"
                brief: count > 0 ? String(count) : ""
                latch: true
                lit: pane.faultsShown
                led: true
                ledLit: !!pane.buffer && pane.buffer.assist.errors > 0
                lamp: pane.buffer && pane.buffer.assist.errors > 0 ? Colours.accent : Colours.hazard
                onClicked: pane.faultsShown = !pane.faultsShown
            }
        }
    }

    // ---- the body: tree | tabs, text, faults, status --------------------------------
    Item {
        id: body

        // the tree's width: as dragged, but never more than 45% of the body,
        // and on a narrow one (the bench on a small screen) it gives way so
        // the text keeps t(520), down to t(140)
        readonly property real treeRoom: Math.max(Tokens.t(140), Math.min(pane.treeWidth, width * 0.45, width - Tokens.t(520)))

        x: pane.margin
        y: header.y + header.height + Tokens.t(10)
        width: parent.width - pane.margin * 2
        height: Math.max(0, parent.height - y - dock.height - prompt.height - pane.margin)

        Item {
            id: treeColumn

            width: pane.treeShown ? body.treeRoom : 0
            height: parent.height
            clip: true
            visible: width > 0

            Behavior on width {
                enabled: !splitter.pressed
                NumberAnimation {
                    duration: Tokens.anim.normal
                    easing.type: Easing.OutCubic
                }
            }

            Rectangle {
                width: body.treeRoom
                height: parent.height
                color: Colours.display
                border.color: tree.activeFocus ? Colours.alpha(Colours.coolant, 0.5) : Colours.displayEdge
                border.width: 1
            }
            FileTree {
                id: tree

                x: 1
                y: 1
                width: body.treeRoom - 2
                height: parent.height - 2
                pane: pane
                root: Procedures.root || Files.home
                active: pane.buffer?.path ?? ""
                dirty: pane.dirty
                onOpenFile: path => pane.open(path, -1, 0)
                onAsk: (what, paths) => pane.ask(what, paths, null)
                onExpandedChanged: pane.keep()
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

                anchors.fill: parent
                enabled: pane.treeShown
                hoverEnabled: true
                cursorShape: Qt.SizeHorCursor
                onPressed: mouse => {
                    fromX = mapToItem(null, mouse.x, mouse.y).x;
                    fromW = treeColumn.width;
                }
                onPositionChanged: mouse => {
                    if (pressed)
                        pane.treeWidth = Math.max(Tokens.t(160), Math.min(body.width * 0.4, fromW + mapToItem(null, mouse.x, mouse.y).x - fromX));
                }
            }
        }

        Item {
            id: main

            x: split.x + split.width
            width: parent.width - x
            height: parent.height

            TabStrip {
                id: tabs

                width: parent.width
                height: implicitHeight
                buffers: pane.buffers
                current: pane.current
                onPicked: i => pane.select(i)
                onClosing: i => pane.closeBuffer(i, false)
            }
            FindBar {
                id: findBar

                y: tabs.height
                width: parent.width
                height: implicitHeight
                pane: pane
                buffer: pane.buffer
            }

            // the text: every buffer is here, the one shown visible
            Item {
                id: page

                y: findBar.y + findBar.height
                width: parent.width
                height: parent.height - y - faultList.height - status.height

                // nothing open
                Column {
                    anchors.centerIn: parent
                    visible: pane.buffers.length === 0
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
                    Txt {
                        anchors.horizontalCenter: parent.horizontalCenter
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
                HoverCard {
                    id: card

                    z: 4
                    visible: false
                    width: implicitWidth
                    height: implicitHeight
                    onWidthChanged: if (visible)
                        pane.placeHover()
                    onHeightChanged: if (visible)
                        pane.placeHover()
                    onHoveredChanged: if (!hovered && !pane.hoverKeyed)
                        hoverAway.restart()
                }
                Timer {
                    id: hoverAway

                    interval: 500
                    onTriggered: if (!card.hovered && !pane.hoverKeyed)
                        pane.closeHover()
                }
            }

            FaultList {
                id: faultList

                y: page.y + page.height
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

                y: parent.height - height
                width: parent.width
                height: implicitHeight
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
        width: parent.width - pane.margin * 2
        height: implicitHeight
        keepAlive: true
        directory: Procedures.root || Files.home
        // the text keeps a few lines at least, with the find bar and the
        // faults up (on a short bench too)
        maxHeight: Math.max(minHeight, pane.height - body.y - prompt.height - pane.margin - Tokens.t(300))
        onOpenChanged: if (!open)
            pane.focusEditor()
        onDockHeightChanged: pane.keep()
    }

    // ---- the questions --------------------------------------------------------------
    PromptStrip {
        id: prompt

        x: pane.margin
        anchors.bottom: parent.bottom
        anchors.bottomMargin: pane.margin
        width: parent.width - pane.margin * 2
        height: implicitHeight
        what: pane.asking !== "" ? pane.asking : pane.buffer?.doc.recovered ? "recovered" : pane.buffer?.doc.changedOnDisk ? "disk" : ""
        paths: pane.asking !== "" ? pane.askPaths : []
        buffer: pane.asking !== "" ? pane.askBuffer : pane.buffer
        onAnswered: (what, choice, text) => pane.answered(what, choice, text)
        onCancelled: pane.unask()
    }

    // a buffer, made by open()
    Component {
        id: bufferMaker

        CodeBuffer {
            id: made

            anchors.fill: parent
            visible: pane.buffer === made
        }
    }
}
