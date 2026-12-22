// shell.qml
//@ pragma UseQApplication
//@ pragma ShellId criticality
//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded

// Criticality shell: a Quickshell status bar in the Criticality palette,
// after Caelestia's bar and the Criticality boot sequence.

import QtQuick
import Quickshell
import qs.services
import qs.config
import qs.modules.annunciator
import qs.modules.assistant
import qs.modules.background
import qs.modules.cheatsheet
import qs.modules.drawers
import qs.modules.grapher
import qs.modules.idle
import qs.modules.lock
import qs.modules.osk
import qs.modules.plantroom
import qs.modules.displays
import qs.modules.files
import qs.modules.editor
import qs.modules.mimic
import qs.modules.shiftlog
import qs.modules.tools
import qs.modules.processes
import qs.modules.netmon
import qs.modules.storage
import qs.modules.units
import qs.modules.polkit
import qs.modules.radios
import qs.modules.rig
import qs.modules.settings
import qs.modules.shutter
import qs.modules.switcher
import qs.modules.fuelmap

ShellRoot {
    id: root

    Component.onCompleted: {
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
        // the annunciator checks from here, and the safety record is settled
        Alarms.armed;
        Safety.days;
        // a timer left running before a restart goes off from here
        Chrono.armed;
        // the night light warms the screen from the start, and the
        // touchpad's scroll factors are read from Hyprland
        NightLight.enabled;
        Scroll.layerFactor;
        // whose sounds are heard is settled at the start (sounds.source)
        Sounds.on;
        // the on-screen keyboard's input method, bound from the start so it
        // hears of the first text field
        Osk.enabled;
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
        // the mimic panel's shortcut and the wake alarms' timer from the start
        Mimic.open;
        WakeAlarms.alarms;
        // the bar's size is kept for each edge it is moved to, from here
        ShellJson.armed;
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
        }
    }

    LazyLoader {
        active: Config.wallpaper.enabled

        Wallpaper {}
    }

    Drawers {
        id: drawers
    }

    Shutter {}

    LazyLoader {
        active: ShellState.cheatsheetOpen

        Cheatsheet {}
    }

    LazyLoader {
        active: ShellState.switcherOpen

        Switcher {}
    }

    LazyLoader {
        active: FuelMap.open

        FuelMapWindow {}
    }

    LazyLoader {
        active: ShellState.settingsOpen

        SettingsWindow {}
    }

    LazyLoader {
        active: ShellState.networkWindowOpen

        NetworkWindow {}
    }

    LazyLoader {
        active: ShellState.bluetoothWindowOpen

        BluetoothWindow {}
    }

    LazyLoader {
        active: ShellState.alarmHistoryOpen

        AlarmHistory {}
    }

    LazyLoader {
        active: ShellState.grapherOpen

        Grapher {}
    }

    LazyLoader {
        active: ShellState.plantRoomOpen

        PlantRoom {}
    }

    LazyLoader {
        active: ShellState.displaysWindowOpen

        DisplaysWindow {}
    }

    LazyLoader {
        active: Units.windowOpen

        UnitsWindow {}
    }

    LazyLoader {
        active: Storage.open

        StorageWindow {}
    }

    LazyLoader {
        active: Processes.windowOpen

        ProcessesWindow {}
    }

    LazyLoader {
        active: NetMon.windowOpen

        NetMonWindow {}
    }

    LazyLoader {
        active: ShiftLog.windowOpen

        ShiftLogWindow {}
    }

    LazyLoader {
        active: Files.windowOpen

        FilesWindow {}
    }

    // the text editor: made the first time it is wanted and kept (its
    // files and its vty with it), and its window
    LazyLoader {
        active: Procedures.started

        EditorDepot {}
    }

    LazyLoader {
        active: Procedures.windowOpen && Config.editor.enabled

        EditorWindow {}
    }

    // the assistant in a window of its own (its plate is the frame's)
    LazyLoader {
        active: Assistant.windowOpen && Config.assistant.enabled

        AssistantWindow {}
    }

    // every workspace at once (Super+Tab)
    LazyLoader {
        active: Mimic.open

        MimicPanel {}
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
        active: Config.lock.enabled

        Lock {}
    }

    // the doors shut on the way out (Session.depart)
    LazyLoader {
        active: Session.curtain

        SessionDoors {}
    }
}
