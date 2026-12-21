// modules/editor/CodeBuffer.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Criticality
import qs.config
import qs.services
import qs.components

// One open file in the editor (EditorPane makes one per tab): the text on
// display glass, with the line numbers and fault marks down its gutter.
//
// A QML TextEdit does the typing, the selection, input methods and undo;
// its CodeDocument (the plugin) reads and writes the file, colours the
// syntax, keeps recovery copies and does the editing the keys below ask
// for, each one undo step; its CodeAssist talks to the language's server
// (faults, completion, hover, definition) and formats. CodeMarks, under the
// text, draws the faults' squiggles and the find matches.
//
// Keys here (the rest go to the pane): Enter indents the new line, Tab and
// Shift+Tab indent and outdent (the lines of a selection), Backspace in
// leading spaces goes back a whole stop, Ctrl+/ comments lines,
// Ctrl+Space completes, Ctrl+I shows what is under the cursor, F12 or
// Ctrl+click goes to the definition, Ctrl+C/X/V copy, cut and paste
// through the Wayland clipboard (wl-copy, wl-paste).
Item {
    id: buffer

    required property Item pane
    // the file; before a new file's first save, where it is to go
    property string path: ""
    readonly property alias doc: doc
    readonly property alias assist: assist
    readonly property alias edit: edit
    readonly property alias flick: flick
    readonly property string name: path.slice(path.lastIndexOf("/") + 1)
    readonly property bool dirty: doc.modified
    // the cursor, 0-based
    readonly property var at: (doc.revision, doc.lineColumn(edit.cursorPosition))
    readonly property int line: at.line ?? 0
    readonly property int column: at.column ?? 0
    // a save is waiting for the format before it (editor.formatOnSave)
    property bool savePending: false
    // the code's size: editor.fontSize at the text size
    readonly property int codePx: Math.max(6, Math.round(Config.editor.fontSize * Tokens.font.scale))
    readonly property real charWidth: fm.advanceWidth(" ")
    readonly property bool wrap: Config.editor.wrap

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
        edit.forceActiveFocus();
    }
    // the cursor to a line and column (0-based), the line a third of the
    // way down the view
    function goTo(line: int, column: int): void {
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
    // write it out: a new file is made where `path` says
    function write(): bool {
        if (doc.status === "empty")
            return doc.saveAs(path, false);
        return doc.save();
    }
    // the faults on the line of `pos`, under it if any are, as text
    function faultsAt(pos: int): string {
        const lc = doc.lineColumn(pos);
        const out = [];
        for (const d of assist.diagnostics) {
            if (lc.line < d.line || lc.line > d.endLine)
                continue;
            if (lc.line === d.line && lc.column < d.column && d.endLine === d.line && d.endColumn > d.column)
                continue;
            if (lc.line === d.endLine && lc.column > d.endColumn && d.endLine === d.line && d.endColumn > d.column)
                continue;
            out.push((d.severity === 1 ? "✕ " : d.severity === 2 ? "⚠ " : "• ") + d.message + (d.source ? "  (" + d.source + ")" : ""));
        }
        return out.join("\n");
    }

    // ---- keys --------------------------------------------------------------
    // the text's own keys; false for the pane to try
    function keys(e: var): bool {
        const ctrl = (e.modifiers & Qt.ControlModifier) !== 0;
        const shift = (e.modifiers & Qt.ShiftModifier) !== 0;
        const alt = (e.modifiers & Qt.AltModifier) !== 0;
        const k = e.key;
        const selStart = edit.selectionStart, selEnd = edit.selectionEnd;
        const picked = selStart !== selEnd;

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
        } else if (ctrl && !alt && (k === Qt.Key_Y && !shift || k === Qt.Key_Z && shift)) {
            // redo by both names, whatever the platform theme says
            if (edit.canRedo)
                edit.redo();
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
            assist.complete(edit.cursorPosition);
        } else if (ctrl && !shift && k === Qt.Key_I) {
            pane.hoverAt(buffer, edit.cursorPosition, true);
        } else if (k === Qt.Key_F12 && !ctrl) {
            assist.definition(edit.cursorPosition);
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
        else if (assist.connected && assist.triggers(ch))
            assist.complete(edit.cursorPosition);
    }

    // ---- the file ------------------------------------------------------------
    // (before the TextEdit: it holds the TextEdit's document)
    CodeDocument {
        id: doc

        textDocument: edit.textDocument
        styles: buffer.pane.styles
        tabWidth: Config.editor.tabWidth
        insertSpaces: Config.editor.insertSpaces
        detectIndent: Config.editor.detectIndent
        highlight: Config.editor.highlight
        maxBytes: Math.max(1, Config.editor.maxFileMiB) * 1048576
        backupDir: Procedures.backupDir

        onFailed: message => {
            buffer.pane.saveFailed(buffer);
            Toasts.show("Procedures", message, "error", "error", -1);
        }
        onSaved: savedPath => {
            buffer.path = savedPath;
            buffer.pane.wasSaved(buffer);
        }
        onReloaded: buffer.ensureVisible()
    }
    CodeAssist {
        id: assist

        document: doc
        client: Config.editor.lsp && doc.status === "ready" && doc.languageId !== "" ? (Procedures.servers.revision, Procedures.servers.clientFor(doc.languageId, doc.path)) : null
        formatter: doc.languageId !== "" ? (Procedures.servers.revision, Procedures.servers.formatterFor(doc.languageId)) : ""

        onCompletions: (pos, items, incomplete) => buffer.pane.showCompletions(buffer, pos, items, incomplete)
        onHovered: (pos, text, markdown) => buffer.pane.showHover(buffer, pos, text, markdown)
        onLocated: (path, line, column) => buffer.pane.jump(path, line, column)
        onNotFound: Toasts.show("Procedures", "No definition found there", "search_off", "info", 2500)
        onFormatted: (ok, message, cursor) => {
            if (cursor >= 0)
                edit.cursorPosition = cursor;
            if (!ok && message)
                Toasts.show("Couldn't format " + buffer.name, message, "error", "error", -1);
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
            width: glass.width - 2
            height: glass.height - 2

            CodeGutter {
                id: gutter

                x: Tokens.t(4)
                width: implicitWidth
                height: parent.height
                document: doc
                contentY: flick.contentY
                topPadding: edit.topPadding
                font: edit.font
                currentLine: buffer.line
                numbers: Config.editor.lineNumbers
                // the cursor's line number, the others, the cursor line's tint
                textColour: Colours.displayText
                dimColour: Colours.alpha(Colours.displayLabel, 0.7)
                currentColour: Colours.alpha(Colours.displayGrid, 0.9)
                errorColour: Colours.displayAccent
                warningColour: Colours.displayHazard
                infoColour: Colours.displayBlue
                onLineClicked: (line, modifiers) => {
                    const span = doc.lineSpan(line);
                    const end = Math.min(span.end + 1, edit.length);
                    if (modifiers & Qt.ShiftModifier)
                        edit.select(Math.min(edit.selectionStart, span.start), Math.max(edit.selectionEnd, end));
                    else
                        edit.select(span.start, end);
                    buffer.focusText();
                }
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

                T.ScrollBar.vertical: T.ScrollBar {
                    width: Tokens.t(7)
                    visible: size < 1
                    contentItem: Rectangle {
                        implicitWidth: Tokens.t(7)
                        color: Colours.alpha(Colours.displayLabel, 0.5)
                    }
                }
                T.ScrollBar.horizontal: T.ScrollBar {
                    height: Tokens.t(7)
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

                    width: buffer.wrap ? flick.width : Math.max(flick.width, implicitWidth)
                    leftPadding: Tokens.t(6)
                    rightPadding: Tokens.t(6)
                    topPadding: Tokens.t(4)
                    bottomPadding: Tokens.t(4)
                    textFormat: TextEdit.PlainText
                    // a link into the Nix store, say: shown, not typed in
                    readOnly: doc.readOnly
                    wrapMode: buffer.wrap ? TextEdit.Wrap : TextEdit.NoWrap
                    font.family: Tokens.font.mono
                    font.pixelSize: buffer.codePx
                    font.weight: Font.Normal
                    color: Colours.displayText
                    selectionColor: Colours.alpha(Colours.displayCoolant, 0.35)
                    selectedTextColor: Colours.displayText
                    cursorDelegate: Rectangle {
                        width: Math.max(2, Tokens.t(2))
                        color: Colours.displayCoolant
                        visible: edit.activeFocus && blink.on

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
                    renderType: Text.NativeRendering

                    Keys.onPressed: event => {
                        if (buffer.keys(event) || buffer.pane.commonKeys(event))
                            event.accepted = true;
                    }
                    onCursorRectangleChanged: buffer.ensureVisible()
                    onCursorPositionChanged: buffer.pane.cursorMoved(buffer)
                    onActiveFocusChanged: if (activeFocus)
                        buffer.pane.focusedBuffer(buffer)

                    // the pointer resting on a word: what it is
                    HoverHandler {
                        id: hover

                        cursorShape: Qt.IBeamCursor
                        onPointChanged: {
                            if (!hovered)
                                return;
                            dwell.restart();
                            buffer.pane.pointerAt(buffer, point.position, true);
                        }
                        onHoveredChanged: if (!hovered) {
                            dwell.stop();
                            buffer.pane.pointerAt(buffer, Qt.point(0, 0), false);
                        }
                    }
                    Timer {
                        id: dwell

                        interval: 600
                        onTriggered: {
                            const p = hover.point.position;
                            const pos = edit.positionAt(p.x, p.y);
                            const r = edit.positionToRectangle(pos);
                            // over the text itself, not the space after a line
                            if (Math.abs(p.x - r.x) <= buffer.charWidth * 1.5 && p.y >= r.y - 2 && p.y <= r.y + r.height + 2)
                                buffer.pane.hoverAt(buffer, pos, false);
                        }
                    }
                    // Ctrl+click: to the definition
                    TapHandler {
                        acceptedModifiers: Qt.ControlModifier
                        acceptedButtons: Qt.LeftButton
                        onTapped: (point, button) => assist.definition(edit.positionAt(point.position.x, point.position.y))
                    }
                }
            }
        }
    }
}
