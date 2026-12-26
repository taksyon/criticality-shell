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

    // (touched from shell.qml once the windows' keepers are up, so an app
    // put up again by them is started)
    readonly property bool armed: true

    Variants {
        id: keepers

        model: ShellApps.all.filter(a => a.process !== "")

        AppProcess {
            command: root.command
        }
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

        // a message of an app process's, percent-encoded JSON
        function say(message: string): void {
            let m = null;
            try {
                m = JSON.parse(decodeURIComponent(message));
            } catch (e) {}
            const k = root.find(String(m?.app ?? ""));
            // (one from a process that has gone since is nobody's)
            if (k && m.pid === k.pid)
                k.hear(String(m.what), m.data ?? {});
            else
                Logger.info("apps", `a message from no app of this shell's (${m?.app ?? "?"}, pid ${m?.pid ?? "?"})`);
        }
        // each app process, a line
        function status(): string {
            return keepers.instances.map(k => `${k.app.process}: ${k.pid === 0 ? "not running" : "pid " + k.pid + (k.up ? "" : ", starting") + (k.showing ? ", on show" : ", hidden") + (k.unsaved ? ", unsaved work" : "")}`).join("\n") || "no app runs as a process of its own";
        }
        // end one by its name (it is started again if its window is open),
        // but not with unsaved work
        function stop(name: string): string {
            const k = root.find(name);
            if (!k || k.pid === 0)
                return "not running: " + name;
            if (k.unsaved)
                return `${name} has unsaved work: save it, or app-host kill ${name}`;
            k.stop();
            return "ok";
        }
        // the same whatever it holds, or if it does not answer
        function kill(name: string): string {
            const k = root.find(name);
            if (!k || k.pid === 0)
                return "not running: " + name;
            k.stop();
            return "ok";
        }
    }
}
