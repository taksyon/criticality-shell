// services/ShellPlates.qml
pragma Singleton

import QtQuick
import Quickshell

// The frame's plates, each once: what the frame window
// (modules/drawers/ContentWindow.qml) needs to know to go through all of
// them at once. Its name in Stacking, whether it wants the keyboard, how
// the close-window key, a click elsewhere and a window going fullscreen
// put it away, the singleton's flag that follows it and its IPC target
// (see ShellPlate for what an entry can say).
//
// The order is the order the frame puts its plates away in: keep it. The
// frame's `plateItems` names the same keys in the same order, each with
// its item (tools/rig/checks/check_plates.py holds the two together, and
// the rig to both).
//
// Not here: what each plate's own request puts away as it comes out (its
// handler in the frame), where it lies and what of it takes clicks (the
// frame's input mask, its openings, the touch zones), the IpcHandlers
// and the flags that follow a plate (written by hand where they always
// were: `mirror` and `ipc` only name them, for the rig and the docs), and
// the apps' windows (ShellApps; its `plate: true` marks an app the rack
// opens itself rather than as a window through the frame's
// toolRunRequested: a plate listed here, or the on-screen keyboard's own
// layer). Only text and functions of a plate's item, so making this makes
// nothing else.
//
// A new plate: see the manual, "Adding a plate".
Singleton {
    id: root

    // every plate, in the order the frame puts them away
    readonly property list<ShellPlate> all: [
        ShellPlate {
            key: "popouts"
            about: "the bar's panels, one at a time (`current`)"
            trays: p => [p.overhangHitbox]
            wantsKeys: p => p.pinned && !p.locked
            dismissable: p => p.pinned && !p.locked
            dismiss: p => p.close()
            clickedAway: p => p.close()
            fullscreenAway: p => p.close(true)
            ipc: "bar"
        },
        ShellPlate {
            key: "dashboard"
            about: "the dashboard, with its terminal and fuel channels' trays"
            trays: p => [p.trayHitbox, p.channelsHitbox]
            wantsKeys: p => p.wantsKeyboard
            dismissable: p => p.isOpen && p.pinned && !p.locked
            dismiss: p => p.close(false)
            clickedAway: p => p.close()
            // (no fullscreenAway: fullscreen turns its `available` off,
            // which puts it away)
            placing: p => p.isOpen ? p.placing : null
            mirror: "ShellState.dashboardOpen"
            ipc: "dashboard"
        },
        ShellPlate {
            key: "launcher"
            about: "the launcher"
            wantsKeys: p => p.wantsKeyboard
            dismissable: p => p.isOpen && !p.locked
            dismiss: p => p.close()
            clickedAway: p => p.close()
            fullscreenAway: p => p.close(true)
            sizing: p => p.isOpen ? p.sizing : null
            placing: p => p.isOpen ? p.placing : null
            mirror: "ShellState.launcherOpen"
            ipc: "launcher"
        },
        ShellPlate {
            key: "controls"
            about: "the control panel"
            wantsKeys: p => p.pinned
            dismissable: p => p.pinned
            dismiss: p => p.close()
            clickedAway: p => p.close()
            fullscreenAway: p => p.close()
            ipc: "controls"
        },
        ShellPlate {
            key: "apps"
            about: "the apparatus rack"
            wantsKeys: p => p.pinned
            dismissable: p => p.pinned && !p.locked
            dismiss: p => p.close()
            clickedAway: p => p.close()
            fullscreenAway: p => p.close(true)
            ipc: "apps"
        },
        ShellPlate {
            key: "emoji"
            about: "the emoji picker"
            wantsKeys: p => p.isOpen
            dismissable: p => p.isOpen
            dismiss: p => p.close()
            clickedAway: p => p.close()
            fullscreenAway: p => p.close()
            sizing: p => p.isOpen ? p.sizing : null
            placing: p => p.isOpen ? p.placing : null
            ipc: "emoji"
        },
        ShellPlate {
            key: "log"
            about: "the event log"
            wantsKeys: p => p.isOpen
            dismissable: p => p.isOpen
            dismiss: p => p.close()
            clickedAway: p => p.close()
            fullscreenAway: p => p.close()
            sizing: p => p.isOpen ? p.sizing : null
            mirror: "Notifs.logOpen"
            ipc: "notifs"
        },
        ShellPlate {
            key: "tools"
            about: "the tool rack"
            wantsKeys: p => p.isOpen
            dismissable: p => p.isOpen
            dismiss: p => p.close()
            clickedAway: p => p.close()
            fullscreenAway: p => p.close()
            ipc: "tools"
        },
        ShellPlate {
            key: "calc"
            about: "the calculator"
            wantsKeys: p => p.wantsKeyboard
            dismissable: p => p.isOpen && !p.locked
            dismiss: p => p.close()
            clickedAway: p => p.close()
            fullscreenAway: p => p.close(true)
            placing: p => p.isOpen ? p.placing : null
            ipc: "calc"
        },
        ShellPlate {
            key: "chrono"
            about: "the timer and stopwatch"
            wantsKeys: p => p.wantsKeyboard
            dismissable: p => p.isOpen && !p.locked
            dismiss: p => p.close()
            clickedAway: p => p.close()
            fullscreenAway: p => p.close(true)
            placing: p => p.isOpen ? p.placing : null
            ipc: "timer"
        },
        ShellPlate {
            key: "checklist"
            about: "the checklist"
            wantsKeys: p => p.wantsKeyboard
            dismissable: p => p.isOpen && !p.locked
            dismiss: p => p.close()
            clickedAway: p => p.close()
            fullscreenAway: p => p.close(true)
            placing: p => p.isOpen ? p.placing : null
            ipc: "checklist"
        },
        ShellPlate {
            key: "handover"
            about: "the shift handover"
            wantsKeys: p => p.wantsKeyboard
            dismissable: p => p.isOpen && !p.locked
            dismiss: p => p.close()
            clickedAway: p => p.close()
            fullscreenAway: p => p.close(true)
            ipc: "handover"
        },
        // (out from under the assistant plate, with its z; `editor bench`
        // brings it out, which is no open)
        ShellPlate {
            key: "bench"
            about: "the editor's bench, beside the assistant plate"
            stacks: false
            wantsKeys: p => p.wantsKeyboard
            // it lets go of the keyboard; unlocked, it goes back in with
            // the plate
            clickedAway: p => p.disengage()
        },
        ShellPlate {
            key: "assistant"
            about: "the assistant plate"
            wantsKeys: p => p.wantsKeyboard
            dismissable: p => p.isOpen && !p.locked
            dismiss: p => p.close()
            clickedAway: p => p.close()
            fullscreenAway: p => p.close(true)
            sizing: p => p.isOpen ? p.sizing : null
            placing: p => p.isOpen ? p.placing : null
            mirror: "Assistant.plateOut"
            ipc: "assistant"
        },
        // (over every plate, out while the pointer or a click holds it:
        // the frame holds its focus grab while it is held)
        ShellPlate {
            key: "bay"
            about: "the service bay's rail"
            stacks: false
            clickedAway: p => p.hide()
            fullscreenAway: p => p.hide()
            ipc: "bay"
        },
        // (they go by themselves)
        ShellPlate {
            key: "levels"
            about: "the level gauges"
            ipc: "osd"
        }
    ]

    // the plates that stack (Stacking), in the same order
    readonly property var stacked: all.filter(p => p.stacks)
}
