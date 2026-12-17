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
    // wins until another is picked.
    readonly property var builtins: ({
            dark: Quickshell.shellDir + "/assets/scheme/criticality-dark.txt",
            light: Quickshell.shellDir + "/assets/scheme/criticality-light.txt",
            "dark-grey": Quickshell.shellDir + "/assets/scheme/criticality-dark-grey.txt",
            "light-grey": Quickshell.shellDir + "/assets/scheme/criticality-light-grey.txt",
            "dark-high-contrast": Quickshell.shellDir + "/assets/scheme/criticality-dark-high-contrast.txt",
            "light-high-contrast": Quickshell.shellDir + "/assets/scheme/criticality-light-high-contrast.txt"
        })
    readonly property string defaultScheme: builtins.dark
    property string picked: ""
    readonly property string configured: Config.appearance.scheme || "dark"
    readonly property string current: picked || configured
    readonly property string schemePath: resolve(current)
    // what `:scheme` offers: the bundled ones, and appearance.scheme when
    // it's a file of your own
    readonly property list<string> schemes: builtins[configured] ? Object.keys(builtins) : [...Object.keys(builtins), configured]

    function resolve(name: string): string {
        if (builtins[name])
            return builtins[name];
        if (name.startsWith("~"))
            return Quickshell.env("HOME") + name.slice(1);
        return name;
    }

    // a scheme's name as the launcher shows it
    function schemeLabel(name: string): string {
        return builtins[name] ? name.replace(/-/g, " ") : name.replace(/.*\//, "").replace(/\.[^.]*$/, "");
    }

    function setScheme(name: string): void {
        picked = name === configured ? "" : name;
        store.setText(JSON.stringify({
            scheme: picked
        }));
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

    // name -> "#rrggbb", from the scheme file (re-parsed whenever it changes)
    readonly property var scheme: parse(schemeFile.text())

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

    // The finish of the plates: "flat" paint, or "brushed" bare metal
    // (grain, a sheen, bevelled edges: see CutBox). A scheme asks for one
    // with a `finish` line; appearance.finish overrides it.
    readonly property string finish: {
        const f = Config.appearance.finish;
        return f === "flat" || f === "brushed" ? f : scheme.finish === "brushed" ? "brushed" : "flat";
    }
    readonly property bool metal: finish === "brushed"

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

    // `c` lit (t above 0, towards white) or shaded (below, towards black),
    // keeping its alpha
    function shade(c: color, t: real): color {
        const to = t > 0 ? 1 : 0;
        const k = Math.abs(t);
        return Qt.rgba(c.r + (to - c.r) * k, c.g + (to - c.g) * k, c.b + (to - c.b) * k, c.a);
    }

    function alpha(c: color, a: real): color {
        return Qt.rgba(c.r, c.g, c.b, a);
    }

    // a dark lamp housing tinted with `c`, for lit annunciator windows
    function lampFill(c: color): color {
        return Qt.rgba(c.r, c.g, c.b, 0.16);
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
                if (parts[0] === "finish") {
                    out.finish = parts[1];
                    continue;
                }
                const h = hex(parts[1]);
                if (h)
                    out[parts[0]] = h;
            }
        }
        return out;
    }

    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality"

    FileView {
        id: store

        path: root.stateDir + "/scheme.json"
        // read before the first frame, so a light scheme doesn't flash dark
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                const json = JSON.parse(text());
                if (typeof json?.scheme === "string")
                    root.picked = json.scheme;
            } catch (err) {}
        }
    }
    Component.onCompleted: Quickshell.execDetached(["mkdir", "-p", stateDir])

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
