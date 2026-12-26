// apps/common/WindowKeep.qml
import QtQuick
import Quickshell

// What an app process keeps of its window, in place of
// services/WindowKeep.qml: the size the core gave for it to open at, and
// the window's own size handed back to the core once it rests, whose
// keeper does all the rest (the size you gave it, its place, bringing it).
Scope {
    id: root

    // the size it opens at (0: the window's own choice)
    property real openW: CoreLink.given.w ?? 0
    property real openH: CoreLink.given.h ?? 0
    // the window (components/AppWindow says)
    property var window: null

    property real lastW: 0
    property real lastH: 0

    // the window's own size, as it changes (the frame says)
    function sized(w: real, h: real): void {
        if (!CoreLink.shown || w < 1 || h < 1)
            return;
        // (the first is told at once: the size it came up at is told from
        // one you gave it by its coming first)
        const first = lastW === 0;
        lastW = Math.round(w);
        lastH = Math.round(h);
        if (first)
            say();
        else
            rest.restart();
    }
    function say(): void {
        rest.stop();
        CoreLink.tell("sized", {
            w: lastW,
            h: lastH
        });
    }
    Timer {
        id: rest

        interval: 200
        onTriggered: root.say()
    }

    Connections {
        target: CoreLink

        // Shown again, it comes up as a new window would: at the size kept
        // for it or its own first one, not the one it was hidden at (a
        // tile's), nor fullscreen. A window takes its asked-for size anew
        // only when that changes, so it is changed there and back.
        function onShowing(w: real, h: real): void {
            root.openW = root.openH = 1;
            root.openW = w;
            root.openH = h;
            if (root.window)
                root.window.fullscreen = root.window.maximized = false;
        }
        // (shut: the size it had is told before that it was)
        function onShownChanged(): void {
            if (CoreLink.shown)
                return;
            if (rest.running)
                root.say();
            root.lastW = root.lastH = 0;
        }
    }
}
