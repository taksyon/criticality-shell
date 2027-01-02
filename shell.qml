// shell.qml
//@ pragma UseQApplication
//@ pragma ShellId criticality
//@ pragma Env CRITICALITY_ROLE=core
//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded

// Criticality shell: a Quickshell status bar in the Criticality palette,
// after Caelestia's bar and the Criticality boot sequence.

// The JavaScript garbage collector runs each cycle whole, not in slices
// between events (Qt's default since 6.8). In Qt 6.12 an object made while
// a sliced cycle is between its marking and its sweep loses the wrapper
// that keeps its QML functions and properties alive; a later cycle frees
// them, and every call into it then says "is not a function"
//@ pragma DefaultEnv QV4_GC_TIMELIMIT=0

import QtQuick
import Quickshell
import Criticality
import qs.services
import qs.config
import qs.modules.background
// the modules of the apps' windows (services/ShellApps.qml names each by
// its module): imported here, or the shell has no such module
import qs.modules.annunciator
import qs.modules.assistant
import qs.modules.cheatsheet
import qs.modules.diff
import qs.modules.displays
import qs.modules.files
import qs.modules.grapher
import qs.modules.hardware
import qs.modules.journal
import qs.modules.gitconsole
import qs.modules.mimic
import qs.modules.netmon
import qs.modules.planner
import qs.modules.plantroom
import qs.modules.processes
import qs.modules.radios
import qs.modules.reader
import qs.modules.pdf
import qs.modules.pictures
import qs.modules.pick
import qs.modules.picker
import qs.modules.settings
import qs.modules.shiftlog
import qs.modules.spreadsheet
import qs.modules.maps
import qs.modules.storage
import qs.modules.sysmon
import qs.modules.units
import qs.modules.drawers
import qs.modules.idle
import qs.modules.lock
import qs.modules.osk
import qs.modules.editor
import qs.modules.tools
import qs.modules.polkit
import qs.modules.rig
import qs.modules.shutter
import qs.modules.sharepicker
import qs.modules.switcher
import qs.modules.touchtest
import qs.modules.fuelmap

