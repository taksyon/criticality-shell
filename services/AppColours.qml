// services/AppColours.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The colours of the programs outside the shell (colours.apps): GTK's, Qt's
// (through qtengine) and Hyprland's borders and shadow follow the scheme on.
//
// services/app-colours.py writes them, from the scheme's roles here: files in
// $XDG_STATE_HOME/criticality/app-colours, which the programs' own settings
// take in, and GTK's light or dark preference and themes in dconf. It says
// there how they are hooked up, what is never written over, and how turning
// it off takes it all back. Hyprland is told by Hypr.applyColours(), once
// the file is there.
//
// A scheme being tried out changes many times a second (the editor's wheel):
// nothing is written until it has stood still for `settle`, so the programs
// that read their colours again at each write do it once.
Singleton {
    id: root

    readonly property bool on: Role.core && Config.colours.apps
    readonly property string dir: Colours.stateDir + "/app-colours"

    // the roles the files are made of, as "#rrggbb"
    readonly property var roles: {
        const out = {
            primary: Colours.primary,
            onPrimary: Colours.m3onPrimary,
            inversePrimary: Colours.inversePrimary,
            secondary: Colours.secondary,
            tertiary: Colours.tertiary,
            onTertiary: Colours.inkOn(Colours.tertiary),
            error: Colours.error,
            onError: Colours.inkOn(Colours.error),
            success: Colours.success,
            onSuccess: Colours.inkOn(Colours.success),
            red: Colours.red,
            blue: Colours.blue,
            mauve: Colours.mauve,
            background: Colours.background,
            surfaceContainerLow: Colours.surfaceContainerLow,
            surfaceContainer: Colours.surfaceContainer,
            surfaceContainerHigh: Colours.surfaceContainerHigh,
            surfaceContainerHighest: Colours.surfaceContainerHighest,
            onSurface: Colours.m3onSurface,
            onSurfaceVariant: Colours.m3onSurfaceVariant,
            outline: Colours.outline,
            outlineVariant: Colours.outlineVariant,
            shadow: Colours.shadow
        };
        // (a scheme file may give a colour an alpha, which none of the
        // three kinds of file is meant to hold)
        for (const k in out)
            out[k] = String(Qt.rgba(out[k].r, out[k].g, out[k].b, 1));
        out.light = Colours.isLight;
        return out;
    }
    // what should be out there: the roles, or "" for nothing of the shell's
    readonly property string wanted: on ? JSON.stringify(roles) : ""
    // what was last written, and what the script said of it
    property string done: ""
    property var report: null
    property string failed: ""
    // the writes of this session, for the rig
    property int runs: 0

    readonly property bool busy: writer.running || settle.running

    onWantedChanged: settle.restart()
    Component.onCompleted: if (Role.core)
        settle.restart()

    function write(): void {
        // (it is started again as it ends, on what is wanted by then)
        if (writer.running)
            return;
        // off, and nothing of the shell's out there: turned off while the
        // shell was away is the case where there is
        if (wanted === "" && done === "" && !stateFile.text())
            return;
        writer.what = wanted;
        writer.command = ["setpriv", "--pdeathsig", "TERM", Quickshell.env("CRITICALITY_PYTHON") || "python3", Quickshell.shellDir + "/services/app-colours.py"].concat(wanted ? ["apply", wanted] : ["off"]);
        writer.running = true;
        runs++;
    }

    Timer {
        id: settle

        interval: 400
        onTriggered: root.write()
    }

    // there while anything of the shell's is out there
    FileView {
        id: stateFile

        path: root.on || root.done !== "" ? "" : root.dir + "/state.json"
        blockLoading: true
        printErrors: false
    }

    Process {
        id: writer

        property string what
        stdout: StdioCollector {
            id: said
        }
        stderr: StdioCollector {
            id: wrong
        }
        onExited: code => {
            root.done = what;
            root.failed = code === 0 ? "" : wrong.text.trim().split("\n").pop() || "exit " + code;
            if (root.failed)
                Logger.warn("colours", "other programs' colours: " + root.failed);
            try {
                root.report = JSON.parse(said.text);
            } catch (e) {
                root.report = null;
            }
            if (root.report)
                root.tell(what !== "", root.report);
            if (root.wanted !== what)
                settle.restart();
        }
    }

    function tell(applied: bool, r: var): void {
        Logger.info("colours", `other programs' colours ${applied ? "set" : "taken back"}: ${r.changed.join(", ") || "nothing new"}`);
        if (r.changed.includes("hyprland.lua"))
            Hypr.applyColours();
        // (each once, and not again at every start: the script keeps count)
        const now = r.news;
        for (const p of now)
            Logger.warn("colours", p + " is not the shell's: left alone (docs/manual.md, \"The colours of other programs\")");
        if (now.length > 0)
            Toasts.show("OTHER PROGRAMS' COLOURS", now.map(p => p.replace(Quickshell.env("HOME"), "~")).join(", ") + (now.length > 1 ? " are" : " is") + " not the shell's: left alone", "palette", "warn", -1, "settings:appearance");
    }

    // how each kind of program is hooked up, for the IPC call
    function status(): string {
        const r = report;
        if (!on)
            return "off: colours.apps in the settings turns it on" + (busy ? " (taking the colours back)" : "");
        if (failed)
            return "failed: " + failed;
        if (!r)
            return "not written yet";
        const gtk = {
            "made": "set, by a gtk.css the shell made",
            "reads it": "set, by a gtk.css that takes the shell's in",
            "not the shell's": "not set: gtk.css is your own, and does not take the shell's in",
            "can't be made": "not set: there is no gtk.css, and none can be made there"
        };
        const qt = {
            "reads it": "set, through qtengine",
            "not the shell's": "not set: qtengine's config.json names another colour scheme",
            "none": "not set: no qtengine config.json"
        };
        const lines = ["GTK 3: " + (gtk[r.gtk3] ?? r.gtk3), "GTK 4: " + (gtk[r.gtk4] ?? r.gtk4)];
        lines.push("light or dark: " + (r.theme ? [r.theme["color-scheme"], r.theme["gtk-theme"], r.theme["icon-theme"]].filter(v => v).join(", ") : "not set: dconf does not answer"));
        lines.push("Qt: " + (qt[r.qt] ?? r.qt));
        lines.push("Hyprland: " + (Hypr.available && Hypr.takesLua() ? "set" : "not set: it needs a Lua config"));
        for (const p of r.refused)
            lines.push("left alone: " + p);
        return lines.join("\n");
    }

    IpcHandler {
        target: "colours"

        // whether other programs' colours follow the scheme (colours.apps),
        // and how each kind is hooked up
        function apps(): string {
            return root.status();
        }
    }
}
