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
// It comes up by itself as osk.show says. With "touch", for a tap in a text
// field and for nothing else: a finger anywhere else on the screen, with a
// field that has focus already, brings nothing. No listener of its own
// tells it where a tap landed. It puts two things it is told anyway side
// by side, and wants them at the same moment (`met`):
//   - the screen was tapped: the gesture daemon writes "touch" to
//     osk.inputFile ("keys" for a hardware key, which puts the keyboard
//     away again);
//   - the field spoke: the compositor's input method says a field took
//     focus (`active`), or that the one with focus sent its state again
//     (`spoke`: its cursor moved to the tap, or its toolkit asked anew).
// A text field of the shell's own is known exactly: its touch comes to
// this process (`fieldTapped`), daemon or none.
// Not told apart: a field of another program that has focus, is tapped and
// says nothing (an empty Qt field, whose cursor has nowhere to go), which
// brings no keyboard; and a tap elsewhere at the very moment a field
// speaks by itself (a terminal printing), which does.
// Opened by hand (`ipc call osk toggle`, or its key) it stays until closed.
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
    // when the screen was last tapped, and when a field last took focus or
    // spoke (ms since the epoch; 0: not since a key, or since it was shut)
    property real tapAt: 0
    property real fieldAt: 0
    // when the daemon last said "touch" (kept through a close)
    property real saidAt: 0
    // The daemon says every tap, not only the first after a key: a "touch"
    // came while touch was already the last thing used. Until one has, a
    // field taking focus while touch was last counts as tapped, as it did
    // before taps were told one by one.
    property bool everyTap: false
    // How far apart the two may come and still be one tap, in ms. The
    // daemon says a tap as the finger lifts (up to 0.6 s after it landed,
    // when the field may have had it already); a field that waits for the
    // finger to lift speaks a moment after.
    readonly property int fieldThenTap: 900
    readonly property int tapThenField: 500
    readonly property bool met: tapAt > 0 && fieldAt > 0 && (fieldAt >= tapAt ? fieldAt - tapAt <= tapThenField : tapAt - fieldAt <= fieldThenTap)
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

    // a field took focus: does that bring the keyboard up
    function wanted(): bool {
        switch (Config.osk.show) {
        case "always":
            return true;
        case "never":
            return false;
        default:
            return met || (!everyTap && lastInput === "touch");
        }
    }

    // a tap and a field's word have just met, or not: up for a tap in a
    // field (osk.show "touch")
    function meet(): void {
        if (enabled && Config.osk.show === "touch" && im.active && met)
            shown = true;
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
        // (the tap that shut it, and what was typed just before, bring
        // nothing back)
        tapAt = 0;
        fieldAt = 0;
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
        store.save({
            centreX: centreX,
            gapY: gapY
        });
    }

    // The touchscreen was tapped, or a hardware key or the pointer used.
    // With osk.show "touch": a tap by itself brings nothing (a field that
    // has focus already was not what was tapped, unless it speaks: `meet`);
    // a hardware key puts the keyboard away.
    function noteInput(kind: string): void {
        const was = lastInput;
        lastInput = kind === "touch" ? "touch" : "keys";
        if (lastInput === "touch") {
            // (one write of the file can be read twice: not two taps)
            if (was === "touch" && Date.now() - saidAt > 60)
                everyTap = true;
            tapAt = saidAt = Date.now();
            meet();
        } else {
            tapAt = 0;
            if (was !== "keys" && Config.osk.show === "touch" && !pinned)
                shown = false;
        }
    }

    // The machine was folded into a tablet (tablet.keyboard), or back. No
    // stray finger, and no keys left to type with: a field that has focus
    // gets the keyboard, tap or none; folded back, it goes like at a key.
    function folded(on: bool): void {
        if (!on) {
            noteInput("keys");
            return;
        }
        lastInput = "touch";
        if (enabled && Config.osk.show === "touch" && im.active)
            shown = true;
    }

    function fieldFocused(): void {
        hideTimer.stop();
        page = numeric ? "numbers" : "letters";
        fieldAt = Date.now();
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
        // the field with focus sent its state again: a tap in it, if the
        // screen was tapped just now
        onSpoke: {
            root.fieldAt = Date.now();
            root.meet();
        }
        // a finger on a text field of the shell's own that has focus: the
        // tap and the field in one (the input method may say `active` only
        // after, which `wanted` then finds met)
        onFieldTapped: {
            root.tapAt = root.fieldAt = Date.now();
            root.meet();
        }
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

    // (written half a second after the last move)
    StateFile {
        id: store

        name: "osk.json"
        tag: "osk"
        newline: true
        delay: 500
        onTaken: value => {
            if (typeof value?.centreX === "number")
                root.centreX = value.centreX;
            if (typeof value?.gapY === "number")
                root.gapY = value.gapY;
        }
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
        // <touch|keys> say the screen was tapped (it comes up if the tap
        // was in a text field), or that a key was: it goes away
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
                everyTap: root.everyTap,
                sinceTap: root.tapAt > 0 ? Date.now() - root.tapAt : -1,
                sinceField: root.fieldAt > 0 ? Date.now() - root.fieldAt : -1,
                page: root.page
            });
        }
    }
}
