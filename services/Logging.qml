// services/Logging.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Criticality
import qs.config

// Feeds the shell's log (Criticality's Logger: the file, the heartbeat, the
// watchdog and every Qt message are its part) with the settings and the
// events worth having on record:
//   info   screens coming and going, sleep and wake, logind's lock and
//          unlock, Hyprland reloading its config or (un)plugging monitors
//   debug  "action": each panel, drawer or tool asked for (IPC, shortcuts)
//          "hypr": every Hyprland event
//
//   crit-shell ipc call log tail 40        the last lines written
//   crit-shell ipc call log mark "text"    a line of your own, to find later
//   crit-shell ipc call log level debug    until the config says otherwise
//   crit-shell ipc call log path
Singleton {
    id: root

    readonly property bool armed: Logger.started

    function describeScreens(): string {
        return Quickshell.screens.map(s => `${s.name} ${s.width}x${s.height}@${s.devicePixelRatio}`).join(", ") || "none";
    }

    Binding {
        target: Logger
        property: "enabled"
        value: Config.logging.enabled
    }
    Binding {
        target: Logger
        property: "level"
        value: Config.logging.level
    }
    Binding {
        target: Logger
        property: "debugCategories"
        value: Config.logging.debugCategories
    }
    Binding {
        target: Logger
        property: "maxSizeKb"
        value: Config.logging.maxSizeKb
    }
    Binding {
        target: Logger
        property: "keep"
        value: Config.logging.keep
    }
    Binding {
        target: Logger
        property: "heartbeat"
        value: Config.logging.heartbeat
    }
    Binding {
        target: Logger
        property: "stallSeconds"
        value: Config.logging.stallSeconds
    }

    // once the bindings above are in
    Component.onCompleted: Qt.callLater(() => {
        Logger.start();
        Logger.info("shell", "screens: " + root.describeScreens() + (Hypr.available ? "" : "; not under Hyprland"));
    })

    Connections {
        target: Quickshell

        function onScreensChanged(): void {
            Logger.info("shell", "screens: " + root.describeScreens());
        }
    }

    // logind: sleep, wake, lock and unlock requests (the lock screen acts on
    // them; this one only listens)
    LogindSession {
        onPrepareForSleep: sleeping => Logger.info("session", sleeping ? "going to sleep" : "woke up")
        onLockRequested: Logger.info("session", "logind asks to lock")
        onUnlockRequested: Logger.info("session", "logind asks to unlock")
    }

    Connections {
        target: Hypr.available ? Hyprland : null

        function onRawEvent(event: HyprlandEvent): void {
            const name = event.name;
            if (name === "configreloaded" || name === "monitoraddedv2" || name === "monitorremovedv2")
                Logger.info("hypr", name + (event.data ? " " + event.data : ""));
            else if (Logger.wants("hypr"))
                Logger.debug("hypr", name + " " + event.data);
        }
    }

    // what was asked for: written at debug ("action"), so it's there when
    // the log is turned up to chase something
    Connections {
        target: ShellState
        // (properties, not wants(): a call doesn't rebind when they change)
        enabled: Logger.level === "debug" || Logger.debugCategories.includes("action")

        function onOpenRequested(name: string): void {
            Logger.debug("action", "bar: open " + name);
        }
        function onCloseRequested(): void {
            Logger.debug("action", "bar: close");
        }
        function onLockRequested(): void {
            Logger.debug("action", "lock");
        }
        function onDashboardRequested(tab: int, toggle: bool): void {
            Logger.debug("action", `dashboard: ${toggle ? "toggle" : "open"} tab ${tab}`);
        }
        function onDashboardCloseRequested(): void {
            Logger.debug("action", "dashboard: close");
        }
        function onLauncherRequested(toggle: bool): void {
            Logger.debug("action", "launcher: " + (toggle ? "toggle" : "open"));
        }
        function onLauncherCloseRequested(): void {
            Logger.debug("action", "launcher: close");
        }
        function onLauncherCommandRequested(text: string): void {
            Logger.debug("action", "launcher: command " + text);
        }
        function onOsdRequested(): void {
            Logger.debug("action", "gauges");
        }
        function onControlsRequested(toggle: bool): void {
            Logger.debug("action", "controls: " + (toggle ? "toggle" : "open"));
        }
        function onControlsCloseRequested(): void {
            Logger.debug("action", "controls: close");
        }
        function onEmojiRequested(toggle: bool, mode: string): void {
            Logger.debug("action", `emoji: ${toggle ? "toggle" : "open"} ${mode}`);
        }
        function onEmojiCloseRequested(): void {
            Logger.debug("action", "emoji: close");
        }
        function onLogRequested(toggle: bool): void {
            Logger.debug("action", "event log: " + (toggle ? "toggle" : "open"));
        }
        function onLogCloseRequested(): void {
            Logger.debug("action", "event log: close");
        }
        function onToolsRequested(toggle: bool, page: string): void {
            Logger.debug("action", `tools: ${toggle ? "toggle" : "open"} ${page}`);
        }
        function onToolsCloseRequested(): void {
            Logger.debug("action", "tools: close");
        }
        function onScreenshotRequested(purpose: string, auto: string): void {
            Logger.debug("action", `screenshot: ${purpose} ${auto}`);
        }
    }

    IpcHandler {
        target: "log"

        // where the log file is
        function path(): string {
            return Logger.path;
        }

        // its last lines
        function tail(lines: int): string {
            return Logger.tail(lines > 0 ? lines : 40);
        }

        // write a line of your own into it
        function mark(text: string): void {
            Logger.info("mark", text);
            Logger.flush();
        }

        // how much is logged, such as debug or info
        function level(name: string): string {
            Logger.level = name;
            Logger.info("log", "level now " + Logger.level + " (over IPC)");
            return Logger.level;
        }
    }
}
