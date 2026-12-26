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
// It follows you as every window of an app does (Assistant.summonWindow
// turns its tab first), and one left open when the shell restarts is put
// up again where it was (its entry says `comesBack`; its keeper,
// services/WindowKeep.qml): its size here, its place through Hyprland.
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
    // the EDITOR key by the tabs, or `editor bench` while this window is
    // where the assistant is. Side by side when the window leaves the
    // conversation and the editor each a working width; in a narrower
    // window (the phone's size it first floats at) the editor goes under
    // the conversation instead, rather than squeezing either.
    readonly property bool benchOut: Config.editor.enabled && !Procedures.apart && Assistant.windowBench
    readonly property bool side: width - room * 3 >= Tokens.s(360) + Tokens.s(480)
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
    onBenchOutChanged: {
        if (benchOut) {
            Procedures.started = true;
            editorEngaged = true;
        } else {
            editorEngaged = false;
            pane.engage();
        }
        Sounds.move(benchOut ? "tray-out" : "tray-in");
    }

    // up: the keys go to the box to type in
    onBackingWindowVisibleChanged: if (backingWindowVisible)
        pane.engage()

    AssistantPane {
        id: pane

        // a column no wider than is good to read, in the middle of a
        // window made wider than that; with the editor beside it, a
        // column at the left and the rest for the editor
        x: win.benchOut && win.side ? win.room : (parent.width - width) / 2
        y: win.room
        width: win.benchOut && win.side ? Math.min(Tokens.t(860), Math.max(Tokens.s(360), (parent.width - win.room * 3) * 0.38)) : Math.min(parent.width - win.room * 2, Tokens.t(860))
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
            Assistant.dock(tab, draft());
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
