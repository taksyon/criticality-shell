// config/Config.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// User settings, read from $XDG_CONFIG_HOME/criticality/shell.json (or the
// path in $CRITICALITY_CONFIG). Every key is optional: anything missing keeps
// the default below. The file is watched, so edits apply live.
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
    readonly property alias polkit: adapter.polkit
    readonly property alias drives: adapter.drives
    readonly property alias network: adapter.network
    readonly property alias netmon: adapter.netmon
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
    readonly property alias assistant: adapter.assistant
    readonly property alias timer: adapter.timer
    readonly property alias nightLight: adapter.nightLight
    readonly property alias updates: adapter.updates
    readonly property alias calendar: adapter.calendar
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

    // The file as it was last read, for telling which keys have been
    // taken out of it since: those go back to their defaults
    // (assets/shell.default.json), as a key that was never there has them.
    // Quickshell's adapter only sets what the file holds
    property var lastDoc: null
    // how many changes of the file have been seen, and how many of them
    // the read now under way (or the last one) began after
    property int changes: 0
    property int readAt: 0
    property bool reading: false

    // (an empty file is one being written in place: not a document)
    function parsed(text: string): var {
        try {
            const doc = JSON.parse(text);
            return doc !== null && typeof doc === "object" && !Array.isArray(doc) ? doc : null;
        } catch (err) {
            return null;
        }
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
                at[key] = defaults[key];
            }
        }
    }

    function fileRead(text: string): void {
        const doc = parsed(text);
        // a file that isn't JSON (half written, say) changes nothing, and
        // the adapter set nothing from it either
        if (doc === null)
            return;
        if (lastDoc !== null) {
            const defaults = parsed(defaultsFile.text());
            if (defaults !== null)
                restore(adapter, lastDoc, doc, defaults);
        }
        lastDoc = doc;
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

        JsonAdapter {
            id: adapter

            property JsonObject appearance: JsonObject {
                // a bundled scheme ("dark", "light", "dark-grey",
                // "light-grey", "dark-high-contrast",
                // "light-high-contrast", "dark-sanrio",
                // "light-sanrio", and the editor themes: "tokyo-night",
                // "tokyo-night-day", "github-dark", "github-light",
                // "one-dark", "one-light", "gruvbox-dark",
                // "gruvbox-light", "catppuccin-mocha",
                // "catppuccin-latte"), or a file: a Caelestia
                // scheme.json, or a "name hex" list like
                // assets/scheme/criticality-dark.txt. The launcher's :scheme
                // picks one too, and that wins until changed there
                property string scheme: "dark"
                // Hack Nerd Font Propo: letters and digits of one width, so
                // readouts don't shift as digits change, and the Nerd Fonts
                // icons at their own widths
                property string font: "Hack Nerd Font Propo"
                // app names in the launcher: the same face unless changed
                property string sansFont: "Hack Nerd Font Propo"
                // multiplies every text size; 1.15 is 15% larger. From 0.85
                // to 1.1 only the text changes; beyond, the whole shell is
                // drawn larger or smaller with it (Tokens.ui)
                property real fontScale: 1
                property string iconFont: "Material Symbols Sharp"
                // multiplies every animation duration; 0 turns them off
                property real animationSpeed: 1
                // see-through panels: 0 is solid, 0.3 lets 30% of what's
                // behind show through the frame, bar, drawers and panels
                // (up to 0.9). Displays and instruments stay solid
                property real transparency: 0
                // and Hyprland blurs what shows through them (frosted
                // glass). Only while transparency is above 0; needs
                // Hyprland's Lua config
                property bool blur: true
                // Hyprland's window borders in the frame's own line colour,
                // the focused window's brighter; needs Hyprland's Lua config
                property bool windowBorders: false
                // spin the core and rings
                property bool animateCore: true
                // frames a second for the motion that never stops (the
                // bar's core, the charge sweep). Each frame redraws the whole frame window, so
                // this is most of the shell's idle CPU: 20 is smooth
                // enough for slow motion; 0 holds it all still
                property int ambientFps: 20
            }

            // the SCRAM window close: a closing window loses its picture
            // like a cut monitor feed, folds to a dot and only then goes.
            // Drawn by the shell's Hyprland plugin (hyprland-plugin/; the
            // Home Manager module's hyprland.plugin.enable loads it), which
            // these drive over `hyprctl eval`; without it, nothing changes
            property JsonObject closeEffect: JsonObject {
                property bool enabled: true
                // the burst, ms, scaled by appearance.animationSpeed (at 0
                // windows close plainly)
                property int duration: 650
                // how hard the picture breaks up: 0 calm to 3 wild
                property real intensity: 1
                // the tube powering off at the end: picture to a line, to a
                // dot that cools
                property bool collapse: true
                // the annunciator plate lit over the picture; "" for none
                property string caption: "SCRAM"
                // and it flashes
                property bool flash: true
                // played as it starts (a name in assets/sounds, or your own
                // sounds directory's); "" for none
                property string sound: "glitch"
                // in the scheme's colours: amber phosphor, a red plate; off
                // leaves the plugin's (or your Hyprland config's) own
                property bool themed: true
            }

            // how windows take and lose focus, beyond Hyprland's own
            property JsonObject windows: JsonObject {
                // a focused floating window loses focus (reads inactive) when
                // the pointer leaves it for the bare desktop; needs the
                // shell's Hyprland plugin and follow_mouse = 1
                property bool unfocusOnLeave: true
                // windows of other shapes than a rectangle (the shell's
                // Hyprland plugin, crit_shape: a window rule or
                // hl.plugin.shape.set gives a window its shape)
                property JsonObject shapes: JsonObject {
                    // shaped windows have their shape; off, every window
                    // is a rectangle again
                    property bool enabled: true
                    // a border along the outline, in Hyprland's border
                    // colours (and a shadow, while Hyprland draws shadows)
                    property bool border: true
                    // the pointer goes through a shape's empty parts to
                    // what is underneath (clicks, hover, scrolling)
                    property bool passThrough: false
                    // the darkroom (screenshot preview) is the shape of its
                    // plates and trays: with passThrough, the room round
                    // them no longer takes the pointer, and blur stays
                    // behind the plates
                    property bool darkroom: true
                }
            }

            // two-finger touchpad scrolling in the shell's lists
            property JsonObject scroll: JsonObject {
                // how far a list moves for how far the fingers go: 1 is
                // as far, 1.5 half as far again
                property real speed: 1
                // divide out the scroll factors Hyprland sets for the apps
                // (input:touchpad:scroll_factor, a window rule's
                // scroll_touchpad), so the shell keeps its own speed
                property bool followHyprland: true
                // carry on when the fingers lift, slowing to a stop
                property bool coast: true
            }

            property JsonObject border: JsonObject {
                property int thickness: 8
                property int rounding: 14
                // corner brackets with a red pip, as on the boot screens
                property bool brackets: true
                // how the tools in the frame (event log, assistant, level
                // gauges, calculator, timer; the launcher's slot) show
                // themselves: "slots" lit at rest, "dark" unlit until the
                // pointer is against their edge or one wants looking at,
                // "bay" one rail of labelled keys out of the middle of the
                // tool edge and nothing else (services/FrameTools.qml)
                property string tools: "slots"
                // ms the pointer rests against an edge before "dark" wakes
                // its slots or the "bay" puts its rail out
                property int toolsDwell: 180
            }

            property JsonObject bar: JsonObject {
                // false: the bar hides to a thin strip and slides out on hover
                property bool persistent: true
                // px at ui 1; a wide bar (about 90 and up) holds its lamps
                // two abreast and its tray icons side by side
                property int width: 52
                // the edge of the screen the bar stands on: "left", "right",
                // "top" or "bottom"
                property string side: "left"
                // px at ui 1: the bar's thickness along the top or bottom
                property int height: 44
                // the size the bar stood at when it was last on each edge
                // (its width on the left or right, its height on the top
                // or bottom), put back when it goes there again; 0: never
                // there yet. Kept by the shell as the bar moves
                // (services/ShellJson.qml)
                property JsonObject sideSizes: JsonObject {
                    property int left: 0
                    property int right: 0
                    property int top: 0
                    property int bottom: 0
                }
                // the entries' panels open on a click only, never on hover
                // (as they always do on a wide bar)
                property bool clickToOpen: false
                property list<string> entries: ["logo", "workspaces", "activeWindow", "spacer", "tray", "status", "clock", "power"]
                property list<string> excludedScreens: []

                property JsonObject workspaces: JsonObject {
                    property int shown: 6
                    // show empty cells, in groups of `shown` (1-6, 7-12, ...)
                    property bool showEmpty: true
                    // only workspaces on this bar's monitor
                    property bool perMonitor: false
                    // one pip per window under the number (max 3)
                    property bool windowPips: true
                    // special workspaces as their own cells under the rest,
                    // in yellow, blue and green by turns
                    property bool specials: true
                    // and one empty cell for a new special workspace,
                    // named s1, s2, ... (click it to open it)
                    property bool spareSpecial: true
                    // keep the special cells in a drawer under the numbered
                    // ones, out only while a special workspace is open
                    property bool tuckSpecials: true
                    // these names first, in this order; then other names
                    // alphabetically, then s1, s2, ... Keep it in step with
                    // any swipe that cycles special workspaces
                    property list<string> specialOrder: ["special"]
                    // a sign in the middle of the screen while an empty
                    // special workspace is open (what's under it shows)
                    property bool specialSign: true
                }

                property JsonObject activeWindow: JsonObject {
                    // longest the app name may run down the bar, in px
                    property int maxLength: 180
                    // the window's title beside the app's name (lying
                    // along a top or bottom bar) or under it (lying flat on
                    // a wide bar); false: the name alone
                    property bool title: false
                }

                property JsonObject tray: JsonObject {
                    // tray items left out, by a part of their id or title
                    // (any case), e.g. ["blueman"] where the Bluetooth
                    // panel stands in for Blueman's applet
                    property list<string> hidden: []
                }

                property JsonObject status: JsonObject {
                    // the master alarm lamp: flashes while an alarm on the
                    // annunciator board waits to be acknowledged
                    property bool alarms: true
                    property bool lockKeys: true
                    property bool audio: true
                    // a mic-off mark on the audio lamp while the mic is muted
                    property bool microphone: true
                    property bool kbLayout: false
                    // lit with the name of Hyprland's submap (a key layer
                    // that is locked on) while one is
                    property bool submap: true
                    property bool network: true
                    // shown while NetworkManager has a VPN profile: lit while
                    // one is up, flashing red when one dropped
                    property bool vpn: true
                    property bool bluetooth: true
                    property bool battery: true
                    // lit while notifications wait unread; click for the log
                    property bool notifications: true
                    // NixOS: lit while a rebuild is pending (see updates);
                    // hover for the flake's inputs and the rebuild key
                    property bool updates: true
                    // a removable drive is in (lit while one is mounted)
                    property bool drives: true
                    // lamps lit by scripts (`crit-shell ipc call lamps set`)
                    property bool lamps: true
                }

                property JsonObject clock: JsonObject {
                    property bool twentyFourHour: true
                    property bool showSeconds: true
                    property bool showDate: true
                }

                property JsonObject scroll: JsonObject {
                    property bool workspaces: true
                    property bool volume: true
                }
            }

            property JsonObject plant: JsonObject {
                property int interval: 2000
                // hwmon sensor, e.g. "coretemp/Package id 0" or a temp*_input path
                property string sensor: ""
                // 0: 5 °C under the sensor's critical limit (85 without one)
                property real tempWarn: 0
                property real tempMax: 105
                property real loadWarn: 0.85
                property string unitName: "UNIT 01"
                // processes listed on the fuel channel panel
                property int channels: 8
                // a machine's own tempWarn and sensor, by host name
                property var hosts: ({})
            }

            // the annunciator board: alarms for what nothing else watches
            property JsonObject alarms: JsonObject {
                // false: nothing is checked and the board stays dark
                property bool enabled: true
                // seconds between checks of the slow ones (units, journal,
                // volumes, the restart check)
                property int interval: 60
                // a toast when an alarm trips
                property bool toast: true
                // windows left unfitted, by key: "outlet", "pressure",
                // "load", "battery", "units", "userUnits", "journal",
                // "trip", "volume", "drive", "burnup", "restart", "charger",
                // "dispatch"
                property list<string> disabled: []
                // a volume this full (%) trips VOLUME LEVEL HI
                property int diskPercent: 90
                // memory this full (%) trips PRIMARY PRESS HI
                property int memoryPercent: 92
                // journal messages at this priority or worse trip the
                // journal alarm: 2 is critical, 3 takes in errors (which
                // some kernels and services write all day)
                property int journalPriority: 2
                // looking this many minutes back
                property int journalMinutes: 15
                // messages holding any of these are passed over
                property list<string> journalIgnore: []
                // a charger offering fewer watts than this trips OFFSITE
                // POWER DEGRADED, where the port reports it (USB-C); 0
                // leaves it to the battery draining while plugged in
                property int chargerWatts: 0
                // a flake.lock whose pin is watched for age; "" tries
                // /etc/nixos/flake.lock. Takes a leading ~
                property string flakeLock: ""
                // the input in it to go by
                property string flakeInput: "nixpkgs"
                // older than this many days trips FUEL BURNUP HI; 0 never
                property int flakeDays: 30
                // turns of the windows kept on record (trips, ACK, clears,
                // RESET) for the alarm history; 0 keeps none
                property int history: 500
            }

            // the on-screen keyboard: it floats over the windows and types
            // through the Wayland input method. While on it holds the
            // seat's input method, so leave it off to use fcitx5 or ibus
            property JsonObject osk: JsonObject {
                property bool enabled: false
                // when a text field takes focus: "touch" opens it if the
                // screen was touched since the last key on a hardware
                // keyboard (inputFile), "always", or "never" (only by
                // hand: `ipc call osk toggle`)
                property string show: "touch"
                // a file holding "touch" or "keys", whichever was used
                // last, written by a touchscreen gesture daemon; "" for
                // $XDG_RUNTIME_DIR/criticality-input
                property string inputFile: ""
                // its width, as a share of the screen's
                property real width: 0.5
                // the XKB layout of the keys it sends: match the keyboard's
                property string layout: "us"
                // a magnified key over the finger while it's down (never
                // in a password field)
                property bool preview: true
                // swipe typing: draw a finger across a word's letters
                // without lifting (never in a password field)
                property bool swipe: true
                // its word list, lines of "word frequency" (the frequency
                // optional), commonest first; "" for the English one that
                // comes with the shell (assets/words/en.txt)
                property string words: ""
            }

            // panel sounds: switches, drawers, the annunciator's horn. They
            // play on the default output as their own stream ("Criticality
            // Shell sounds" in a mixer)
            property JsonObject sounds: JsonObject {
                property bool enabled: true
                // whose sounds are heard: "shell" for the panel sounds,
                // with the desktop's event sounds stood down, or "system"
                // for the other way round
                property string source: "shell"
                // 0..1, on top of the output's own volume
                property real volume: 0.5
                // playback rate of the shell's sounds: 2 twice as fast, 0.5 half (0.25..4)
                property real speed: 1
                // sounds keep step with the strokes: their rate follows appearance.animationSpeed (its inverse) instead of speed
                property bool followAnimation: false
                // sounds left out, by name or the start of one: "geiger"
                // silences geiger-1..3, "toast" every toast. The names are
                // the files in assets/sounds
                property list<string> muted: []
                // seconds the horn sounds for an alarm nobody acknowledges;
                // 0 for no horn, -1 until it is acknowledged
                property int horn: 6
                // the radiation monitor clicks at each count while the core
                // monitor is open
                property bool geiger: true
                // a directory of .wav files to play instead: one with the
                // same name stands in for a bundled sound
                property string directory: ""
                // when the output is held awake between sounds, so the
                // first after a quiet spell isn't lost to it waking:
                // "never", "mains" (while plugged in) or "always". Awake,
                // the sound card can't power down: a little battery
                property string awake: "never"
            }

            property JsonObject session: JsonObject {
                property list<string> lock: ["loginctl", "lock-session"]
                // Stop the compositor so the display manager's session ends
                // cleanly. Not `loginctl terminate-session`: that SIGTERMs
                // sddm-helper too, SDDM takes its exit as a failed login and
                // never restarts the greeter (black screen).
                property list<string> logout: ["sh", "-c", "if uwsm check is-active 2>/dev/null; then exec uwsm stop; elif [ \"$(hyprctl dispatch 'hl.dsp.exit()')\" != ok ]; then hyprctl dispatch exit; fi"]
                property list<string> suspend: ["systemctl", "suspend"]
                property list<string> hibernate: ["systemctl", "hibernate"]
                property list<string> reboot: ["systemctl", "reboot"]
                property list<string> shutdown: ["systemctl", "poweroff"]
                property int holdMs: 900
            }

            property JsonObject dashboard: JsonObject {
                property bool enabled: true
                // open when the pointer touches the top edge above it
                property bool showOnHover: true
                // how far a two-finger sideways swipe goes before it turns
                // the page, in px of scrolling
                property real swipeDistance: 45

                property JsonObject weather: JsonObject {
                    // "" locates you by IP (ip-api.com); "lat,lon"; or a
                    // place name, looked up with Open-Meteo's geocoder
                    property string location: ""
                    property bool fahrenheit: false
                    property int refreshMinutes: 20
                }
                // the tape deck's sources (MPRIS players)
                property JsonObject media: JsonObject {
                    // players by name, first wins: with none picked, the
                    // first of these playing (or else running) takes the
                    // deck. A name matches any part of a player's name,
                    // desktop entry or bus name: ["cider", "spotify"]
                    property list<string> preferred: []
                    // the music apps the source selector offers to start
                    // when they aren't running, by desktop entry id or
                    // name; [] finds them (Music, audio players, the
                    // usual names)
                    property list<string> apps: []
                    // players left off the deck altogether, matched as for
                    // preferred: ["chromium"] for a browser's tabs
                    property list<string> hidden: []
                    // the special workspace a music app started from the
                    // source selector opens on (Hyprland); "" starts it
                    // on the workspace you are on
                    property string workspace: "music"
                    // a file holding a Cider app token, for the deck's
                    // playlists. Optional: without it, the first token
                    // made in Cider is used (Settings > Connectivity >
                    // Manage External Application Access). Keep it out of
                    // any repository.
                    property string ciderToken: "~/.config/criticality/cider-token"
                }
            }

            // the level gauges out of the right side of the frame
            property JsonObject osd: JsonObject {
                property bool enabled: true
                // bring them out when the pointer touches the right edge
                property bool showOnHover: true
                // how long they stay out after the last change, in ms
                property int hideDelay: 900
                // a gauge for the screen backlight, where there is one
                property bool brightness: true
                // which /sys/class/backlight device; "" takes the first
                property string backlight: ""
            }

            // the app launcher out of the bottom of the frame
            // the wallpaper, drawn behind everything on each screen; picked
            // in the launcher with :wallpaper
            property JsonObject wallpaper: JsonObject {
                // false: leave the background to another program
                property bool enabled: true
                // where :wallpaper looks for images (and its subfolders);
                // "" is Wallpapers/ in your XDG pictures directory
                property string directory: ""
                // one flat colour in place of the image: "#1a1b26", or
                // "scheme" for the scheme's background colour; "" is the
                // image. A later pick in :wallpaper wins until this changes
                property string colour: ""
                // true: the live reactor core in place of the image or colour;
                // its assemblies glow with CPU load, coolant flows with memory
                property bool live: false
            }

            // the colour scheme drawn from the wallpaper image
            property JsonObject colours: JsonObject {
                // draw the scheme from the wallpaper and switch to it whenever
                // the wallpaper changes (:scheme's "from wallpaper" does it once)
                property bool fromWallpaper: false
            }

            property JsonObject launcher: JsonObject {
                property bool enabled: true
                // a lit slot in the bottom frame: click it, or drag it up
                property bool handle: true
                // bring it up when the pointer touches the bottom edge
                // under it; it goes again when the pointer leaves, unless
                // you've typed in it
                property bool showOnHover: false
                // rows on show before the list scrolls
                property int shown: 7
                // how wide it is, in px (scaled with the rest of the shell)
                property int width: 640
                // runs apps marked Terminal=true; the app's command is appended
                property list<string> terminal: ["xdg-terminal-exec"]
                // put in front of every launch, e.g. ["app2unit", "--"] or
                // ["uwsm", "app", "--"], so apps get their own systemd unit
                // instead of living under the shell's process
                property list<string> prefix: []
                // Vim keys: Escape goes to normal mode (j/k into the
                // results, i/a to type again) instead of closing
                property bool vimKeys: false
                // the flake :nix searches; "" is the pinned nixpkgs of the
                // flake the update status watches (else "nixpkgs")
                property string nixpkgs: ""
                // also search your files (plocate's database, else fd),
                // from the third letter typed
                property bool files: true
                // convert currencies too ("20 usd in eur"): the ECB's rates,
                // fetched from frankfurter.app once a day when first asked
                property bool currency: true
                // the last row on every search: {} is where the words go;
                // "" leaves it off
                property string webSearch: "https://duckduckgo.com/?q={}"
                // the password manager :pass looks in: "rbw", "pass",
                // "gopass" or "op" (1Password's CLI); "" is the first of
                // those installed
                property string passwords: ""
                // a copied password is wiped from the clipboard after this
                // many seconds (0: left there)
                property int clearAfter: 45
            }

            // the line of workspaces, zoomed out to (a four-finger swipe up)
            property JsonObject fuelmap: JsonObject {
                property bool enabled: true
                // how far the fingers go sideways, in touchpad units, to
                // move one workspace along the line
                property real swipeDistance: 110
                // how far the fingers go up, in touchpad units, to draw it
                // all the way out of the screen
                property real riseDistance: 80
                // go to the workspace at once under the map as it zooms
                // into the card, without Hyprland's own slide behind it
                property bool instantSwitch: true
            }

            // the control panel out of the bottom frame, near the right corner
            property JsonObject controls: JsonObject {
                property bool enabled: true
                // bring it up when the pointer touches the bottom edge under it
                property bool showOnHover: true
            }

            // the apparatus rack: the shell's own apps as keys, out of the
            // bottom frame near the left corner
            property JsonObject apps: JsonObject {
                property bool enabled: true
                // bring it up when the pointer touches the bottom edge under it
                property bool showOnHover: true
            }

            // screen recording (wf-recorder), from the control panel or the
            // record shortcuts
            property JsonObject recording: JsonObject {
                // where recordings go; "" is Recordings/ in the XDG videos
                // directory. Takes a leading ~
                property string directory: ""
                // encode on the GPU (VA-API) when it can; software if not
                property bool hardware: true
                // open a finished recording in the trimmer, to cut its ends
                property bool trimAfter: true
            }

            // the notification daemon: popups at the top right, and the
            // event log from the right edge
            property JsonObject notifications: JsonObject {
                // false: leave notifications to another daemon (mako, dunst, ...)
                property bool enabled: true
                // ms a popup stays when the app doesn't say; critical ones
                // stay until dismissed
                property int timeout: 6000
                // popups shown at once; the rest wait their turn
                property int maxPopups: 4
                // notifications the log keeps; the oldest go first
                property int history: 100
                // how wide the log is, in px (scaled with the shell)
                property int logWidth: 400
                // the lit slot at the top of the right frame that brings out
                // the log
                property bool handle: true
            }

            // the calculator: a keypad out of the right frame, sums by bc
            property JsonObject calculator: JsonObject {
                property bool enabled: true
                // the lit slot in the right frame, below the gauges, that
                // brings it out
                property bool handle: true
            }

            // the assistant: Claude on a plate out of the right frame, through
            // the Claude Code CLI and its sign-in (services/Assistant.qml)
            property JsonObject assistant: JsonObject {
                property bool enabled: true
                // the lit slot in the right frame that brings it out
                property bool handle: true
                // how wide the plate's text is, before scaling; never more
                // than half the screen
                property int width: 520
                // the Claude Code CLI
                property string command: "claude"
                // the model on the CLAUDE tab and on the CLAUDE CODE tab
                // ("sonnet", "opus", a full name); "" for the CLI's own
                property string model: ""
                property string codeModel: ""
                // where CLAUDE CODE works; "~" is the home directory
                property string directory: "~"
                // a reply finished while its tab isn't in view, and leave
                // asked, as a desktop notification: clicked, it opens the
                // plate on the reply
                property bool notify: true
                // claude runs apart from the shell, so a turn under way
                // outlives a restart, a crash or a rebuild of it
                // (services/assistant-host.py); false: as the shell's child
                property bool detached: true
                // dictation: the recording (a WAV file) is added to the end of
                // this and what it prints is typed in; [] for none
                property list<string> dictation: ["whisper-cli", "-nt", "-np", "-m", "~/.local/share/whisper/ggml-base.en.bin", "-f"]
                // The faces and sizes of what is read on it: messages
                // (yours, Claude's, and the box you type in), the code in
                // a reply, commands (a tool's row, and what leave is asked
                // for) and summaries (the panel's own notes, queued
                // messages, an agent's line). A font "" is the panel font
                // (appearance.font); a size is px before
                // appearance.fontScale, 0 for the shell's own (14, 12, 12
                // and 11).
                property string messageFont: ""
                property int messageFontSize: 0
                property string codeFont: ""
                property int codeFontSize: 0
                property string commandFont: ""
                property int commandFontSize: 0
                property string summaryFont: ""
                property int summaryFontSize: 0
            }

            // the timer and the stopwatch: a plate out of the right frame,
            // below the calculator
            property JsonObject timer: JsonObject {
                property bool enabled: true
                // the lit slot in the right frame, below the calculator's,
                // that brings it out
                property bool handle: true
                // seconds the bell rings when the timer goes off; 0 for no
                // bell, -1 until it is stopped
                property int ring: 30
                // the preset keys, in minutes: one starts the timer at once
                property list<int> presets: [1, 5, 10, 25]
            }

            // the screen warmed for the evening (hyprsunset): from the
            // control panel, or crit-shell ipc call nightlight ...
            property JsonObject nightLight: JsonObject {
                // false: the shell leaves the screen's colour alone
                property bool enabled: true
                // K: the night's warmth (the control panel's rod moves it
                // too) and the day's; 6500 is neutral
                property int night: 3400
                property int day: 6500
                // "sun": by sunrise and sunset where the weather is for;
                // or fixed times, "21:00-07:00", with half-hour ramps
                property string schedule: "sun"
                // minutes before sunset the warming starts, and after it
                // that it is full; the morning is the same turned round
                property int evening: 150
                property int dusk: 30
            }

            // NixOS update status: the flake's inputs' ages, and whether
            // the running system is behind its source (the bar's updates
            // lamp and its panel)
            property JsonObject updates: JsonObject {
                property bool enabled: true
                // the flake's directory; "" is where alarms.flakeLock is
                // (/etc/nixos when that is unset). Takes a leading ~
                property string flake: ""
                // run in a terminal (launcher.terminal) by the panel's keys;
                // {flake} is the directory above
                property string rebuild: "sudo nixos-rebuild switch --flake {flake}"
                property string update: "nix flake update --flake {flake}"
                // minutes between checks
                property int interval: 10
                // the plant room's keys, in the same terminal: {input} is
                // a flake input's name, {generation} a system generation,
                // {generations} one or more, {days} keepDays below
                property string updateInput: "nix flake update {input} --flake {flake}"
                property string switchGeneration: "sudo nix-env -p /nix/var/nix/profiles/system --switch-generation {generation} && sudo /nix/var/nix/profiles/system/bin/switch-to-configuration switch"
                property string deleteGenerations: "sudo nix-env -p /nix/var/nix/profiles/system --delete-generations {generations} && sudo /run/current-system/bin/switch-to-configuration boot"
                property string collect: "nix-store --gc"
                property string purge: "sudo nix-collect-garbage --delete-older-than {days}d && sudo /run/current-system/bin/switch-to-configuration boot"
                // PURGE keeps the generations younger than this
                property int keepDays: 14
            }

            // the full calendar: a window of its own, with entries and
            // their reminders
            property JsonObject calendar: JsonObject {
                property bool enabled: true
                // the share of the screen's area its window opens at, 0.2
                // to 0.9, until you give it a size of your own
                property real size: 0.5
                // notify when an entry's reminder falls due
                property bool reminders: true
                // read-only ICS feeds shown beside your own entries:
                // [{ "name": "Work", "url": "https://…/basic.ics", "colour": "#4fd8c4" }];
                // webcal:// is read as https://, CalDAV through its ICS export URL
                property var subscriptions: []
                // minutes between fetches of the subscriptions (5 at the least)
                property int refresh: 30
            }

            // the clock panel: world clocks beside the month
            property JsonObject clock: JsonObject {
                // [{ "label": "Tokyo", "tz": "Asia/Tokyo" }], tz from the TZ
                // database; label optional, the city from tz otherwise
                property var zones: []
            }

            // the terminal: a tray out from under the dashboard, from the
            // key at the right of its selector
            property JsonObject terminal: JsonObject {
                property bool enabled: true
                // the grid; the rows give way on a screen too short for them
                property int columns: 80
                property int rows: 18
                // px, before appearance.fontScale
                property int fontSize: 13
                // what it runs: "" is $SHELL
                property string shell: ""
                // lines kept above the screen
                property int scrollback: 2000
            }

            // short status messages up out of the bottom frame edge, beside
            // the bar (`crit-shell ipc call toast show ...` for your own)
            property JsonObject toasts: JsonObject {
                property bool enabled: true
                // ms one stays; alarms stay twice as long
                property int timeout: 5000
                // what the shell raises them for
                property bool charger: true
                property bool audioDevice: true
                property bool silence: true
                property bool keepAwake: true
                // the power mode changing (the panel's keys, or the
                // laptop's own power-mode key)
                property bool powerProfile: true
            }

            // battery warnings, as toasts
            property JsonObject battery: JsonObject {
                // charge levels (%) to warn at on the way down; the
                // lowest two are alarms
                property list<int> warnLevels: [20, 10, 5]
                // at or under this, count down a minute to criticalAction;
                // plugging in calls it off. 0: never
                property int criticalLevel: 3
                // "hibernate", "suspend", "shutdown" (session.* commands),
                // or "" to only warn
                property string criticalAction: "hibernate"
                // a power-mode key that only changes the firmware's
                // profile sets the power-profiles daemon's to match
                property bool followPlatformProfile: true
            }

            // the emoji picker (criticality:emoji)
            property JsonObject emoji: JsonObject {
                // paste the pick into the window that had the keyboard
                // (Hyprland presses Ctrl+V); off, it only goes on the clipboard
                property bool type: true
                // emoji font family; "" is Noto Color Emoji
                property string font: ""
                // the picker's grid: glyphs across, and rows on show
                property int columns: 14
                property int rows: 6
            }

            // the tool rack (criticality:tools) and its clipboard history
            // (criticality:clipboard)
            property JsonObject tools: JsonObject {
                property bool enabled: true
                // a clipboard entry picked with Enter is pasted into the
                // window that had the keyboard (Hyprland presses Ctrl+V);
                // off, it only goes back on the clipboard
                property bool paste: true
                // the key trace's names for keys that have none, by XKB
                // key code: { "248": "MODE" }
                property var keyNames: ({})
            }

            // the settings window (criticality:settings)
            property JsonObject settings: JsonObject {
                // the share of the screen's area it opens at, 0.1 to 0.9;
                // it's a window, and can be resized from there
                property real size: 0.25
            }

            property JsonObject logging: JsonObject {
                // false: no log file. The log is
                // $XDG_STATE_HOME/criticality/shell.log (~/.local/state),
                // or $CRITICALITY_LOG; it outlives a crash or a hard reboot
                property bool enabled: true
                // the least the shell's own lines are written at: "debug",
                // "info", "warn", "error" (Qt's and Quickshell's messages:
                // warnings up, whatever this says)
                property string level: "info"
                // categories written down to debug whatever `level` says,
                // e.g. ["action", "hypr", "clipboard"]
                property list<string> debugCategories: []
                // the file rotates at this size, keeping `keep` old ones
                property int maxSizeKb: 2048
                property int keep: 3
                // seconds between heartbeat lines (load, free memory, the
                // shell's size, how late it ran); 0 none
                property int heartbeat: 60
                // seconds the shell's main thread may hang before the
                // watchdog writes it down (while it hangs); 0 off
                property int stallSeconds: 5
            }

            // NetworkManager: the VPN lamp, levers and alarm (services/Network.qml)
            property JsonObject network: JsonObject {
                property JsonObject vpn: JsonObject {
                    // trip the annunciator's VPN window when a VPN that was
                    // up goes down without the shell's lever (and stays down
                    // for 10 s)
                    property bool alarm: true
                }
            }

            // the effluent monitor: the network monitor's window and its
            // marks on suspicious traffic (services/NetMon.qml)
            property JsonObject netmon: JsonObject {
                // read in the background too, every `interval` seconds,
                // and trip the annunciator's EFFLUENT RADIATION HI window
                // on a red mark. Off: read only while the window is open
                property bool watch: false
                property int interval: 10
                // seconds between reads while the window is open
                property int refresh: 2
                // remote ports marked red: cleartext remote shells (23),
                // IRC (6667-6669), mining pools (3333, 5555, 7777,
                // 14444), the usual backdoors (1337, 4444, 31337)
                property list<int> ports: [23, 1337, 3333, 4444, 5555, 6667, 6668, 6669, 7777, 14444, 31337]
                // a file of IPs and CIDRs to mark red, one a line, # for
                // comments; nothing is fetched. Takes a leading ~
                property string blocklist: ""
                // internet hosts one program may reach in a minute before
                // it is marked (scanning, beaconing); 0 never
                property int fanout: 60
                // look the internet hosts' names up (getent hosts), while
                // the window is open
                property bool resolve: true
                // the packet detector's alerts (Suricata's eve.json,
                // followed with tail -F; services/Perimeter.qml)
                property JsonObject ids: JsonObject {
                    property bool enabled: false
                    property string eve: "/var/log/suricata/eve.json"
                    // alerts this bad or worse (1 worst, 3 least) trip
                    // PERIMETER INTRUSION: red at 1, amber otherwise
                    property int minSeverity: 2
                    // minutes an alert stays on the board and marks its
                    // address, and before the same one rings again
                    property int hold: 30
                    // signatures that never ring (they are still listed):
                    // any part of the name, or the rule's number. For the
                    // ones your own machine sets off: ["SSDP Amplification"]
                    property list<string> quiet: []
                }
                // the firewall's refused connections (the kernel's
                // "refused connection: " lines, journalctl -k -f)
                property JsonObject firewall: JsonObject {
                    property bool enabled: false
                    // refused from one source inside `window` seconds
                    // trips CONTAINMENT PRESSURE HI
                    property int burst: 10
                    property int window: 60
                    property int hold: 30
                    // ports never counted: mDNS, SSDP, DHCP, NetBIOS, LLMNR
                    property list<int> ignorePorts: [67, 68, 137, 138, 139, 1900, 5353, 5355]
                }
            }

            // removable drives (UDisks): the bar's drive lamp and its panel
            property JsonObject drives: JsonObject {
                property bool enabled: true
                // mount what's on a drive as it is plugged in (not an
                // encrypted one: that waits for its passphrase)
                property bool automount: false
                // open the file manager on a volume once mounted
                property bool openOnMount: false
                // a toast as a drive comes in and once it is safe to pull
                property bool toast: true
            }

            // the shell's own file manager (FUEL HANDLING)
            property JsonObject files: JsonObject {
                // open folders in it wherever the shell shows one (drives,
                // the spent fuel pool, the launcher); false: xdg-open, the
                // desktop's own file manager
                property bool inShell: false
                // vim's keys in its panes: h j k l, gg/G, / to search, yy dd
                // p, v for a range, r a A D u... (F1 or ? lists them). Typing
                // then no longer starts a search; the usual keys still work.
                property bool vimKeys: false
            }

            // PROCEDURES: the text editor (modules/editor), in a window of its
            // own, with the file tree, a vty and language servers
            property JsonObject editor: JsonObject {
                // false: no editor at all (window, launcher and rack keys, IPC)
                property bool enabled: true
                // the EDITOR key beside the assistant plate's tabs, and the slot
                // on its free edge, that slide the editor out from under it,
                // the bench (its shortcut and IPC work without them)
                property bool bench: true
                // px of the code, before appearance.fontScale
                property int fontSize: 13
                // columns to a tab stop, and to a level of indentation
                property int tabWidth: 4
                // indent with spaces (unless the file says otherwise)
                property bool insertSpaces: true
                // follow the file's own indentation, tabs or spaces and how many
                property bool detectIndent: true
                // long lines wrap instead of running off to the right
                property bool wrap: false
                // the numbers down the gutter (faults are marked there anyway)
                property bool lineNumbers: true
                // syntax colours (KSyntaxHighlighting)
                property bool highlight: true
                // MiB: bigger files are not opened
                property int maxFileMiB: 4
                // the file tree is out, and the vty up, when the editor first
                // opens (both are kept from one time to the next after that)
                property bool tree: true
                property bool vty: false
                // dot files in the tree, and names left out of it
                property bool hidden: true
                property list<string> ignore: [".git", "node_modules", "result", ".direnv", "__pycache__"]
                // a click in the tree opens the file (or the folder); false:
                // a click picks the row and a double click opens, as in Fuel
                // handling
                property bool treeSingleClick: false
                // the folder it opens on with nothing else to go on; "" is home.
                // Takes a leading ~
                property string directory: ""
                // language servers: faults, completion, hover, go to definition
                property bool lsp: true
                // a language's server or formatter, by LSP language id, over the
                // built-in ones: { "python": "pyright-langserver --stdio" }; ""
                // turns one off. A formatter's command may hold {file} {ext}
                // {dir} {temp}
                property var servers: ({})
                property var formatters: ({})
                // format each file as it is saved (the editor's ON SAVE key
                // flips this); a file that can't be formatted is saved as it is
                property bool formatOnSave: false
                // text files opened from the file manager and the launcher go
                // to the editor instead of xdg-open
                property bool openText: false
                // reopen the last session's folder and files
                property bool restore: true
                // copies of unsaved edits, offered back after a crash
                property bool recovery: true
                // Vim's keys: modes, motions, operators, registers, : commands
                // in the text, and Vim's moves in the file tree
                property bool vim: false
                // the vim keys' own maps: "<modes> <keys>" (modes n, i, v;
                // none is n) to the keys they stand for, in Vim's names:
                // { "i jk": "<Esc>", "nv H": "^" }
                property var vimMaps: ({})
                // what edits the text: "builtin" (this editor), "nvim" or "vim"
                // (in a terminal in the tab, with your own config), or a
                // command that takes a file and +line
                property string engine: "builtin"
            }

            // the polkit authentication agent: the plate that asks for a
            // password when a program needs the system's leave
            property JsonObject polkit: JsonObject {
                // false: leave it to another agent (hyprpolkitagent,
                // polkit-gnome, ...); only one can serve a session
                property bool enabled: true
            }

            // the vigilance device: what the shell does as nobody touches
            // the machine (seconds since the last input; 0 is never). The
            // lock comes after a count of `warning` seconds that any input,
            // or the ACKNOWLEDGE key, stops. Off by default: turn hypridle's
            // own timeouts off when turning this on. Keep-awake holds it all
            property JsonObject idle: JsonObject {
                property bool enabled: false
                // dim the backlight to dimLevel % (back on any input)
                property int dim: 0
                property int dimLevel: 10
                property int lock: 600
                // the count before the lock (0: lock without one)
                property int warning: 20
                // the screens off (DPMS)
                property int screenOff: 0
                // suspend, or run sleepCommand instead when it isn't empty
                // (["systemctl", "suspend-then-hibernate"])
                property int sleep: 0
                property list<string> sleepCommand: []
                // nothing of it while an app is making sound, or while a
                // media player is playing (a video, sound or none)
                property bool holdOnAudio: true
                property bool holdOnVideo: true
                // a machine's own: its host name to the keys that differ
                // there, { "tower": { "lock": 600, "dim": 0 } }
                property var hosts: ({})
            }

            // the displays window (`:displays`)
            property JsonObject displays: JsonObject {
                // seconds a change waits to be kept before the screens go
                // back (0: kept at once)
                property int confirm: 15
                // make the kept layouts again at start, on a config reload
                // and when a screen is plugged in
                property bool restore: true
            }

            // a convertible's tablet side: the hinge switch and the
            // accelerometer
            property JsonObject tablet: JsonObject {
                property bool enabled: true
                // turn the built-in screen with the machine: "tablet" (in
                // tablet mode only), "always" or "never"
                property string autoRotate: "tablet"
                // the screen that turns; "" for the built-in one (eDP, ...)
                property string output: ""
                // folding into tablet mode counts as a touch for the
                // on-screen keyboard (osk.show "touch")
                property bool keyboard: true
            }

            // the touchscreen: telling a hand resting on it from a finger
            // meaning it (palm rejection). The pen rules and palmReach hold
            // touches back from every app, through the shell's Hyprland
            // plugin; holdTime and the cluster keep a grip from opening the
            // shell's drawers or making a gesture (the gesture daemon reads
            // them from this file too)
            property JsonObject touch: JsonObject {
                property bool palmRejection: true
                // while the screen's own pen is in range, a touch anywhere
                // on the screen is the hand holding it (libinput alone only
                // drops a patch beside the pen); no gestures either
                property bool penGuard: true
                // and for this long after the pen goes, ms
                property int penGrace: 500
                // a touch landing this close to one held back is the same
                // hand, mm; 0 for no
                property real palmReach: 30
                // a finger that rests still this long is a grip: no tap,
                // no stroke, not one of a gesture's fingers, ms
                property int holdTime: 500
                // touches landing this close together, mm, within
                // clusterTime of each other are a hand
                property real clusterDistance: 10
                property int clusterTime: 150
                // the cluster rule for the apps too: off, as it can take a
                // pinch's second finger
                property bool clusterApps: false
            }

            property JsonObject lock: JsonObject {
                // false: no lock screen (leave locking to hyprlock, swaylock, ...)
                property bool enabled: true
                // lock when logind says the machine is about to sleep. The
                // shell takes no sleep delay, so pair it with hypridle's
                // before_sleep_cmd for a lock that's up before the screen goes
                property bool beforeSleep: true
                // PAM service: "" uses the bundled assets/pam.d/criticality,
                // a name ("login", "swaylock", ...) one from /etc/pam.d
                property string pamService: ""
                // unlock with an enrolled finger too, when fprintd has one
                property bool fingerprint: true
                // PAM service for the finger: "" uses the bundled
                // assets/pam.d/criticality-fingerprint, a name one from /etc/pam.d
                property string fingerprintPamService: ""
                // unlock with your face too, where Howdy is installed
                property bool face: true
                // PAM service for the face: "" uses the bundled
                // assets/pam.d/criticality-face, a name one from /etc/pam.d
                property string facePamService: ""
                // operator photo; "" tries ~/.face, then AccountsService's icon
                property string avatar: ""
                // output that gets the operator console, e.g. "DP-3"; ""
                // uses the focused monitor. Other screens get the core.
                property string consoleScreen: ""
            }

            property JsonObject screenshot: JsonObject {
                // where shots are saved; "" is Screenshots/ in the XDG
                // pictures directory. Takes a leading ~
                property string directory: ""
                // save every shot there as soon as it's taken. Off: shots
                // are kept in memory until you save one from the preview
                property bool autoSave: false
                // an outside editor, run by Shift+E in the preview (EDIT
                // itself brings out the built-in tools). {file} is the
                // shot, {dir} the directory above (made if need be);
                // without a {file} the shot's path is appended. [] for none.
                // For satty: ["satty", "--filename", "{file}",
                // "--output-filename", "{dir}/Screenshot_%Y-%m-%d_%H-%M-%S.png",
                // "--copy-command", "wl-copy"]
                property list<string> editor: []
                // the text grab's languages, for tesseract's -l: "eng",
                // "eng+deu", ... (each needs its tesseract language data)
                property string textLanguages: "eng"
                // the editor's pen: a stroke held still at its end
                // becomes the line, arrow, rectangle or ellipse it was
                // drawn as
                property bool smartShapes: true
            }
        }
    }
}
