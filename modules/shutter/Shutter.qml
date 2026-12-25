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
//   share    a screen-share request from the portal (share()): pick a
//            screen, a window or a region for the app, nothing is shot
//   text     pick, read the text in it (tesseract), and put that on the
//            clipboard; the shot itself is never kept
//
//   crit-shell ipc call screenshot <freeze|screen|window|clip|text|close>
//   crit-shell ipc call screenshot open <file>   any picture, in the preview
//   crit-shell ipc call share pick <reply> <windows> <remember>   the portal's
//   picker (hypr/share-picker.sh, set as xdph's custom_picker_binary)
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

    // A screen-share request in hand (purpose "share"): the file the
    // answer goes to (hypr/share-picker.sh waits on it and prints it for
    // xdg-desktop-portal-hyprland), the windows the portal offers, a list
    // of {handle, cls, title, address}, and whether the app may keep the
    // choice for next time (xdph's restore token, the "r" flag).
    property string shareReply: ""
    property var shareWindows: []
    property bool shareRemember: false
    readonly property bool sharing: armed && purpose === "share"
    // the focused screen's list of what can be shared, for the rig's probe
    property Item sheet: null

    // XDPH_WINDOW_SHARING_LIST as xdph 1.5.0 writes it: one window after
    // another, each "<handle>[HC>]<class>[HT>]<title>[HE>]<address>[HA>]",
    // the address being Hyprland's, in decimal
    function parseShareList(list: string): var {
        const out = [];
        for (const entry of list.split("[HA>]")) {
            const c = entry.indexOf("[HC>]"), t = entry.indexOf("[HT>]"), e = entry.indexOf("[HE>]");
            if (c < 0 || t < c || e < t)
                continue;
            const handle = entry.slice(0, c).trim();
            const raw = entry.slice(e + 5).trim();
            const n = raw.startsWith("0x") ? parseInt(raw, 16) : Number(raw);
            out.push({
                handle: handle,
                cls: entry.slice(c + 5, t),
                title: entry.slice(t + 5, e),
                // as Hyprland's IPC writes it ("0x55d0c3a1b2c0"); an address
                // past 2^53 loses its last digits and is matched by name
                address: Number.isSafeInteger(n) ? "0x" + n.toString(16) : ""
            });
        }
        return out;
    }

    // a share request from the portal; "busy" while one is still open
    function share(reply: string, list: string, remember: bool): string {
        if (shareReply !== "")
            return "busy";
        // a screenshot being picked gives way to it
        if (armed)
            disarm();
        shareWindows = parseShareList(list);
        shareRemember = remember;
        shareReply = reply;
        arm("share", "");
        return "ok";
    }

    // The answer, in the form xdph reads from its picker: "[SELECTION]",
    // the flags ("r": keep it), "/", then screen:<output>, window:<handle>
    // or region:<output>@<x>,<y>,<w>,<h>. "" refuses the share. Written
    // whole and then moved, so the helper never reads half of it.
    function reply(selection: string): void {
        const path = shareReply;
        if (!path)
            return;
        shareReply = "";
        shareWindows = [];
        const text = selection ? "[SELECTION]" + (shareRemember ? "r" : "") + "/" + selection : "";
        Quickshell.execDetached(["sh", "-c", 'printf "%s\\n" "$2" > "$1.part" && mv -f -- "$1.part" "$1"', "sh", path, text]);
    }

    function answer(selection: string): void {
        reply(selection);
        disarm();
    }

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
        // put away unanswered: the share is refused
        reply("");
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

    IpcHandler {
        target: "share"

        // the screen-share portal's picker: the shutter in share mode asks
        // what an app may see, and writes xdph's answer to the file reply;
        // windows is XDPH_WINDOW_SHARING_LIST, remember the "remember this
        // choice" switch to start with. Says ok, or busy. Run by
        // hypr/share-picker.sh, not by hand
        function pick(reply: string, windows: string, remember: bool): string {
            return root.share(reply, windows, remember);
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
