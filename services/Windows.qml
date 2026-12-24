// services/Windows.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// The keepers of the apps' windows (WindowKeep.qml), one for each app of
// services/ShellApps.qml whose window has a title, and what they share:
// one asking of Hyprland, the file of the sizes you gave
// ($XDG_STATE_HOME/criticality/windows.json: {"storage": [1200, 800]}),
// and the start, when a window left open by the shell before this one
// is put up again (an app that says `comesBack`).
// A service reads this only inside a function or a handler, never in a
// binding or Component.onCompleted: making it makes ShellApps, which
// reads most services.
Singleton {
    id: root

    Variants {
        id: keepers

        model: ShellApps.all.filter(a => a.title !== "")

        WindowKeep {
            hub: root
        }
    }
    function keeper(key: string): WindowKeep {
        return keepers.instances.find(k => k.app.key === key) ?? null;
    }
    // ask for an app's window: ShellApp.summon
    function summon(key: string, toggle: bool, over = false): void {
        ShellApps.find(key)?.summon(toggle, over);
    }

    // the size a window at `place` would float at: [w, h], or null (a
    // tiled one has the size it last floated at, if it did)
    function floatSize(place: var): var {
        const tiled = place?.floating === false;
        const w = Number(tiled ? place?.fw : place?.w);
        const h = Number(tiled ? place?.fh : place?.h);
        return w > 0 && h > 0 ? [w, h] : null;
    }
    // ask Hyprland where the windows are, a moment from now
    function ask(): void {
        whereLater.restart();
    }
    Timer {
        id: whereLater

        interval: 350
        onTriggered: if (keepers.instances.some(k => k.toplevel))
            Hyprland.refreshToplevels()
    }
    // floated, tiled or pinned by hand
    Connections {
        target: Hyprland
        enabled: keepers.instances.some(k => k.tracks && k.toplevel)

        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "changefloatingmode" || event.name === "pin")
                root.ask();
        }
    }

    // Hyprland says nothing of a window dragged about, so while one that
    // is to come back has the keyboard (which one being moved does) it is
    // asked now and then: a shell that goes with no warning has a place
    // that recent
    Timer {
        interval: 4000
        repeat: true
        running: keepers.instances.some(k => k.app.comesBack && (k.toplevel?.activated ?? false))
        onTriggered: Hyprland.refreshToplevels()
    }

    // the most a side of a kept size can be
    readonly property int most: 16384
    property bool begun: false
    // a size was taken (seed) before the file of sizes was read
    property bool seeded: false
    // This shell is the first of the login session (known from begin()).
    // Each shell leaves its Hyprland's instance in a file in
    // $XDG_RUNTIME_DIR, which goes when the session does (it is made anew
    // as you log in; a new Hyprland is a new session too), so a restart
    // of the shell within a session finds it and is no new session. With
    // no such file, a window's kept file there (WindowKeep.kept: written
    // by every shell since login, by builds before this file too) says a
    // shell has run in this session already.
    property bool newSession: false
    readonly property string sessionId: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || "session"
    // once, from shell.qml: the sizes you gave, then the windows left open
    // (the file was read as this was made: services/StateFile.qml). An
    // app whose size is for the session only (ShellApp.sessionSize) takes
    // none in a new session: its window opens at its own first size.
    function begin(): void {
        if (begun)
            return;
        take(sizeFile.value, false);
        const before = sessionFile.text().trim();
        newSession = before !== sessionId && (before !== "" || !keepers.instances.some(k => k.kept()));
        sessionFile.setText(sessionId + "\n");
        begun = true;
        let dropped = false;
        for (const k of keepers.instances) {
            if (newSession && k.app.sessionSize && k.openW > 0) {
                k.openW = k.openH = 0;
                dropped = true;
            }
        }
        if (seeded || dropped)
            saveSizes();
        for (const k of keepers.instances)
            k.resume();
    }
    // The sizes the file gives: at the start, and when it is changed
    // elsewhere (`outside`), when a shut window whose size is gone from it
    // goes back to its own. An open window keeps the size it opens at
    // until it is shut.
    function take(sizes: var, outside: bool): void {
        for (const k of keepers.instances) {
            if (!k.app.keepsSize || (outside && k.up))
                continue;
            const s = sizes?.[k.app.key];
            const w = Array.isArray(s) ? Number(s[0]) : 0;
            const h = Array.isArray(s) ? Number(s[1]) : 0;
            // (a size no screen has was not given by you)
            if (w >= 1 && h >= 1 && w <= most && h <= most) {
                k.openW = Math.round(w);
                k.openH = Math.round(h);
            } else if (outside) {
                k.openW = k.openH = 0;
            }
        }
    }
    // The sizes as the file has them: for an open window the size it
    // would keep were it shut now (the size it opens at is not changed
    // under it).
    function sizesValue(): var {
        const out = {};
        for (const k of keepers.instances) {
            const s = (k.up ? k.yours() : null) ?? [k.openW, k.openH];
            if (s[0] > 0 && s[1] > 0)
                out[k.app.key] = s;
        }
        return out;
    }
    // a save asked for before the file was handed over (a seed at the start)
    property bool owed: false
    function saveSizes(): void {
        if (!begun)
            return;
        // (the same text as the file's writes nothing)
        owed = !sizeFile.save(sizesValue());
    }
    // An open window has another size: written down a moment later, so
    // that a shell that goes with the window still open (a restart, the
    // end of the session) has the size you gave it.
    function note(): void {
        sizesLater.restart();
    }
    Timer {
        id: sizesLater

        interval: 1000
        onTriggered: root.saveSizes()
    }
    // A size for an app with none kept: the assistant's, which was kept
    // with its conversations once (and is from a session before: not
    // taken in a new one by an app whose size is for the session).
    function seed(key: string, w: real, h: real): void {
        const k = keeper(key);
        if (!k || !k.app.keepsSize || k.up || k.openW > 0 || !(w > 0 && h > 0))
            return;
        if (k.app.sessionSize && newSession)
            return;
        k.openW = w;
        k.openH = h;
        seeded = true;
        saveSizes();
    }
    // back to the window's own size ("": every app). One that is open
    // keeps its size until it is shut.
    function forget(key: string): void {
        for (const k of keepers.instances)
            if ((key === "" || k.app.key === key) && !k.up)
                k.openW = k.openH = 0;
        saveSizes();
    }
    FileView {
        id: sessionFile

        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/criticality-windows-session"
        blockLoading: true
        printErrors: false
    }
    StateFile {
        id: sizeFile

        name: "windows.json"
        tag: "windows"
        onTaken: (value, outside) => {
            if (outside)
                root.take(value, true);
            else if (root.owed)
                root.saveSizes();
        }
    }
}
