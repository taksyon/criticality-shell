// modules/shutter/Shutter.qml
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
//   text     pick, read the text in it (tesseract), and put that on the
//            clipboard; the shot itself is never kept
//
//   crit-shell ipc call screenshot <freeze|screen|window|clip|text|close>
//   crit-shell ipc call screenshot open <file>   any picture, in the preview
//   hl.dsp.global("criticality:screenshot")  (and screenshotScreen,
//   screenshotWindow, screenshotClip, screenshotText)
Scope {
    id: root

    property bool armed: false
    // where the shot goes: "preview", "clip" or "text"
    property string purpose: "preview"
    // "" to pick by hand, or "screen" / "window" to take one at once
    property string auto: ""
    // the shot's pixels are in hand / the flash has played: once both are
    // true the overlay goes
    property bool grabbed: false
    property bool flashed: false
    readonly property bool shooting: saver.busy || grabbed
    // the darkroom (Preview), for the rig's probe
    readonly property alias preview: preview

    // the shot in flight: whether it went straight to the directory, and
    // the screen it came from (the preview opens there)
    property bool keptNow: false
    property var fromScreen: null

    function arm(purpose: string, auto: string): void {
        if (armed)
            return;
        // A preview on show stays, and is in the frozen copy like any
        // window, so it can be photographed itself. A shot that opens the
        // preview takes its place then (Preview.open closes the old one);
        // one for the clipboard or for text leaves it as it is.
        root.purpose = purpose;
        root.auto = auto;
        grabbed = flashed = false;
        Sounds.play("freeze");
        // window rectangles for snapping come from lastIpcObject
        if (Hypr.available)
            Hyprland.refreshToplevels();
        armed = true;
    }

    function disarm(): void {
        armed = false;
    }

    // put away by hand, with nothing taken
    function cancel(): void {
        Sounds.play("dismiss");
        disarm();
    }

    // a second press of the same shortcut puts the shutter away
    function toggle(purpose: string, auto: string): void {
        if (armed)
            cancel();
        else
            arm(purpose, auto);
    }

    // item: a frozen ScreencopyView; rect in its coordinates
    function shoot(item: Item, size: size, rect: rect, screen: var): bool {
        if (shooting)
            return false;
        keptNow = Config.screenshot.autoSave && purpose !== "text";
        fromScreen = screen;
        const path = keptNow ? saver.newPath(Config.screenshot.directory) : saver.scratchPath();
        Sounds.play("shutter");
        return saver.save(item, size, rect, path);
    }

    function copy(path: string, thenDiscard: bool): void {
        // Also to the primary selection, which is what a middle click (a
        // three-finger tap) pastes; that one may fail (Hyprland's
        // misc:middle_click_paste off). wl-copy reads the whole file before
        // it forks, so the rm can go after
        Quickshell.execDetached(["sh", "-c", "wl-copy --type image/png < \"$1\" || exit; wl-copy --primary --type image/png < \"$1\"; [ \"$2\" = 1 ] && rm -f -- \"$1\"", "sh", path, thenDiscard ? "1" : "0"]);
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
            if (root.purpose === "text") {
                reader.read(path);
            } else if (root.purpose === "clip") {
                root.copy(path, !root.keptNow);
                // no-op without a notification daemon
                Quickshell.execDetached(["notify-send", "-a", "Criticality", ...(root.keptNow ? ["-i", path] : []), "Exposure on the clipboard", root.keptNow ? path : "Not saved to disk"]);
            } else {
                preview.open(path, root.keptNow, root.fromScreen);
            }
        }
        onFailed: error => {
            Logger.warn("screenshot", "not taken: " + error);
            root.disarm();
        }
    }

    // the text grab: tesseract reads the shot, which is then thrown away
    Process {
        id: reader

        property string file

        function read(path: string): void {
            file = path;
            const langs = Config.screenshot.textLanguages || "eng";
            command = ["sh", "-c", 'command -v tesseract >/dev/null || exit 127; tesseract "$1" stdout -l "$2" 2>/dev/null; s=$?; rm -f -- "$1"; exit $s', "sh", path, langs];
            running = true;
        }

        stdout: StdioCollector {
            id: readText
        }
        onExited: code => {
            const text = readText.text.replace(/\f/g, "").replace(/[ \t]+\n/g, "\n").replace(/\n{3,}/g, "\n\n").trim();
            if (code === 127) {
                Toasts.show("TEXT GRAB", "tesseract isn't installed", "document_scanner", "error", -1);
            } else if (code !== 0) {
                Toasts.show("TEXT GRAB", "tesseract failed (exit " + code + "); check screenshot.textLanguages", "document_scanner", "error", -1);
            } else if (!text) {
                Toasts.show("TEXT GRAB", "No text found in that region", "document_scanner", "warn", -1);
            } else {
                Quickshell.execDetached(["wl-copy", "--", text]);
                const flat = text.replace(/\s+/g, " ");
                Toasts.show("TEXT ON THE CLIPBOARD", flat.length > 90 ? flat.slice(0, 89) + "…" : flat, "document_scanner", "ok", -1);
            }
        }
    }

    // the tool rack (modules/tools) asks for shots this way
    Connections {
        target: ShellState

        // (not the preview: it is a window, closed as one, and may be on
        // another workspace than the window being closed)
        function onDismissRequested(): void {
            if (!root.armed)
                return;
            root.disarm();
            ShellState.dismissed++;
        }

        function onScreenshotRequested(purpose: string, auto: string): void {
            root.arm(purpose, auto);
        }

        function onDarkroomRequested(file: string): void {
            root.disarm();
            preview.open(file, true, null);
        }
    }

    Preview {
        id: preview

        shutter: root
    }

    IpcHandler {
        target: "screenshot"

        // freeze the screen and pick a region or a window; then the preview
        function freeze(): void {
            root.arm("preview", "");
        }

        // the focused screen, then the preview
        function screen(): void {
            root.arm("preview", "screen");
        }

        // the active window, then the preview
        function window(): void {
            root.arm("preview", "window");
        }

        // pick, straight to the clipboard
        function clip(): void {
            root.arm("clip", "");
        }

        // pick, and read the text in it (OCR)
        function text(): void {
            root.arm("text", "");
        }

        // put the picker and the preview away
        function close(): void {
            root.disarm();
            preview.close();
        }

        // hold a picture file up in the preview, to mark it up; the file is
        // left where it is
        function open(file: string): void {
            root.disarm();
            preview.open(file, true, null);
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

    GlobalShortcut {
        appid: "criticality"
        name: "screenshotText"
        description: "Freeze the screen and copy the text in a region (OCR)"
        onPressed: root.toggle("text", "")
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