ShellRoot {
    id: root

    Component.onCompleted: {
        // with this root gone the shell goes: what waits is written before
        LastCall.watch(root);
        // the log first: it opens its file once the settings are in
        Logging.armed;
        // start sampling now, so the chart has history when first opened
        Plant.power;
        // and the wattmeter, so the power supply panel has a trace too
        Generator.watts;
        ShellState.barHidden;
        // the battery warnings and the shell's own toasts watch from here
        BatteryAlarm.critical;
        Toasts.armed;
        // the laptop's own power-mode key is followed from here
        PowerMode.armed;
        // the launcher's counts see apps opened by keys from the start, not
        // only once the launcher has been opened
        Apps.counts;
        // the annunciator checks from here, and the safety record is settled
        Alarms.armed;
        Safety.days;
        // a timer left running before a restart goes off from here
        Chrono.armed;
        // the checklist's IPC, for a script that fills it before its
        // plate was ever out
        Checklist.armed;
        // the shift handover says itself at a login, and answers IPC
        Handover.armed;
        News.armed;
        // the night light warms the screen from the start, and the
        // touchpad's scroll factors are read from Hyprland
        NightLight.enabled;
        Scroll.layerFactor;
        // other applications' file dialogs are answered from the start
        FilePortal.serving;
        // whose sounds are heard is settled at the start (sounds.source)
        Sounds.on;
        // other programs' colours follow the scheme from the start, and are
        // taken back where that was turned off while the shell was away
        AppColours.on;
        // the on-screen keyboard's input method, bound from the start so it
        // hears of the first text field
        Osk.enabled;
        // what opens a link over IPC
        Links.inWindow;
        // the touch test page hears a gesture said over IPC
        TouchTest.open;
        // the polkit agent registers from the start (polkit.enabled)
        Polkit.enabled;
        // the idle timeouts (idle.enabled), the lamps scripts lit, the
        // tablet's switch and sensor, and the kept display layouts
        Idle.enabled;
        Lamps.lamps;
        Tablet.enabled;
        Displays.available;
        // the charge limit answers `ipc call charge` from the start
        ChargeLimit.available;
        // the deck's lyrics answer `ipc call lyrics` from the start (they
        // read nothing until the deck is in view)
        Lyrics.wanted;
        // and the power switches `ipc call power`
        PowerSwitches.hasUsb;
        // the port map answers `ipc call ports` from the start (it reads
        // nothing until the hardware window opens)
        Ports.wanted;
        // the mimic panel's shortcut and the wake alarms' timer from the start
        Mimic.open;
        WakeAlarms.alarms;
        // the bar's size is kept for each edge it is moved to, from here
        ShellJson.armed;
        SettingsSnapshots.armed;
        BarLayout.armed;
        // the pick mode's key and its IPC answer from the start
        PickMode.on;
        // the keepers of the apps' windows (services/Windows.qml): the
        // sizes you gave, and a window left open is put up again
        Windows.begin();
        // the apps that run as processes of their own, and their line here
        AppProcesses.begin(root);
    }

    // The default font is Hack Nerd Font Propo: Hack's fixed-width letters
    // and digits, with the Nerd Fonts icons at their own widths. Its files
    // aren't in this tree (11 MB): the Nix package points this at the
    // directory holding them; otherwise fontconfig finds it.
    Repeater {
        model: {
            const dir = Quickshell.env("CRITICALITY_FONT_DIR") ?? "";
            return dir ? ["Regular", "Bold", "Italic", "BoldItalic"].map(w => dir + "/HackNerdFontPropo-" + w + ".ttf") : [];
        }

        FontLoader {
            required property string modelData

            source: "file://" + modelData
            onStatusChanged: if (status === FontLoader.Error)
                console.warn("Couldn't load font from CRITICALITY_FONT_DIR:", modelData)
        }
    }
    // DejaVu Sans draws the glyph register's symbols Hack has no glyph for
    // (Hack is cut from DejaVu Sans Mono, with fewer of them). The Nix
    // package points this at its file; otherwise fontconfig finds it.
    FontLoader {
        readonly property string path: Quickshell.env("CRITICALITY_SYMBOL_FONT") ?? ""

        source: path ? "file://" + path : ""
        onStatusChanged: if (status === FontLoader.Error)
            console.warn("Couldn't load symbol font from CRITICALITY_SYMBOL_FONT:", path)
    }
    // The graphing calculator's mathematics is set in STIX Two Math, which
    // has the italic letters of mathematics (𝑥, 𝜃) of its own. Not bundled:
    // packagers point this at STIXTwoMath-Regular.otf; otherwise fontconfig
    // finds it, and without it the grapher makes do with a slanted serif.
    FontLoader {
        readonly property string path: Quickshell.env("CRITICALITY_MATH_FONT") ?? ""

        source: path ? "file://" + path : ""
        onStatusChanged: if (status === FontLoader.Error)
            console.warn("Couldn't load mathematics font from CRITICALITY_MATH_FONT:", path)
    }
    // The icon font isn't bundled (it's ~10 MB). Packagers can point this at
    // MaterialSymbolsSharp*.ttf; otherwise it's found through fontconfig.
    FontLoader {
        readonly property string path: Quickshell.env("CRITICALITY_ICON_FONT") ?? ""

        source: path ? "file://" + path : ""
        onStatusChanged: if (status === FontLoader.Error)
            console.warn("Couldn't load icon font from CRITICALITY_ICON_FONT:", path)
    }

    // The emoji picker's colour font (Noto Color Emoji): not bundled either.
    FontLoader {
        readonly property string path: Quickshell.env("CRITICALITY_EMOJI_FONT") ?? ""

        source: path ? "file://" + path : ""
        onStatusChanged: if (status === FontLoader.Error)
            console.warn("Couldn't load emoji font from CRITICALITY_EMOJI_FONT:", path)
    }

    // the test rig's state probe (tools/rig): made only under
    // CRITICALITY_RIG=1 on a fake Hyprland in a rig's scratch runtime
    // directory, which no real session is, so never in a normal session
    LazyLoader {
        active: Quickshell.env("CRITICALITY_RIG") === "1" && Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") === "fake" && String(Quickshell.env("XDG_RUNTIME_DIR")).includes("/crit-rig-")

        RigProbe {
            frames: drawers
            shutter: camera
            wallpaper: backdrop
            lock: containment
            switcher: picking
            fuelMap: mapped
        }
    }

    LazyLoader {
        id: backdrop

        active: Config.wallpaper.enabled

        Wallpaper {}
    }

    Drawers {
        id: drawers
    }

    Shutter {
        id: camera
    }

    LazyLoader {
        id: picking

        active: ShellState.switcherOpen

        Switcher {}
    }

    // a program asks to share the screen (recording.sharePicker)
    LazyLoader {
        active: SharePicker.up

        SharePlate {}
    }

    LazyLoader {
        id: mapped

        active: FuelMap.open

        FuelMapWindow {}
    }

    // the text editor: made the first time it is wanted and kept (its
    // files and its vty with it), and its window; none here with a process
    // of its own (editor.ownProcess)
    LazyLoader {
        active: Procedures.started && !Procedures.apart

        // (its window left open at a restart, or the assistant's with the
        // editor beside the conversation: with the files it had)
        EditorDepot {
            resumes: cameBack
            cameBack: Assistant.benchBack || (Windows.keeper("editor")?.cameBack ?? false)
        }
    }

    // the windows of the shell's own apps (services/ShellApps.qml), each
    // made while it is open
    Variants {
        model: ShellApps.windowed

        LazyLoader {
            id: loader

            required property ShellApp modelData

            active: modelData.isOpen
            // (the loader its parent: it is kept as long as the loader)
            component: Qt.createComponent(modelData.window.replace(/\.\w+$/, ""), modelData.window.replace(/^.*\./, ""), Component.PreferSynchronous, loader)
        }
    }

    // the file picker: a window for each thing asked of it
    Variants {
        model: FilePicker.requests

        PickerWindow {}
    }

    // the tool rack's QR, ruler, magnifier and archive windows
    InstrumentWindows {}

    LazyLoader {
        active: Config.osk.enabled

        Keyboard {}
    }

    // no input for a while: the count to the lock (idle.lock)
    LazyLoader {
        active: Idle.counting

        Vigilance {}
    }

    // a program asking polkit for a password
    LazyLoader {
        active: Polkit.shown

        AuthPlate {}
    }

    LazyLoader {
        id: containment

        active: Config.lock.enabled

        Lock {}
    }

    // the pick mode's outlines and card (services/PickMode.qml)
    LazyLoader {
        active: PickMode.on

        PickPanes {}
    }

    // the doors shut on the way out (Session.depart)
    LazyLoader {
        active: Session.curtain

        SessionDoors {}
    }
}
