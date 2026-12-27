// modules/assistant/AssistantWindow.qml
import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.editor

// THE ASSISTANT in a window of its own (AssistantPane.qml is what it shows,
// as the plate out of the frame does): Claude where a window can go, on
// any workspace, floating at the size you give it or tiled if you tile it.
// The plate and the window show the same conversations, and both can
// be up at once. Its EDITOR key lays the editor beside the conversation,
// as the plate's slides the bench out (`benchOut`). The key in the plate's header sends the assistant here,
// with its tab and what was typed; the one in this header sends it back.
//   crit-shell ipc call assistant-window toggle | open | close | chat | code
// Wide enough, it is laid out as a desk and not as the plate is (PaneState
// `desk`).
// It follows you as every window of an app does (Assistant.summonWindow
// turns its tab first), and one left open when the shell restarts is put
// up again where it was (its entry says `comesBack`; its keeper,
// services/WindowKeep.qml): its size here, its place through Hyprland, with
// what was typed on each tab (AssistantPane `leaves`) and the editor beside
// the conversation if it was there.
AppWindow {
    id: win

    app: "assistant"
    // With no size of yours kept, a phone's: an iPhone 16 Pro Max's
    // screen, 440 x 956 points, held to what the bar and the frame leave
    // of a shorter screen in that shape. It is the size the window first
    // floats at in a login session (its entry says `sessionSize`). In
    // the screen's logical px as they are, not through Tokens.s: it is a
    // phone's size, which does not grow with the shell's UI scale.
    readonly property size phone: fitted(440, 956)

    firstWidth: phone.width
    firstHeight: phone.height
    minimumSize: Qt.size(Tokens.s(360), Tokens.s(340))

    readonly property real room: Tokens.s(16)
    // The editor (Procedures, the one there is) beside the conversation:
    // the editor's key by the tabs, or `editor bench` while this window is
    // where the assistant is. Side by side when the window leaves the
    // conversation and the editor each a working width; in a narrower
    // window (the phone's size it first floats at) the editor goes under
    // the conversation instead, rather than squeezing either.
    readonly property bool benchOut: Config.editor.enabled && !Procedures.apart && Assistant.windowBench
    readonly property bool side: stageWidth - room * 3 >= Tokens.s(360) + Tokens.s(480)
    // Wide enough to be laid out as a desk (PaneState `desk`), whatever is
    // beside the conversation. A low window comes to it later: the narrow
    // layout has its tabs in its header there, and a column takes width
    // and gives no height back.
    readonly property Latch desk: Latch {
        value: win.stageWidth - win.room * 2
        at: pane.low ? Tokens.s(900) : Tokens.s(700)
        slack: Tokens.s(30)
    }
    // the conversation's share with the editor beside it (on a desk, the
    // rail is beside the two)
    readonly property real beside: Math.min(Tokens.t(860), Math.max(Tokens.s(desk.over ? 390 : 360), (stageWidth - room * 3) * 0.38)) + (desk.over ? Tokens.s(62) : 0)
    // the editor's own window shortcuts (F4, Ctrl+`, ...) only while it was
    // the last of the two clicked, so typing to Claude never sets them off
    property bool editorEngaged: false

    function toggleBench(): void {
        // the editor is another process's: its window
        if (Procedures.apart) {
            Procedures.toggle();
            return;
        }
        Assistant.windowBench = !Assistant.windowBench;
    }
    // what comes back with it after a restart of the shell: the words typed
    // on each tab, and which of the two had the keys
    shows: QtObject {
        function leaves(): var {
            return Object.assign({
                editing: win.benchOut && win.editorEngaged
            }, pane.leaves());
        }
        function takes(c: var): void {
            pane.takes(c);
            win.toEditor = c.editing === true;
            win.keysBack();
        }
    }
    // (up again with the editor beside it: not slid out now)
    property bool made: false
    Component.onCompleted: {
        made = true;
        if (!benchOut)
            return;
        Procedures.started = true;
        settling = Assistant.benchBack;
    }
    // Both the box, as the window comes up, and the editor, as it is made
    // and comes to its seat, take the keys: once all that is over they go
    // to the one that had them.
    property bool settling: false
    property bool toEditor: false
    function keysBack(): void {
        if (settling && benchOut && backingWindowVisible && seat.holds && Procedures.paneReady)
            Qt.callLater(() => Qt.callLater(settleKeys));
    }
    function settleKeys(): void {
        if (!settling)
            return;
        settling = false;
        if (!toEditor) {
            pane.focusEntry();
            return;
        }
        editorEngaged = true;
        Procedures.pane?.focusEditor();
    }
    Connections {
        target: Procedures
        enabled: win.settling

        function onPaneReadyChanged(): void {
            win.keysBack();
        }
        function onSeatChanged(): void {
            win.keysBack();
        }
    }
    onBenchOutChanged: {
        if (!made)
            return;
        if (benchOut) {
            // (the desk's left column makes way for it: the keys are out of
            // there first, or the box would have them back from the editor)
            pane.focusEntry();
            Procedures.started = true;
            editorEngaged = true;
        } else {
            editorEngaged = false;
            pane.engage();
        }
        Sounds.move(benchOut ? "tray-out" : "tray-in");
    }

    // up: the keys go to the box to type in
    onBackingWindowVisibleChanged: if (backingWindowVisible) {
        pane.engage();
        keysBack();
    }

    AssistantPane {
        id: pane

        // all of the window; with the editor beside it, a part at the left
        // and the rest for the editor
        x: win.room
        y: win.room
        width: win.benchOut && win.side ? win.beside : parent.width - win.room * 2
        desk: win.desk.over
        height: win.benchOut && !win.side ? Math.round((parent.height - win.room * 3) * 0.45) : parent.height - win.room * 2
        place: "window"
        host: win
        shown: win.backingWindowVisible
        inView: shown && Assistant.windowInView
        tab: Assistant.windowTab
        benchOn: Config.editor.enabled && Config.editor.bench
        benchOut: win.benchOut
        onTabChanged: Assistant.windowTab = tab
        onPopRequested: {
            noteReading();
            Assistant.dock(tab, draft(), otherDrafts());
        }
        onBenchToggled: win.toggleBench()
        onTypingChanged: if (typing)
            win.editorEngaged = false
    }

    // the editor's bay: a coolant seam on the side it meets the
    // conversation, and the editor (or the placard saying where it is)
    Item {
        id: bay

        objectName: "assistantBay"
        visible: win.benchOut
        x: win.side ? pane.x + pane.width + win.room : win.room
        y: win.side ? win.room : pane.y + pane.height + win.room
        width: win.side ? parent.width - x - win.room : parent.width - win.room * 2
        height: win.side ? parent.height - win.room * 2 : parent.height - y - win.room

        Rectangle {
            x: win.side ? -Math.round(win.room / 2) - width / 2 : 0
            y: win.side ? 0 : -Math.round(win.room / 2) - height / 2
            width: win.side ? Tokens.s(2) : bay.width
            height: win.side ? bay.height : Tokens.s(2)
            color: Colours.coolant
            opacity: seat.holds ? 0.9 : 0.35
        }

        EditorSeat {
            id: seat

            anchors.fill: parent
            objectName: "assistant"
            wanted: win.benchOut && win.backingWindowVisible
            keys: win.editorEngaged
            margin: 0
            host: win
        }

        // a press anywhere on the editor gives it the keys back (after
        // typing to Claude); only watching, so the press still lands
        Item {
            anchors.fill: parent
            z: 1000

            PointHandler {
                acceptedButtons: Qt.AllButtons
                onActiveChanged: {
                    if (!active || win.editorEngaged)
                        return;
                    win.editorEngaged = true;
                    Qt.callLater(() => {
                        const p = Procedures.pane;
                        if (p && seat.holds && !p.focus)
                            p.focusEditor();
                    });
                }
            }
        }
    }

    // turned to a tab from outside (a notification clicked, ipc chat | code)
    Connections {
        target: Assistant

        function onWindowTabChanged(): void {
            if (pane.tab !== Assistant.windowTab)
                pane.tab = Assistant.windowTab;
        }
    }
}
