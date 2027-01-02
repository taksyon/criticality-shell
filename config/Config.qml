// config/Config.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// User settings, read from $XDG_CONFIG_HOME/criticality/shell.json (or the
// path in $CRITICALITY_CONFIG). Every key is optional: anything missing keeps
// the default below. The file is watched, so edits apply live. Its `hosts`
// gives a machine keys of its own, laid over the rest where the shell runs
// on that machine (one shell.json shared by several through git).
//
// This file is where a setting is made: the adapter below holds every key,
// its type and its default, and the comment right over a key (no blank
// line between) is its row in docs/config.md, in Markdown. A comment at the
// end of a key's line is for readers of the code only. A group named in
// FOLDED in tools/check-settings.py is one row, from its own comment
// (bar.sideSizes). tools/check-settings.py --write makes
// assets/shell.default.json and the tables of docs/config.md from it; the
// settings window's field for the key goes in modules/settings/Schema.qml.
Singleton {
    id: root

    readonly property string path: Quickshell.env("CRITICALITY_CONFIG") || ((Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/criticality/shell.json")

    readonly property alias appearance: adapter.appearance
    readonly property alias closeEffect: adapter.closeEffect
    readonly property alias windows: adapter.windows
    readonly property alias border: adapter.border
    readonly property alias scroll: adapter.scroll
    readonly property alias bar: adapter.bar
    readonly property alias plant: adapter.plant
    readonly property alias session: adapter.session
    readonly property alias lock: adapter.lock
    readonly property alias idle: adapter.idle
    readonly property alias displays: adapter.displays
    readonly property alias tablet: adapter.tablet
    readonly property alias touch: adapter.touch
    readonly property alias pointer: adapter.pointer
    readonly property alias polkit: adapter.polkit
    readonly property alias drives: adapter.drives
    readonly property alias network: adapter.network
    readonly property alias netmon: adapter.netmon
    readonly property alias sysmon: adapter.sysmon
    readonly property alias maps: adapter.maps
    readonly property alias links: adapter.links
    readonly property alias dashboard: adapter.dashboard
    readonly property alias osd: adapter.osd
    readonly property alias launcher: adapter.launcher
    readonly property alias fuelmap: adapter.fuelmap
    readonly property alias screenshot: adapter.screenshot
    readonly property alias controls: adapter.controls
    readonly property alias apps: adapter.apps
    readonly property alias recording: adapter.recording
    readonly property alias notifications: adapter.notifications
    readonly property alias toasts: adapter.toasts
    readonly property alias calculator: adapter.calculator
    readonly property alias handover: adapter.handover
    readonly property alias assistant: adapter.assistant
    readonly property alias timer: adapter.timer
    readonly property alias nightLight: adapter.nightLight
    readonly property alias updates: adapter.updates
    readonly property alias calendar: adapter.calendar
    readonly property alias shiftlog: adapter.shiftlog
    readonly property alias terminal: adapter.terminal
    readonly property alias battery: adapter.battery
    readonly property alias emoji: adapter.emoji
    readonly property alias tools: adapter.tools
    readonly property alias wallpaper: adapter.wallpaper
    readonly property alias settings: adapter.settings
    readonly property alias logging: adapter.logging
    readonly property alias alarms: adapter.alarms
    readonly property alias osk: adapter.osk
    readonly property alias sounds: adapter.sounds
    readonly property alias colours: adapter.colours
    readonly property alias clock: adapter.clock
    readonly property alias files: adapter.files
    readonly property alias editor: adapter.editor
    readonly property alias hosts: adapter.hosts

    // this machine's name, which `hosts` (and plant.hosts, idle.hosts) are
    // looked up by: /etc/hostname, or $CRITICALITY_HOST in its place (a
    // machine known by another name, and the rig, which fakes one)
    readonly property string hostName: Quickshell.env("CRITICALITY_HOST") || hostFile.text().trim()
    // where the adapter reads the settings in force from: shell.json with
    // this machine's entry of `hosts` laid over it. Written here, not
    // applied key by key after the file is read, so a key the machine
    // overrides never stands for a moment at the shared value (a scheme
    // or a font size changed twice at every save). An app process
    // (config/Role.qml) has a file of its own: one writer to a file
    readonly property string inForcePath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/criticality/shell.in-force" + (Role.app ? "." + Role.name : "") + ".json"

    // The settings in force as they were last read (the file with this
    // machine's entry laid over it), for telling which keys have been
    // taken out since: those go back to their defaults
    // (assets/shell.default.json), as a key that was never there has them.
    // Quickshell's adapter only sets what the file holds
    property var lastDoc: null
    // shell.json as it was last read, whatever it holds (not JSON, too):
    // services/SettingsSnapshots.qml keeps copies of it by this
    property string fileText: ""
    // the settings in force couldn't be written down (said once)
    property bool inForceFailed: false
    // how many changes of the file have been seen, and how many of them
    // the read now under way (or the last one) began after
    property int changes: 0
    property int readAt: 0
    property bool reading: false
    // assets/shell.default.json as defaultOf first read it: { doc }
    readonly property var defaultsRead: ({})

    // the default of a dotted key ("bar.clock.showSeconds"), as
    // assets/shell.default.json has it, or undefined: what the settings
    // window shows and resets a field to. A copy of its own each time, as
    // a field keeps and hands on its default
    function defaultOf(key: string): var {
        if (defaultsRead.doc === undefined)
            defaultsRead.doc = parsed(defaultsFile.text());
        let at = defaultsRead.doc;
        for (const part of key.split("."))
            at = at !== null && typeof at === "object" ? at[part] : undefined;
        return at === undefined ? undefined : JSON.parse(JSON.stringify(at));
    }

    // (an empty file is one being written in place: not a document)
    function parsed(text: string): var {
        try {
            const doc = JSON.parse(text);
            return doc !== null && typeof doc === "object" && !Array.isArray(doc) ? doc : null;
        } catch (err) {
            return null;
        }
    }

    function plain(v: var): bool {
        return v !== null && typeof v === "object" && !Array.isArray(v);
    }

    // the value at `parts` (["bar", "side"]) of a parsed shell.json, or
    // undefined
    function valueIn(doc: var, parts: var): var {
        let at = doc;
        for (const part of parts) {
            if (!plain(at))
                return undefined;
            at = at[part];
        }
        return at;
    }

    // `value` put at `parts` of `doc`, making the objects on the way;
    // undefined takes the key out, and with it what that leaves empty of
    // a machine's entry of `hosts` (the shared part keeps its objects).
    // A null on the way in an entry (a section taken out there, so at its
    // defaults) becomes those defaults first: made an empty object, the
    // section's shared keys would come back with the one written
    function putIn(doc: var, parts: var, value: var): void {
        const trail = [doc];
        let at = doc;
        for (const [i, part] of parts.slice(0, -1).entries()) {
            if (at[part] === null && parts[0] === "hosts" && i >= 2)
                at[part] = inForceUnderNull(doc, parts.slice(2, i + 1));
            if (!plain(at[part]))
                at[part] = {};
            at = at[part];
            trail.push(at);
        }
        const last = parts[parts.length - 1];
        if (value !== undefined) {
            at[last] = value;
            return;
        }
        delete at[last];
        if (parts[0] !== "hosts")
            return;
        for (let i = trail.length - 1; i > 0 && Object.keys(trail[i]).length === 0; i--)
            delete trail[i - 1][parts[i - 1]];
    }

    // what an entry of `hosts` holds in place of a null at `parts` (a
    // section taken out on this machine) for the same settings in force:
    // the section's defaults, with a null for each shared key they lack
    function inForceUnderNull(doc: var, parts: var): var {
        const def = defaultOf(parts.join("."));
        return entryValue(valueIn(doc, parts), plain(def) ? def : {});
    }

    // how much of `path` (one in this machine's entry: ["hosts", name,
    // ...]) leads to a null above its last key, the null's own part
    // included, or 0: a write there replaces that null whole (putIn)
    function nullOn(doc: var, path: var): int {
        if (path[0] !== "hosts")
            return 0;
        let at = doc;
        for (let i = 0; i < path.length - 1; i++) {
            if (!plain(at))
                return 0;
            at = at[path[i]];
            if (at === null && i >= 2)
                return i + 1;
        }
        return 0;
    }

    // this machine's entry of `hosts` in a parsed shell.json, or null
    function hostEntry(doc: var): var {
        const own = hostName && plain(doc?.hosts) ? doc.hosts[hostName] : undefined;
        return plain(own) ? own : null;
    }

    // `over` laid on `base`: objects merged key by key, anything else
    // (a list, a number) replaced whole, and a null taking the key out
    // (undefined for a null `over`), so an entry of `hosts` can drop a
    // key of a shared map. A new value; neither is changed
    function laid(base: var, over: var): var {
        if (over === undefined || over === null)
            return undefined;
        if (!plain(over))
            return JSON.parse(JSON.stringify(over));
        const out = plain(base) ? JSON.parse(JSON.stringify(base)) : {};
        for (const key of Object.keys(over)) {
            const v = laid(out[key], over[key]);
            if (v === undefined)
                delete out[key];
            else
                out[key] = v;
        }
        return out;
    }

    // what an entry of `hosts` holds for a key so that, laid over the
    // shared `base`, it comes to `value`: `value`, with a null for every
    // key of a shared map that `value` no longer has (a key taken out of
    // a map on one machine only)
    function entryValue(base: var, value: var): var {
        if (!plain(base) || !plain(value))
            return value;
        const out = {};
        for (const key of Object.keys(value))
            out[key] = entryValue(base[key], value[key]);
        for (const key of Object.keys(base)) {
            if (!(key in value))
                out[key] = null;
        }
        return out;
    }

    // what a key that is not in `doc` was set to under the name it had
    // before, or undefined
    function formerly(doc: var, key: string): var {
        if (key !== "files.folders")
            return undefined;
        return valueIn(inForce(doc), ["files", "inShell"]) === true ? "shell" : undefined;
    }

    // the settings in force on this machine: `doc` with its entry of
    // `hosts` laid over it (`hosts` itself is not overridden from there)
    function inForce(doc: var): var {
        const own = hostEntry(doc);
        if (own === null)
            return doc;
        const out = JSON.parse(JSON.stringify(doc));
        for (const key of Object.keys(own)) {
            if (key === "hosts")
                continue;
            const v = laid(out[key], own[key]);
            if (v === undefined)
                delete out[key];
            else
                out[key] = v;
        }
        return out;
    }

    // whether this machine's entry of `hosts` in `doc` holds the dotted
    // key, or a null above it (a section taken out on this machine): then
    // that is where the key is read from, and written to
    function hosted(doc: var, key: string): bool {
        const parts = key.split(".");
        const own = hostEntry(doc);
        if (parts[0] === "hosts" || own === null)
            return false;
        let at = own;
        for (const part of parts) {
            if (!plain(at))
                return false;
            at = at[part];
            if (at === null)
                return true;
            if (at === undefined)
                return false;
        }
        return true;
    }

    // where a write of the dotted key goes in `doc`: this machine's entry
    // of `hosts` when that already holds the key (so a machine that has
    // its own value keeps it to itself), the shared key otherwise
    function writtenAt(doc: var, key: string): var {
        const parts = key.split(".");
        return hosted(doc, key) ? ["hosts", hostName].concat(parts) : parts;
    }

    // every key of `was` that `now` has lost, under the adapter's object
    // `at`, set to what `defaults` says
    function restore(at: var, was: var, now: var, defaults: var): void {
        for (const key of Object.keys(was)) {
            if (defaults[key] === undefined || at[key] === undefined)
                continue;
            const here = now[key];
            if (at[key] instanceof JsonObject) {
                // a section: what it held before, less what it holds now
                // (gone, or something that isn't a section: nothing)
                const held = was[key] !== null && typeof was[key] === "object" ? was[key] : {};
                const holds = here !== null && typeof here === "object" && !Array.isArray(here) ? here : {};
                restore(at[key], held, holds, defaults[key]);
            } else if (here === undefined) {
                // (a copy: `defaults` is the parse defaultOf keeps)
                at[key] = JSON.parse(JSON.stringify(defaults[key]));
            }
        }
    }

    function fileRead(text: string): void {
        fileText = text;
        const raw = parsed(text);
        // a file that isn't JSON (half written, say) changes nothing
        if (raw === null)
            return;
        const doc = inForce(raw);
        for (const key of ["files.folders"]) {
            const was = formerly(doc, key);
            if (was !== undefined && valueIn(doc, key.split(".")) === undefined)
                putIn(doc, key.split("."), was);
        }
        // the adapter takes it from there at once (the write is blocking,
        // and the adapter follows what its file view holds even should the
        // write fail)
        inForceFile.setText(JSON.stringify(doc, null, 4) + "\n");
        if (lastDoc !== null) {
            // parsed once, not at every save of the settings window
            if (defaultsRead.doc === undefined)
                defaultsRead.doc = parsed(defaultsFile.text());
            const defaults = defaultsRead.doc;
            if (defaults !== null)
                restore(adapter, lastDoc, doc, defaults);
        }
        lastDoc = doc;
    }

    FileView {
        id: hostFile

        path: "/etc/hostname"
        blockLoading: true
        printErrors: false
    }

    FileView {
        id: defaultsFile

        path: Quickshell.shellDir + "/assets/shell.default.json"
        blockLoading: true
        printErrors: false
    }

    // a read asked for while one is under way is not begun (FileView), so
    // a second save right after the first would be missed: the file is
    // read a moment after its last change, and once more when it changed
    // again during the read
    Timer {
        id: reread

        interval: 30
        onTriggered: {
            // (one under way: it says when it is done, below)
            if (root.reading)
                return;
            root.readAt = root.changes;
            root.reading = true;
            file.reload();
        }
    }

    // the file gone, and still gone a moment later (not one being put in
    // place of another): every key at its default
    Timer {
        id: gone

        interval: 300
        onTriggered: root.fileRead("{}")
    }

    FileView {
        id: file

        path: root.path
        watchChanges: true
        blockLoading: true
        printErrors: false
        onFileChanged: {
            root.changes++;
            reread.restart();
        }
        onLoaded: {
            root.reading = false;
            gone.stop();
            root.fileRead(text());
            if (root.changes !== root.readAt)
                reread.restart();
        }
        // read before anything asks: a load is otherwise finished a moment
        // after the shell starts, and whatever looks at a setting as it
        // comes up (the power-on sound's own file, what is muted) would
        // see the defaults. blockLoading alone waits only for a read
        Component.onCompleted: text()
        onLoadFailed: err => {
            if (err !== FileViewError.FileNotFound)
                console.warn("Config: couldn't read", root.path, "-", FileViewError.toString(err));
            else if (root.lastDoc !== null)
                gone.restart();
            root.reading = false;
            if (root.changes !== root.readAt)
                reread.restart();
        }
    }

    // The settings in force: what fileRead hands it, never read back from
    // the disk (no preload, no watch), so another shell writing the same
    // file changes nothing here. The adapter follows its text
    FileView {
        id: inForceFile

        path: root.inForcePath
        preload: false
        blockWrites: true
        printErrors: false
        onSaveFailed: err => {
            if (!root.inForceFailed)
                console.warn("Config: couldn't write", root.inForcePath, "-", FileViewError.toString(err), "(the settings still apply)");
            root.inForceFailed = true;
        }

        JsonAdapter {
            id: adapter

            property JsonObject appearance: JsonObject {
                // The colour scheme: `"dark"`, `"light"`, `"dark-grey"`
                // (gunmetal plates and chrome edges, lit like a hot cell:
                // Corium, Yellowcake, Cherenkov, Tritium), `"light-grey"`
                // (agate-grey cabinets with radiochemistry-lab legends: Trefoil
                // magenta, Sodium-fire orange, Heavy water, Trinitite),
                // `"dark-high-contrast"` and `"light-high-contrast"` (black or
                // white plates, 7:1 lamps), `"dark-sanrio"` and
                // `"light-sanrio"` (plum-black or strawberry-milk plates, lamps
                // in bow pink, custard, cloud blue and mint), the eight of the
                // shell's own; a well-known editor theme under its own name:
                // `"tokyo-night"` and `"tokyo-night-day"`, `"github-dark"` and
                // `"github-light"`, `"one-dark"` and `"one-light"`,
                // `"gruvbox-dark"` and `"gruvbox-light"`, `"catppuccin-mocha"`
                // and `"catppuccin-latte"` (see the manual's Colours for how
                // their colours are placed); or a file of your own. A file can
                // be a Caelestia `scheme.json` (for example
                // `~/.local/state/caelestia/scheme.json`, and the shell
                // recolours itself whenever you switch schemes there) or a
                // `name hex` list in the format of
                // `assets/scheme/criticality-dark.txt`. The scheme editor (the
                // settings window's Appearance › Colours page) saves schemes of
                // that kind to `$XDG_CONFIG_HOME/criticality/schemes/`. The
                // launcher's `:scheme` switches too, and lists the ones saved
                // there; a scheme picked there wins over this one until you
                // pick another.
                property string scheme: "dark"
                // The shell's look: `"reactor"`, the control room it was drawn
                // as, or `"plain"`: modern and quiet, with rounded corners, a
                // sans face and everyday names, and the same controls in the
                // same colour scheme. Changes at once. The plain look is
                // unfinished: only the control panel follows it yet, and the
                // rest of the shell stays as it is. It is set in `sansFont` if
                // you have chosen one, else in the system's own sans.
                property string look: "reactor"
                // The main font. Every label, readout and number uses it. A
                // font with digits of one width keeps the readouts from jumping
                // as they change. Any installed font works, such as `"JetBrains
                // Mono"`.
                property string font: "Hack Nerd Font Propo"
                // The font for app names in the launcher.
                property string sansFont: "Hack Nerd Font Propo"
                // Multiplies every text size. `1.15` makes text 15% larger.
                // From `0.85` to `1.1` only the text changes size; beyond that
                // the whole shell (bar, frame, panels, icons) grows or shrinks
                // in step with it, as far as its largest panels still fit the
                // smallest screen connected. Sizes are in logical pixels, so
                // they already follow your monitor scale; `bar.width`,
                // `border.thickness` and `border.rounding` are sizes at a scale
                // of 1.
                property real fontScale: 1 // Tokens.ui
                // The icon font. The shell names icons by their Material
                // Symbols names, so another font only works if it has the same
                // names: `"Material Symbols Rounded"` and `"Material Symbols
                // Outlined"` are the other two styles.
                property string iconFont: "Material Symbols Sharp"
                // Multiplies every animation's duration. `0.5` makes animations
                // twice as fast, `2` twice as slow, and `0` turns animation
                // off.
                property real animationSpeed: 1
                // See-through panels, in every scheme. `0` is solid; `0.3` lets
                // 30% of what's behind show through the frame, the bar, the
                // drawers, popouts and menus, and the panels on them (at most
                // `0.9`). Display windows (clocks, counters, chart traces) and
                // instrument faces stay solid, so readouts stay legible.
                // Hyprland blurs what shows through unless `blur` is off.
                property real transparency: 0
                // While `transparency` is above `0`, Hyprland blurs what shows
                // through the shell (frosted glass). The shell sets the layer
                // rule itself over `hyprctl eval`, and again after each config
                // reload, so this needs Hyprland's Lua config (0.57+). Blur
                // costs GPU time; `false` leaves the panels clear. With a
                // `hyprland.conf`, it does nothing: add `layerrule = blur,
                // criticality-shell` and `layerrule = ignorealpha 0.05,
                // criticality-shell` yourself.
                property bool blur: true
                // Hyprland's window borders in the colour of the frame's line
                // (the scheme's `surface1`): the focused window's border a
                // brighter shade of it and the others in the line colour
                // itself. Group borders follow; shadows are left as your config
                // has them. It follows the scheme as it changes. Set over
                // `hyprctl eval` like `blur`, and again after each config
                // reload, so it needs Hyprland's Lua config; turning it off
                // reloads Hyprland's config to put your own colours back.
                property bool windowBorders: false
                // Spins the reactor core and its rings, in the bar and on
                // larger views of the core. `false` holds them still. The
                // dashboard's core has a key of its own,
                // `dashboard.spinCore`.
                property bool animateCore: true
                // The most frames per second for motion that never stops: the
                // bar's core and the battery's charging sweep. Both are drawn
                // in small windows of their own over the bar, so a frame
                // redraws those few pixels and not the whole screen; even so
                // this motion accounts for most of the shell's CPU use at idle.
                // The rate follows the load: 5 a second while the machine idles
                // and the core's rings only creep, up to this figure as they
                // speed up (and while the battery's charging sweep runs). The
                // live wallpaper (`wallpaper.live`) moves at this figure
                // whatever the load: the whole screen behind your windows is
                // then drawn this many times a second. `0`
                // holds all of it still. The lock screen moves at this figure
                // while somebody is at it, and one step a second while it is
                // left alone. Larger views of the core (dashboard, core
                // monitor) turn at 30 a second while they are open.
                property int ambientFps: 20
            }

            // the SCRAM window close: a closing window loses its picture
            // like a cut monitor feed, folds to a dot and only then goes.
            // Drawn by the shell's Hyprland plugin (hyprland-plugin/; the
            // Home Manager module's hyprland.plugin.enable loads it), which
            // these drive over `hyprctl eval`; without it, nothing changes
            property JsonObject closeEffect: JsonObject {
                // `false`: windows close as usual even with the plugin loaded.
                property bool enabled: true
                // The burst in ms, from the first tear to the dot, before the
                // window really closes. Multiplied by
                // `appearance.animationSpeed`; at speed `0` windows close
                // plainly.
                property int duration: 650
                // How hard the picture breaks up, from `0` (it only folds away)
                // to `3`.
                property real intensity: 1
                // The tube powers off at the end: the picture folds to a line,
                // the line to a dot that cools while the window goes. `false`:
                // the torn picture fades out instead.
                property bool collapse: true
                // The annunciator plate lit over the picture until the tube
                // folds. `""` for none.
                property string caption: "SCRAM"
                // The plate flashes; `false` burns it steady.
                property bool flash: true
                // Played as an effect starts, a name from `assets/sounds` (or
                // your own sounds directory). `""` for none. The window panel's
                // CLOSE key then skips its own click.
                property string sound: "glitch"
                // The scheme's colours: the phosphor in `tertiary` (amber), the
                // split fringes in `red` and `teal`, a `red` plate lettered in
                // `onPrimary`, and the dead screen in `background` (drawn only
                // if you turn on the plugin's `backdrop_alpha`; by default
                // nothing is drawn round the folding window). They follow the
                // scheme as it changes. `false` leaves the plugin's own (or
                // what your Hyprland config sets).
                property bool themed: true
            }

            // how the shell's windows are laid out, and how windows take and
            // lose focus, beyond Hyprland's own
            property JsonObject windows: JsonObject {
                // A focused floating window loses keyboard focus, and shows as
                // inactive, when the pointer leaves it for the bare desktop
                // (the wallpaper, or no surface). Coming back over it focuses
                // it again. Only a pointer that was over the window and then
                // left counts: a window focused from the keyboard, the
                // switcher, or by opening while the pointer was out on the
                // desktop keeps focus until the pointer has been in and out,
                // and a pointer that doesn't move never unfocuses. Passing over
                // the bar, the frame or a popout on the way is not leaving, and
                // moving onto another window is Hyprland's own follow-mouse.
                // Never while a button is held, a window is dragged, a menu is
                // open or the window is fullscreen, and not from touch. Needs
                // Hyprland's `input:follow_mouse` at `1` (its default).
                // `false`: focus stays until another window takes it.
                property bool unfocusOnLeave: true
                // The shell's app windows that are open when the shell
                // restarts (its restart key, a rebuild, a crash) are open
                // again once it is back: where they were, tiled or floating
                // as they were, showing what they showed. Not after a new
                // login, and not one you closed. `false`: only the
                // assistant's comes back.
                property bool comeBack: true
                // The shell's app windows (files, the editor, the assistant,
                // the shift log and the rest) take a tile in Hyprland's
                // layout as they open. `false`: they float instead, centred,
                // at the size they ask for or the size you last gave them.
                // Changed, the ones open now are tiled or floated to match.
                // The darkroom, the file picker and the settings always
                // float. Needs Hyprland's Lua config with the shell's
                // `setup()`; with hyprland.conf, write the window rule for
                // class `org.quickshell` yourself.
                property bool tile: true
                // When the shell restarts (its key, `crit-shell-restart`, a
                // rebuild), a stand-in with its picture holds the place of
                // each app window that was open until the new shell has
                // opened it again, so nothing beside it moves. `false`: the
                // windows beside them grow into the gap and shrink back.
                // Needs Hyprland's Lua config.
                property bool standIns: true
                // While a heavy window (the editor, the assistant, the shift
                // log, the grapher) is being resized, its text (the
                // grapher's paper) keeps the size it had and is laid out
                // again once, a moment after the size stops changing,
                // instead of on every step the compositor sends; a picture
                // of it as it was fades into the new. With animations off
                // nothing is held. The keys, panels and frame still follow
                // the drag; text grown past the edge is cut until you let
                // go. `false`: the text follows every step.
                property bool holdTextOnResize: false
                // Vim's basic keys in every text field of the shell's windows
                // and panels (the settings' fields, the shift log's boxes, the
                // assistant's box, search lines) but the passwords: a field
                // starts in insert
                // mode, as it is without them, and Escape goes to normal mode
                // (`h j k l w b e 0 ^ $ gg G`, `i a I A o O`, `x X D C s S`,
                // `d c y` with a motion or doubled, `p P`, `u` and Ctrl+R, `v
                // V`, counts); Escape again does what it did before. The mode
                // shows in the field's corner. The editor has its own
                // (`editor.vim`), and the launcher's (`launcher.vimKeys`) stand
                // in for these while they are on. See [the
                // manual](manual.md#vim-keys-in-text-fields).
                property bool vimFields: false
                // How long an app of the shell that runs as a process of
                // its own stays loaded once its window is closed, in
                // minutes, so that it opens again at once: then it ends,
                // and its memory with it. Never while it has unsaved work.
                // `0` ends it as its window closes, `-1` never does. (Today
                // that is the text editor, with `editor.ownProcess` on.)
                property int keepAlive: 60
                // windows of other shapes than a rectangle (the hyprshapes
                // Hyprland plugin: a window rule or hl.plugin.hyprshapes.set
                // gives a window its shape)
                property JsonObject shapes: JsonObject {
                    // Windows given a shape
                    // (`require("criticality").shaped_rule(...)`, a
                    // `hyprshapes` window rule, or `hl.plugin.hyprshapes.set`)
                    // have it, as their border and pointer area:
                    // [the manual](manual.md#window-shapes). It
                    // is for windows that draw themselves in that shape; a
                    // window's picture is never cut. `false`: every window is a
                    // rectangle again, at once.
                    property bool enabled: true
                    // A border along a shaped window's outline,
                    // `general:border_size` wide in Hyprland's border colours
                    // (the frame's line colour with
                    // `appearance.windowBorders`), and its shadow while
                    // Hyprland's `decoration:shadow:enabled` is on. `false`: no
                    // outline (the window has no border at all, since
                    // Hyprland's own is hidden for it).
                    property bool border: true
                    // The pointer goes through the empty parts of a shaped
                    // window to what is underneath: hover, clicks, scrolling,
                    // touch and focus-follows-mouse reach the window or desktop
                    // below. Not while a button is held (it stays with the
                    // window it was pressed on), nor for where a dragged window
                    // is dropped (the shaped window's whole box counts). Sent
                    // again after every config reload; until then the empty
                    // parts take the pointer as a rectangle's would. With
                    // `unfocusOnLeave`, the pointer in an empty part of the
                    // focused window's own shape hasn't left it: the window
                    // keeps focus until the pointer leaves its box.
                    property bool passThrough: false
                    // The screenshot preview is the shape of its plate and
                    // trays (its input and visible regions follow them as they
                    // slide): with `passThrough`, the clear room round them
                    // doesn't take the pointer, and blur stays behind the
                    // plates. `false`: the whole window is its box again, and
                    // nothing is blurred behind it.
                    property bool darkroom: true
                    // The darkroom's plates and trays get the outline too:
                    // the border and shadow along their exact edges (the
                    // plate's cut corners, the trays' gussets, cut ends and
                    // notches), following the trays as they slide. With
                    // `darkroom` and `border`. `false`: the plates keep only
                    // their own lines. The settings window's tablet and its
                    // panels go by it too.
                    property bool darkroomBorder: false
                    // The shell's windows drawn as one cut-corner plate (the
                    // archive, the checksum, converter, QR code, regex, scratch
                    // pad and trimmers), and the settings' tablet, are
                    // that shape: see-through round it, with the border, shadow
                    // and pointer area along its cut corners. `false`: they are
                    // drawn on their rectangle, as without the plugin.
                    property bool plates: true
                    // Shaped windows keep their shape in a tile too (hyprshapes'
                    // `on_tiled`), as the shell's own windows take a
                    // tile while `windows.tile` is on; your own `shaped_rule`
                    // windows as well, since it is one option for all. `false`:
                    // a tiled window is a rectangle, and only floating ones are
                    // shaped.
                    property bool tiled: true
                }
            }

            // two-finger touchpad scrolling in the shell's lists
            property JsonObject scroll: JsonObject {
                // How far a list moves for how far the fingers go: `1` is as
                // far, `1.5` half as far again.
                property real speed: 1
                // Divide out Hyprland's scroll factors, so the shell keeps its
                // own speed whatever they are set to for the apps. `false`
                // takes the scroll as Hyprland sends it.
                property bool followHyprland: true
                // A list carries on when the fingers lift, as fast as they were
                // going, slowing to a stop. Fingers back on the pad catch it.
                property bool coast: true
                // Fast fingers move a list further than they travel, and
                // more with each flick that follows another the same way;
                // slow ones move it exactly as far, as before. `1` is up to
                // two and a half times for a fast stroke, `0` none, `3` the
                // most.
                property real accel: 1
            }

            property JsonObject border: JsonObject {
                // Width of the frame, in px.
                property int thickness: 8
                // Radius of the inner corners, and of the curved gusset where a
                // panel meets the frame, in px.
                property int rounding: 14
                // Corner brackets with a red pip, as on the boot screens.
                property bool brackets: true
                // How the tools in the frame (event log, assistant, level
                // gauges, calculator, timer, checklist, and the launcher's
                // slot) show
                // themselves. `"slots"`: a lit slot for each, shining softly at
                // rest. `"dark"`: the same slots unlit at rest; the pointer
                // resting against an edge wakes the slots in it, and a slot
                // lights by itself only when it wants looking at (a timer
                // ringing, a critical notification, Claude waiting for leave).
                // `"bay"`: no slots; one service bay at mid-height of the tool
                // edge, marked by two seam ticks, puts out a rail of labelled
                // keys with their readouts, and only a tool that wants looking
                // at shows in the frame. See [Frame
                // tools](manual.md#frame-tools).
                property string tools: "slots" // services/FrameTools.qml
                // How long the pointer rests against an edge before `"dark"`
                // wakes its slots or the `"bay"` puts its rail out, in ms.
                property int toolsDwell: 180
                // On a touchpad, run a finger to the `"bay"`'s rail and on
                // to a key: the key it is lifted from opens, with no tap.
                // The pad is read for this while the rail is out, which
                // takes the `input` group. `false`: a key is tapped or
                // clicked. Off until it has been tried with a real finger.
                property bool toolsRelease: false
                // The tools in the frame, in the order they stand in: down
                // the service bay's rail, and the calculator's, timer's and
                // checklist's slots under the gauges with `"slots"` and
                // `"dark"` (the event log, the assistant and the gauges keep
                // their places there). The names are `"log"`,
                // `"assistant"`, `"levels"`, `"calc"`, `"timer"` and
                // `"checklist"`; a name the shell does not know is passed
                // over, and a tool not named here (one the shell gains
                // later, or one you left out of the list) stands after
                // those that are, so nothing goes missing by an old list.
                // To take one out, name it in `toolsHidden`. EDIT RAIL (a
                // right click on the rail) writes both.
                property list<string> toolsOrder: ["log", "assistant", "levels", "calc", "timer", "checklist"]
                // Tools left out of the frame, by the same names: no key on
                // the rail and no slot. They still open by their shortcuts
                // and IPC calls, and the gauges still come out as the
                // volume changes.
                property list<string> toolsHidden: []
            }

            property JsonObject bar: JsonObject {
                // `true` keeps the bar out and reserves space for it. `false`
                // hides it to a thin strip that slides out when the pointer
                // touches its edge. On a top or bottom edge the stretch
                // where the dashboard or the launcher comes out brings that
                // alone.
                property bool persistent: true
                // Width of the bar, in px. The smallest allowed is 40. From
                // about 90 the status lamps sit two abreast and tray icons side
                // by side. Up a side the bar's pocket is a channel 32 px deep,
                // whatever the width, cut at 45° in two steps with a ledge
                // between, a fainter lip line inside the bar along it and a
                // vent grille across its floor (on the bar beside it instead
                // where the `activeWindow` name stands in the channel, from
                // about 90).
                property int width: 52
                // The edge of the screen the bar stands on: `"left"`,
                // `"right"`, `"top"` or `"bottom"`. Popouts come out of the
                // bar, dropping down from a top bar and rising from a bottom
                // one. The drawers on the bar's edge come out from under it as
                // they would from the frame: the gauges, log, calculator and
                // timer on the right (out of the left frame instead when the
                // bar itself is on the right, the gauges over the log); the
                // dashboard at the top. Standing up a bar on the right, the
                // window's name reads downwards. The bar has a pocket cut in it
                // where the `spacer` lies, its edge stepping in and back out
                // (along the top or bottom as far as the frame): the dashboard
                // comes down out of it under a top bar (rest the pointer on the
                // screen's top edge there) and the launcher up out of it over a
                // bottom one (its slot is in the bottom frame there). With no
                // room for a pocket that drawer has no hover strip or slot. The
                // control panel and apparatus rack live in hot corners away
                // from the bar (see `controls`, `apps`). Dragging the bar off
                // its edge and dropping it on another sets this.
                property string side: "left"
                // Height of a top or bottom bar, in px (40 at the least). Its
                // entries run left to right. The pocket's cut, in two steps
                // with a ledge between, stands at 45° up to 44 and steepens as
                // the bar thickens, square at 120 (the settings window's
                // widest) and beyond.
                property int height: 44
                // The size the bar stood at when it was last on each edge: its
                // width on the left or right, its height along the top or
                // bottom. The shell keeps these as the bar moves: on going back
                // to an edge it takes that edge's size again (into `width` or
                // `height`), unless the size was changed along with the side.
                // 0: never on that edge yet, so `width` or `height` stands as
                // it is.
                property JsonObject sideSizes: JsonObject { // services/ShellJson.qml
                    property int left: 0
                    property int right: 0
                    property int top: 0
                    property int bottom: 0
                }
                // `true`: the entries open their panels on a click only, never
                // on hover, as on a wide bar. A lamp's own click (mute, the
                // radio, the event log) moves to the middle or right button.
                property bool clickToOpen: false
                // What the bar shows, from top to bottom. Leave an entry out to
                // remove it. Up a side, `"logo"` right before `"workspaces"`
                // stands right after it. See the table after this one.
                property list<string> entries: ["logo", "workspaces", "activeWindow", "spacer", "tray", "status", "clock", "power"]
                // Outputs that get no bar, by name, such as `"HDMI-A-1"`.
                // `hyprctl monitors` lists the names.
                property list<string> excludedScreens: []
                // A screen's own bar, by output name: `{ "HDMI-A-1": { "entries":
                // ["workspaces", "spacer", "clock"], "side": "bottom",
                // "height": 60 } }`. `entries` gives that screen a list of its
                // own in place of `entries` above; `side`, `width` and
                // `height` give it an edge and a size of its own in place
                // of the three above. Each is optional, and a screen not
                // named, or a key it does not hold, goes by everyone's.
                // The sizes kept for each edge (`sideSizes`) are everyone's
                // bar's alone. The rest of the bar is the same on every
                // screen. EDIT BAR in the bar's menu writes this (OWN LIST
                // on its ENTRIES leaf, THIS SCREEN ONLY on its BAR leaf),
                // and so does dragging the bar of such a screen to another
                // edge. Screens go by output name, so with one `shell.json`
                // on several machines two screens of one name (two
                // laptops' `eDP-1`) share an entry, unless it is written
                // under `hosts.<name>.bar.screens`.
                property var screens: ({})
                // Named layouts of the bar, each a copy of some of the keys
                // of `bar`, written as they are here: `{ "docked": { "outputs":
                // ["DP-1"], "side": "left", "width": 90, "entries": ["logo",
                // "workspaces", "spacer", "clock"], "status": { "battery":
                // false } } }`. Putting a profile on the bar copies the keys
                // it holds over the bar's own and leaves the rest; PROFILE
                // on the EDIT BAR page of the bar's menu saves, picks,
                // renames and removes them (saved there, one holds `side`,
                // `width`, `height`, `persistent`, `entries`, `screens` and
                // `status`), and `crit-shell ipc call bar profile <name>`
                // picks one. `outputs` is optional: the profile is put on by
                // itself when every output it names is connected (the
                // connector, `"DP-1"`, or what `hyprctl monitors` calls the
                // monitor's `description`); of several such, the one that
                // names the most, then the first by name. With no `outputs`
                // anywhere nothing switches by itself. See [Bar
                // profiles](manual.md#bar-profiles).
                property var profiles: ({})
                // The profile last put on the bar, `""` for none. The shell
                // writes this; the bar can have been changed since.
                property string profile: ""

                property JsonObject workspaces: JsonObject {
                    // How many workspace cells show at a time. Past that, the
                    // cells move in groups: 1 to 6, then 7 to 12, and so on.
                    property int shown: 6
                    // Show cells for empty workspaces within the group. `false`
                    // shows only workspaces that exist.
                    property bool showEmpty: true
                    // Show only the workspaces on this bar's monitor.
                    property bool perMonitor: false
                    // A pip under the number for each window on the workspace,
                    // up to 3.
                    property bool windowPips: true
                    // Give special workspaces (scratchpads) cells of their own
                    // under the normal ones. They are coloured yellow, blue and
                    // green in turn.
                    property bool specials: true
                    // Add one empty **+** cell after the special workspaces.
                    // Clicking it opens a new special workspace, named `s1`,
                    // `s2` and so on.
                    property bool spareSpecial: true
                    // Keep the special cells (and the **+**) in a drawer under
                    // the numbered cells, out of the way. It slides out while a
                    // special workspace is open and back in when you leave it.
                    // `false` shows them all the time.
                    property bool tuckSpecials: true
                    // The order of special workspace cells. Names in this list
                    // come first, in this order. Then other names follow
                    // alphabetically, then `s1`, `s2` and so on. If a gesture
                    // or keybind cycles through special workspaces, give it the
                    // same order.
                    property list<string> specialOrder: ["special"]
                    // While an empty special workspace is open, hang a sign in
                    // its colour in the middle of the screen and run a line in
                    // that colour round the inside of the frame, so the
                    // workspace showing through doesn't pass for the one you're
                    // on. Click the sign to close the special workspace.
                    property bool specialSign: true
                }

                property JsonObject activeWindow: JsonObject {
                    // The longest the app's name is drawn, in px; longer names
                    // are cut short. Up the usual bar this much bar is kept for
                    // it under the entry before it, whatever the name, so the
                    // pocket's cut after it stays put as the focus moves. On a
                    // wide bar, or a top or bottom one, it stands in the
                    // pocket, as long as the name up to this (and the pocket's
                    // floor). On a top or bottom bar with `title`, the name and
                    // title share three times this.
                    property int maxLength: 180
                    // Show the window's title as well: after the app's name on
                    // a top or bottom bar, under it (stood up in the pocket
                    // with the name, where the channel is deep enough for both
                    // lines) on a wide one. `false` shows the name alone.
                    property bool title: false
                }

                property JsonObject tray: JsonObject {
                    // Tray items to leave out. Each string is matched, in any
                    // case, against part of an item's id or title.
                    // `["blueman"]` hides Blueman's applet, whose menu the
                    // Bluetooth panel covers, while the applet keeps running.
                    property list<string> hidden: []
                }

                property JsonObject status: JsonObject {
                    // The master alarm lamp for the [annunciator
                    // board](#alarms). It flashes while an alarm waits to be
                    // acknowledged, and stays lit amber while acknowledged
                    // alarms stand. Hover for the board, click to pin it,
                    // right-click to acknowledge. Hidden when `alarms.enabled`
                    // is `false`.
                    property bool alarms: true
                    // Caps Lock and Num Lock.
                    property bool lockKeys: true
                    // Output volume and mute. Click mutes the output. Right- or
                    // middle-click mutes the mic. Scroll sets the volume.
                    property bool audio: true
                    // A mic-off mark on the audio lamp while the microphone is
                    // muted.
                    property bool microphone: true
                    // The keyboard layout.
                    property bool kbLayout: false
                    // Lit with the name of Hyprland's submap (its first four
                    // letters) while one is in force: a key layer you have
                    // locked on in your Hyprland config. Dark and out of the
                    // way otherwise. Click lets go of the submap.
                    property bool submap: true
                    // Network connection.
                    property bool network: true
                    // The VPN on the network lamp: a padlocked link while one
                    // is up (amber while it switches), flashing red when one
                    // dropped. Hover for the network panel.
                    property bool vpn: true
                    // Bluetooth.
                    property bool bluetooth: true
                    // The battery, drawn as a control rod. It is hidden on
                    // machines without a battery.
                    property bool battery: true
                    // Notifications: lit while some wait unread, flashing red
                    // for a critical one. Hover for the latest seven and a
                    // CLEAR ALL key, click for the event log, right-click to
                    // silence popups. Hidden when `notifications.enabled` is
                    // `false`.
                    property bool notifications: true
                    // NixOS [update status](#updates): lit amber while a
                    // rebuild (or a restart for a new kernel) is pending. Hover
                    // for the flake's inputs and the REBUILD key, click to pin
                    // it, right-click to check again. Hidden off NixOS, and
                    // when `updates.enabled` is `false`.
                    property bool updates: true
                    // [Removable drives](#drives): shown while one is in, lit
                    // while one of its volumes is mounted, with the count.
                    // Hover for the panel (mount, unmount, unlock, open,
                    // eject), click to pin it, right-click to read the drives
                    // again. Hidden when `drives.enabled` is `false`.
                    property bool drives: true
                    // Lamps lit by scripts (`crit-shell ipc call lamps set
                    // <key> <icon> <level> <text>`), one each, coloured by
                    // level and flashing for `error`. Hover for the list,
                    // right-click one to put it out. See [Lamps for your
                    // scripts](../README.md#lamps-for-your-scripts).
                    property bool lamps: true
                }

                property JsonObject clock: JsonObject {
                    // 24-hour time. `false` uses 12-hour time.
                    property bool twentyFourHour: true
                    // Show seconds.
                    property bool showSeconds: true
                    // Show the date under the time.
                    property bool showDate: true
                }

                property JsonObject scroll: JsonObject {
                    // Scrolling over the workspace cells, or in the corner
                    // of the screen beside them, switches workspace. A
                    // touchpad swipe moves one workspace. A mouse wheel moves
                    // one per notch. While a special workspace is open,
                    // scrolling steps through the special workspaces.
                    property bool workspaces: true
                    // Scrolling over the audio lamp sets the volume.
                    property bool volume: true
                }
            }

            property JsonObject plant: JsonObject {
                // Time between samples, in ms. A shorter interval updates the
                // gauges more often, at the cost of a little more CPU. With the
                // screens off, or locked and left alone, every fifth is taken.
                property int interval: 2000
                // The CPU temperature sensor. `""` picks one: a known CPU chip
                // (`coretemp`, `k10temp` and the like) if there is one,
                // otherwise a CPU thermal zone. To choose one yourself, give a
                // hwmon chip and label such as `"coretemp/Package id 0"` or
                // `"k10temp/Tctl"`, or the full path of a `temp*_input` file.
                property string sensor: ""
                // CPU temperature, in °C, at which the temperature gauges go
                // red, the core SCRAMs (dims, with a red trefoil) and CORE
                // OUTLET TEMP HI trips. `0` takes it from the sensor: 5 °C
                // under its critical limit (hwmon `temp*_crit`, the point where
                // the CPU throttles; 100 °C on most Intel laptop chips, so 95),
                // or 85 if the sensor reports none.
                property real tempWarn: 0
                // The top of the temperature gauges' scale, in °C.
                property real tempMax: 105
                // CPU load, from 0 to 1, at which the load gauges and per-core
                // rods turn to the warning colour.
                property real loadWarn: 0.85
                // The name stencilled on the dashboard, core monitor and lock
                // screen.
                property string unitName: "UNIT 01"
                // How many processes the fuel channel panel lists, from 3 to
                // 16.
                property int channels: 8
                // A machine's own settings, for one shell.json shared between
                // several: a host name (as in `/etc/hostname`) to the keys of
                // this section that differ there. Only `tempWarn` and `sensor`
                // are read from it, as in `{ "yoga9i": { "tempWarn": 98 } }`.
                property var hosts: ({})
            }

            // the annunciator board: alarms for what nothing else watches
            property JsonObject alarms: JsonObject {
                // `false` checks nothing, leaves the board dark and hides the
                // bar's alarm lamp.
                property bool enabled: true
                // Seconds between checks of the slow alarms (failed units, the
                // journal, filesystems, the restart check). At least 10. Drive
                // health is read every thirtieth check.
                property int interval: 60
                // Raise a toast when an alarm trips, with an ACK key for that
                // alarm.
                property bool toast: true
                // Windows to leave out of service, by key. See the table after
                // this one.
                property list<string> disabled: []
                // A filesystem at or over this percentage full trips `volume`.
                property int diskPercent: 90
                // Memory at or over this percentage in use trips `pressure`.
                property int memoryPercent: 92
                // The 5 minute load average at or over the core count times
                // this trips `load`: `1` trips at 8 on 8 cores, `1.5` at 12.
                // Builds and test runs keep the load over the core count for
                // minutes on end; raise this if they trip it.
                property real loadPerCore: 1
                // Journal messages at this priority or worse trip `journal`.
                // `2` is critical. `3` takes in errors, which some kernels and
                // services write constantly, so pair it with `journalIgnore`.
                property int journalPriority: 2
                // How far back the journal check looks, in minutes. The alarm
                // clears once the messages are older than this, or as soon as
                // you ACK it: messages you have seen are done with, and only
                // new ones raise it again.
                property int journalMinutes: 15
                // Journal messages containing any of these strings are passed
                // over.
                property list<string> journalIgnore: []
                // A USB-C charger offering fewer watts than this trips
                // `charger`, on machines whose port reports what it negotiated.
                // `0` leaves that out: the window then goes only by the battery
                // draining while plugged in.
                property int chargerWatts: 0
                // A `flake.lock` to watch for age. `""` tries
                // `/etc/nixos/flake.lock`. `~` works. With no such file the
                // `burnup` window is out of service.
                property string flakeLock: ""
                // The input in that lock file whose age counts.
                property string flakeInput: "nixpkgs"
                // The input pinned this many days ago or more trips `burnup`.
                // `0` turns the alarm off.
                property int flakeDays: 30
                // How many turns of the windows (trips, ACK, clears, returns,
                // RESET) the alarm history keeps, in
                // `$XDG_STATE_HOME/criticality/alarm-history.json`; past that
                // the oldest go. `0` keeps no record. The HISTORY key under the
                // board opens it.
                property int history: 500
            }

            // the on-screen keyboard: it floats over the windows and types
            // through the Wayland input method. While on it holds the
            // seat's input method, so leave it off to use fcitx5 or ibus
            property JsonObject osk: JsonObject {
                // Run it. It becomes the seat's input method, so nothing else
                // may be one: not squeekboard, fcitx5 or ibus.
                property bool enabled: false
                // What brings it up by itself: `"touch"` a tap on the
                // touchscreen in a text field (a tap anywhere else brings
                // nothing, whether a field has focus or not; see `inputFile`),
                // `"always"` every field that takes focus, `"never"` only by
                // hand.
                property string show: "touch"
                // The file a gesture daemon writes `touch` to at every tap on
                // the screen and `keys` at a hardware key or the pointer, for
                // `"touch"`. A tap brings the keyboard up if a text field takes
                // focus or moves its cursor at that moment; a hardware key puts
                // it away. `""` is `$XDG_RUNTIME_DIR/criticality-input`.
                // `crit-shell ipc call osk input touch` does the same.
                property string inputFile: ""
                // How wide it is, as a share of the screen (at least 480
                // pixels). The keys grow with it, up to a limit.
                property real width: 0.5
                // The XKB layout of the keymap it types with. Characters it
                // lacks, like é or €, are sent as text to the field instead.
                property string layout: "us"
                // Show the key under your finger above it, larger. Never shown
                // in a password field.
                property bool preview: true
                // Swipe typing: draw a finger across a word's letters without
                // lifting, and the word goes in when it lifts, with runners-up
                // in the header to tap. Letters page only, never in a password
                // field.
                property bool swipe: true
                // The swipe word list: a file of lines `word frequency` (the
                // frequency optional), commonest first. `""` is the English
                // list that comes with the shell (`assets/words/en.txt`, 40,000
                // words).
                property string words: ""
            }

            // panel sounds: switches, drawers, the annunciator's horn. They
            // play on the default output as their own stream ("Criticality
            // Shell sounds" in a mixer)
            property JsonObject sounds: JsonObject {
                // Play them.
                property bool enabled: true
                // Whose sounds are heard. `"shell"`: the panel sounds, and the
                // desktop's event sounds stand down while the shell runs (GTK's
                // `org.gnome.desktop.sound event-sounds` is turned off, and
                // `$XDG_RUNTIME_DIR/criticality-sounds` reads `shell <pid>` for
                // scripts to check). `"system"`: the shell is silent and the
                // desktop's are back on.
                property string source: "shell"
                // How loud, 0 to 1, on top of the output's own volume.
                property real volume: 0.5
                // Playback rate of the shell's sounds, 0.25 to 4: `2` twice as
                // fast (and higher), `0.5` half.
                property real speed: 1
                // The sounds' rate follows `appearance.animationSpeed` (its
                // inverse: slower animations, slower sounds), overriding
                // `speed` while animations are on.
                property bool followAnimation: false
                // Sounds left out, by name or the start of one: `"geiger"`
                // silences `geiger-1` to `geiger-3`, `"toast"` every toast,
                // `"key"` the keys.
                property list<string> muted: []
                // Seconds the horn sounds for an alarm nobody acknowledges. `0`
                // is no horn, `-1` until it is acknowledged. Warnings only
                // chime, once.
                property int horn: 6
                // The radiation monitor clicks at each count while the core
                // monitor is open.
                property bool geiger: true
                // A directory of your own `.wav` files (16-bit or float, any
                // rate). One named like a bundled sound, e.g. `drop.wav`, plays
                // instead of it. `~` works. Read when the shell starts.
                property string directory: ""
                // A sound file of your own for one sound, by the sound's name:
                // `{ "toast-error": "~/Music/klaxon.ogg" }`. Any format ffmpeg
                // reads; the first 30 seconds are made into a WAV under
                // `$XDG_STATE_HOME/criticality/sounds-own`, again when the
                // file changes. It wins over `directory` and the bundled
                // sound. A name alone is one of the shell's own files:
                // `{ "bell": "alarm.wav" }`. Set from Settings, Sounds, Your
                // sounds.
                property var own: ({})
                // When the output is held awake between sounds. An output that
                // has gone to sleep takes a moment to wake, and a click that
                // arrives that late is dropped: usually the first drawer after
                // a quiet spell. `"never"`: the stream is paused two seconds
                // after the last sound (pointing at the bar still wakes it
                // ahead of time). `"mains"`: held awake while plugged in.
                // `"always"`: on battery too. Not while the session is locked
                // or the screens are off. Held awake, the sound card can't
                // power down, which costs a little battery.
                property string awake: "never"
            }

            property JsonObject session: JsonObject {
                // Locks the session when the built-in lock screen is off
                // (`lock.enabled: false`). While it's on, the shell locks with
                // its own screen and this command isn't used.
                property list<string> lock: ["loginctl", "lock-session"]
                // Logs out, back to the login screen: `uwsm stop` under uwsm,
                // else Hyprland's exit dispatcher (Lua config, then the legacy
                // one). Not `loginctl terminate-session`: that kills the
                // display manager's helper too, and SDDM reads the kill as a
                // failed login and leaves the screen black.
                property list<string> logout: ["sh", "-c", "if uwsm check is-active 2>/dev/null; then exec uwsm stop; elif [ \"$(hyprctl dispatch 'hl.dsp.exit()')\" != ok ]; then hyprctl dispatch exit; fi"]
                // Suspends.
                property list<string> suspend: ["systemctl", "suspend"]
                // Hibernates. Empty (`[]`): this machine never does, and the power
                // panel has no COLD STANDBY key; an empty battery counts down to
                // suspending instead.
                property list<string> hibernate: ["systemctl", "hibernate"]
                // Reboots.
                property list<string> reboot: ["systemctl", "reboot"]
                // Powers off.
                property list<string> shutdown: ["systemctl", "poweroff"]
                // How long, in ms, to hold a power panel button before it acts,
                // so a stray click doesn't shut the machine down. The lock
                // button never needs longer than 400 ms.
                property int holdMs: 900
            }

            property JsonObject dashboard: JsonObject {
                // `false` removes the dashboard.
                property bool enabled: true
                // Lower it when the pointer touches the top edge of the screen
                // (under a top bar, the top edge in the bar's pocket). With
                // `false`, open it with a keybind (`crit-shell ipc call
                // dashboard toggle`).
                property bool showOnHover: true
                // How far a two-finger sideways swipe on the touchpad has to go
                // to turn the page, in px of scrolling. Smaller turns pages
                // sooner.
                property real swipeDistance: 45
                // Turns the core on the first page as the bar's turns,
                // faster as the load rises, whatever
                // `appearance.animateCore` says. It turns only while that
                // page is on screen: it stops as the dashboard goes back
                // up, on the other pages, with the screens off and while
                // the session is locked. It turns in a small window of its
                // own laid over the page, so only those few pixels are
                // redrawn, and holds still while the plate or the pages
                // move and while another panel lies over it. `false` holds
                // it still, and so does `appearance.animationSpeed` `0`.
                property bool spinCore: true

                property JsonObject weather: JsonObject {
                    // Where the weather is for. `""` locates you by IP address
                    // (ip-api.com). It also takes coordinates as `"lat,lon"`,
                    // or a place name, which Open-Meteo's geocoder looks up.
                    property string location: ""
                    // Weather temperatures in °F. The performance page stays in
                    // °C.
                    property bool fahrenheit: false
                    // The most often weather is fetched, in minutes, while the
                    // dashboard is in use. The smallest allowed is 5. Nothing
                    // is fetched until the dashboard first opens.
                    property int refreshMinutes: 20
                }
                // the tape deck's sources (MPRIS players)
                property JsonObject media: JsonObject {
                    // Players in order of preference, as `["cider",
                    // "spotify"]`. Until you pick a source on the deck (the
                    // pick is kept across restarts), the first of these that is
                    // playing takes the deck, else the first running.
                    property list<string> preferred: []
                    // The music apps the SOURCE list offers to start when they
                    // aren't running, by desktop entry id or name. `[]` finds
                    // them: apps in the Music category, audio players that
                    // aren't video players, and the usual names (Cider,
                    // Spotify, Tidal, Strawberry, Rhythmbox, ...).
                    property list<string> apps: []
                    // Players left off the deck altogether, as `["chromium"]`
                    // for a browser's tabs.
                    property list<string> hidden: []
                    // The special workspace a music app opens on when the
                    // SOURCE list starts it (Hyprland): it comes up there
                    // without taking a tile on the workspace you are on, and
                    // without the view going to it. Its cell on the bar (MU) or
                    // `togglespecialworkspace music` shows it. `""` starts the
                    // app on the current workspace. An app that was already
                    // running stays where it is. Once the app's window is up it
                    // is moved there if it came up elsewhere (a wrapper, a
                    // hand-over to another process), and the view goes to it.
                    property string workspace: "music"
                    // A file holding a Cider app token and nothing else, for
                    // the deck's playlist key when Cider is the source. The
                    // file is optional: without it the shell uses the first
                    // token Cider itself holds in its settings
                    // (`~/.config/sh.cider.genten/spa-config.yml`), so making
                    // one in Cider is enough (Settings > Connectivity > Manage
                    // External Application Access, with the library and
                    // playback scopes). Players with the standard MPRIS
                    // playlists interface need no token. Keep such a file out
                    // of any repository.
                    property string ciderToken: "~/.config/criticality/cider-token"
                    // Lyrics under the deck's cover art, when the source
                    // gives any: a player's own (the MPRIS field
                    // `xesam:asText`, plain text or LRC), applesauce's, or
                    // what `crit-shell ipc call lyrics set` was given. Lines
                    // with times follow the singing. `false` leaves the
                    // window out and asks nothing of any source.
                    property bool lyrics: true
                    // The port of applesauce's control API (`port` in
                    // `~/.config/applesauce/config.toml`). With applesauce
                    // on the deck and the deck in view it is asked for the
                    // track's lyrics with the time of each word, and for
                    // what the favourite, library and autoplay keys show
                    // and do. It wants no token.
                    property int applesaucePort: 10767
                }
            }

            // the level gauges out of the right side of the frame
            property JsonObject osd: JsonObject {
                // `false` removes the gauges.
                property bool enabled: true
                // Bring the gauges out when the pointer rests on the right edge
                // of the screen for a moment (about a third of a second).
                property bool showOnHover: true
                // How long, in ms, the gauges stay out after the last change.
                property int hideDelay: 900
                // A gauge for screen brightness: the backlight's or, on a
                // machine with none, the monitors' that take it over DDC/CI,
                // all of them together.
                property bool brightness: true
                // Which device under `/sys/class/backlight` to read. `""` takes
                // the first one.
                property string backlight: ""
            }

            // the wallpaper, drawn behind everything on each screen; picked
            // in the launcher with :wallpaper
            property JsonObject wallpaper: JsonObject {
                // Draw the wallpaper. `false` leaves the background to another
                // program (hyprpaper, swww, ...).
                property bool enabled: true
                // Where `:wallpaper` looks for images (JPEG, PNG, WebP, BMP),
                // down to three folders deep. `~` works. `""` is `Wallpapers/`
                // in your XDG pictures directory.
                property string directory: ""
                // One flat colour in place of the image: `"#1a1b26"` (or
                // `"#rgb"`), or `"scheme"` for the scheme's background colour,
                // which follows the scheme. `""` is the image. A wallpaper or
                // colour picked in `:wallpaper` afterwards wins, until you
                // change this key again: whichever was set last is on.
                property string colour: ""
                // The live reactor core in place of the image or colour: fuel
                // assemblies glow with each CPU core's load, coolant streaks
                // rise faster with memory use, the pool glow follows activity.
                // It moves on the ambient tick (`appearance.ambientFps`) and
                // holds still while locked, with the screens off, or under a
                // fullscreen window.
                property bool live: false
            }

            // where the colour scheme comes from and what else follows it:
            // drawn from the wallpaper image, and other programs' colours
            property JsonObject colours: JsonObject {
                // The colours of other programs follow the scheme: GTK's (and
                // its light or dark preference, theme and icon theme), Qt's
                // through qtengine, and the borders and shadow of a Hyprland
                // with a Lua config. A file the shell did not make is never
                // written over: `crit-shell ipc call colours apps` says how
                // each kind is hooked up, and the manual ("The colours of
                // other programs") how to do it and which open programs change
                // at once. Turned off, the colours from before come back.
                // Terminals keep their own.
                property bool apps: false
                // Draw the colour scheme from the wallpaper image
                // (`tools/gen-schemes.py --from-image`) into
                // `$XDG_STATE_HOME/criticality/wallpaper-scheme.txt` and switch
                // to it whenever the wallpaper changes. `:scheme` offers "from
                // wallpaper" while an image is on, whatever this says.
                property bool fromWallpaper: false
            }

            // the app launcher out of the bottom of the frame
            property JsonObject launcher: JsonObject {
                // `false` removes the launcher.
                property bool enabled: true
                // A lit slot in the bottom frame. Click it to open the
                // launcher, or drag it up to pull the launcher out by hand.
                // With `false`, open it with a keybind (`crit-shell ipc call
                // launcher toggle`). Over a bottom bar it is in the bar's
                // pocket (none with no room for a pocket, nor the `showOnHover`
                // strip).
                property bool handle: true
                // Brings the launcher up when the pointer touches its slot in
                // the bottom frame (the edge from one of the slot's end stops
                // to the other, no wider). It goes again when the pointer
                // leaves the slot and the launcher, unless you've typed in it
                // or clicked the slot; then it stays until Escape or a click
                // elsewhere. Works with or without `handle` (without, the
                // same stretch of the edge, unmarked).
                property bool showOnHover: false
                // How many rows of apps show before the list scrolls.
                property int shown: 7
                // How wide the launcher is, in px. Like every size, it's scaled
                // with the shell (`appearance.fontScale`).
                property int width: 640
                // The terminal that runs apps marked `Terminal=true`. The app's
                // command is appended.
                property list<string> terminal: ["xdg-terminal-exec"]
                // A command put in front of every launch. `["app2unit", "--"]`
                // or `["uwsm", "app", "--"]` give each app its own systemd unit
                // instead of running it under the shell's process.
                property list<string> prefix: []
                // Vim keys. Escape goes to normal mode instead of closing
                // (Escape again closes): `j` goes down into the results and `k`
                // back up, past the first onto the search line; `gg`/`G` the
                // first and last; `h l w b e 0 ^ $` move and `x X D C s S dd cc
                // dw cw` edit the line, `u` undoes, and counts work (`3j`). `i
                // a I A` type again, `/` starts a new search, `:` a command.
                // Enter launches in either mode; the mode shows in the corner,
                // as in Vim. Down in a command's results, `h` and `l` step left
                // and right through the wallpapers, and in the lists of
                // commands and schemes `l` chooses the row, as Enter does.
                property bool vimKeys: false
                // The flake `:nix` searches, as `"nixpkgs"` or
                // `"github:NixOS/nixpkgs/nixos-unstable"`. `""` is the nixpkgs
                // pinned by the flake `updates` watches, which is already
                // fetched (and quick after the first search), else the
                // registry's `nixpkgs`.
                property string nixpkgs: ""
                // Search your files as well, from the third letter typed:
                // plocate's database where it can be read, else fd. Only under
                // your home, and not in hidden folders unless a word you typed
                // is in the folder's name.
                property bool files: true
                // Convert currencies too (`20 usd in eur`, `$20 to gbp`), at
                // the European Central Bank's reference rates. They are fetched
                // from frankfurter.app (no account) the first time a conversion
                // asks for them, and kept for a day. With `false` nothing is
                // fetched.
                property bool currency: true
                // The last row of every search: the words, searched on the web.
                // `{}` is where they go. `""` leaves the row off.
                property string webSearch: "https://duckduckgo.com/?q={}"
                // The password manager `:pass` looks in: `"rbw"` (Bitwarden),
                // `"pass"`, `"gopass"` or `"op"` (1Password's CLI). `""` takes
                // the first of those installed.
                property string passwords: ""
                // Seconds before a password or code that `:pass` copied is
                // cleared from the clipboard, unless something else was copied
                // since. `0` leaves it there.
                property int clearAfter: 45
            }

            // the line of workspaces, zoomed out to (a four-finger swipe up)
            property JsonObject fuelmap: JsonObject {
                // `false` leaves the fuel map shut, whatever asks for it.
                property bool enabled: true
                // How far the fingers go sideways, in touchpad units, to move
                // one workspace along the line. Smaller runs further for the
                // same swipe.
                property real swipeDistance: 110
                // How far the fingers go up, in touchpad units, to draw the map
                // all the way out of the screen. Smaller opens it with a
                // shorter swipe; three quarters of it up, the map springs all
                // the way out and stays out until the fingers lift, which goes
                // to the card picked. Let go short of that and it goes back in
                // (past half of it, or on a quick flick up, it goes to the
                // card).
                property real riseDistance: 80
                // Go to the workspace at once under the map as it zooms into
                // the card: Hyprland's `workspaces` animation is switched off
                // for that one switch and put back as it was a moment later.
                // `false` lets it slide behind the map as any switch does.
                // Needs a Lua config (Hyprland 0.57+) with the `workspaces`
                // animation set by name with a bezier (and
                // `workspacesIn`/`workspacesOut` left to follow it); otherwise
                // it slides.
                property bool instantSwitch: true
            }

            // the control panel out of the bottom frame, near the right corner
            property JsonObject controls: JsonObject {
                // `false` turns the control panel off.
                property bool enabled: true
                // Bring the panel out when the pointer goes into its corner (no
                // mark shows it). It goes away again when the pointer leaves.
                // With `false`, open it with `crit-shell ipc call controls
                // toggle` or the `criticality:controls` shortcut.
                property bool showOnHover: true
                // How big the panel's levers, keys and rows are drawn: `1`
                // is their full size, which makes a panel most of a screen
                // tall; `0.7` is about as tall as the apparatus rack. From
                // `0.5` to `1`. The plain look's sheet is not scaled.
                property real scale: 0.7
            }

            // the apparatus rack: the shell's own apps as keys, out of the
            // bottom frame near the left corner
            property JsonObject apps: JsonObject {
                // `false` turns the rack off, and the launcher's APPARATUS tab
                // with it.
                property bool enabled: true
                // Bring the rack out when the pointer goes into its corner (no
                // mark shows it). It goes away again when the pointer leaves.
                // With `false`, open it with `crit-shell ipc call apps toggle`
                // or the `criticality:apps` shortcut.
                property bool showOnHover: true
            }

            // screen recording (wf-recorder), from the control panel or the
            // record shortcuts
            property JsonObject recording: JsonObject {
                // Where recordings are saved, as `Recording_<date>.mp4`. `""`
                // is `Recordings/` in your XDG videos directory. A leading `~`
                // works.
                property string directory: ""
                // Encode on the GPU with VA-API (`/dev/dri/renderD128`). If
                // that won't start, the recording falls back to the CPU at
                // once. `false` always uses the CPU.
                property bool hardware: true
                // A finished recording opens in TRIM VIDEO, to cut and
                // save it. `false`: only the notification.
                property bool trimAfter: true
                // A program that asks to share the screen (a browser, a call)
                // is answered from the shell's own plate, and not Hyprland's
                // window. Only where the screen-share portal runs
                // `crit-share-picker` (its `custom_picker_binary`: the manual,
                // "Sharing the screen").
                property bool sharePicker: false
            }

            // the notification daemon: popups at the top right, and the
            // event log from the right edge
            property JsonObject notifications: JsonObject {
                // Run the notification daemon. Only one can run, so with
                // another (Caelestia, mako, dunst) already up the shell stands
                // aside anyway; `false` leaves notifications to it for good,
                // and hides the event log and the bar lamp.
                property bool enabled: true
                // How long a popup stays, in ms, when the app doesn't say.
                // Critical notifications stay until dismissed.
                property int timeout: 6000
                // Popups shown at once. The rest are in the event log.
                property int maxPopups: 4
                // Notifications the event log keeps. Past that the oldest go.
                property int history: 100
                // How wide the event log is, in px, scaled with the shell.
                property int logWidth: 400
                // A lit slot at the top of the right frame that opens and
                // closes the event log. Amber while some wait unread, flashing
                // red for a critical one, dim otherwise.
                property bool handle: true
            }

            // the calculator: a keypad out of the right frame, sums by bc
            property JsonObject calculator: JsonObject {
                // `false` leaves it out: no slot, and the shortcut and IPC do
                // nothing.
                property bool enabled: true
                // A lit slot in the right frame, below the gauges' drawer, that
                // opens and closes it.
                property bool handle: true
            }

            // the shift handover: what the shift before left, on a plate out
            // of the bottom frame
            property JsonObject handover: JsonObject {
                // The plate comes by itself once as you log in (never when the
                // shell is restarted inside a login), if a line of it has
                // something to say: work orders open, items left on the
                // checklist, alarms since the login before. `false`: only when
                // asked for (`crit-shell ipc call handover open`).
                property bool atLogin: false
                // After a rebuild the plate comes by itself with what is new in
                // the shell since the build before (the entries of its
                // `NEWS.md` not shown yet), each with a key that puts its
                // lines on the checklist. It takes no keys until the pointer
                // is on it. `false`: only when asked for.
                property bool news: true
            }

            // the assistant: Claude on a plate out of the right frame, through
            // the Claude Code CLI and its sign-in (services/Assistant.qml)
            property JsonObject assistant: JsonObject {
                // `false` leaves it out: no slot, and the shortcut and IPC do
                // nothing.
                property bool enabled: true
                // A lit slot in the right frame, between the event log's and
                // the gauges, that opens and closes it. It glows while a reply
                // is coming and flashes red while leave is asked.
                property bool handle: true
                // What Claude Code thinks you may say next, dim in the empty
                // box to type in after a reply: Tab puts it there to send or
                // change. Claude's own tabs only; each is a small request
                // more of your plan. `false`: none asked for.
                property bool suggestions: true
                // How wide the plate's contents are, in px before the shell's
                // own scaling. Never more than half the screen. The
                // conversation's margins (`margin`) come out of it. The
                // editor's bench takes its share of the room left beside it.
                property int width: 520
                // The room left either side of the conversation, in px before
                // the shell's own scaling, so that it reads as a column of
                // text with margins and not from edge to edge.
                property int margin: 24
                // The widest the conversation's column of text goes, in px
                // before the shell's own scaling: in a wider plate or window
                // it stays this wide, in the middle. `0` is as wide as there
                // is room.
                property int measure: 760
                // Who answers on the talking tab: `"claude"` (Claude, through the
                // Claude Code CLI and the account it is signed in to),
                // `"codex"` (OpenAI's models, through the Codex CLI and its
                // sign-in) or `"local"` (an open model on a server of your
                // own, `localUrl`). A tab can pick another in its model menu,
                // or with `/engine`. A conversation stays with the one it was
                // begun with: a change here is for the next one. Anything
                // else is `"claude"`.
                property string engine: "claude"
                // The same, for the tabs that read files and run commands.
                property string codeEngine: "claude"
                // The Claude Code CLI: a name on `PATH`, or a path. An open
                // model (`"local"`) is run through it too.
                property string command: "claude"
                // Claude's model on the talking tab: `"sonnet"`, `"opus"`,
                // `"haiku"` or a model's full name. Empty leaves it to the CLI.
                property string model: ""
                // The same, for the CLAUDE CODE tabs.
                property string codeModel: ""
                // The model that names a conversation with Claude once it is
                // put away (a new conversation begun, or a past one taken
                // back): a few words on what it was about, in place of its
                // first message, in the list of past conversations. One short
                // turn on your account, with no tools. `""` keeps the first
                // message as the name. One with an open model is named by that
                // model, never by Claude (`""`: not at all), and one with Codex
                // keeps its first message.
                property string nameModel: "haiku"
                // How many of the conversations Claude Code keeps itself (a
                // transcript each in `~/.claude/projects`: one had in a
                // terminal, or on another machine whose `~/.claude` is synced
                // here) the history lists beside those the panel put away,
                // the newest first, on a tab with Claude. Looked for only
                // while the history is on show, and never written to. `0`:
                // only the panel's own.
                property int outsideSessions: 40
                // The Codex CLI: a name on `PATH`, or a path. Sign in to it with
                // `codex login` in a terminal.
                property string codexCommand: "codex"
                // Codex's model on the talking tab, as its model menu names it.
                // Empty is Codex's own.
                property string codexModel: ""
                // The same, for the tabs with tools.
                property string codexCodeModel: ""
                // Where the server of an open model answers: any that speaks
                // Anthropic's `/v1/messages` (llama-server, Ollama, LM Studio,
                // vLLM).
                property string localUrl: "http://127.0.0.1:8080" // services/assistant-local.py
                // Its model on the talking tab, as the server lists it. Empty is
                // the first it lists.
                property string localModel: ""
                // The same, for the tabs with tools.
                property string localCodeModel: ""
                // A file with the server's key in it, for a server that wants
                // one. The file's path and not the key: this file is often in a
                // repository others can read.
                property string localKeyFile: ""
                // The tools an open model has on a tab with tools, by Claude
                // Code's names for them. All of them are a prompt of about
                // 13,000 tokens, more than many a local model has room for;
                // these six are about 5,000. `[]` for all of them.
                property list<string> localTools: ["Bash", "Read", "Edit", "Write", "Glob", "Grep"]
                // Where CLAUDE CODE works: files in it are read without asking,
                // anything outside it is asked about. `~` is the home
                // directory. A code tab given a folder of its own on the
                // plate works there instead. A conversation belongs to the
                // directory it began in; change this and the next message
                // starts a new one.
                property string directory: "~"
                // A reply that finishes while its tab isn't in view, and leave
                // asked on a tab that isn't, come as a desktop notification
                // ("Claude replied", with the start of the reply). Clicking it
                // opens the plate on that tab with the reply in view; one per
                // tab, a newer one in the old one's place, taken back once the
                // reply is seen. `false` for none.
                property bool notify: true
                // Focus mode, on the CLAUDE CODE tabs: each stretch of tool calls
                // in the conversation is one summary row ("Read 4 files, ran 3
                // commands"), counted from the calls themselves, which opens
                // on a click to the calls as they are shown without it. What
                // Claude says, failed and refused calls and its questions
                // always show. The FOCUS key in the assistant's header turns
                // it on and off. A view only: nothing kept changes.
                property bool focus: false
                // Claude runs apart from the shell (a systemd scope of its own,
                // `criticality-assistant-<tab>-<id>.scope`, or a daemon where
                // there is no user manager), so a turn under way, agents in the
                // background and leave being asked carry on through a restart,
                // a crash or a rebuild of the shell, which takes them up again
                // as they were. Not through a logout or a reboot. `crit-shell
                // ipc call assistant jobs` lists what runs, `assistant stopJob`
                // ends one. A scope stays listed by `systemctl --user` while
                // anything Claude started still runs in it (a shell it
                // restarted among them): `assistant jobs` says whether a job
                // runs, and stopping such a unit stops those programs too.
                // `false`: Claude is the shell's own child and stops with it.
                // See [a turn outlives the
                // shell](manual.md#a-turn-outlives-the-shell).
                property bool detached: true // services/assistant-host.py
                // The machine `crit-remote` goes to when it is not told one: a host
                // as `ssh` knows it (a name in `~/.ssh/config`, `user@host`), with
                // this shell running on it. Its assistant is then had in a terminal
                // here: read, written to, and given leave. Empty: it asks to be told.
                // See [from another machine](manual.md#from-another-machine).
                property string remoteHost: "" // services/assistant-remote.py
                // The command that writes out what was dictated: the recording
                // (a 16 kHz WAV file) is added to the end, and what it prints
                // is typed in. `~` is the home directory. The default is
                // whisper.cpp with its base English model, which has to be
                // fetched to that path (`whisper-cpp-download-ggml-model
                // base.en`). `[]` for no dictation.
                property list<string> dictation: ["whisper-cli", "-nt", "-np", "-m", "~/.local/share/whisper/ggml-base.en.bin", "-f"]
                // The face of what you and Claude say, and of the box you type
                // in. Empty is the panel font (`appearance.font`).
                property string messageFont: ""
                // Its size in px, before `appearance.fontScale`. `0` is the
                // shell's own (14).
                property int messageFontSize: 0
                // The face of the code in a reply. Empty is the panel font.
                property string codeFont: ""
                // Its size; `0` is the shell's own (12).
                property int codeFontSize: 0
                // The face of a tool's row in the conversation and of what
                // leave is asked for. Empty is the panel font.
                property string commandFont: ""
                // Its size; `0` is the shell's own (12).
                property int commandFontSize: 0
                // The face of the panel's own notes, of messages waiting their
                // turn and of an agent's line in the agents list. Empty is the
                // panel font.
                property string summaryFont: ""
                // Its size; `0` is the shell's own (11).
                property int summaryFontSize: 0
                // Paths in a reply (absolute, `~/`, or from a Claude Code tab's
                // folder, with a `:line` or without) are links once they are
                // found to be there: a click opens the file with `xdg-open`, or
                // a text file given a line in the shell's editor at that line.
                // Whether each is there is asked off the GUI thread and kept a
                // while.
                property bool fileLinks: true
                // Colours by Markdown element, wherever the shell lays Markdown
                // out (the assistant's replies, Document control): a `#rrggbb`
                // colour, or a colour name of the scheme (`coolant`, `hazard`,
                // `pink`, ...). Empty, or what is neither, is the scheme's own
                // pick, given with each.
                property JsonObject markdown: JsonObject {
                    // A `#` heading. Empty: the scheme's `coolant`.
                    property string heading1: ""
                    // A `##` heading. Empty: the scheme's `pink`.
                    property string heading2: ""
                    // A `###` heading and every smaller one. Empty: the scheme's `hazard`.
                    property string heading3: ""
                    // **Strong** words. Empty: the scheme's `bright`.
                    property string strong: ""
                    // *Emphasised* words. Empty: the scheme's `lavender`.
                    property string emphasis: ""
                    // A link. Empty: the scheme's `sky`.
                    property string link: ""
                    // `Inline code` (a fenced block keeps its language's colours, on the glass). Empty: the scheme's `uranium`.
                    property string code: ""
                    // A `>` quote. Empty: the scheme's `label`.
                    property string quote: ""
                    // The markers of a `-` list. Empty: the scheme's `hazard`.
                    property string bullet: ""
                    // The numbers of a `1.` list. Empty: the scheme's `hazard`.
                    property string number: ""
                    // The words in a table. Empty: the scheme's `teal`.
                    property string table: ""
                }
            }

            // the timer and the stopwatch: a plate out of the right frame,
            // below the calculator
            property JsonObject timer: JsonObject {
                // `false` leaves it out: no slot, and the shortcuts, the IPC
                // and the tool rack's keys for it do nothing.
                property bool enabled: true
                // A lit slot in the right frame, below the calculator's, that
                // opens and closes it. It glows while the timer or the
                // stopwatch runs and flashes red when the timer goes off.
                property bool handle: true
                // Seconds the bell rings when the timer goes off. `0` rings no
                // bell (the toast and the flashing slot only); `-1` rings until
                // it is stopped.
                property int ring: 30
                // The preset keys over the keypad, in minutes; one starts the
                // timer at once. Four fit.
                property list<int> presets: [1, 5, 10, 25]
            }

            // the screen warmed for the evening (hyprsunset): from the
            // control panel, or crit-shell ipc call nightlight ...
            property JsonObject nightLight: JsonObject {
                // `false` leaves the screen's colour alone. Needs Hyprland.
                property bool enabled: true
                // The night's colour temperature, in K; lower is warmer (2700
                // is very warm). The control panel's rod moves it too, and the
                // rod's setting is kept until this changes.
                property int night: 3400
                // The day's, in K. `6500` is neutral.
                property int day: 6500
                // `"sun"`: by sunrise and sunset where you are. Or fixed times,
                // `"21:00-07:00"`: warm between them, with half-hour ramps
                // outside them.
                property string schedule: "sun"
                // Minutes before sunset the warming starts. The morning ramp
                // ends as long after sunrise.
                property int evening: 150
                // Minutes after sunset it is fully warm. The morning ramp
                // starts as long before sunrise.
                property int dusk: 30
            }

            // NixOS update status: the flake's inputs' ages, and whether
            // the running system is behind its source (the bar's updates
            // lamp and its panel)
            property JsonObject updates: JsonObject {
                // `false` turns the checks and the lamp off.
                property bool enabled: true
                // The flake's directory. `""` is the directory of
                // `alarms.flakeLock` (`/etc/nixos` when that is unset). Takes a
                // leading `~`.
                property string flake: ""
                // The file the panel's EDIT key opens, in your default
                // editor. `""` is `flake.nix` in the directory above; a
                // relative name is looked for there. Takes a leading `~`.
                property string flakeFile: ""
                // The panel's REBUILD key runs this with `sh -c` in a terminal
                // that slides out of the panel; `{flake}` is the directory
                // above. When it finishes, Enter closes the terminal and the
                // panel, and the status is checked again. `crit-shell ipc call
                // updates rebuild` still opens it in a terminal window
                // (`launcher.terminal`, after `launcher.prefix`).
                property string rebuild: "sudo nixos-rebuild switch --flake {flake}"
                // The UPDATE INPUTS key's command, run the same way (in the
                // panel's terminal; over IPC, `crit-shell ipc call updates
                // update`, in a terminal window).
                property string update: "nix flake update --flake {flake}"
                // Minutes between checks. It also checks when `flake.lock`
                // changes and when the panel opens.
                property int interval: 10
                // An input's UPDATE key.
                property string updateInput: "nix flake update {input} --flake {flake}"
                // SWITCH TO: rolls the system to the generation picked.
                property string switchGeneration: "sudo nix-env -p /nix/var/nix/profiles/system --switch-generation {generation} && sudo /nix/var/nix/profiles/system/bin/switch-to-configuration switch"
                // DELETE: deletes the generation picked (never the running one)
                // and rewrites the boot menu.
                property string deleteGenerations: "sudo nix-env -p /nix/var/nix/profiles/system --delete-generations {generations} && sudo /run/current-system/bin/switch-to-configuration boot"
                // COLLECT: garbage-collects the store.
                property string collect: "nix-store --gc"
                // PURGE: deletes the generations older than `keepDays` days,
                // collects, and rewrites the boot menu.
                property string purge: "sudo nix-collect-garbage --delete-older-than {days}d && sudo /run/current-system/bin/switch-to-configuration boot"
                // How many days of generations PURGE keeps.
                property int keepDays: 14
            }

            // the full calendar: a window of its own, with entries and
            // their reminders
            property JsonObject calendar: JsonObject {
                // `false` leaves it out: its window shuts, no key on the month
                // panels, the rack or the launcher, the shortcut and IPC do
                // nothing, and no reminders.
                property bool enabled: true
                // The share of the screen's area its window opens at, 0.2 to
                // 0.9, in the screen's shape. Once you resize the window it
                // opens at your size.
                property real size: 0.5
                // Send a notification when an entry's reminder falls due.
                // `false` keeps the entries and says nothing.
                property bool reminders: true
                // Read-only calendars shown beside your entries: `{ "name",
                // "url", "colour" }` each. The `url` is a feed's (`webcal://`
                // is read as `https://`; CalDAV through its ICS export URL) or
                // an `.ics` file's path (`~` is home), read again at every
                // refresh. The calendar's import key (`I`) adds and drops them.
                // Times are converted to local time. Fetched with curl and
                // cached in `$XDG_CACHE_HOME/criticality/calendar`. They never
                // remind and can't be edited.
                property var subscriptions: []
                // Minutes between fetches of the subscriptions (5 at the
                // least).
                property int refresh: 30
            }

            // the shift log's window (modules/shiftlog)
            property JsonObject shiftlog: JsonObject {
                // The groups of the OVERVIEW tab, by the start of a work
                // order's title before its first `:` ("panels" takes
                // "panels: the clock drifts"), case ignored, in this order.
                // Empty: a group for every start the titles have.
                property list<string> groups: []
                // A folder that something else keeps the same on every
                // machine (`~/Sync/shiftlog`, by Syncthing say), to carry the
                // work orders between them: each machine writes its own to a
                // file of its own there, `shiftlog-<hostname>.json`, and
                // merges in the others' (the newer version of each order
                // wins, a scrapped one stays scrapped), by itself whenever
                // one changes, and on the SYNC key or `shiftlog sync`. The
                // folder is not made here. The orders' pictures go along, as
                // WebP files in `shots/` there. Empty: off.
                property string syncFolder: ""
                // Used when `syncFolder` is empty: a file in a git checkout to
                // carry the work orders between machines through
                // (`~/notes/shiftlog.json`). The SYNC key in the window's
                // header, and `shiftlog sync`, merge the orders here with the
                // ones there (the newer version of each wins, a scrapped one
                // stays scrapped), write both, and commit and push that file
                // alone. The checkout is pulled only when nothing else in it
                // has changed. Pictures stay on the machine they were taken
                // on. Empty: off; with both empty there is no key.
                property string sync: ""
            }

            // the clock panel: world clocks beside the month
            property JsonObject clock: JsonObject {
                // World clocks: `{ "label": "Tokyo", "tz": "Asia/Tokyo" }`, tz
                // from the TZ database. Their offsets are asked of `date` once
                // a minute while the panel is out.
                property var zones: []
            }

            // the terminal: a tray out from under the dashboard, from the
            // key at the right of its selector
            property JsonObject terminal: JsonObject {
                // `false` leaves it out: no key on the dashboard, and the
                // shortcut and IPC do nothing.
                property bool enabled: true
                // The grid's width in characters (20 to 300). The tray is as
                // wide as this makes it.
                property int columns: 80
                // Its height in lines. On a screen too short for them under the
                // dashboard's current page, it takes as many as fit (at least
                // 4).
                property int rows: 18
                // The text's size in px, before `appearance.fontScale`. The
                // font is `appearance.font`.
                property int fontSize: 13
                // The program it runs, as a path. Empty is `$SHELL`.
                property string shell: ""
                // Lines kept above the screen, for the wheel and Shift+PageUp.
                // `0` keeps none.
                property int scrollback: 2000
            }

            // short status messages up out of the bottom frame edge, beside
            // the bar (`crit-shell ipc call toast post ...` for your own)
            property JsonObject toasts: JsonObject {
                // Show toasts. `false` turns them all off, the battery
                // warnings' included.
                property bool enabled: true
                // How long a toast stays, in ms. Alarms (the `error` level)
                // stay twice as long, and the annunciator's six times, while
                // there is an ACK key on them to press.
                property int timeout: 5000
                // A toast when the charger is plugged in or pulled, with the
                // charge. Only on machines with a battery.
                property bool charger: true
                // A toast when the default output or input device changes,
                // naming the new one.
                property bool audioDevice: true
                // A toast when notification popups are silenced or turned back
                // on.
                property bool silence: true
                // A toast when keep-awake is turned on or off.
                property bool keepAwake: true
                // A toast when the power mode changes: from the power supply
                // panel, another program, or the laptop's own power-mode key.
                property bool powerProfile: true
            }

            // battery warnings, as toasts
            property JsonObject battery: JsonObject {
                // Charge levels, in %, to warn at on the way down, once each.
                // The lowest two are alarms (red, with hazard striping); the
                // lowest is "station blackout imminent". After a resume below
                // several levels, only the lowest is shown. `[]` turns the
                // warnings off.
                property list<int> warnLevels: [20, 10, 5]
                // At or under this charge, a toast stays up and counts down a
                // minute to `criticalAction`. Plugging in calls it off. `0`
                // turns this off.
                property int criticalLevel: 3
                // What happens when the minute runs out: `"hibernate"`,
                // `"suspend"` or `"shutdown"`, using the commands in
                // [session](#session). `""` only warns. Hibernating needs swap
                // at least the size of your memory, set up as the resume
                // device; if it isn't, choose `"suspend"`.
                property string criticalAction: "hibernate"
                // Some laptops have a power-mode key that changes only the
                // firmware's profile (`/sys/firmware/acpi/platform_profile`),
                // not the power-profiles daemon the power supply panel uses, so
                // the key moves half of the power mode. With this on, the shell
                // sets the daemon's profile to match when the firmware's
                // changes by itself. It asks up to three times; if the daemon
                // still hasn't followed, the panel goes back to the mode the
                // daemon has, a toast says so, and the annunciator's LOAD
                // DISPATCH MISMATCH window lights.
                property bool followPlatformProfile: true
                // The auto saver (the power supply panel's AUTO SAVER switch):
                // power saver when the charger comes out, and the mode it had
                // before back when the charger goes in. It waits a moment after
                // the charger so that TLP, which switches the mode by itself,
                // goes first. A mode picked by hand on battery is kept.
                property bool autoSaver: false
            }

            // the emoji picker (criticality:emoji)
            property JsonObject emoji: JsonObject {
                // Paste the pick into the window you were typing in, as well as
                // copying it: Hyprland presses Ctrl+V there (Ctrl+Shift+V in a
                // terminal). `false` only copies it to the clipboard.
                property bool type: true
                // The colour emoji font family. `""` is Noto Color Emoji, which
                // the Nix package brings. Symbols are drawn in
                // `appearance.sansFont`.
                property string font: ""
                // Glyphs across the picker, 8 to 28.
                property int columns: 14
                // Rows of glyphs on show before the grid scrolls, 3 to 14.
                property int rows: 6
            }

            // the tool rack (criticality:tools) and its clipboard history
            // (criticality:clipboard)
            property JsonObject tools: JsonObject {
                // `false` turns off the tool rack and its clipboard history.
                property bool enabled: true
                // Enter on a clipboard entry puts it back on the clipboard and
                // pastes it into the window you were in: Hyprland presses
                // Ctrl+V there (Ctrl+Shift+V in a terminal). Shift+Enter only
                // copies. `false` only copies.
                property bool paste: true
                // Names the key trace shows for keys, by XKB key code (the code
                // the trace reads out), for keys that have no name of their
                // own: `{ "248": "MODE" }`. A key the kernel doesn't know
                // arrives as key code 248 and reads UNKNOWN.
                property var keyNames: ({})
                // The time zones the converter shows a time in, by their
                // IANA names (`"Asia/Tokyo"`), in that order.
                property list<string> zones: ["UTC", "America/New_York", "Europe/London", "Asia/Tokyo"]
                // WAV, MP3, FLAC, Ogg, Opus, M4A, AAC, AIFF, WavPack and
                // MKA files open in TRIM SOUND from anywhere on the desktop
                // (`xdg-open`, a file manager's double click). `false`
                // gives them back to whatever opened them before. It
                // writes `~/.config/hyprland-mimeapps.list`, never
                // `mimeapps.list`.
                property bool soundTrimDefault: false
                // The pick mode (`ipc call pick toggle`) takes the keyboard
                // while it is on, so that Escape leaves it wherever the
                // keyboard was, and its card's keys work (C, W, the arrows):
                // nothing can be typed anywhere meanwhile. `false`: the keys
                // go where they went, Escape leaves the mode only while a
                // panel or window of the shell has the keyboard (its key
                // again and a right press always do), and the card is
                // worked with the pointer. See [the
                // manual](manual.md#the-pick-mode).
                property bool pickKeys: false
            }

            // the settings window (criticality:settings)
            property JsonObject settings: JsonObject {
                // The share of the screen's area the window's plate opens at,
                // 0.1 to 0.9, in the screen's shape: `0.25` is half its width
                // and half its height. Its two trays have their room beside it.
                // The other app windows open at this share whole. They are
                // windows, so you can resize them from there.
                property real size: 0.25
                // How many copies of `shell.json` are kept to go back to
                // (0 to 50): the file as it stood before it was changed,
                // by the shell or by hand, one a minute at the most, in
                // `$XDG_STATE_HOME/criticality/shell-snapshots`. The
                // settings window lists them (Panels, Go back). `0` keeps
                // none; the ones already there stay. See [the
                // manual](manual.md#going-back-to-an-earlier-shelljson).
                property int snapshots: 12
            }

            property JsonObject logging: JsonObject {
                // `false` writes nothing.
                property bool enabled: true
                // The least the shell's own lines are written at: `"debug"`,
                // `"info"`, `"warn"` or `"error"`. Qt's and Quickshell's
                // messages are written from warnings up whatever this says.
                property string level: "info"
                // Categories written down to debug whatever `level` says. One
                // takes in those under it: `"qs.dbus"` covers
                // `"qs.dbus.properties"`. The shell's are `action` (every
                // panel, drawer and tool asked for) and `hypr` (every Hyprland
                // event); Qt's and Quickshell's work too (`"qml"` for
                // `console.log`).
                property list<string> debugCategories: []
                // The file is rotated at this size (at least 64): `shell.log.1`
                // is the newest old one.
                property int maxSizeKb: 2048
                // Old files kept.
                property int keep: 3
                // Seconds between heartbeat lines: load, free memory, the
                // shell's size and how late its main thread ran. A gap in them
                // dates a freeze. `0` for none.
                property int heartbeat: 60
                // A watchdog writes it down when the shell's main thread hangs
                // this long, while it hangs. `0` turns it off.
                property int stallSeconds: 5
            }

            // NetworkManager: the VPN lamp, levers and alarm (services/Network.qml)
            property JsonObject network: JsonObject {
                property JsonObject vpn: JsonObject {
                    // Trip the annunciator's CONTAINMENT VPN LOST window when a
                    // VPN that was up goes down without the shell's lever and
                    // stays down for 10 s.
                    property bool alarm: true
                }
            }

            // the parameter display: the system monitor's window
            // (services/Sysmon.qml)
            property JsonObject sysmon: JsonObject {
                // Milliseconds between reads of the tab on show (250 to
                // 60000). The other tabs are read every ten seconds
                // meanwhile, for their charts; nothing is read while the
                // window is shut, out of sight or paused. The window's RATE
                // key steps it through 250, 500, 1000, 2000 and 5000.
                property int interval: 500
                // Seconds the charts go back (10 to 3600). The window's SPAN
                // key steps it through 1, 2, 5, 15 and 30 minutes.
                property int span: 120
            }

            // the maps' window (services/Maps.qml, modules/maps)
            property JsonObject maps: JsonObject {
                // The tile server the map's pictures come from: an `http` or
                // `https` address with `{z}`, `{x}` and `{y}` in it.
                // OpenStreetMap's own by default. Another has rules of its
                // own, and may want a key in the address.
                property string tiles: "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
            }

            // web links, wherever one is clicked (services/Links.qml)
            property JsonObject links: JsonObject {
                // Where a web link opens. `"browser"`: the default browser
                // (`xdg-open`). `"window"`: the link window, a small portrait
                // Firefox on a profile of its own. Ctrl held on the click goes
                // the other way. With no `firefox` on PATH they open in the
                // default browser.
                property string open: "browser"
                // The link window's width in logical px, 360 at least. Pages
                // lay themselves out as for a phone up to about 600. Held to
                // nine tenths of the screen, as its height is.
                property int width: 480
                // Its height in logical px, 400 at least. Both count from the
                // next time it opens.
                property int height: 860
            }

            // the effluent monitor: the network monitor's window and its
            // marks on suspicious traffic (services/NetMon.qml)
            property JsonObject netmon: JsonObject {
                // Read the sockets in the background too, every `interval`
                // seconds, and trip the annunciator's EFFLUENT RADIATION HI
                // window (`netmon`) on a red mark that isn't trusted.
                property bool watch: false
                // Seconds between background reads.
                property int interval: 10
                // Seconds between reads while the window is open.
                property int refresh: 2
                // Remote ports marked red (amber on the LAN): telnet, IRC,
                // mining pools (stratum), the usual backdoor ports.
                property list<int> ports: [23, 1337, 3333, 4444, 5555, 6667, 6668, 6669, 7777, 14444, 31337]
                // A file of IP addresses and CIDR ranges (`203.0.113.7`,
                // `198.51.100.0/24`, `2001:db8::/32`), one a line, `#` for
                // comments. A connection to an internet address in it is marked
                // red (private and link-local ranges in the list are ignored,
                // so FireHOL's level 1 `.netset` works as is). Nothing is
                // downloaded: fill it yourself or keep it fresh with a timer.
                // `~` works; the file is watched.
                property string blocklist: ""
                // A program that reaches more internet hosts than this in a
                // minute is marked amber (scanning, beaconing). Browsers can
                // come close: trust the program if it does. `0` never.
                property int fanout: 60
                // Show internet hosts by name, looked up with `getent hosts`
                // (reverse DNS), while the window is open.
                property bool resolve: true
                // the packet detector's alerts (Suricata's eve.json,
                // followed with tail -F; services/Perimeter.qml)
                property JsonObject ids: JsonObject {
                    // Follow the packet detector's (Suricata's) alerts as they
                    // are written: the monitor's DETECTOR list, `ids` marks on
                    // connections to the addresses they name, and the
                    // annunciator's PERIMETER INTRUSION window (`ids`). Runs
                    // whether or not the window is open.
                    property bool enabled: false
                    // Suricata's eve.json. It must be readable by you; until it
                    // is, the monitor shows the detector OFFLINE (and nothing
                    // rings). `~` works.
                    property string eve: "/var/log/suricata/eve.json"
                    // Alerts this bad or worse trip the window (1 the worst, 3
                    // the least): red when one is severity 1, amber otherwise.
                    // Milder ones are listed only.
                    property int minSeverity: 2
                    // Minutes an alert stays on the board and marks its
                    // address, and before the same signature from the same
                    // address rings again after ACK.
                    property int hold: 30
                    // Signatures that are listed in the monitor but never trip
                    // the window: any part of the name (case ignored) or the
                    // rule's number, as `["SSDP Amplification", "2019102"]`.
                    // For rules your own machine sets off in the ordinary run
                    // of things (UPnP discovery, an updater's HTTP client).
                    property list<string> quiet: []
                }
                // the firewall's refused connections (the kernel's
                // "refused connection: " lines, journalctl -k -f)
                property JsonObject firewall: JsonObject {
                    // Follow the connections the firewall refuses (the kernel's
                    // `refused connection: ` lines, from NixOS
                    // `networking.firewall.logRefusedConnections`, read with
                    // `journalctl -k -f`): the monitor's REFUSED list and the
                    // annunciator's CONTAINMENT PRESSURE HI window
                    // (`firewall`). Needs the `systemd-journal` group.
                    property bool enabled: false
                    // Refused connections from one source that trip the window.
                    property int burst: 10
                    // Seconds the burst has to come in.
                    property int window: 60
                    // Minutes a burst stays on the board, and before the same
                    // source rings again after ACK.
                    property int hold: 30
                    // Ports never listed or counted: the LAN's DHCP, NetBIOS,
                    // SSDP, mDNS and LLMNR chatter. Multicast and broadcast
                    // addresses are always ignored.
                    property list<int> ignorePorts: [67, 68, 137, 138, 139, 1900, 5353, 5355]
                }
            }

            // removable drives (UDisks): the bar's drive lamp and its panel
            property JsonObject drives: JsonObject {
                // `false` stops watching drives and hides the lamp.
                property bool enabled: true
                // Mount what's on a drive as it is plugged in. An encrypted
                // volume still waits for its passphrase in the panel.
                property bool automount: false
                // Open the file manager (`files.folders`) on a volume once it is
                // mounted.
                property bool openOnMount: false
                // A toast when a drive comes in (a click on it opens the drive
                // in the file manager, mounting it first), and when an ejected
                // one is safe to pull.
                property bool toast: true
            }

            // the shell's own file manager (FUEL HANDLING)
            property JsonObject files: JsonObject {
                // PNG, JPEG, WebP, GIF, SVG and BMP files (and AVIF, TIFF
                // and ICO where Qt has the plugin) open in the shell's
                // picture viewer, RADIOGRAPHY, from anywhere on the desktop
                // (`xdg-open`, a file manager's double click). `false`
                // gives them back to whatever opened them before. It
                // writes `~/.config/hyprland-mimeapps.list`, never
                // `mimeapps.list`.
                property bool pictureDefault: false
                // Where a folder opens wherever the shell opens one (a link in
                // the assistant, drives, the spent fuel pool, the launcher's
                // file search). `"auto"`: the desktop's default application
                // for folders when that is a file manager, else another
                // installed file manager, else the shell's own. An editor
                // that has made itself the default for folders is passed
                // over. `"system"`: whatever `xdg-open` opens it in.
                // `"shell"`: the shell's own. (`inShell: true`, as it was
                // before, still means `"shell"`.)
                property string folders: "auto"
                // Vim's keys in its panes, beside the usual ones: `j k` down
                // and up, `h` up a folder and `l` into one (or open a file),
                // `gg G` the ends, Ctrl+D/Ctrl+U half pages, `/` to search then
                // `n N` through the matches, `yy` copy, `dd` cut, `p` paste,
                // `yp` copy the path, `v` a range, Space picks a row, `V` all,
                // `r` rename, `a` a new file, `A` a new folder, `D` to the
                // trash, `u` undo (restore in the trash), `.` hidden files, `o`
                // open with, `i` properties, `e` the editor, `t` a terminal,
                // `m` the menu, `?` the list of keys, `q` closes. Typing then
                // no longer starts a search.
                property bool vimKeys: false
                // The preview at the foot of the places, over the sample deck:
                // the picture under the cursor, or a video's poster frame
                // (made by ffmpeg, kept under `~/.cache/criticality`). Its head
                // folds it; `false` is folded, and reads nothing.
                property bool preview: true
                // Other applications' open and save dialogs in the shell's
                // file picker, through xdg-desktop-portal. It needs the
                // portal told as well, which the Home Manager and NixOS
                // modules do (`filePortal.enable`): see [the
                // manual](manual.md#other-applications-file-dialogs). With the
                // shell stopped, or this off, they get another portal's.
                property bool portal: false
                // Two fingers across the touchpad, over a directory, go back
                // (to the right) and forward (to the left), in the file manager
                // and the file picker: one step a swipe, as the fingers lift.
                property bool swipe: true
                // The folder the file manager opens in (its left pane), `~`
                // for home. Empty: where each pane was left.
                property string startIn: ""
                // How many of the folders last visited the places list under
                // Recent, 0 to 20, and of the files last opened for whoever
                // asks the file picker, among its places. 0 lists and keeps none.
                property int recent: 8
                // Folders before files, whatever the sort (Sort by, Folders
                // first, in the menus sets it too).
                property bool foldersFirst: true
                // How tall the rows of the list are: `"compact"`, `"normal"` or
                // `"roomy"` (easier under a finger).
                property string rows: "normal"
                // The Changed column with the whole date and time
                // (`2026-03-14 15:09`). `false`: the time for today, the day for
                // this year, the date before that.
                property bool fullDates: false
            }

            // PROCEDURES: the text editor (modules/editor), in a window of its
            // own, with the file tree, a vty and language servers
            property JsonObject editor: JsonObject {
                // `false` leaves it out: no launcher or rack entry, no EDIT key
                // in Fuel handling, and the shortcut and IPC do nothing.
                property bool enabled: true
                // The editor runs as a process of its own, started the first
                // time it is opened: what it does can't hold the bar up, and
                // its memory goes when it ends (`windows.keepAlive`). Read
                // once, as the shell starts: a change waits for the next
                // start. The bench can't hold it then: the editor's keys, the
                // bench's shortcut and its IPC call open the window instead.
                // Off while it is new. See [the
                // manual](manual.md#the-editor-in-a-process-of-its-own).
                property bool ownProcess: false
                // The editor's key left of the assistant plate's tabs, which
                // slides the editor out from under it, a little lower than the
                // plate and part of the way across the screen ([the
                // bench](manual.md#the-bench)), and the same key in the
                // assistant's window, which lays the editor beside the
                // conversation there. `false` takes both keys away; the
                // shortcut and IPC still bring it out. The bench needs the
                // assistant (`assistant.enabled`): with that off, the shortcut
                // and IPC open the window instead.
                property bool bench: true
                // The code's face, and that of a tab of nvim or Vim. Empty is
                // the panel font (`appearance.font`) when its letters are all
                // one width, as the default's are, else the system's
                // monospace: a sans panel font leaves the code in columns, as
                // the terminal does.
                property string font: ""
                // The code's size in px, before `appearance.fontScale`.
                property int fontSize: 13
                // Columns to a tab stop and to an indent (1 to 16).
                property int tabWidth: 4
                // Indent with spaces; `false` with tabs. A file's own
                // indentation wins with `detectIndent`.
                property bool insertSpaces: true
                // Follow the indentation a file already has (tabs or spaces,
                // and how many).
                property bool detectIndent: true
                // Wrap long lines at the edge.
                property bool wrap: false
                // Line numbers in the gutter. The fault marks show either way.
                property bool lineNumbers: true
                // Syntax colours (KDE's KSyntaxHighlighting definitions,
                // coloured from the scheme).
                property bool highlight: true
                // Files bigger than this many MiB aren't opened (1 to 64).
                property int maxFileMiB: 4
                // The file tree is out when the editor first opens; TREE and
                // Ctrl+B change it after.
                property bool tree: true
                // The vty is up when the editor first opens; VTY and F4 change
                // it after.
                property bool vty: false
                // Dot files in the tree (Ctrl+H there flips it for now).
                property bool hidden: true
                // The size of the names in the tree in px, before
                // `appearance.fontScale` (6 to 40); its rows and icons go with
                // it.
                property int treeFontSize: 12
                // Names left out of the tree.
                property list<string> ignore: [".git", "node_modules", "result", ".direnv", "__pycache__"]
                // A click in the tree opens the file, or opens and shuts the
                // folder. `false`: a click picks the row and a double click
                // opens, as in Fuel handling (a folder's chevron takes one
                // click either way).
                property bool treeSingleClick: false
                // The folder it opens on with nothing else to go on. Empty is
                // the home directory; `~` works.
                property string directory: ""
                // Language servers. `false` edits every file without one.
                property bool lsp: true
                // Language id to server command, over the built-in table: `{
                // "python": "pyright-langserver --stdio" }`. `""` turns a
                // language's server off. Quotes group words; nothing is
                // expanded. A server that needs a project's own shell can be
                // run in it: `{ "cpp": "nix develop -c clangd" }`.
                property var servers: ({})
                // Language id to formatter command, over the built-in table,
                // with `{file}`, `{ext}`, `{dir}` and `{temp}` (a temporary
                // copy of the text; without it the text goes on stdin). `""`
                // turns one off.
                property var formatters: ({})
                // Format each file before it is saved, with its server or
                // formatter (*Format on save* in the editor's EDIT menu flips
                // this). The save waits at most 4 s and is never lost to it: a
                // file that can't be formatted is saved as it is, with a note.
                property bool formatOnSave: false
                // Text files opened from Fuel handling (Enter, a double click)
                // and the launcher's file search go to the editor instead of
                // `xdg-open`.
                property bool openText: false
                // Reopen the last session's folder, files, tree and vty when it
                // starts.
                property bool restore: true
                // Keep copies of unsaved edits in
                // `$XDG_STATE_HOME/criticality/procedures`, so a crash or
                // restart doesn't lose them; the file comes back with them and
                // asks whether to keep them.
                property bool recovery: true
                // Vim's keys in the text and the tree: normal, insert, replace
                // and visual modes (characters and lines), counts, registers
                // (`a`–`z`, `"+`/`"*` the clipboard, `0`, `_`), `.`, the
                // motions, operators and text objects, the `:` commands (`:w :q
                // :e :s :set` and more), macros, the jump list, and the
                // language server's `gd K ]d [d gl`. The mode, what is typed so
                // far and the recording show in the status strip; the cursor is
                // a block outside insert mode. See [the
                // manual](manual.md#vim-keys).
                property bool vim: false
                // Maps for the Vim keys, Vim's notation on both sides: `{ "i
                // jk": "<Esc>", "nv H": "^" }`. The modes before the space (`n`
                // normal, `i` insert, `v`/`x` visual) default to normal. A key
                // that starts a map waits a second for the rest. Not recursive.
                property var vimMaps: ({})
                // What edits the files: `"builtin"` (the editor's own text),
                // `"nvim"`, `"vim"`, or a command of your own (`"nvim -u
                // ~/.config/nvim/lean.lua"`, `"hx"`). Anything but `"builtin"`
                // runs in a terminal tab with your own config and keys: nvim
                // gets a socket of its own and every file goes into the one
                // nvim, the tab and the unsaved count follow it, and closing
                // the tab asks about its unsaved buffers; Vim and other
                // commands get a tab a file. One that isn't installed falls
                // back to the built-in editor, with a note. See [the
                // manual](manual.md#nvim-or-vim-instead).
                property string engine: "builtin"
            }

            // the polkit authentication agent: the plate that asks for a
            // password when a program needs the system's leave
            property JsonObject polkit: JsonObject {
                // The shell is the session's polkit authentication agent: the
                // plate that asks for your password when a program needs the
                // system's leave. Only one agent can serve a session, so turn
                // others off (hyprpolkitagent, polkit-gnome), or set this to
                // `false` to keep one of them.
                property bool enabled: true
            }

            // the vigilance device: what the shell does as nobody touches
            // the machine (seconds since the last input; 0 is never). The
            // lock comes after a count of `warning` seconds that any input,
            // or the ACKNOWLEDGE key, stops. Off by default: turn hypridle's
            // own timeouts off when turning this on. Keep-awake holds it all
            property JsonObject idle: JsonObject {
                // The shell's own idle timeouts. Turn hypridle's (or
                // swayidle's) timeouts off when turning this on, or both act.
                property bool enabled: false
                // Dim the backlight to `dimLevel` after this long; any input
                // brings it back.
                property int dim: 0
                // The dimmed backlight, in %.
                property int dimLevel: 10
                // Lock after this long.
                property int lock: 600
                // Before the lock, the VIGILANCE plate counts this many seconds
                // down over every screen; any input or its ACKNOWLEDGE key
                // stops it. `0` locks without a count.
                property int warning: 20
                // Turn the screens off (DPMS) after this long; any input turns
                // them on.
                property int screenOff: 0
                // Suspend after this long, with the session's suspend command.
                property int sleep: 0
                // Run this instead of suspending, as in `["systemctl",
                // "suspend-then-hibernate"]`.
                property list<string> sleepCommand: []
                // Hold all of it off (dimming, the lock, screens off, sleep)
                // while an app is making sound: an output stream that is
                // running, not a paused one. Looked at every few seconds; the
                // counts start again when the sound stops.
                property bool holdOnAudio: true
                // The same while a media player says it is playing (MPRIS): a
                // video in a browser or a player, with sound or without.
                property bool holdOnVideo: true
                // A machine's own settings, for one shell.json shared between
                // several: a host name (as in `/etc/hostname`) to the keys of
                // this section that differ there, as in `{ "tower": { "lock":
                // 600, "dim": 0, "sleepCommand": ["systemctl", "hibernate"] }
                // }`. Keys it leaves out stay as above. `crit-shell ipc call
                // idle status` says what is in force.
                property var hosts: ({})
            }

            // the displays window (`:displays`)
            property JsonObject displays: JsonObject {
                // Seconds a change waits to be kept before the screens go back
                // as they were. `0` keeps every change at once.
                property int confirm: 15
                // Make the layouts kept in the window again when the shell
                // starts, when Hyprland reloads its config (which puts the
                // config's own monitor rules back) and when a screen is plugged
                // in. `false` leaves them saved but unused.
                property bool restore: true
            }

            // a convertible's tablet side: the hinge switch and the
            // accelerometer
            property JsonObject tablet: JsonObject {
                // Watch the switch and the sensor, where the machine has them.
                property bool enabled: true
                // Turn the built-in screen with the machine: `"tablet"` in
                // tablet mode only (upright again when folded back),
                // `"always"`, or `"never"`. The control panel's ROTATION LOCK
                // holds it either way.
                property string autoRotate: "tablet"
                // The output that turns, such as `"eDP-1"`. `""` is the
                // built-in one (the first eDP, LVDS or DSI screen).
                property string output: ""
                // Folding into tablet mode counts as a touch for the [on-screen
                // keyboard](#osk), so a focused text field brings it up (with
                // `osk.show` `"touch"`); folding back puts it away.
                property bool keyboard: true
            }

            // the touchscreen: telling a hand resting on it from a finger
            // meaning it (palm rejection). The pen rules and palmReach hold
            // touches back from every app, through the shell's Hyprland
            // plugin; holdTime and the cluster keep a grip from opening the
            // shell's drawers or making a gesture (the gesture daemon reads
            // them from this file too)
            property JsonObject touch: JsonObject {
                // All of it. `false`: every touch counts, as before (a touch
                // zone takes the first finger only).
                property bool palmRejection: true
                // While the screen's own pen is in range, a touch anywhere on
                // the screen is the hand holding it: it reaches no app and no
                // touch zone, and the gesture daemon makes no gestures.
                // libinput alone only drops touches in a patch beside the pen.
                // A pen on another device (a tablet on the desk) changes
                // nothing.
                property bool penGuard: true
                // And for this long after the pen leaves range, ms: the heel of
                // the hand lands as the pen lifts away.
                property int penGrace: 500
                // A touch landing within this many mm of one held back is the
                // same hand (its knuckles, its little finger), and is held back
                // too until it lifts. `0`: no.
                property real palmReach: 30
                // A finger that rests still this long, ms, is a grip (a thumb
                // holding the tablet, a hand on the lid's edge). On a touch
                // zone it opens nothing, when it lifts or if it then slides, so
                // a tap there has to lift sooner. Within 20 mm of the screen's
                // edge the gesture daemon leaves it out of its finger count.
                property int holdTime: 500
                // Two touches landing closer together than this, mm, within
                // `clusterTime` of each other are parts of one palm: the
                // gesture daemon leaves both out until they spread apart
                // (fingertips bunched for a pinch out can land that close; a
                // palm's parts move together or not at all).
                property real clusterDistance: 10
                // That time, ms. On a touch zone, two fingers at once, or a
                // second landing within this of the first, are a hand: neither
                // opens anything, and nothing does until all have lifted.
                property int clusterTime: 150
                // Hold back from the apps, too, a touch landing that close to
                // another so soon (only the later one: the first has already
                // gone to the app). Off, as a pinch can begin with the fingers
                // together, and an app that loses the second finger pans
                // instead of zooming.
                property bool clusterApps: false
                // The file a gesture daemon writes each gesture to, for the
                // touch test page (`ipc call touchtest open`): one line, written in place,
                // `<n> <kind> <fingers> <direction>` with `n` counted up
                // (`17 swipe 3 up`, `18 tap 1 -`). Read only while that page
                // is open. `""` is `$XDG_RUNTIME_DIR/criticality-gestures`.
                // `crit-shell ipc call touch gesture swipe 3 up` says one too.
                property string gestureFile: ""
            }

            property JsonObject pointer: JsonObject {
                // Set the mouse pointer's speed from here. `false`: the
                // shell leaves `input.sensitivity` as your Hyprland config
                // has it (switching this off puts that back with a config
                // reload).
                property bool setSpeed: false
                // Hyprland's `input.sensitivity`, from `-1` (slowest) to `1`
                // (fastest); `0` is libinput's own speed. Sent over
                // `hyprctl eval` as it changes and again after each config
                // reload; needs a Lua config (Hyprland 0.57+).
                property real speed: 0
            }

            property JsonObject lock: JsonObject {
                // `false` turns off the built-in lock screen. Locking then runs
                // `session.lock`, so point that at another locker (hyprlock,
                // swaylock and so on).
                property bool enabled: true
                // Lock when logind announces the machine is about to sleep or
                // hibernate. The doors slam shut (about 150 ms, without the
                // console, which comes up on waking), and the shell holds sleep
                // back with a logind delay inhibitor until they have met, for
                // at most 2 s.
                property bool beforeSleep: true
                // The PAM service that checks your password. `""` uses the
                // bundled `assets/pam.d/criticality`. A name such as `"login"`
                // uses `/etc/pam.d/<name>`.
                property string pamService: ""
                // Unlock with a finger on the reader too, alongside the
                // passkey. It only turns on when fprintd lists a finger
                // enrolled for you (`fprintd-enroll`).
                property bool fingerprint: true
                // The PAM service that checks your finger. `""` uses the
                // bundled `assets/pam.d/criticality-fingerprint`, which needs
                // `pam_fprintd.so` in PAM's module directory. On NixOS it isn't
                // there, so make a service that names it by path and put its
                // name here.
                property string fingerprintPamService: ""
                // Unlock with your face too, alongside the passkey, where
                // [Howdy](https://github.com/boltgolt/howdy) is installed. The
                // camera takes one look when the lock goes up, when the machine
                // wakes, and when you press a key after a while.
                property bool face: true
                // The PAM service that checks your face. `""` uses the bundled
                // `assets/pam.d/criticality-face`, which needs `pam_howdy.so`
                // in PAM's module directory. On NixOS it isn't there, so make a
                // service that names it by path and put its name here.
                property string facePamService: ""
                // The operator photo. `""` tries `~/.face`, then your
                // AccountsService icon.
                property string avatar: ""
                // The output that shows the password console, such as `"DP-3"`.
                // `""` uses the focused monitor. Other screens show the core.
                property string consoleScreen: ""
            }

            property JsonObject screenshot: JsonObject {
                // Where shots are saved. `""` is `Screenshots/` in your XDG
                // pictures directory. A leading `~` works.
                property string directory: ""
                // Save every shot to `directory` as soon as it's taken. With
                // `false`, shots stay in a temporary folder until you save one
                // from the preview.
                property bool autoSave: false
                // The preview opens fullscreen. `false`: as a window of its
                // own that floats, the shape of its plates. F11 in it goes
                // from one to the other, for that shot.
                property bool fullscreen: true
                // An outside editor, run by Shift+E in the preview (the EDIT
                // key itself brings out the built-in tools). It gets the shot
                // with whatever marks are on it. `{file}` becomes the shot's
                // path and `{dir}` becomes `directory` (created if need be).
                // Without a `{file}`, the shot's path is appended to the end.
                // `[]` for none. For satty: `["satty", "--filename", "{file}",
                // "--output-filename",
                // "{dir}/Screenshot_%Y-%m-%d_%H-%M-%S.png", "--copy-command",
                // "wl-copy"]` (satty is no longer part of the Nix package:
                // install it yourself).
                property list<string> editor: []
                // The languages the text grab (OCR, on the tool rack or
                // `criticality:screenshotText`) reads, in tesseract's `-l`
                // form: `"eng+deu"` for English and German. Each needs
                // tesseract's language data; the Nix package brings English
                // only, and a `tesseract` earlier on your `PATH` is used
                // instead of its own.
                property string textLanguages: "eng"
                // In the editor, a pen stroke held still for half a second at
                // its end becomes the straight line, arrow (straight or
                // curved), rectangle, ellipse, equilateral triangle or
                // five-pointed star it was drawn as.
                property bool smartShapes: true
            }

            // Settings a machine has of its own, for one shell.json shared by
            // several: a host name (as in `/etc/hostname`) to a part of this
            // file, laid over the rest when the shell runs on that machine, as
            // in `{ "yoga9i": { "appearance": { "fontScale": 1.2 }, "bar": {
            // "side": "left" } } }`. Objects are merged key by key, and a key
            // set to null here is taken out (a host can drop a key of a shared
            // map); a list or a value replaces the shared one. A change to a key the machine has here
            // (the settings window, the bar dragged to another edge) is
            // written here, and to the shared key otherwise. `plant.hosts` and
            // `idle.hosts` still work, and win over this.
            property var hosts: ({})
        }
    }
}
