// services/Links.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Criticality
import qs.config

// Every web link the shell opens, wherever it was clicked: in the default
// browser (xdg-open), or in the link window (links.open), a small portrait
// Firefox beside the one you use. Ctrl held on the click goes the other way.
//
// The link window is the installed Firefox, kept safe by its own updates,
// on a profile of its own in the shell's state directory: it knows none of
// your logins, and your Firefox, running or not, never hears of it. Firefox
// finds a running one of itself by the profile's path, so the next link
// goes to the same window as a new tab. Hyprland knows the window by its
// app id (Hypr.linksLua, hypr/criticality.lua). No user agent is made up:
// a page is laid out for a phone because the window is that narrow.
//
// What reaches a browser is one argument that begins with http:// or
// https:// (WebLink), in an argument list, never in a line for a shell.
//   crit-shell ipc call links open URL | other URL
// An app in a process of its own has apps/common/Links.qml in this one's
// place, which hands the link here.
Singleton {
    id: root

    // links go to the link window
    readonly property bool inWindow: Config.links.open === "window"
    // the program it is (a check gives the name of one that is not there)
    property string firefox: "firefox"
    readonly property string profile: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality/links/firefox"

    // a web address, as a click on one tells it from a path or a mailto:
    function web(url: string): bool {
        return /^\s*https?:/i.test(url);
    }

    // a link clicked: where links.open says, the other way with Ctrl
    function follow(url: string): void {
        open(url, WebLink.turned());
    }

    // the same, `other` for the other way. What came of it: "window",
    // "browser", or "refused" for what is no web address.
    function open(url: string, other = false): string {
        const to = WebLink.clean(url);
        if (to === "") {
            Logger.warn("links", `link not opened: ${String(url).slice(0, 200)}`);
            return "refused";
        }
        if (inWindow === (other === true)) {
            browse(to);
            return "browser";
        }
        waiting = waiting.concat([to]);
        if (!ready.running)
            ready.running = true;
        return "window";
    }

    function browse(to: string): void {
        Quickshell.execDetached(["xdg-open", to]);
    }

    // the links for the window, until its profile is in order
    property var waiting: []
    // there is no Firefox: said once
    property bool said: false

    // The scheme on, for the window's frame (assets/links/userChrome.css is
    // drawn in these alone) and for the pages that have a dark and a light
    // dress. Written with the profile at each link; Firefox reads it as it
    // starts, so an open window keeps the colours it opened in.
    readonly property string colours: {
        const roles = {
            frame: Colours.crust,
            bar: Colours.base,
            field: Colours.surface0,
            raised: Colours.surface1,
            edge: Colours.surface2,
            text: Colours.text,
            bright: Colours.bright,
            label: Colours.label,
            coolant: Colours.coolant
        };
        // (whole colours: a scheme file may give one an alpha)
        const hex = c => String(Qt.rgba(c.r, c.g, c.b, 1));
        return `/* the shell's scheme, written by services/Links.qml */\n:root {\n  color-scheme: ${Colours.isLight ? "light" : "dark"} !important;\n${Object.keys(roles).map(k => `  --crit-${k}: ${hex(roles[k])};\n`).join("")}}\n`;
    }

    // The profile made ready, for you alone to read, each time: the shell's
    // settings for it (assets/links) may be newer than the ones there. The
    // running Firefox reads them as it next starts.
    // A Firefox forgets as its window is closed. One that was ended with it
    // open (a logout, a shutdown, a crash) would forget at its next start,
    // but only while the link loads, which would still be given the old
    // cookies: so they go here first, if its prefs.js says that is owed and
    // no Firefox runs on the profile. (Its `lock` names one by its pid,
    // which after a reboot may be some other program's: it is Firefox if it
    // was started with this path, or, one that restarted itself, if it has
    // the profile's lock file open.)
    Process {
        id: ready

        command: ["sh", "-c", 'command -v "$1" >/dev/null || exit 127; umask 077; pid=$(readlink "$2/lock" 2>/dev/null | sed "s/.*+//"); held=; if [ -n "$pid" ]; then grep -qaF -- "$2" "/proc/$pid/cmdline" 2>/dev/null && held=1; for f in "/proc/$pid/fd/"*; do [ "$f" -ef "$2/.parentlock" ] && held=1; done; fi; if [ -z "$held" ] && grep -q "sanitize\\.pending.*shutdown" "$2/prefs.js" 2>/dev/null; then rm -rf "$2"/cookies.sqlite* "$2"/storage/default/http*; fi; mkdir -p "$2/chrome" && chmod 700 "$2" && install -m 600 "$3/user.js" "$2/user.js" && printf "\\n// the scheme on is a dark one (0) or a light one (1), whatever a theme put into every profile says\\nuser_pref(\\\"layout.css.prefers-color-scheme.content-override\\\", %s);\\n" "$5" >>"$2/user.js" && install -m 600 "$3/userChrome.css" "$3/userContent.css" "$2/chrome/" && printf %s "$4" >"$2/chrome/colours.css"', "links", root.firefox, root.profile, Quickshell.shellPath("assets/links"), root.colours, Colours.isLight ? "1" : "0"]
        // (one more clicked as the last was being seen to)
        onRunningChanged: if (!running && root.waiting.length > 0)
            Qt.callLater(() => running = running || root.waiting.length > 0)
        onExited: code => {
            const all = root.waiting;
            root.waiting = [];
            if (all.length === 0)
                return;
            if (code === 0) {
                root.front();
                for (const to of all)
                    Quickshell.execDetached([...Config.launcher.prefix, root.firefox, "--profile", root.profile, "--name", Hypr.linksClass, to]);
                return;
            }
            Logger.warn("links", code === 127 ? "no firefox on PATH: links go to the default browser" : `the link window's profile could not be made (${code}): ${root.profile}`);
            if (!root.said) {
                root.said = true;
                Toasts.show(code === 127 ? "No Firefox" : "No link window", (code === 127 ? "The link window is a Firefox, and there is none here." : "Its profile could not be written: the shell's log says more.") + " Links open in the default browser.", "public_off", "warn", -1);
            }
            for (const to of all)
                root.browse(to);
        }
    }

    // The window, open already, comes to the workspace in front of you and
    // to the top; a new one opens there by itself.
    function front(): void {
        if (!Hypr.available)
            return;
        const t = Hyprland.toplevels.values.find(w => w.lastIpcObject?.class === Hypr.linksClass && !/^Picture.in.[Pp]icture$/.test(w.title));
        if (!t)
            return;
        const here = Hypr.targetWorkspace();
        if (here && t.workspace && t.workspace.name !== here.name)
            Hypr.bringWindow(t, here, false);
        else
            Hypr.frontWindow(t, false);
    }

    IpcHandler {
        target: "links"

        // <URL> a web link, as a click on one opens it (links.open)
        function open(url: string): string {
            return root.open(url, false);
        }
        // <URL> the other way: the link window or the default browser
        function other(url: string): string {
            return root.open(url, true);
        }
    }
}
