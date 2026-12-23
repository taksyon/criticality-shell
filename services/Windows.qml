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
    function summon(key: string, toggle: bool): void {
        ShellApps.find(key)?.summon(toggle);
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

    property bool begun: false
    // a size was taken (seed) before the file of sizes was read
    property bool seeded: false
    // once, from shell.qml: the sizes you gave, then the windows left open
    function begin(): void {
        if (begun)
            return;
        let sizes = {};
        try {
            sizes = JSON.parse(sizeFile.text()) ?? {};
        } catch (err) {}
        for (const k of keepers.instances) {
            const s = sizes[k.app.key];
            if (k.app.keepsSize && Array.isArray(s) && s[0] > 0 && s[1] > 0) {
                k.openW = Number(s[0]);
                k.openH = Number(s[1]);
            }
        }
        begun = true;
        if (seeded)
            saveSizes();
        for (const k of keepers.instances)
            k.resume();
    }
    function saveSizes(): void {
        if (!begun)
            return;
        const out = {};
        for (const k of keepers.instances)
            if (k.openW > 0 && k.openH > 0)
                out[k.app.key] = [k.openW, k.openH];
        sizeFile.setText(JSON.stringify(out));
    }
    // A size for an app with none kept: the assistant's, which was kept
    // with its conversations once.
    function seed(key: string, w: real, h: real): void {
        const k = keeper(key);
        if (!k || !k.app.keepsSize || k.up || k.openW > 0 || !(w > 0 && h > 0))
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
        id: sizeFile

        path: Apps.stateDir + "/windows.json"
        blockLoading: true
        printErrors: false
    }
}
