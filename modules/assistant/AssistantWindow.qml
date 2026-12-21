// modules/assistant/AssistantWindow.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// THE ASSISTANT in a window of its own (AssistantPane.qml is what it shows,
// as the plate out of the frame does): Claude where a window can go, on
// any workspace, floating at the size you give it or tiled if you tile it.
// The plate and the window show the same two conversations, and both can
// be up at once. The key in the plate's header sends the assistant here,
// with its tab and what was typed; the one in this header sends it back.
//   crit-shell ipc call assistant-window toggle | open | close | chat | code
// It follows you as the settings window does (Assistant.summonWindow), and
// one left open when the shell restarts is put up again where it was
// (Assistant.windowWas): its size here, its place through Hyprland.
FloatingWindow {
    id: win

    title: Assistant.windowTitle
    color: Colours.base
    // the size it had last (Assistant keeps it; it only changes while the
    // window is shut), else a column: most of the screen's height, under
    // half its width
    implicitWidth: Math.max(minimumSize.width, Assistant.windowW > 0 ? Assistant.windowW : Math.round((screen?.width ?? Tokens.t(1600)) * 0.44))
    implicitHeight: Math.max(minimumSize.height, Assistant.windowH > 0 ? Assistant.windowH : Math.round((screen?.height ?? Tokens.t(1000)) * 0.8))
    minimumSize: Qt.size(Tokens.s(360), Tokens.s(340))

    // (not while the shell itself is going: a window that shuts then was
    // not shut by you, and is to come back)
    onClosed: if (!Assistant.leaving)
        Assistant.windowOpen = false
    onWidthChanged: Assistant.sizeWindow(width, height)
    onHeightChanged: Assistant.sizeWindow(width, height)
    // up: the keys go to the box to type in
    onBackingWindowVisibleChanged: if (backingWindowVisible)
        pane.engage()

    AssistantPane {
        id: pane

        readonly property real room: Tokens.s(16)

        // a column no wider than is good to read, in the middle of a
        // window made wider than that
        anchors.horizontalCenter: parent.horizontalCenter
        y: room
        width: Math.min(parent.width - room * 2, Tokens.t(860))
        height: parent.height - room * 2
        place: "window"
        shown: win.backingWindowVisible
        inView: shown && Assistant.windowInView
        tab: Assistant.windowTab
        onTabChanged: Assistant.windowTab = tab
        onPopRequested: Assistant.dock(tab, draft())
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
