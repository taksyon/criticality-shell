// apps/common/Links.qml
pragma Singleton

import QtQuick
import Quickshell
import Criticality

// Web links clicked in an app process, in place of services/Links.qml:
// handed to the core, which alone has the link window and its profile.
Singleton {
    function web(url: string): bool {
        return /^\s*https?:/i.test(url);
    }
    function follow(url: string): void {
        open(url, WebLink.turned());
    }
    // (only what a browser would be given goes at all, so a "link" of a
    // megabyte is no message)
    function open(url: string, other = false): string {
        const to = WebLink.clean(url);
        if (to === "") {
            Logger.warn("links", `link not opened: ${String(url).slice(0, 200)}`);
            return "refused";
        }
        CoreLink.tell("link", {
            url: to,
            other: other === true
        });
        return "";
    }
}
