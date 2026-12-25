// services/WidgetKeep.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.config

// What the shell keeps of one desk widget while its window comes and goes:
// whether the window is to be up, the place it is sent to as it maps, and
// the place it stands at now. Widgets (services) makes one for each widget
// of its list.
//
// A widget's window is put up in the order services/WindowKeep.qml puts
// one back after a restart, and every time, not only then: Hyprland has no
// place for a new window but the middle of the screen, where its rule for
// the shell's windows floats them. So the window is made first and held
// back unseen (`up`): its size is its own to say, and a first place needs
// it. Then a rule is made for its place (Hypr.comeBackRule), the window is
// shown once Hyprland has the rule, or a moment later at most (`clear`),
// and the rule is turned off once Hyprland lists the window; what the rule
// did not do is then sent (Hypr.restoreRequest). The place is the one in
// Widgets.places, or the widget's first place (Widgets.firstPlace).
Scope {
    id: root

    // the widget's entry in Widgets.all
    required property var modelData
    // Widgets itself (it is still being made when its keepers are, so
    // they are handed it and never name it)
    property QtObject hub: null
    readonly property string key: modelData.key
    readonly property string title: Hypr.widgetPrefix + modelData.name
    // the name its rule is kept under in Hyprland (a word: the rig's fake
    // Hyprland reads it as one)
    readonly property string ruleKey: "widget_" + key

    // it is out, and widgets are on
    readonly property bool wanted: !!hub && hub.ready && Config.widgets.enabled && hub.out.includes(key)
    // its window is to be made now: modules/widgets/WidgetWindows.qml
    // makes it while this is true. Made is not yet shown.
    property bool up: false
    // the window may be shown: Hyprland has the rule for its place, or
    // there is none to make (components/WidgetWindow.qml waits for this)
    property bool clear: false
    // the window, once it is made; and it has said its size (its `ready`),
    // so its place can be worked out
    readonly property var window: up && hub ? (hub.windows.find(w => w.key === key) ?? null) : null
    readonly property bool sized: window?.ready === true
    // the place it is yet to be sent to, until Hyprland lists the window
    property var was: null
    // The windows of its title Hyprland listed before this one was
    // shown: one that is going (the window made again at another scale),
    // or one the rig's fake Hyprland still lists. None of them is this one.
    property var stale: []
    // the window as Hyprland lists it: null off Hyprland, and until it maps
    readonly property HyprlandToplevel toplevel: {
        if (!clear || !Hypr.available)
            return null;
        const pid = Quickshell.processId;
        return Hyprland.toplevels.values.find(t => t.title === root.title && (t.lastIpcObject?.pid ?? pid) === pid && !root.stale.some(s => s === t)) ?? null;
    }
    // its address, once Hyprland has said the window is the shell's own
    // (a new one is known by its title alone till then, which another
    // program's could share): "" until then
    readonly property string address: toplevel && toplevel.lastIpcObject?.pid === Quickshell.processId ? toplevel.address : ""

    onWantedChanged: {
        if (wanted)
            arrive();
        else
            leave();
    }

    onSizedChanged: if (sized)
        Qt.callLater(place)

    // The window made, unseen: where it goes is worked out once it has
    // said its size (place()).
    function arrive(): void {
        if (wanted)
            up = true;
    }
    // Where it goes, the rule for it, and then the window shown: the rule
    // first where there is a Hyprland and a place to go to. (Not gated on a
    // Lua config, which Quickshell learns only a moment after the shell
    // starts: with the classic one the eval fails at once, and the window
    // is sent to its place once listed.)
    function place(): void {
        // (an eval of a moment ago still on its way: its end comes round
        // to here again)
        if (!sized || clear || ruleLate.running || ruling.running)
            return;
        let spot = hub.places[key] ?? null;
        if (!spot && Hypr.available) {
            // (a first place: waited for, a moment at most, while the
            // shell is too new to know the screen)
            if (!surveyed && !late) {
                surveyLate.start();
                return;
            }
            spot = hub.firstPlace(key, window.implicitWidth, window.implicitHeight);
        }
        was = spot ? Object.assign({
            floating: true
        }, spot) : null;
        if (was && Hypr.available) {
            ruleSent = true;
            ruling.exec(["hyprctl", "eval", Hypr.comeBackRule(ruleKey, title, was)]);
            ruleLate.restart();
        } else
            comeUp();
    }
    function comeUp(): void {
        ruleLate.stop();
        if (clear)
            return;
        if (!wanted) {
            leave();
            return;
        }
        stale = Hypr.available ? Hyprland.toplevels.values.filter(t => t.title === root.title) : [];
        clear = true;
    }
    function leave(): void {
        ruleLate.stop();
        surveyLate.stop();
        late = false;
        // (the window object goes a moment after `up` does: it is no
        // longer this widget's window, nor the next arrival's)
        if (window)
            hub.present(window, false);
        clear = false;
        up = false;
        was = null;
        stale = [];
        ruleOff();
    }
    // A first place needs the focused monitor and the edges the shell
    // keeps clear on it. Neither is known in the shell's first moments:
    // Quickshell asks for the monitors only once its first request has
    // been answered, and services/Reserved.qml learns from a hyprctl run
    // whose the edges are. `late`: waited long enough, the window comes
    // up with what is known.
    readonly property bool surveyed: !!Hyprland.focusedMonitor && Reserved.decided
    property bool late: false
    onSurveyedChanged: if (surveyed && surveyLate.running) {
        surveyLate.stop();
        place();
    }
    Timer {
        id: surveyLate

        interval: 1000
        onTriggered: {
            root.late = true;
            root.place();
        }
    }
    // The window made again where it stands: its size is fixed as it is
    // made, so another UI scale is another window (Tokens.ui).
    Connections {
        target: Tokens

        function onUiChanged(): void {
            if (!root.up)
                return;
            root.leave();
            Qt.callLater(root.arrive);
        }
    }

    // the rule of Hypr.comeBackRule has been made (or may have been) and
    // is not yet turned off
    property bool ruleSent: false

    function ruleOff(): void {
        if (!ruleSent)
            return;
        ruleSent = false;
        // (its eval still on its way: the rule is turned off once that is
        // done, as an off sent now could get there first and find none)
        if (!ruling.running)
            Quickshell.execDetached(["hyprctl", "eval", Hypr.comeBackOff(ruleKey)]);
    }
    Process {
        id: ruling

        onExited: {
            // Hyprland has the rule: the window comes up (if the wait for
            // it has not put it up already)
            if (root.ruleSent) {
                root.comeUp();
                return;
            }
            // turned off while it was on its way (the widget put away, or
            // its window listed without it)
            Quickshell.execDetached(["hyprctl", "eval", Hypr.comeBackOff(root.ruleKey)]);
            // (put away and out again meanwhile: its place from the start)
            root.place();
        }
    }
    Timer {
        id: ruleLate

        interval: 1000
        onTriggered: root.comeUp()
    }

    // ---- where it stands ----
    // Hyprland lists the window: to its place, if it is yet to go there,
    // and then asked where it is
    onToplevelChanged: {
        if (!toplevel)
            return;
        if (was)
            putBack();
        else
            placeNow();
        hub.ask();
    }
    Connections {
        target: root.toplevel

        // (not while it is yet to go to its place: where it came up is
        // not where it stands)
        function onLastIpcObjectChanged(): void {
            if (root.was)
                root.putBack();
            else
                root.placeNow();
        }
        // Given the keyboard: taken hold of, and Hyprland then lets it
        // over a fullscreen window, which it says only when asked. Let go
        // of: it may have been moved meanwhile.
        function onActivatedChanged(): void {
            if (root.toplevel.activated)
                root.hub.stir();
            root.hub.ask();
        }
        function onWorkspaceChanged(): void {
            root.hub.ask();
        }
    }
    // Where Hyprland has it, for Widgets to keep. Not while you have
    // tiled it or made it fullscreen: the place it floated at stays.
    function placeNow(): void {
        const o = toplevel?.lastIpcObject;
        if (!o?.at || !o?.size || o.pid !== Quickshell.processId || o.floating !== true || Number(o.fullscreen) > 0)
            return;
        const n = [o.at[0], o.at[1], o.size[0], o.size[1]].map(Number);
        if (!n.every(Number.isFinite))
            return;
        hub.placed(key, {
            x: n[0],
            y: n[1],
            w: n[2],
            h: n[3],
            ws: String(o.workspace?.name ?? ""),
            wsId: Number(o.workspace?.id ?? 0),
            pinned: o.pinned === true
        });
    }
    // To the place it was to go to. Only once Hyprland has said whose the
    // window is: asked, and this comes round again with the answer.
    function putBack(): void {
        const t = toplevel;
        const w = was;
        if (!t || !w)
            return;
        if (t.lastIpcObject?.pid !== Quickshell.processId) {
            Hyprland.refreshToplevels();
            return;
        }
        was = null;
        ruleOff();
        // (a place no longer on a screen is not gone to: the window stays
        // where it came up)
        const there = Hypr.onScreen(w) ? w : Object.assign({}, w, {
            x: NaN,
            y: NaN
        });
        // (mapped there by the rule, nothing is sent: only what the rule
        // did not do, where it did not take)
        const req = Hypr.restoreRequest(t.address, there, String(t.workspace?.name ?? ""), Hyprland.usingLua, t.lastIpcObject);
        if (req === "")
            placeNow();
        else if (Hyprland.usingLua)
            Hypr.dispatch(req);
        else
            Quickshell.execDetached(["hyprctl", "--batch", req]);
        hub.ask();
    }
}
