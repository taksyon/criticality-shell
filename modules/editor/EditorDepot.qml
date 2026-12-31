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
        transformOrigin: Item.TopLeft
        keysOn: Procedures.seat?.keys ?? false
    }

    // The pane takes its seat's size (zoomed by itself where it is a guest:
    // EditorSeat). Put away, it keeps the one it had, which is why these
    // are no bindings: at no size every open file would be laid out anew,
    // going and coming back, a tenth of a second for a long one, taken out
    // of the bench's way out and in.
    function fit(): void {
        const seat = Procedures.seat;
        if (!seat)
            return;
        pane.scale = seat.paneZoom;
        pane.margin = seat.margin;
        pane.edge = seat.edge;
        pane.width = seat.width / seat.paneZoom;
        pane.height = seat.height / seat.paneZoom;
    }
    Connections {
        target: Procedures.seat

        function onWidthChanged(): void {
            depot.fit();
        }
        function onHeightChanged(): void {
            depot.fit();
        }
        function onPaneZoomChanged(): void {
            depot.fit();
        }
        function onMarginChanged(): void {
            depot.fit();
        }
    }

    Connections {
        target: Procedures

        function onOpenRequested(path: string, line: int, column: int): void {
            pane.open(path, line, column);
        }
        // a host took it: the keyboard follows
        function onSeatChanged(): void {
            depot.fit();
            if (Procedures.seat)
                Qt.callLater(pane.focusEditor);
        }
    }

    Component.onCompleted: {
        fit();
        Procedures.pane = pane;
        // (the files' texts come after the window: EditorPane.fill, which
        // keeps what the recovery copies hold as each is read in)
        pane.keepBack = cameBack;
        pane.restore(resumes || Config.editor.restore ? Procedures.session() : null);
        Procedures.paneReady = true;
        Procedures.drain();
        if (Procedures.seat)
            Qt.callLater(pane.focusEditor);
    }
}
