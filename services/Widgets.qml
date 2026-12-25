// services/Widgets.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.config

// THE DESK WIDGETS: small windows of the shell's own, each cut to a shape
// of its own, that stand on the desktop (modules/widgets; every one starts
// at components/WidgetWindow.qml). This is the list of them, which are
// out, where each stands and a little state kept for each, all in
// $XDG_STATE_HOME/criticality/widgets.json:
//
//   {"out": ["lattice"], "places": {"lattice": {"x": 1490, "y": 64, ...}},
//    "state": {"pendant": {"bank": 1}}}
//
// None is out until you put it out (the settings window's Widgets tab,
// the launcher, IPC). One that is out comes back where it stood when the
// shell starts again, in a new login too: its keeper (WidgetKeep.qml) has
// Hyprland put the window at its place as it maps, and reads the place
// again whenever it may have been dragged.
//
//   crit-shell ipc call widgets toggle | open | close <key>
//   crit-shell ipc call widgets list
Singleton {
    id: root

    // Every widget, in the order the settings page lists them. `key` is
    // its name in code, over IPC and in the launcher; `type` its file in
    // modules/widgets; `name` its window's title after Hypr.widgetPrefix;
    // `legend` its name on the plant; `about` what it is, in a line.
    // `spot` is where it first stands: shares of the room the screen
    // leaves round a window of its size, across and down.
    readonly property var all: [
        {
            key: "lattice",
            type: "FuelLattice",
            name: "Fuel lattice",
            legend: "FUEL LATTICE",
            icon: "hive",
            about: "A honeycomb of fuel cells, one to each CPU thread, the hottest drawn out as the hot channel",
            spot: [1, 0]
        },
        {
            key: "pendant",
            type: "PendantStation",
            name: "Pendant station",
            legend: "PENDANT STATION",
            icon: "grid_view",
            about: "A tabbed plate of keys: the shell's own apps, and the apps you start most",
            spot: [0, 0]
        },
        {
            key: "synchroscope",
            type: "Synchroscope",
            name: "Synchroscope",
            legend: "SYNCHROSCOPE",
            icon: "music_note",
            about: "The tape deck's player, as a triangle with a dial that goes once round a track",
            spot: [1, 1]
        },
        {
            key: "clock",
            type: "MasterClock",
            name: "Master clock",
            legend: "MASTER CLOCK",
            icon: "schedule",
            about: "The time and the date on two leaning shards of glass",
            spot: [0.5, 0]
        },
        {
            key: "trefoil",
            type: "Trefoil",
            name: "Trefoil",
            legend: "TREFOIL",
            icon: "mode_fan",
            about: "The processor's load and heat and the memory in use, as three blades round the regime's lamp",
            spot: [0.5, 1]
        },
        {
            key: "tank",
            type: "DecayTank",
            name: "Decay tank",
            legend: "DECAY TANK",
            icon: "hourglass_bottom",
            about: "The shell's timer, as an hourglass that is one piece while it runs",
            spot: [0, 1]
        }
    ]
    readonly property var keys: all.map(w => w.key)

    // what every widget window's title starts with, and whether a window
    // (as Hyprland lists it, or as `hyprctl clients -j` gives it) is one
    // of them: both are services/Hypr.qml's, which the lists of windows read
    readonly property string titlePrefix: Hypr.widgetPrefix
    function isWidget(toplevel: var): bool {
        return Hypr.isWidget(toplevel);
    }

    // widgets.json has been read: until then nothing is out
    property bool ready: false
    // the keys of the widgets that are out, in the order they were put out
    property var out: []
    // where each stands, by key: {x, y, w, h, ws, wsId, pinned} as
    // Hyprland last gave it (a widget that has never been out has none)
    property var places: ({})
    // what each widget keeps for itself, by key: an object of its own
    // names (the pendant's bank and picks). Read it with state() or, in a
    // widget, WidgetWindow's `store`; change it with setState() or `keep`.
    property var states: ({})
    // the widgets' windows that are up, for the rig's probe
    property var windows: []
    // the shell itself is going: a window that shuts now was not put away
    property bool leaving: false
    // the settings window's page of them while it is on show
    // (modules/widgets/WidgetsPane.qml), for the rig's probe
    property var pane: null

    // the widget of that key in the list, or null
    function entry(key: string): var {
        return all.find(w => w.key === key) ?? null;
    }
    // its window's title ("" for no such widget)
    function title(key: string): string {
        const e = entry(key);
        return e ? titlePrefix + e.name : "";
    }
    function isOut(key: string): bool {
        return out.includes(key);
    }
    // its keeper, or null
    function keeper(key: string): WidgetKeep {
        return keepers.instances.find(k => k.key === key) ?? null;
    }
    // its window while it is up, or null
    function window(key: string): var {
        return windows.find(w => w.key === key) ?? null;
    }
    // a window says it is there, or gone (components/WidgetWindow.qml)
    function present(win: var, shown: bool): void {
        const rest = windows.filter(w => w !== win);
        windows = shown ? rest.concat([win]) : rest;
    }

    // Put one out, away, or the other of the two. Each returns "" or why
    // not: no such widget, widgets turned off, or a widgets.json that
    // can't be read (services/StateFile.qml: nothing is changed then).
    function open(key: string): string {
        if (!entry(key))
            return `no widget "${key}": ${keys.join(", ")}`;
        if (!Config.widgets.enabled)
            return "widgets are turned off (widgets.enabled)";
        if (!store.canChange())
            return store.refusal;
        if (!isOut(key)) {
            out = out.concat([key]);
            save();
        }
        return "";
    }
    function close(key: string): string {
        if (!entry(key))
            return `no widget "${key}": ${keys.join(", ")}`;
        if (!store.canChange())
            return store.refusal;
        if (isOut(key)) {
            out = out.filter(k => k !== key);
            save();
        }
        return "";
    }
    function toggle(key: string): string {
        return isOut(key) ? close(key) : open(key);
    }
    // the same with no one to answer to (a launcher command): why not is
    // said in a toast
    function flip(key: string): void {
        const why = toggle(key);
        if (why !== "")
            Toasts.show("Widgets", why, "widgets", "warn", -1);
    }

    // what a widget keeps for itself ({} for nothing yet)
    function state(key: string): var {
        return states[key] ?? ({});
    }
    // one name of it set (or taken out, with undefined or null); the value
    // is anything JSON holds. False when the file can't be read: nothing
    // is changed then.
    function setState(key: string, name: string, value: var): bool {
        if (!entry(key) || !store.canChange())
            return false;
        const mine = Object.assign({}, states[key] ?? {});
        if (value === undefined || value === null)
            delete mine[name];
        else
            mine[name] = value;
        const next = Object.assign({}, states);
        if (Object.keys(mine).length > 0)
            next[key] = mine;
        else
            delete next[key];
        states = next;
        save();
        return true;
    }

    // Where a widget stands now, as its keeper read it from Hyprland. Kept
    // by the way: while the file can't be read the place is still known
    // here, it just isn't written down.
    function placed(key: string, place: var): void {
        const old = places[key];
        if (old && ["x", "y", "w", "h", "ws", "wsId", "pinned"].every(k => old[k] === place[k]))
            return;
        const can = store.canWrite();
        const next = Object.assign({}, places);
        next[key] = place;
        places = next;
        if (can)
            save();
    }
    // Where a widget stands the first time it is put out: on the focused
    // monitor, in the room its reserved edges leave (the bar, the frame),
    // each at a spot of its own. `width` and `height` are its window's own
    // (window px: its keeper asks once the window knows its size, which
    // the lattice's is only then). The edges are the shell's own where it
    // has Hyprland reserve them (Reserved.zones: right at once), or else
    // as Hyprland last listed them. Null where Hyprland has no monitor to
    // say: the window then comes up where the shell's windows do.
    function firstPlace(key: string, width: real, height: real): var {
        const e = entry(key);
        const m = Hyprland.focusedMonitor;
        if (!e || !m)
            return null;
        const scale = m.scale > 0 ? m.scale : 1;
        const turned = Number(m.lastIpcObject?.transform ?? 0) % 2 === 1;
        const own = Reserved.zones[m.name];
        const edge = (Array.isArray(own) && own.length === 4 ? own : m.lastIpcObject?.reserved ?? []).map(v => Number(v) || 0);
        const gap = Tokens.s(24);
        const roomW = (turned ? m.height : m.width) / scale - (edge[0] ?? 0) - (edge[2] ?? 0) - gap * 2;
        const roomH = (turned ? m.width : m.height) / scale - (edge[1] ?? 0) - (edge[3] ?? 0) - gap * 2;
        return {
            x: Math.round(m.x + (edge[0] ?? 0) + gap + e.spot[0] * Math.max(0, roomW - width)),
            y: Math.round(m.y + (edge[1] ?? 0) + gap + e.spot[1] * Math.max(0, roomH - height)),
            w: width,
            h: height
        };
    }

    // ---- the file ----
    function value(): var {
        return {
            out: out,
            places: places,
            state: states
        };
    }
    function save(): void {
        store.save(value());
    }
    // what the file holds: at the start, and as it is when another
    // program changes it (a widget it puts out comes out, one it puts
    // away goes; a place it gives is where that widget next comes up)
    function take(data: var): void {
        const plain = v => v !== null && typeof v === "object" && !Array.isArray(v);
        const only = v => {
            const kept = {};
            if (plain(v))
                for (const k of keys)
                    if (plain(v[k]))
                        kept[k] = v[k];
            return kept;
        };
        places = only(data?.places);
        states = only(data?.state);
        out = Array.isArray(data?.out) ? keys.filter(k => data.out.includes(k)).sort((a, b) => data.out.indexOf(a) - data.out.indexOf(b)) : [];
        ready = true;
    }
    StateFile {
        id: store

        name: "widgets.json"
        tag: "widgets"
        // (a place read twice in a row, a state set key by key: one write)
        delay: 300
        onTaken: value => root.take(value)
    }

    Connections {
        target: Qt.application

        function onAboutToQuit(): void {
            root.leaving = true;
        }
    }

    // ---- the keepers, and what they share: one asking of Hyprland ----
    Variants {
        id: keepers

        model: root.all

        WidgetKeep {
            hub: root
        }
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
        enabled: keepers.instances.some(k => k.toplevel)

        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "changefloatingmode" || event.name === "pin")
                root.ask();
        }
    }
    // Hyprland says nothing of a window dragged about. So for a while
    // after a widget was last taken hold of (stir(): given the keyboard,
    // pressed, the pointer on it or leaving it), while it can be seen and
    // has the keyboard (which one being moved does), it is asked now and
    // then: a shell that goes with no warning has a place that recent.
    // Not for as long as it has the keyboard: one alone on its workspace
    // keeps it for hours.
    readonly property bool polling: poll.running
    property bool stirred: false
    function stir(): void {
        if (!keepers.instances.some(k => k.toplevel))
            return;
        stirred = true;
        calm.restart();
    }
    Timer {
        id: calm

        interval: 10000
        onTriggered: root.stirred = false
    }
    Timer {
        id: poll

        interval: 4000
        repeat: true
        running: root.stirred && root.windows.some(w => w.live && (w.toplevel?.activated ?? false))
        onTriggered: Hyprland.refreshToplevels()
    }

    IpcHandler {
        target: "widgets"

        // a desk widget out or away, by its key: lattice, pendant,
        // synchroscope, clock, trefoil or tank
        function toggle(key: string): string {
            return root.toggle(key) || key + (root.isOut(key) ? " out" : " away");
        }
        function open(key: string): string {
            return root.open(key) || key + " out";
        }
        function close(key: string): string {
            return root.close(key) || key + " away";
        }
        // the widgets, a line each: its key, out or away (every one is
        // away while widgets.enabled is off), what it is
        function list(): string {
            const on = Config.widgets.enabled;
            return root.all.map(w => `${w.key.padEnd(13)} ${(on && root.isOut(w.key) ? "out" : "away").padEnd(5)} ${w.legend}: ${w.about}`).join("\n");
        }
    }
}
