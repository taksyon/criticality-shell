// services/Osk.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The on-screen keyboard's state: whether it's up, which keys it shows,
// where it floats. The keyboard itself is modules/osk/Keyboard.qml.
//
// It comes up by itself when a text field takes focus (the input method's
// `active`), as osk.show says: with "touch", only while the last thing used
// was the touchscreen, which a gesture daemon writes to osk.inputFile
// ("touch" or "keys"); a hardware key then puts it away again. Opened by
// hand (`ipc call osk toggle`, or its key) it stays until closed.
//
// Where it was left is kept in $XDG_STATE_HOME/criticality/osk.json.
Singleton {
    id: root

    readonly property alias im: im
    readonly property bool enabled: Config.osk.enabled
    property bool shown: false
    // opened by hand: it stays when the field loses focus
    property bool pinned: false
    // "touch" or "keys": what was used last (osk.inputFile)
    property string lastInput: "keys"
    // letters, symbols or numbers
    property string page: "letters"
    // where it floats: its centre across the screen and its bottom edge's
    // gap up from the bottom, as shares of the screen
    property real centreX: 0.5
    property real gapY: 0.04
    // the keyboard's window (modules/osk/Keyboard.qml), for the drawers'
    // focus grab to let through
    property var window: null

    readonly property string inputPath: Config.osk.inputFile || ((Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/criticality-input")
    readonly property bool numeric: ["digits", "number", "phone", "pin"].includes(im.purpose)

    function wanted(): bool {
        switch (Config.osk.show) {
        case "always":
            return true;
        case "never":
            return false;
        default:
            return lastInput === "touch";
        }
    }

    function open(): void {
        if (!enabled)
            return;
        pinned = true;
        shown = true;
    }

    function close(): void {
        pinned = false;
        shown = false;
    }

    function toggle(): void {
        if (shown)
            close();
        else
            open();
    }

    // where the keyboard was moved to, kept for next time
    function place(cx: real, gap: real): void {
        centreX = Math.max(0, Math.min(1, cx));
        gapY = Math.max(0, Math.min(1, gap));
        saveTimer.restart();
    }

    // the touchscreen or the keyboard was used: with osk.show "touch", come
    // up for a field being typed in, or go away for a hardware key
    function noteInput(kind: string): void {
        const was = lastInput;
        lastInput = kind === "touch" ? "touch" : "keys";
        if (lastInput === was || Config.osk.show !== "touch")
            return;
        if (lastInput === "touch" && im.active)
            shown = true;
        else if (lastInput === "keys" && !pinned)
            shown = false;
    }

    function fieldFocused(): void {
        hideTimer.stop();
        page = numeric ? "numbers" : "letters";
        if (wanted())
            shown = true;
    }

    InputMethod {
        id: im

        enabled: root.enabled
        layout: Config.osk.layout

        onActiveChanged: {
            if (active)
                root.fieldFocused();
            else if (!root.pinned)
                hideTimer.restart();
        }
        onContentChanged: if (active)
            root.page = root.numeric ? "numbers" : "letters"
    }

    // moving from one field to the next deactivates and activates again:
    // stay up through that
    Timer {
        id: hideTimer

        interval: 250
        onTriggered: if (!im.active && !root.pinned)
            root.shown = false
    }

    FileView {
        path: root.enabled ? root.inputPath : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        // empty for a moment while it's rewritten in place
        onLoaded: if (text().trim())
            root.noteInput(text().trim())
    }

    FileView {
        id: store

        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality/osk.json"
        printErrors: false
        onLoaded: {
            try {
                const s = JSON.parse(text());
                if (typeof s.centreX === "number")
                    root.centreX = s.centreX;
                if (typeof s.gapY === "number")
                    root.gapY = s.gapY;
            } catch (e) {}
        }
    }

    Timer {
        id: saveTimer

        interval: 500
        onTriggered: store.setText(JSON.stringify({
            centreX: root.centreX,
            gapY: root.gapY
        }) + "\n")
    }

    IpcHandler {
        target: "osk"

        // the on-screen keyboard
        function toggle(): void {
            root.toggle();
        }
        function open(): void {
            root.open();
        }
        function close(): void {
            root.close();
        }
        // say what is typing, touch or keys, so it shows itself for touch and
        // stays away for keys
        function input(kind: string): void {
            // (what was used last, for a daemon that can't write the file)
            root.noteInput(kind);
        }
        // whether it is up, and why, as JSON
        function state(): string {
            return JSON.stringify({
                enabled: root.enabled,
                available: im.available,
                typing: im.typing,
                active: im.active,
                purpose: im.purpose,
                shown: root.shown,
                pinned: root.pinned,
                lastInput: root.lastInput,
                page: root.page
            });
        }
    }
}
