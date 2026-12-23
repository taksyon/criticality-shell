// services/Notifs.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import qs.config

// The notification daemon (org.freedesktop.Notifications) and its records.
// Every notification goes in the event log, newest first; it also pops up
// for notifications.timeout ms (or as long as the app asks), unless the log
// is silenced, though critical ones always come through and stay until
// dismissed. Hovering a popup holds it. Only one daemon can run: with another
// (Caelestia, mako, dunst) already up, this one stands aside, and turning
// notifications.enabled off leaves it to them.
//   criticality-shell ipc call notifs toggle | open | close | clear | silence
Singleton {
    id: root

    // Entry objects, newest first
    property var list: []
    // those popping up, newest first (the first notifications.maxPopups show)
    readonly property var popups: list.filter(e => e.popup).slice(0, Math.max(1, Config.notifications.maxPopups))
    readonly property int unread: list.filter(e => !e.read).length
    // an unread critical one: the bar lamp flashes for it
    readonly property bool alarm: list.some(e => !e.read && e.critical)
    // popups held back (critical ones still come); kept across restarts
    property bool silenced: false
    // the log is open somewhere: nothing pops up, it's all in there
    property bool logOpen: false
    readonly property bool serving: Config.notifications.enabled

    // One swipe, one notification: once a swipe has sent one away, the rest
    // of it (the fingers still moving, the touchpad's coasting) is spent,
    // so the one that moves up under the pointer doesn't follow. A new
    // swipe counts once the scrolling has rested. Shared by the bar's
    // popout, the log and the popups.
    property bool swipeSpent: false

    // a swipe sent one away
    function swipeDone(): void {
        swipeSpent = true;
        swipeRest.restart();
    }

    // more scrolling arrived: true if it belongs to a spent swipe
    function swipeIsSpent(): bool {
        if (swipeSpent)
            swipeRest.restart();
        return swipeSpent;
    }

    Timer {
        id: swipeRest

        interval: 260
        onTriggered: root.swipeSpent = false
    }

    function dismiss(e: QtObject): void {
        if (!e)
            return;
        list = list.filter(x => x !== e);
        e.notification?.dismiss();
        e.destroy(1000);
    }

    function clear(): void {
        const all = list;
        list = [];
        for (const e of all) {
            e.notification?.dismiss();
            e.destroy(1000);
        }
    }

    function markRead(): void {
        for (const e of list)
            e.read = true;
    }

    function setSilenced(on: bool): void {
        silenced = on;
        if (on)
            for (const e of list)
                if (!e.critical)
                    e.popup = false;
        store.setText(JSON.stringify({
            silenced: silenced
        }));
    }

    // an app icon or image as something an Image can load
    function iconSource(icon: string): string {
        if (!icon)
            return "";
        if (icon.startsWith("/"))
            return "file://" + icon;
        // a file, or a picture Quickshell holds; never one off the network,
        // which would let whatever sent the notification have this machine
        // call out
        if (icon.includes("://"))
            return /^(file|image|qrc):/i.test(icon) ? icon : "";
        return Quickshell.iconPath(icon, true);
    }

    // a notification's body as the card shows it: its markup less any
    // pictures, which a Text would go and fetch
    function bodyText(body: string): string {
        return (body || "").replace(/<\s*img\b[^>]*>/gi, "");
    }

    // a link in a notification is opened only if it is one of these
    function openLink(link: string): void {
        if (/^(https?|mailto):/i.test(link))
            Qt.openUrlExternally(link);
        else
            Logger.warn("notifs", `link not opened: ${link}`);
    }

    function add(n: Notification): void {
        n.tracked = true;
        const e = entryComponent.createObject(root, {
            notification: n
        });
        let next = [e, ...list];
        const max = Math.max(1, Config.notifications.history);
        while (next.length > max) {
            const old = next.pop();
            old.notification?.dismiss();
            old.destroy(1000);
        }
        list = next;
        // held popups are quiet too, but for a critical one
        if (!silenced || e.critical)
            Sounds.play("notify");
    }

    onLogOpenChanged: if (logOpen) {
        for (const e of list)
            e.popup = false;
        markRead();
    }

    LazyLoader {
        active: root.serving

        NotificationServer {
            keepOnReload: true
            persistenceSupported: true
            bodySupported: true
            bodyMarkupSupported: true
            bodyHyperlinksSupported: true
            actionsSupported: true
            actionIconsSupported: false
            imageSupported: true

            onNotification: n => root.add(n)

            Component.onCompleted: {
                // after a reload, pick the ones still open back up
                for (const n of trackedNotifications.values)
                    if (!root.list.some(e => e.notification === n))
                        root.add(n);
            }
        }
    }

    Component {
        id: entryComponent

        QtObject {
            id: entry

            property Notification notification
            // copied, so the log keeps them once the app has closed it
            property string appName: ""
            property string appIcon: ""
            property string summary: ""
            property string body: ""
            property string image: ""
            property bool critical: false
            property bool low: false
            property var actions: []
            property bool fleeting: false
            property real time: Date.now()
            property bool read: false
            property bool popup: false
            // the pointer is on it: it stays
            property bool held: false
            readonly property int timeout: {
                const t = notification?.expireTimeout ?? -1;
                return t > 0 ? t : Math.max(1000, Config.notifications.timeout);
            }
            // 1 .. 0 as its popup runs out (for the popup's rod)
            property real left: 1

            function update(): void {
                const n = notification;
                if (!n)
                    return;
                appName = n.appName || "";
                appIcon = n.appIcon || desktopIcon(n.desktopEntry);
                summary = n.summary || "";
                body = n.body || "";
                image = n.image || "";
                critical = n.urgency === NotificationUrgency.Critical;
                low = n.urgency === NotificationUrgency.Low;
                actions = [...(n.actions ?? [])].filter(a => a.identifier !== "default");
                fleeting = n.transient;
            }
            function desktopIcon(id: string): string {
                if (!id)
                    return "";
                return DesktopEntries.byId(id)?.icon ?? "";
            }
            // the default action (clicking the notification), if it has one
            function activate(): void {
                const a = [...(notification?.actions ?? [])].find(a => a.identifier === "default");
                if (a)
                    a.invoke();
                if (!notification?.resident)
                    root.dismiss(entry);
            }
            function invoke(a: var): void {
                a.invoke();
                if (!notification?.resident)
                    root.dismiss(entry);
            }

            Component.onCompleted: {
                update();
                read = root.logOpen;
                popup = !root.logOpen && (critical || !root.silenced);
            }

            // an app replacing its notification pops it up again
            property Connections watch: Connections {
                target: entry.notification

                function onSummaryChanged(): void {
                    entry.refresh();
                }
                function onBodyChanged(): void {
                    entry.refresh();
                }
                function onClosed(reason): void {
                    // closed by the app: it goes from the screen, not the log
                    entry.popup = false;
                    entry.actions = [];
                    entry.notification = null;
                    if (entry.fleeting)
                        root.dismiss(entry);
                }
            }

            function refresh(): void {
                update();
                time = Date.now();
                left = 1;
                read = root.logOpen;
                popup = !root.logOpen && (critical || !root.silenced);
            }

            // counts the popup down; critical ones don't run out
            property Timer clock: Timer {
                running: entry.popup && !entry.critical && !entry.held
                interval: 100
                repeat: true
                onTriggered: {
                    entry.left = Math.max(0, entry.left - interval / entry.timeout);
                    if (entry.left <= 0) {
                        entry.popup = false;
                        // a transient one isn't kept
                        if (entry.fleeting)
                            root.dismiss(entry);
                    }
                }
            }
        }
    }

    FileView {
        id: store

        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality/notifications.json"
        printErrors: false
        onLoaded: {
            try {
                root.silenced = !!JSON.parse(text())?.silenced;
            } catch (err) {}
        }
    }

    IpcHandler {
        target: "notifs"

        // the event log
        function toggle(): void {
            ShellState.logRequested(true);
        }
        function open(): void {
            ShellState.logRequested(false);
        }
        function close(): void {
            ShellState.logCloseRequested();
        }
        // dismiss every notification
        function clear(): void {
            root.clear();
        }
        // hold popups, or let them through again
        function silence(): void {
            root.setSilenced(!root.silenced);
        }
    }
}
