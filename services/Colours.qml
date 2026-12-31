// services/Colours.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The Criticality palette. Defaults are built in; a Caelestia scheme file
// (scheme.json, or the plain "name hex" list Caelestia exports) overrides
// any colour it names, and is watched for changes.
//
// Two vocabularies are exposed, as in the scheme: Material roles (primary,
// surfaceContainer, outlineVariant, ...) and Catppuccin-style names (red,
// teal, base, surface1, ...). Components mostly use the short aliases at the
// bottom (accent, coolant, hazard, plate, edge, ...).
Singleton {
    id: root

    // The bundled schemes, by name. appearance.scheme names one of these or
    // points at a file of your own; a scheme picked in the launcher
    // (`:scheme`) is kept in $XDG_STATE_HOME/criticality/scheme.json and
    // wins until another is picked. Schemes saved from the settings
    // window's scheme editor go in $XDG_CONFIG_HOME/criticality/schemes
    // (`saved`), and are offered beside the bundled ones.
    readonly property var builtins: ({
            dark: Quickshell.shellDir + "/assets/scheme/criticality-dark.txt",
            light: Quickshell.shellDir + "/assets/scheme/criticality-light.txt",
            "dark-grey": Quickshell.shellDir + "/assets/scheme/criticality-dark-grey.txt",
            "light-grey": Quickshell.shellDir + "/assets/scheme/criticality-light-grey.txt",
            "dark-high-contrast": Quickshell.shellDir + "/assets/scheme/criticality-dark-high-contrast.txt",
            "light-high-contrast": Quickshell.shellDir + "/assets/scheme/criticality-light-high-contrast.txt",
            "dark-sanrio": Quickshell.shellDir + "/assets/scheme/criticality-dark-sanrio.txt",
            "light-sanrio": Quickshell.shellDir + "/assets/scheme/criticality-light-sanrio.txt",
            // well-known editor themes, under their own names: a dark
            // and a light one of each (tools/gen-schemes.py, THEMES)
            "tokyo-night": Quickshell.shellDir + "/assets/scheme/tokyo-night.txt",
            "tokyo-night-day": Quickshell.shellDir + "/assets/scheme/tokyo-night-day.txt",
            "github-dark": Quickshell.shellDir + "/assets/scheme/github-dark.txt",
            "github-light": Quickshell.shellDir + "/assets/scheme/github-light.txt",
            "one-dark": Quickshell.shellDir + "/assets/scheme/one-dark.txt",
            "one-light": Quickshell.shellDir + "/assets/scheme/one-light.txt",
            "gruvbox-dark": Quickshell.shellDir + "/assets/scheme/gruvbox-dark.txt",
            "gruvbox-light": Quickshell.shellDir + "/assets/scheme/gruvbox-light.txt",
            "catppuccin-mocha": Quickshell.shellDir + "/assets/scheme/catppuccin-mocha.txt",
            "catppuccin-latte": Quickshell.shellDir + "/assets/scheme/catppuccin-latte.txt"
        })
    readonly property string defaultScheme: builtins.dark
    property string picked: ""
    readonly property string configured: Config.appearance.scheme || "dark"
    readonly property string current: picked || configured
    readonly property string schemePath: resolve(current)
    // what `:scheme` offers: the bundled ones, appearance.scheme when it's
    // a file of your own, and the ones saved from the editor
    readonly property list<string> schemes: {
        const out = Object.keys(builtins);
        // "From wallpaper", while an image is on (or it's the one on)
        if (Wallpapers.current || current === "wallpaper")
            out.push("wallpaper");
        for (const n of [configured, picked, ...saved])
            if (n && !out.includes(n) && !builtins[n])
                out.push(n);
        return out;
    }

    // ---- a scheme drawn from the wallpaper ------------------------------
    // "wallpaper" is a scheme name like the bundled ones: tools/gen-schemes.py
    // --from-image draws it from the image on show (see there for how) into
    // $XDG_STATE_HOME/criticality/wallpaper-scheme.txt, and picking it in
    // :scheme draws it afresh. With colours.fromWallpaper on it is drawn and
    // switched to whenever the wallpaper changes; with it off, a wallpaper
    // scheme that's on is redrawn for the new image but nothing else is.
    readonly property string wallpaperScheme: stateDir + "/wallpaper-scheme.txt"
    readonly property bool fromWallpaper: Config.colours?.fromWallpaper ?? false
    readonly property string wallpaperImage: Wallpapers.current
    property bool drawing: false
    // set while the drawer hands its scheme to setScheme()
    property bool drawn: false

    function drawFromWallpaper(apply: bool): void {
        const img = Wallpapers.current;
        if (!img) {
            Logger.warn("colours", "no wallpaper image to draw a scheme from");
            return;
        }
        drawer.apply = apply;
        drawer.command = ["setpriv", "--pdeathsig", "TERM", Quickshell.env("CRITICALITY_PYTHON") || "python3", Quickshell.shellDir + "/tools/gen-schemes.py", "--from-image", img, "--out", wallpaperScheme];
        // a second change while one is drawing: start over on the new image
        if (drawer.running)
            drawer.again = true;
        else
            drawer.running = true;
        drawing = true;
    }

    onWallpaperImageChanged: {
        if (!wallpaperImage)
            return;
        if (fromWallpaper)
            drawFromWallpaper(true);
        else if (current === "wallpaper")
            drawFromWallpaper(false);
    }
    // turned on: draw it now, rather than at the next change
    onFromWallpaperChanged: if (fromWallpaper && wallpaperImage)
        drawFromWallpaper(true)

    Process {
        id: drawer

        property bool apply
        property bool again
        stderr: StdioCollector {
            id: drawerErr
        }
        onExited: code => {
            if (again) {
                again = false;
                running = true;
                return;
            }
            root.drawing = false;
            if (code !== 0) {
                Logger.warn("colours", "couldn't draw a scheme from the wallpaper: " + drawerErr.text.trim());
                return;
            }
            const p = Object.assign({}, root.previews);
            delete p.wallpaper;
            root.previews = p;
            if (root.current === "wallpaper")
                schemeFile.reload();
            else if (apply) {
                root.drawn = true;
                root.setScheme("wallpaper");
                root.drawn = false;
            }
        }
    }

    // the scheme editor's own: where it saves, and what is there (paths)
    readonly property string userDir: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/criticality/schemes"
    property list<string> saved: []
    // a scheme the editor may write over: one of its own
    readonly property bool currentIsSaved: schemePath.startsWith(userDir + "/")

    function findSaved(): void {
        if (!savedProc.running)
            savedProc.running = true;
    }

    // The editor's changes, previewed on everything until saved or
    // dropped: { name: "#rrggbb" } over the scheme file's own. A scheme
    // switched to drops them.
    property var overrides: ({})
    onSchemePathChanged: overrides = ({})

    // set one colour (or "" to give it back to the scheme)
    function override(name: string, hex: string): void {
        const o = Object.assign({}, overrides);
        if (hex)
            o[name] = hex;
        else
            delete o[name];
        overrides = o;
    }

    // Write `colours` ({ name: "#rrggbb" }) as a "name hex" scheme to
    // `path` and switch to it; `done(ok)` after. Writing over the scheme
    // that is on reloads it.
    function writeScheme(path: string, colours: var, done: var): void {
        const lines = ["# Criticality colour scheme, saved by the scheme editor " + Qt.formatDateTime(new Date(), "yyyy-MM-dd HH:mm")];
        for (const k of Object.keys(colours).sort())
            lines.push(k + " " + String(colours[k]).replace(/^#/, ""));
        writer.done = done ?? null;
        writer.target = path;
        writer.command = ["sh", "-c", 'mkdir -p -- "$(dirname -- "$1")" && printf "%s\n" "$2" > "$1"', "sh", path, lines.join("\n")];
        writer.running = true;
    }

    Process {
        id: writer

        property var done: null
        property string target
        onExited: code => {
            const ok = code === 0;
            if (ok) {
                // (its swatches in the launcher are read again)
                const p = Object.assign({}, root.previews);
                delete p[writer.target];
                root.previews = p;
                if (writer.target === root.schemePath) {
                    root.overrides = ({});
                    schemeFile.reload();
                } else {
                    root.setScheme(writer.target);
                }
                root.findSaved();
            } else {
                Logger.warn("colours", "couldn't write the scheme to " + writer.target);
            }
            if (writer.done)
                writer.done(ok);
        }
    }

    Process {
        id: savedProc

        command: ["sh", "-c", 'for f in "$1"/*.txt "$1"/*.json; do [ -f "$f" ] && echo "$f"; done; true', "sh", root.userDir]
        stdout: StdioCollector {
            onStreamFinished: root.saved = text.split("\n").filter(l => l.length > 0)
        }
    }

    function resolve(name: string): string {
        if (name === "wallpaper")
            return wallpaperScheme;
        if (builtins[name])
            return builtins[name];
        if (name.startsWith("~"))
            return Quickshell.env("HOME") + name.slice(1);
        return name;
    }

    // a scheme's name as the launcher shows it
    function schemeLabel(name: string): string {
        if (name === "wallpaper")
            return "from wallpaper";
        return builtins[name] ? name.replace(/-/g, " ") : name.replace(/.*\//, "").replace(/\.[^.]*$/, "");
    }

    function setScheme(name: string): void {
        // drawn afresh from the image on show, then switched to
        if (name === "wallpaper" && !drawn && Wallpapers.current) {
            drawFromWallpaper(true);
            return;
        }
        if (name === "wallpaper" && !drawn && !wallpaperSchemeCheck.text()) {
            Logger.warn("colours", "no wallpaper image and no wallpaper scheme drawn yet");
            return;
        }
        // (scheme.json can't be read: refused, and said so)
        if (!store.canChange())
            return;
        overrides = ({});
        picked = name === configured ? "" : name;
        store.save({
            scheme: picked
        });
    }

    // a scheme's colours without switching to it, for the launcher's
    // swatches: { name: "#rrggbb" }
    function peek(name: string): var {
        return previews[name] ?? (name === current ? scheme : {});
    }
    property var previews: ({})
    // read every scheme on offer, for the launcher's swatches
    function loadPreviews(): void {
        if (previewProc.running)
            return;
        const names = schemes.filter(n => !previews[n]);
        if (names.length === 0)
            return;
        previewProc.names = names;
        previewProc.command = ["sh", "-c", 'for f; do echo "@@scheme"; cat -- "$f"; done', "sh", ...names.map(n => resolve(n))];
        previewProc.running = true;
    }

    // name -> "#rrggbb", from the scheme file (re-parsed whenever it
    // changes), and with the editor's changes over it
    readonly property var fileScheme: parse(schemeFile.text())
    readonly property var scheme: Object.keys(overrides).length > 0 ? Object.assign({}, fileScheme, overrides) : fileScheme

    function pick(name: string, fallback: color): color {
        const v = scheme[name];
        return v ? v : fallback;
    }

    // Material roles. The on* roles get Caelestia's m3 prefix: QML reads any
    // property named on<Capital> as a signal handler.
    readonly property color primary: pick("primary", "#ff474c")
    readonly property color m3onPrimary: pick("onPrimary", "#2b0607")
    readonly property color primaryContainer: pick("primaryContainer", "#361314")
    readonly property color m3onPrimaryContainer: pick("onPrimaryContainer", "#f9f9f7")
    readonly property color inversePrimary: pick("inversePrimary", "#cc3a3e")
    readonly property color secondary: pick("secondary", "#4fd8c4")
    readonly property color secondaryContainer: pick("secondaryContainer", "#152f2b")
    readonly property color m3onSecondaryContainer: pick("onSecondaryContainer", "#8ce8db")
    readonly property color tertiary: pick("tertiary", "#ffb547")
    readonly property color tertiaryContainer: pick("tertiaryContainer", "#362813")
    readonly property color m3onTertiaryContainer: pick("onTertiaryContainer", "#ffcf85")
    readonly property color error: pick("error", "#ff6b6f")
    readonly property color errorContainer: pick("errorContainer", "#4a0000")
    readonly property color success: pick("success", "#a3e635")
    readonly property color background: pick("background", "#000000")
    readonly property color surface: pick("surface", "#000000")
    readonly property color surfaceContainerLow: pick("surfaceContainerLow", "#070707")
    readonly property color surfaceContainer: pick("surfaceContainer", "#0f0f0f")
    readonly property color surfaceContainerHigh: pick("surfaceContainerHigh", "#141414")
    readonly property color surfaceContainerHighest: pick("surfaceContainerHighest", "#21262d")
    readonly property color m3onSurface: pick("onSurface", "#c9d1d9")
    readonly property color m3onSurfaceVariant: pick("onSurfaceVariant", "#8b949e")
    readonly property color outline: pick("outline", "#6e7681")
    readonly property color outlineVariant: pick("outlineVariant", "#30363d")
    readonly property color shadow: pick("shadow", "#000000")

    // named colours
    readonly property color red: pick("red", "#ff474c")
    readonly property color maroon: pick("maroon", "#cc3a3e")
    readonly property color pink: pick("pink", "#ff6b6f")
    readonly property color peach: pick("peach", "#ff8f4a")
    readonly property color yellow: pick("yellow", "#ffb547")
    readonly property color green: pick("green", "#a3e635")
    readonly property color teal: pick("teal", "#4fd8c4")
    readonly property color sky: pick("sky", "#8ce8db")
    readonly property color blue: pick("blue", "#6c8cff")
    readonly property color sapphire: pick("sapphire", "#99b0ff")
    readonly property color mauve: pick("mauve", "#b48cff")
    readonly property color lavender: pick("lavender", "#cfb3ff")
    readonly property color rosewater: pick("rosewater", "#e6d49a")
    readonly property color flamingo: pick("flamingo", "#c9a36b")
    readonly property color text: pick("text", "#c9d1d9")
    readonly property color subtext1: pick("subtext1", "#b1bac4")
    readonly property color subtext0: pick("subtext0", "#8b949e")
    readonly property color overlay2: pick("overlay2", "#7d8590")
    readonly property color overlay1: pick("overlay1", "#6e7681")
    readonly property color overlay0: pick("overlay0", "#484f58")
    readonly property color surface2: pick("surface2", "#30363d")
    readonly property color surface1: pick("surface1", "#21262d")
    readonly property color surface0: pick("surface0", "#141414")
    readonly property color base: pick("base", "#070707")
    readonly property color mantle: pick("mantle", "#030303")
    readonly property color crust: pick("crust", "#000000")

    // appearance.transparency: how much of what's behind shows through the
    // frame and the plates. Displays and instrument faces stay solid
    readonly property real panelOpacity: 1 - Math.max(0, Math.min(0.9, Config.appearance.transparency))

    // control-room aliases
    readonly property color frame: alpha(crust, panelOpacity)           // the screen border and the bar
    readonly property color plate: alpha(base, panelOpacity)            // panels and plates
    readonly property color plateRaised: alpha(surfaceContainer, Math.min(1, panelOpacity + 0.1))
    readonly property color edge: surface1               // 1px panel borders
    readonly property color edgeStrong: surface2
    readonly property color engraving: overlay0          // dim labels, unlit lamps
    readonly property color label: subtext0
    readonly property color bright: m3onPrimaryContainer   // the brightest text
    readonly property color accent: primary              // criticality red
    readonly property color accentDim: inversePrimary
    readonly property color coolant: secondary           // teal / Cherenkov
    readonly property color hazard: tertiary             // amber
    readonly property color uranium: success             // uranium glass green
    readonly property color ion: mauve                   // violet
    // cyan, for what must be told apart from coolant: a scheme's sky is next
    // to its teal, so it is taken some of the way to its blue
    readonly property color cyan: mix(sky, blue, 0.4)

    // a light scheme: pale plates, printed (dark) legends
    readonly property bool isLight: background.hslLightness > 0.5

    // The display: the smoked glass in front of a clock's digits, a counter
    // or a chart trace. It stays dark in every scheme, as real ones do, and
    // has its own lit colours, so on a light scheme a readout is lit on
    // glass rather than printed on the plate. A scheme sets these as
    // display, displayEdge, ... displayRed (see the bundled ones); a scheme
    // without them gets the dark scheme's glass and lamps when it's light,
    // and its own plate and lamps when it's dark.
    //
    // On a light scheme the glass is dark for the plate around it, not
    // black (black glass on a pale plate is a hole in it): near-black,
    // lifted glassLift of the way to the frame's colour, so the paler the
    // scheme the paler its glass. The bundled schemes are made the same
    // way (tools/gen-schemes.py).
    readonly property real glassLift: 0.15
    readonly property color display: pick("display", isLight ? mix("#121514", crust, glassLift) : crust)
    readonly property color displayEdge: pick("displayEdge", isLight ? mix("#383e37", crust, glassLift) : edge)
    readonly property color displayGrid: pick("displayGrid", isLight ? mix("#232825", crust, glassLift) : surface0)
    readonly property color displayText: pick("displayText", isLight ? "#d4dad2" : text)
    readonly property color displayLabel: pick("displayLabel", isLight ? "#98a096" : subtext0)
    // the brightest text on the glass, as `bright` is on a plate (which on
    // a light scheme is the darkest, and all but gone on the glass)
    readonly property color displayBright: pick("displayBright", isLight ? mix(displayText, "#ffffff", 0.6) : bright)
    readonly property color displayAccent: pick("displayRed", isLight ? "#ff474c" : accent)
    readonly property color displayHazard: pick("displayYellow", isLight ? "#ffb547" : hazard)
    readonly property color displayCoolant: pick("displayTeal", isLight ? "#4fd8c4" : coolant)
    readonly property color displayUranium: pick("displayGreen", isLight ? "#a3e635" : uranium)
    readonly property color displayIon: pick("displayMauve", isLight ? "#b48cff" : ion)
    readonly property color displaySky: pick("displaySky", isLight ? "#8ce8db" : sky)
    readonly property color displayPeach: pick("displayPeach", isLight ? "#ff8f4a" : peach)
    readonly property color displayBlue: pick("displayBlue", isLight ? "#6c8cff" : blue)

    // a plate colour as it's lit on the display: for readouts whose colour
    // is worked out from state (coolant when charging, accent when low...)
    function lit(c: color): color {
        const pairs = [[accent, displayAccent], [hazard, displayHazard], [coolant, displayCoolant], [uranium, displayUranium], [ion, displayIon], [sky, displaySky], [peach, displayPeach], [blue, displayBlue], [bright, displayText], [text, displayText], [label, displayLabel], [engraving, displayLabel]];
        for (const [from, to] of pairs)
            if (Qt.colorEqual(c, from))
                return to;
        // anything else keeps its hue, lifted to read on the glass
        return c.hslLightness < 0.62 ? Qt.hsla(c.hslHue, c.hslSaturation, 0.68, c.a) : c;
    }

    // `a` taken `t` of the way to `b`
    function mix(a: color, b: color, t: real): color {
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1);
    }

    // WCAG 2's relative luminance, and the contrast ratio of two colours
    // (1 to 21): 4.5 is AA for body text, 7 AAA, 3 for large text and
    // the parts of a control
    function luminance(c: color): real {
        const lin = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
    }
    function contrast(a: color, b: color): real {
        const la = luminance(a), lb = luminance(b);
        return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
    }

    function alpha(c: color, a: real): color {
        return Qt.rgba(c.r, c.g, c.b, a);
    }

    // a dark lamp housing tinted with `c`, for lit annunciator windows
    function lampFill(c: color): color {
        return Qt.rgba(c.r, c.g, c.b, 0.16);
    }

    // a key lit by its lamp: the plate taken half way to `c`, so the pick
    // stands out from the other keys by its lightness and not by its hue
    // alone (a dim tint of grey or blue is all but invisible), with the
    // ink that reads on it. A face that stands less than 2:1 from the
    // plate, or that no ink reads on 4.5:1, is taken toward the scheme's
    // text or away from it, whichever gets there sooner, keeping as much
    // of the lamp's hue as it can.
    function lampLit(c: color): color {
        const face = mix(surfaceContainer, c, 0.5);
        const away = inkOn(text);
        const ok = f => contrast(f, surfaceContainer) >= 2 && contrast(f, inkOn(f)) >= 4.5;
        for (let t = 0; t < 1; t += 0.1) {
            const toward = mix(face, text, t);
            if (ok(toward))
                return toward;
            const off = mix(face, away, t);
            if (ok(off))
                return off;
        }
        return text;
    }
    function lampInk(c: color): color {
        return inkOn(lampLit(c));
    }
    // the scheme's darkest or lightest colour, whichever reads on `face`
    function inkOn(face: color): color {
        return [crust, base, bright, text].reduce((a, b) => contrast(face, b) > contrast(face, a) ? b : a);
    }

    function parse(text: string): var {
        const out = {};
        const hex = v => {
            v = String(v).trim().replace(/^#/, "");
            return /^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/.test(v) ? "#" + v : null;
        };
        const trimmed = text.trim();
        if (trimmed.startsWith("{")) {
            // Caelestia's scheme.json: { "colours": { "primary": "ff474c", ... } }
            try {
                const json = JSON.parse(trimmed);
                const colours = json.colours ?? json.colors ?? json;
                for (const k in colours) {
                    const h = hex(colours[k]);
                    if (h)
                        out[k] = h;
                }
            } catch (e) {
                Logger.warn("colours", `can't parse ${root.schemePath}: ${e}`);
            }
        } else {
            for (const line of trimmed.split("\n")) {
                const parts = line.trim().split(/\s+/);
                if (parts.length < 2)
                    continue;
                const h = hex(parts[1]);
                if (h)
                    out[parts[0]] = h;
            }
        }
        return out;
    }

    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality"

    // whether a drawn wallpaper scheme is on disk, for setScheme()
    FileView {
        id: wallpaperSchemeCheck

        path: root.wallpaperScheme
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }

    // (an edit of the file switches the scheme too)
    StateFile {
        id: store

        name: "scheme.json"
        tag: "colours"
        onTaken: value => {
            if (typeof value?.scheme === "string")
                root.picked = value.scheme;
        }
    }
    // (an app offers no schemes: no `sh` is run for them there)
    Component.onCompleted: if (Role.core)
        findSaved()

    Process {
        id: previewProc

        property list<string> names
        stdout: StdioCollector {
            onStreamFinished: {
                const p = Object.assign({}, root.previews);
                const parts = text.split("@@scheme\n").slice(1);
                previewProc.names.forEach((n, i) => p[n] = root.parse(parts[i] ?? ""));
                root.previews = p;
            }
        }
    }

    FileView {
        id: schemeFile

        path: root.schemePath
        watchChanges: true
        blockLoading: true
        onFileChanged: reload()
        onLoadFailed: err => Logger.warn("colours", `no scheme at ${root.schemePath}: using the built-in palette`)
    }
}
