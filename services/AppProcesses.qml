// services/AppProcesses.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality

// The shell's apps that run as processes of their own (the entries of
// ShellApps with `process`), a keeper each (AppProcess.qml), and the core's
// end of their line to it: what an app says comes to `app-host say`
// (services/CoreLink.qml has the words). Only the core has this.
Singleton {
    id: root

    // how this very build is run: the wrapper says (nix/package.nix), as a
    // `crit-shell` on PATH may be another build's
    readonly property list<string> command: [Quickshell.env("CRITICALITY_COMMAND") || "crit-shell"]

    // from shell.qml, with its root object, once the windows' keepers are up:
    // an app put up again by them is started, and as the root goes so do
    // the apps
    function begin(root: QtObject): void {
        AppLine.endAppsWith(root);
    }

    Variants {
        id: keepers

        model: ShellApps.all.filter(a => a.process !== "")

        AppProcess {
            command: root.command
            clear: root.clear
        }
    }

    // No app of this shell's from before it crashed is still there (it was
    // relaunched in the same process, whose children they are): none is
    // started beside one, on the same files. They end by themselves
    // (services/CoreLink.qml), and are ended if they do not
    property bool clear: false
    Component.onCompleted: clear = AppLine.clear()
    Timer {
        interval: 50
        repeat: true
        running: !root.clear
        onTriggered: root.clear = AppLine.clear()
    }

    // the keeper of the app with that name (`process`), or null
    function find(name: string): AppProcess {
        return keepers.instances.find(k => k.app.process === name) ?? null;
    }

    // whose windows are the shell's: Hypr is asked by nearly every part, so
    // it is told rather than asking here
    Binding {
        target: Hypr
        property: "appPids"
        value: keepers.instances.map(k => k.pid).filter(p => p > 0)
    }

    IpcHandler {
        target: "app-host"

        // a message of an app process's, percent-encoded JSON, or a piece
        // of one (services/IpcQueue.qml): "", or why it is not taken
        function say(message: string): string {
            const pid = Number(/^\+(\d+)\./.exec(message)?.[1] ?? 0);
            const by = pid > 0 ? keepers.instances.find(k => k.pid === pid) : null;
            const word = by ? by.line.joined(message) : message;
            if (by && word === "")
                return "";
            let m = null;
            try {
                m = JSON.parse(decodeURIComponent(word));
            } catch (e) {}
            const k = root.find(String(m?.app ?? ""));
            // (one from a process that has gone since is nobody's; one still
            // there ends by this answer: services/CoreLink.qml, `stranger`)
            if (k && m.pid === k.pid) {
                k.hear(String(m.what), m.data ?? {});
                return "";
            }
            const why = `not an app of this shell's: ${m?.app ?? "?"}, pid ${m?.pid ?? (pid || "?")}`;
            Logger.info("apps", why);
            return why;
        }
        // the apps that run as a process of their own, a line each: running
        // or not, on show or hidden, and with unsaved work
        function status(): string {
            return keepers.instances.map(k => `${k.app.process}: ${k.pid === 0 ? "not running" : "pid " + k.pid + (k.up ? "" : ", starting") + (k.showing ? ", on show" : ", hidden") + (k.unsaved ? ", unsaved work" : "")}`).join("\n") || "no app runs as a process of its own";
        }
        // end one (editor), but not with unsaved work; it is started again
        // if its window is open
        function stop(name: string): string {
            const k = root.find(name);
            if (!k || k.pid === 0)
                return "not running: " + name;
            if (k.unsaved)
                return `${name} has unsaved work: save it, or app-host kill ${name}`;
            k.stop();
            return "ok";
        }
        // end one whatever it holds, or if it does not answer
        function kill(name: string): string {
            const k = root.find(name);
            if (!k || k.pid === 0)
                return "not running: " + name;
            k.stop();
            return "ok";
        }
    }
}
