// services/WindowKeep.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland

// What the shell keeps of one app's window while the window itself comes
// and goes: it brings it to you. Windows (services) makes one for each
// app with a title.
Scope {
    id: root

    required property ShellApp modelData
    readonly property ShellApp app: modelData
    // Windows itself (it is still being made when its keepers are, so
    // they are handed it and never name it)
    property QtObject hub: null
    readonly property bool up: app.isOpen

    // ---- it follows you ----
    property HyprlandToplevel summoned: null
    // "bring" or "focus"
    property string errand: ""

    // Open the window, or follow you with it: open on another workspace
    // (another monitor's too) it moves to the one in front of you
    // (Hypr.hereWorkspace) and takes the keyboard; open on this one it
    // takes the keyboard, or with `toggle` (its key, ipc toggle) closes.
    // So its key brings it from elsewhere and only a second press puts it
    // away. Off Hyprland it opens and closes as ever.
    function summon(toggle: bool): void {
        const t = up ? Hypr.shellToplevel(app.title) : null;
        const plan = Hypr.summonPlan(up, toggle, app.follows ? t?.workspace ?? null : null, Hypr.hereWorkspace());
        if (plan === "open")
            app.raise();
        else if (plan === "close")
            app.close();
        else if (t) {
            summoned = t;
            errand = plan;
            later.restart();
        }
    }
    // A moment later, as the switcher's: a panel it was asked from (the
    // launcher, the control panel) may still hold the keyboard, and would
    // hand it back to the window it came from as it closes.
    Timer {
        id: later

        interval: 60
        onTriggered: {
            const t = root.summoned;
            root.summoned = null;
            if (!t || !root.up)
                return;
            if (root.errand === "bring")
                Hypr.bringWindow(t, Hypr.hereWorkspace());
            else
                Hypr.focusWindow(t.address);
        }
    }
    onUpChanged: if (!up)
        summoned = null
}
