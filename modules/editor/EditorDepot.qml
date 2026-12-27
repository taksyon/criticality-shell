// modules/editor/EditorDepot.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// Where the one editor lives (shell.qml loads this the first time the
// editor is wanted, and keeps it). It owns the EditorPane; whichever host
// holds Procedures.seat shows it, by being its visual parent. With no seat
// the pane has no parent and is drawn nowhere, but its buffers, undo
// history, tree and vty go on as they were.
Scope {
    id: depot

    // the last session comes back whatever editor.restore says: the editor
    // is a process of its own, and one before it had this shell's session
    property bool resumes: false
    // The window was open as the shell restarted, and is back: so are the
    // unsaved edits, as they were, with no question whether to keep them.
    // (Where the file was changed on disk meanwhile, or before, it is that
    // which is asked, as while the shell runs: CodeDocument, changedOnDisk.)
    property bool cameBack: false

    Component.onDestruction: if (Procedures.pane === pane)
        Procedures.pane = null

    EditorPane {
        id: pane

        parent: Procedures.seat
        visible: !!Procedures.seat
        // (zoomed by itself where it is a guest: EditorSeat)
        width: parent ? parent.width / scale : 0
        height: parent ? parent.height / scale : 0
        scale: Procedures.seat?.paneZoom ?? 1
        transformOrigin: Item.TopLeft
        keysOn: Procedures.seat?.keys ?? false
        margin: Procedures.seat?.margin ?? Tokens.t(14)
    }

    Connections {
        target: Procedures

        function onOpenRequested(path: string, line: int, column: int): void {
            pane.open(path, line, column);
        }
        // a host took it: the keyboard follows
        function onSeatChanged(): void {
            if (Procedures.seat)
                Qt.callLater(pane.focusEditor);
        }
    }

    Component.onCompleted: {
        Procedures.pane = pane;
        pane.restore(resumes || Config.editor.restore ? Procedures.session() : null);
        if (cameBack)
            for (const b of pane.buffers)
                if (b.doc.recovered)
                    b.doc.keepRecovered();
        Procedures.paneReady = true;
        Procedures.drain();
        if (Procedures.seat)
            Qt.callLater(pane.focusEditor);
    }
}
