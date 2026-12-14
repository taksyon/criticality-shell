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
// cut from the frozen copy and, by default, opened in the preview (Preview),
// where it can be copied, saved or edited. It isn't written to disk unless
// you save it there, or turn on screenshot.autoSave.
//
//   freeze   pick a region / window / screen, then the preview
//   screen   the focused screen at once, then the preview
//   window   the active window at once, then the preview
//   clip     pick, and straight to the clipboard; no preview
//
//   crit-shell ipc call screenshot <freeze|screen|window|clip|close>
//   hl.dsp.global("criticality:screenshot")  (and screenshotScreen,
//   screenshotWindow, screenshotClip)
Scope {
    id: root

    property bool armed: false
    // where the shot goes: "preview" or "clip"
    property string purpose: "preview"
    // "" to pick by hand, or "screen" / "window" to take one at once
    property string auto: ""
    // the shot's pixels are in hand / the flash has played: once both are
    // true the overlay goes
    property bool grabbed: false
    property bool flashed: false
    readonly property bool shooting: saver.busy || grabbed

    // the shot in flight: whether it went straight to the directory, and
    // the screen it came from (the preview opens there)
    property bool keptNow: false
    property var fromScreen: null

    function arm(purpose: string, auto: string): void {
        if (armed)
            return;
        // a new shot replaces the one being previewed (and the preview
        // mustn't be in the frozen copy)
        preview.close();
        root.purpose = purpose;
        root.auto = auto;
        grabbed = flashed = false;
        // window rectangles for snapping come from lastIpcObject
        if (Hypr.available)
            Hyprland.refreshToplevels();
        armed = true;
    }

    function disarm(): void {
        armed = false;
    }

    // a second press of the same shortcut puts the shutter away
    function toggle(purpose: string, auto: string): void {
        if (armed)
            disarm();
        else
            arm(purpose, auto);
    }

    // item: a frozen ScreencopyView; rect in its coordinates
    function shoot(item: Item, size: size, rect: rect, screen: var): bool {
        if (shooting)
            return false;
        keptNow = Config.screenshot.autoSave;
        fromScreen = screen;
        const path = keptNow ? saver.newPath(Config.screenshot.directory) : saver.scratchPath();
        return saver.save(item, size, rect, path);
    }

    function copy(path: string, thenDiscard: bool): void {
        // wl-copy reads the whole file before it forks, so it can go after
        Quickshell.execDetached(["sh", "-c", "wl-copy --type image/png < \"$1\" && [ \"$2\" = 1 ] && rm -f -- \"$1\"", "sh", path, thenDiscard ? "1" : "0"]);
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
            if (root.purpose === "clip") {
                root.copy(path, !root.keptNow);
                // no-op without a notification daemon
                Quickshell.execDetached(["notify-send", "-a", "Criticality", ...(root.keptNow ? ["-i", path] : []), "Exposure on the clipboard", root.keptNow ? path : "Not saved to disk"]);
            } else {
                preview.open(path, root.keptNow, root.fromScreen);
            }
        }
        onFailed: error => {
            console.warn("Screenshot not taken:", error);
            root.disarm();
        }
    }

    Preview {
        id: preview

        shutter: root
    }

    IpcHandler {
        target: "screenshot"

        function freeze(): void {
            root.arm("preview", "");
        }

        function screen(): void {
            root.arm("preview", "screen");
        }

        function window(): void {
            root.arm("preview", "window");
        }

        function clip(): void {
            root.arm("clip", "");
        }

        function close(): void {
            root.disarm();
            preview.close();
        }
    }

    GlobalShortcut {
        appid: "criticality"
        name: "screenshot"
        description: "Freeze the screen and take a screenshot into the preview"
        onPressed: root.toggle("preview", "")
    }

    GlobalShortcut {
        appid: "criticality"
        name: "screenshotScreen"
        description: "Screenshot the focused screen into the preview"
        onPressed: root.toggle("preview", "screen")
    }

    GlobalShortcut {
        appid: "criticality"
        name: "screenshotWindow"
        description: "Screenshot the active window into the preview"
        onPressed: root.toggle("preview", "window")
    }

    GlobalShortcut {
        appid: "criticality"
        name: "screenshotClip"
        description: "Freeze the screen and copy a screenshot to the clipboard"
        onPressed: root.toggle("clip", "")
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
