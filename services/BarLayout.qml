// services/BarLayout.qml
pragma Singleton

import QtQuick
import Quickshell
import qs.config

// What stands on each screen's bar, and the bar's settings changed from the
// bar itself (the EDIT BAR page of its menu, modules/popouts/BarEdit.qml,
// and an entry dragged along the bar while that page is up). A screen
// named in bar.screens with a list of its own shows that one; every other
// screen shows bar.entries.
Singleton {
    id: root

    // the screen whose bar is being edited (the page is up there), or ""
    property string editing: ""

    // the screen has a list of its own
    function own(screen: string): bool {
        return Array.isArray(Config.bar.screens?.[screen]?.entries);
    }
    // what its bar holds, as written (Bar.qml's `shown` is what is drawn)
    function entries(screen: string): var {
        return Array.from(own(screen) ? Config.bar.screens[screen].entries : Config.bar.entries);
    }

    // one key under `bar`, on the bar at once and into the file
    function put(key: string, value: var): void {
        const path = key.split(".");
        let at = Config.bar;
        for (const part of path.slice(0, -1))
            at = at[part];
        at[path[path.length - 1]] = value;
        // (a write that fails is said by ShellJson, in a toast of its own)
        ShellJson.put("bar." + key, value);
    }

    // the list the screen shows: its own where it has one, else everyone's
    function setEntries(screen: string, list: var): void {
        if (!own(screen)) {
            put("entries", list);
            return;
        }
        const all = Object.assign({}, Config.bar.screens);
        all[screen] = Object.assign({}, all[screen], {
            entries: list
        });
        put("screens", all);
    }
    // A list of its own for the screen, begun as a copy of what it shows
    // now; or that list dropped, and bar.entries again.
    function setOwn(screen: string, on: bool): void {
        if (screen === "" || on === own(screen))
            return;
        const all = Object.assign({}, Config.bar.screens);
        if (on) {
            all[screen] = Object.assign({}, all[screen], {
                entries: entries(screen)
            });
        } else {
            const rest = Object.assign({}, all[screen]);
            delete rest.entries;
            if (Object.keys(rest).length > 0)
                all[screen] = rest;
            else
                delete all[screen];
        }
        put("screens", all);
    }
}
