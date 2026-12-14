pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The wallpaper: which image is on (kept in
// $XDG_STATE_HOME/criticality/wallpaper.json) and the images there are to
// choose from, in wallpaper.directory and its subfolders. The launcher's
// :wallpaper picks one; modules/background draws it.
//   criticality-shell ipc call wallpaper set <path> | get
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string directory: {
        const d = Config.wallpaper.directory;
        if (!d)
            return picturesDir + "/Wallpapers";
        return (d.startsWith("~") ? home + d.slice(1) : d).replace(/\/+$/, "");
    }
    property string picturesDir: home + "/Pictures"

    // the image on show ("" for none)
    property string current: ""
    // the images to choose from, sorted by path
    property list<string> files: []
    property bool scanning: false

    function set(path: string): void {
        current = path;
        store.setText(JSON.stringify({
            path: path
        }));
    }

    function refresh(): void {
        if (scanning)
            return;
        scanning = true;
        lister.command = ["find", "-L", directory, "-maxdepth", "3", "-type", "f", "(", "-iname", "*.jpg", "-o", "-iname", "*.jpeg", "-o", "-iname", "*.png", "-o", "-iname", "*.webp", "-o", "-iname", "*.bmp", ")"];
        lister.running = true;
    }

    Process {
        id: lister

        stdout: StdioCollector {
            onStreamFinished: {
                root.files = text.split("\n").filter(l => l.length > 0).sort();
                root.scanning = false;
            }
        }
        onExited: root.scanning = false
    }

    // XDG_PICTURES_DIR, when it's set somewhere other than ~/Pictures
    Process {
        running: true
        command: ["xdg-user-dir", "PICTURES"]
        stdout: StdioCollector {
            onStreamFinished: {
                const d = text.trim();
                if (d && d !== root.home)
                    root.picturesDir = d;
            }
        }
    }

    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || home + "/.local/state") + "/criticality"

    FileView {
        id: store

        path: root.stateDir + "/wallpaper.json"
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                const json = JSON.parse(text());
                if (typeof json?.path === "string")
                    root.current = json.path;
            } catch (err) {}
        }
        // first run: carry over the wallpaper Caelestia had on, if any
        onLoadFailed: caelestia.reload()
    }
    FileView {
        id: caelestia

        path: (Quickshell.env("XDG_STATE_HOME") || root.home + "/.local/state") + "/caelestia/wallpaper/path.txt"
        preload: false
        printErrors: false
        onLoaded: {
            const p = text().trim();
            if (p && !root.current)
                root.current = p;
        }
    }

    Component.onCompleted: Quickshell.execDetached(["mkdir", "-p", stateDir])

    IpcHandler {
        target: "wallpaper"

        function set(path: string): void {
            root.set(path);
        }
        function get(): string {
            return root.current;
        }
    }
}
