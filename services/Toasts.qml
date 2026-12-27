// services/Toasts.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.config

// Toasts: short status messages, plates that come up out of the bottom
// frame edge beside the bar and go back down in a few seconds. The shell
// raises them for what changes under you (the charger, the audio device,
// silencing, keep-awake, a Wi-Fi connection, the battery running down);
// anything else can with
//   crit-shell ipc call toast post <title> <message> <icon> <level>
// where level is info, ok, warn or error and icon a Material Symbols name.
// Hovering one holds it; a click puts it away. A toast with the same title
// as one still up replaces it, so repeats don't pile up.
//
// A toast can say where it came from (show()'s last word, `from`): a left
// click then opens that before the toast goes, and the plate carries an
// arrow to say so. "app:<key>" is an app of ShellApps (a tool of the rack
// that has no window is run as the rack runs it), "panel:<name>" one of
// the bar's panels (brought out, and left out if it is out already),
// "settings:<section>" a page of the settings, "controls" the control
// panel. A toast raised from something a click would take away from
// where you are (the editor on a bench, a list on the dashboard) says
// no place.
//
// The annunciator's carry an ACK key while their window is still to be
// acknowledged, and stay longer for it (`keyedStay`).
Singleton {
    id: root

    // the toasts up, oldest first
    property var toasts: []
    readonly property int maxShown: 4

    component Toast: QtObject {
        property string title
        // run on a left click before it goes, if set (a function): show()
        // sets it for a toast that says where it came from, and a caller
        // with something of its own to do sets it on what show() returns
        property var action: null
        property string message
        property string icon: "info"
        // info, ok, warn, error
        property string level: "info"
        // ms it stays; 0 until put away (or replaced)
        property int timeout: 5000
        property real remaining: timeout
        property bool held: false
        // what the plate's ACK key does (a function), and whether it has
        // one to press: set by services/Alarms.qml on what show() returns
        property var ack: null
        property bool canAck: false
    }

    // ms one stays by its level, and one with a key on it: long enough to
    // look up from what you were at, read it and reach for the key
    function stay(level: string): int {
        return level === "error" ? Config.toasts.timeout * 2 : Config.toasts.timeout;
    }
    readonly property int keyedStay: Config.toasts.timeout * 6

    // how many are counting down: a toast that stays until put away, or one
    // held under the pointer, needs no tick
    property int counting: 0
    function recount(): void {
        counting = toasts.filter(t => t.timeout > 0 && !t.held).length;
    }
    onToastsChanged: recount()

    Component {
        id: toastComp

        Toast {
            onHeldChanged: root.recount()
            // acknowledged some other way: the key goes, and with it the
            // longer stay it was for
            onCanAckChanged: if (!canAck)
                remaining = Math.min(remaining, root.stay(level))
        }
    }

    function show(title: string, message: string, icon: string, level: string, timeout: int, from): QtObject {
        if (!Config.toasts.enabled)
            return null;
        const where = typeof from === "string" ? from : "";
        const ms = timeout === undefined || timeout < 0 ? stay(level) : timeout;
        let list = toasts.filter(t => t.title.toLowerCase() !== title.toLowerCase());
        const t = toastComp.createObject(root, {
            title: title,
            message: message ?? "",
            icon: icon || "info",
            level: ["info", "ok", "warn", "error"].includes(level) ? level : "info",
            timeout: ms,
            remaining: ms,
            action: where !== "" ? () => root.go(where) : null
        });
        list.push(t);
        // the oldest go first when there are too many, one with a key on it
        // only when the others all have one: a run of plain toasts is not
        // to carry off an alarm nobody has answered. Never the new one
        // (which gets its key after this)
        while (list.length > maxShown) {
            const plain = list.findIndex(x => !x.canAck);
            list.splice(plain < list.length - 1 ? plain : 0, 1);
        }
        toasts = list;
        Sounds.toast(t.level);
        return t;
    }

    // open what a toast came from (see the top of the file); a word that
    // names nothing opens nothing
    function go(from: string): void {
        const at = from.indexOf(":");
        const kind = at < 0 ? from : from.slice(0, at);
        const name = at < 0 ? "" : from.slice(at + 1);
        if (kind === "app") {
            const app = ShellApps.find(name);
            if (app?.openable)
                app.open();
            else if (app)
                ShellState.toolRunRequested(name, 0);
        } else if (kind === "panel")
            ShellState.showRequested(name);
        else if (kind === "settings")
            ShellState.showSettings(name);
        else if (kind === "controls")
            ShellState.controlsRequested(false);
    }

    function dismiss(t: QtObject): void {
        toasts = toasts.filter(x => x !== t);
    }

    function dismissTitled(title: string): void {
        toasts = toasts.filter(x => x.title.toLowerCase() !== title.toLowerCase());
    }

    // counts the toasts down while any are up
    Timer {
        running: root.counting > 0
        interval: 50
        repeat: true
        onTriggered: {
            const gone = [];
            for (const t of root.toasts) {
                if (t.timeout <= 0 || t.held)
                    continue;
                t.remaining -= interval;
                if (t.remaining <= 0)
                    gone.push(t);
            }
            if (gone.length > 0)
                root.toasts = root.toasts.filter(t => !gone.includes(t));
        }
    }

    IpcHandler {
        target: "toast"

        // raise a toast; icon is a Material Symbols name, level one of info,
        // ok, warn, error
        function post(title: string, message: string, icon: string, level: string): void {
            // (not "show": the ipc command line takes that for its own)
            root.show(title, message, icon, level, -1);
        }
        // put every toast away
        function clear(): void {
            root.toasts = [];
        }
    }

    // ---- what the shell raises them for ---------------------------------

    // everything reports its state as it comes up; only changes after that
    property bool armed: false

    Timer {
        running: true
        interval: 4000
        onTriggered: {
            root.armed = true;
            root.lastSink = Audio.sink?.id ?? -1;
            root.lastSource = Audio.source?.id ?? -1;
        }
    }

    readonly property bool hasBattery: !!UPower.displayDevice?.isLaptopBattery

    Connections {
        target: UPower

        function onOnBatteryChanged(): void {
            if (!root.armed || !Config.toasts.charger || !root.hasBattery)
                return;
            const pc = Math.round((UPower.displayDevice?.percentage ?? 0) * 100) + "%";
            if (UPower.onBattery)
                root.show("On battery", "Charger disconnected · " + pc, "battery_alert", "info", -1, "panel:battery");
            else
                root.show("On grid", "Charger connected · " + pc, "power", "ok", -1, "panel:battery");
        }
    }

    // the default devices: a pick can bounce back (see Audio.choose), so
    // settle before saying anything
    property int lastSink: -1
    property int lastSource: -1

    Connections {
        target: Audio

        function onSinkChanged(): void {
            if (root.armed)
                audioSettle.restart();
        }
        function onSourceChanged(): void {
            if (root.armed)
                audioSettle.restart();
        }
    }

    Timer {
        id: audioSettle

        interval: 900
        onTriggered: {
            const sink = Audio.sink, source = Audio.source;
            if (sink && sink.id !== root.lastSink && Config.toasts.audioDevice)
                root.show("Audio output", sink.description || sink.name, "volume_up", "info", -1, "panel:audio");
            else if (source && source.id !== root.lastSource && Config.toasts.audioDevice)
                root.show("Audio input", source.description || source.name, "mic", "info", -1, "panel:audio");
            root.lastSink = sink?.id ?? -1;
            root.lastSource = source?.id ?? -1;
        }
    }

    Connections {
        target: Notifs

        function onSilencedChanged(): void {
            if (root.armed && Config.toasts.silence)
                root.show(Notifs.silenced ? "Silenced" : "Notifications on", Notifs.silenced ? "Popups held; critical ones still come through" : "Popups back on", Notifs.silenced ? "notifications_off" : "notifications", "info", -1, "panel:notifs");
        }
    }

    Connections {
        target: KeepAwake

        function onActiveChanged(): void {
            if (root.armed && Config.toasts.keepAwake)
                root.show("Keep awake", KeepAwake.active ? (KeepAwake.minutes < 0 ? "On until turned off" : "On for " + KeepAwake.label(KeepAwake.minutes).toLowerCase()) : "Off: the idle timeouts are back", "coffee", KeepAwake.active ? "ok" : "info", -1, "controls");
        }
    }
}
