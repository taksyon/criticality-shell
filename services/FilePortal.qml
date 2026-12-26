// services/FilePortal.qml
pragma Singleton

import QtQuick
import Quickshell
import qs.config
import Criticality

// Other applications' open and save dialogs in the shell's file picker
// (files.portal, off by default): the backend of xdg-desktop-portal's file
// chooser, which asks here once portals.conf names it. The calls and their
// answers are the plugin's (FileChooserPortal); this puts each to FilePicker
// and hands back what was picked. With the shell away, or this off, D-Bus
// starts helper/crit-portal.cpp instead, which passes the calls on to
// another backend.
Singleton {
    id: root

    // read once in shell.qml, so that it is there from the start
    readonly property bool serving: portal.serving
    // the requests out: { handle: FilePicker's ticket }
    property var tickets: ({})

    function ask(handle: string, call: string, what: var): void {
        // (what an application is called, where it says who it is: one that
        // isn't sandboxed often doesn't)
        const name = what.app !== "" ? DesktopEntries.heuristicLookup(what.app)?.name || what.app : "";
        const files = what.files ?? [];
        tickets[handle] = FilePicker.ask(Object.assign({}, what, {
            caller: "portal:" + what.app,
            // every request stands by itself: two windows of one application
            // may ask at once
            several: true,
            strict: true,
            about: files.length > 0 ? (name || "An application") + " saves " + files.length + (files.length === 1 ? " file" : " files") + " in it: " + files.slice(0, 4).join(", ") + (files.length > 4 ? "…" : "") : name !== "" ? "Asked for by " + name : "Asked for by an application"
        }), answer => {
            delete tickets[handle];
            portal.answer(handle, answer);
        });
    }

    FileChooserPortal {
        id: portal

        enabled: Config.files.portal
        onAsked: (handle, call, what) => root.ask(handle, call, what)
        onClosed: handle => {
            if (root.tickets[handle])
                FilePicker.cancel(root.tickets[handle]);
        }
    }
}
