// services/CoreLink.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// An app process's end of its line to the core: whether its window is to
// be on show, what it tells the core and what the core tells it. Only an
// app has one (Role.app); the core's end is services/AppProcesses.qml,
// which starts the app and keeps it.
//
// The core decides: an app's window is open while the core's flag for it
// is (ShellApp.isOpen), so its key, the rack, the launcher and the IPC
// work as for a window of the core's own. The app shows and hides by
// `shown` and says when its window was shut by hand. Hidden, it stays
// loaded, so that it opens again at once, and ends after
// windows.keepAlive minutes, but never with `unsaved` work or while
// something runs in it (`busy`).
//
// Told to the core (tell(what, data)):
//   up                    loaded, and answering
//   closed {turn}         the window was shut by hand
//   sized {w, h}          the window's size, once it rests
//   unsaved {on}          there is work a stop would lose, or no longer
//   set {changes, along}  settings to write (services/ShellJson.qml)
//   zoom {factor}         the window's zoom, to keep
//   toast {...}           a toast to raise
//   open {app}            another app to open, by its key
//   link {url, other}     a web link to open (services/Links.qml)
//   pick {ticket, what}   a file to be picked (apps/common/FilePicker.qml)
//   unpick {ticket}       nobody waits for that one any more
//   opened {caller, path} a file opened, for the picker's recent files
// and any other word goes to the app's entry (ShellApp.hears).
// Told by the core (`crit-shell app <name> ipc --pid <pid> call app say`):
//   show {turn, w, h}, hide
//   picked {ticket, answer}  what became of a `pick`
// and any other word as `asked`.
//
// It ends with the core, a crash of the core's too, and by SIGTERM, both by
// `ending` first (the plugin's AppLine sees them).
Singleton {
    id: root

    // what the core gave as it started this: {core, title, turn, w, h,
    // again, back} (core: its pid; again: it has had one of these before;
    // back: its window was left open as the shell restarted). It
    // comes down a pipe, not in the environment, which whatever is started
    // from here would inherit
    readonly property var given: AppLine.begin()
    // started by the core; by hand (`crit-shell app <name>`, from a terminal
    // in the shell too) an app is on its own: it tells nobody, and its
    // window shut ends it
    readonly property bool supervised: (given.core ?? 0) > 0
    // the window's title, by which the core and Hyprland know it
    readonly property string title: given.title || Role.name
    // the window is to be on show
    property bool shown: true
    // the showing in force, by its number: a "closed" says which one was
    // shut, so that one crossing a new "show" on the way is known as old
    property int turn: given.turn ?? 0
    // Work that ending the process would lose. The app's root binds it.
    property bool unsaved: false
    // Something runs in it that would be cut off: a function saying so,
    // asked as the app is about to end by itself. The app's root sets it.
    property var busy: null

    // the core says something of the app's own
    signal asked(string what, var data)
    // the core's file picker has answered (apps/common/FilePicker.qml)
    signal picked(int ticket, var answer)
    // the core did not take what it was told (it does not answer)
    signal refused(string what, var data)
    // about to be shown at that size (0: its own first size)
    signal showing(real w, real h)
    // about to end, by itself or with the core: what waits to be written is
    // written now
    signal ending
    property bool leaving: false
    function leave(): void {
        if (leaving)
            return;
        // (the window going now was not shut by anybody)
        leaving = true;
        ending();
        Qt.quit();
    }
    Connections {
        target: AppLine

        function onEnded(): void {
            root.leave();
        }
    }

    function tell(what: string, data: var): void {
        if (supervised && !leaving)
            queue.send({
                app: Role.name,
                pid: Quickshell.processId,
                what: what,
                data: data ?? {}
            });
    }
    // from the app's root, once it is made
    function begin(): void {
        tell("up", {});
        if (unsaved)
            tell("unsaved", {
                on: true
            });
    }
    // the window was shut by hand
    function closed(): void {
        if (!supervised) {
            Qt.quit();
            return;
        }
        shown = false;
        tell("closed", {
            turn: turn
        });
    }
    onUnsavedChanged: tell("unsaved", {
        on: unsaved
    })

    function hear(m: var): void {
        const data = m?.data ?? {};
        if (m?.what === "show") {
            turn = data.turn ?? turn;
            if (!shown)
                showing(data.w ?? 0, data.h ?? 0);
            shown = true;
        } else if (m?.what === "hide")
            shown = false;
        else if (m?.what === "picked")
            picked(data.ticket ?? 0, data.answer ?? {});
        else if (m?.what)
            asked(m.what, data);
    }

    // Hidden a long time, with nothing to lose (and the core told all there
    // was to tell: a "closed" it never had would be a death to it).
    readonly property bool idle: supervised && !shown && !unsaved && Config.windows.keepAlive >= 0 && queue.count === 0
    onIdleChanged: if (!idle)
        askAgain.stop()
    function finish(): void {
        if (!idle)
            return;
        if (busy && busy()) {
            askAgain.restart();
            return;
        }
        leave();
    }
    Timer {
        interval: Math.max(0, Config.windows.keepAlive) * 60000
        running: root.idle
        onTriggered: root.finish()
    }
    Timer {
        id: askAgain

        interval: 10000
        onTriggered: root.finish()
    }

    // how the core's answer to an app that is not its own begins
    // (services/AppProcesses.qml)
    readonly property string stranger: "not an app of this shell's"

    IpcQueue {
        id: queue

        to: [Quickshell.env("CRITICALITY_COMMAND") || "crit-shell", "ipc", "--pid", String(root.given.core ?? 0), "call", "app-host", "say"]
        onRefused: (m, words) => {
            Logger.warn("apps", `the core did not take "${m.what}" from ${Role.name}${words ? ": " + words : ""}`);
            // no core to belong to, or one that has another in its place
            if (m.what === "up" || words.startsWith(root.stranger)) {
                Logger.error("apps", `${Role.name} ends: ${words || "no shell answers it"}`);
                root.leave();
            }
            root.refused(m.what, m.data);
        }
    }

    IpcHandler {
        target: "app"

        // a message of the core's, percent-encoded JSON, or a piece of one
        function say(message: string): void {
            const word = queue.joined(message);
            if (word === "")
                return;
            try {
                root.hear(JSON.parse(decodeURIComponent(word)));
            } catch (e) {
                Logger.warn("apps", `${Role.name}: a message that can't be read: ${e?.message ?? e}`);
            }
        }
        // what it is doing, a line
        function status(): string {
            return `${Role.name}: ${root.shown ? "on show" : "hidden"}${root.unsaved ? ", unsaved work" : ""}${root.supervised ? "" : ", on its own"}`;
        }
    }
}
