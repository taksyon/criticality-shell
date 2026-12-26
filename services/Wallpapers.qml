// services/Wallpapers.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The wallpaper: which image is on, or which one flat colour in its place
// (kept in $XDG_STATE_HOME/criticality/wallpaper.json), and the images
// there are to choose from, in wallpaper.directory and its subfolders. The
// launcher's :wallpaper picks one; modules/background draws it.
//   criticality-shell ipc call wallpaper set <path> | colour <hex|scheme> | get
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

    // What was picked last, in the launcher or over IPC: an image, or a
    // colour in its place ("#rrggbb", or "scheme" for the scheme's
    // background colour, whichever scheme is on).
    property string picked: ""
    property string pickedColour: ""
    // wallpaper.colour as it stood at that pick. The key holds until
    // something is picked, and holds again once it is changed: whichever
    // of the two was set last is on, so they don't fight.
    property string over: ""
    readonly property string configured: {
        const c = Config.wallpaper.colour.trim();
        const n = parseColour(c);
        if (c && !n)
            Logger.warn("wallpaper", `wallpaper.colour "${c}" is not #rgb, #rrggbb or "scheme": ignored`);
        return n;
    }
    readonly property bool configWins: configured !== "" && (over !== configured || (!picked && !pickedColour))

    // the flat colour on show: "#rrggbb", "scheme", or "" for an image
    readonly property string colour: configWins ? configured : pickedColour
    readonly property bool solid: colour !== ""
    // the image on show ("" for none, or under a colour)
    readonly property string current: solid ? "" : picked
    // A colour ("#rrggbb") tried on over whatever is on, while the
    // launcher's colour selector is choosing one; "" otherwise. Never
    // stored: setColour() keeps it.
    property string preview: ""
    // the images to choose from, sorted by path
    property list<string> files: []
    property bool scanning: false

    // (each refused while wallpaper.json can't be read: nothing changes,
    // and services/StateFile.qml says so)
    function set(path: string): void {
        if (!store.canChange())
            return;
        picked = path;
        pickedColour = "";
        save();
    }

    // a new one is coming up on a screen: heard once, however many screens
    // it goes up on
    property string hungLast: ""

    function hung(source: string): void {
        if (source === hungLast)
            return;
        hungLast = source;
        Sounds.move(Sounds.pick("wallpaper-set", "flap"));
    }

    // false if `c` isn't a colour
    function setColour(c: string): bool {
        const n = parseColour(c);
        if (!n || !store.canChange())
            return false;
        picked = "";
        pickedColour = n;
        save();
        return true;
    }

    // "#RGB", "#rrggbb" or "scheme", tidied; "" for anything else. No
    // alpha: there is nothing behind the wallpaper to show through.
    function parseColour(c: string): string {
        const t = c.trim().toLowerCase();
        if (t === "scheme")
            return t;
        if (/^#[0-9a-f]{6}$/.test(t))
            return t;
        if (/^#[0-9a-f]{3}$/.test(t))
            return "#" + t[1] + t[1] + t[2] + t[2] + t[3] + t[3];
        return "";
    }

    function save(): void {
        over = configured;
        store.save({
            path: picked,
            colour: pickedColour,
            over: over
        });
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

    StateFile {
        id: store

        name: "wallpaper.json"
        tag: "wallpaper"
        onTaken: (value, outside) => {
            if (typeof value?.path === "string")
                root.picked = value.path;
            if (typeof value?.colour === "string")
                root.pickedColour = root.parseColour(value.colour);
            if (typeof value?.over === "string")
                root.over = value.over;
            // first run: carry over the wallpaper Caelestia had on, if any
            if (!outside && store.missing)
                caelestia.reload();
        }
    }
    FileView {
        id: caelestia

        path: (Quickshell.env("XDG_STATE_HOME") || root.home + "/.local/state") + "/caelestia/wallpaper/path.txt"
        preload: false
        printErrors: false
        onLoaded: {
            const p = text().trim();
            if (p && !root.picked && !root.pickedColour)
                root.picked = p;
        }
    }

    IpcHandler {
        target: "wallpaper"

        // the wallpaper's path, or its colour when it is one
        function get(): string {
            return root.solid ? root.colour : root.current;
        }
        // change it to that picture
        function set(path: string): void {
            root.set(path);
        }
        // one flat colour instead: "#1a1b26", or scheme for the scheme's
        // background
        function colour(colour: string): string {
            if (!store.canChange())
                return store.refusal;
            return root.setColour(colour) ? "ok" : "not a colour: #rgb, #rrggbb or scheme";
        }
    }
}
