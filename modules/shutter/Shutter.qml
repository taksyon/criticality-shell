pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Criticality
import qs.config
import qs.services

// Freeze-frame screenshots. Arming the shutter copies every screen once and
// lays the copies over everything, so what you were looking at holds still
// (a menu, a tooltip, a frame of video) while you pick what to keep: drag
// out a region, click a window, or Enter for the whole screen. The shot is
// cut from the frozen copy, saved, and put on the clipboard.
//   crit-shell ipc call screenshot freeze    (or close)
//   hl.dsp.global("criticality:screenshot")
Scope {
    id: root

    property bool armed: false
    // the shot's pixels are in hand / the flash has played: once both are
    // true the overlay goes
    property bool grabbed: false
    property bool flashed: false
    readonly property bool shooting: saver.busy || grabbed

    function arm(): void {
        if (armed)
            return;
        grabbed = flashed = false;
        // window rectangles for snapping come from lastIpcObject
        if (Hypr.available)
            Hyprland.refreshToplevels();
        armed = true;
    }

    function disarm(): void {
        armed = false;
    }

    // item: a frozen ScreencopyView; rect in its coordinates
    function shoot(item: Item, size: size, rect: rect): bool {
        if (shooting)
            return false;
        const path = saver.newPath(Config.screenshot.directory);
        return saver.save(item, size, rect, path);
    }

    function settle(): void {
        if (grabbed && flashed)
            disarm();
    }

    onGrabbedChanged: settle()
    onFlashedChanged: settle()

    Snapshot {
        id: saver

        onGrabbed: root.grabbed = true
        onSaved: path => {
            if (Config.screenshot.clipboard)
                Quickshell.execDetached(["sh", "-c", "wl-copy --type image/png < \"$1\"", "sh", path]);
            // no-op without a notification daemon
            Quickshell.execDetached(["notify-send", "-a", "Criticality", "-i", path, "Exposure recorded", path]);
            if (Config.screenshot.editor.length > 0)
                Quickshell.execDetached([...Config.screenshot.editor, path]);
        }
        onFailed: error => {
            console.warn("Screenshot not saved:", error);
            root.disarm();
        }
    }

    IpcHandler {
        target: "screenshot"

        function freeze(): void {
            root.arm();
        }

        function close(): void {
            root.disarm();
        }
    }

    // bind with hl.dsp.global("criticality:screenshot"); pressed again, it
    // puts the shutter away
    GlobalShortcut {
        appid: "criticality"
        name: "screenshot"
        description: "Freeze the screen and take a screenshot"
        onPressed: root.armed ? root.disarm() : root.arm()
    }

    LazyLoader {
        active: root.armed

        Scope {
            Variants {
                model: Quickshell.screens

                Exposure {
                    shutter: root
                }
            }
        }
    }
}
