// services/BatteryAlarm.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.UPower
import qs.config

// Battery warnings. On battery, a toast as the charge falls past each of
// battery.warnLevels (the lowest two as alarms); at battery.criticalLevel a
// toast that stays up and counts down a minute to battery.criticalAction
// (hibernate, suspend or shutdown), called off by plugging in. Charging
// re-arms them all.
Singleton {
    id: root

    readonly property UPowerDevice dev: UPower.displayDevice
    readonly property bool present: !!dev?.isLaptopBattery && dev.ready
    readonly property int percent: Math.round((dev?.percentage ?? 0) * 100)
    readonly property bool draining: present && UPower.onBattery

    // highest first
    readonly property var levels: Array.from(Config.battery.warnLevels).filter(l => l > 0).sort((a, b) => b - a)
    // levels already warned of since the last charge
    property var warned: []
    property bool critical: false
    property int countdown: 0
    property QtObject criticalToast: null

    function timeLeft(): string {
        const s = dev?.timeToEmpty ?? 0;
        if (s <= 0)
            return "";
        const m = Math.round(s / 60);
        return " · about " + (m >= 60 ? Math.floor(m / 60) + " h " + (m % 60) + " min" : m + " min") + " left";
    }

    function check(): void {
        if (!draining) {
            warned = [];
            if (critical)
                stand();
            return;
        }
        if (Config.battery.criticalLevel > 0 && percent <= Config.battery.criticalLevel && !critical) {
            trip();
            return;
        }
        // the lowest level passed that hasn't been warned of; the levels
        // above it count as warned too (no string of toasts after a resume)
        const passed = levels.filter(l => percent <= l);
        if (passed.length === 0)
            return;
        const lowest = passed[passed.length - 1];
        if (warned.includes(lowest))
            return;
        warned = passed;
        const rank = levels.indexOf(lowest);
        const alarm = rank >= levels.length - 2 && levels.length > 1;
        Sounds.over("battery-low");
        Toasts.show(rank === levels.length - 1 && levels.length > 1 ? "Station blackout imminent" : alarm ? "Battery very low" : "Battery low", percent + "%" + timeLeft() + ". Connect the charger.", alarm ? "battery_alert" : "battery_low", alarm ? "error" : "warn", -1, "panel:battery");
    }

    // (a machine without a command to hibernate with suspends: nothing at
    // all at the end of the count would be the worst of the three)
    readonly property string action: Config.battery.criticalAction === "hibernate" && !Session.canHibernate ? "suspend" : Config.battery.criticalAction
    readonly property string actionName: ({
            hibernate: "Hibernating",
            suspend: "Suspending",
            shutdown: "Shutting down"
        })[action] ?? ""

    // the critical level: count down to the action, if there is one
    function trip(): void {
        critical = true;
        if (!actionName) {
            Sounds.over("battery-critical");
            criticalToast = Toasts.show("Battery critical", percent + "%. Connect the charger now.", "battery_alert", "error", 0, "panel:battery");
            return;
        }
        countdown = 60;
        tick.start();
        showCountdown();
    }

    // the toast stays up; only its count changes
    function showCountdown(): void {
        // at the trip, then every ten seconds of the count
        if (countdown % 10 === 0)
            Sounds.over("battery-critical");
        const message = actionName + " in " + countdown + " s. Connect the charger to stop it.";
        if (criticalToast && Toasts.toasts.includes(criticalToast))
            criticalToast.message = message;
        else
            criticalToast = Toasts.show("Battery critical", message, "battery_alert", "error", 0, "panel:battery");
    }

    // called off: the charger went in
    function stand(): void {
        tick.stop();
        critical = false;
        if (criticalToast) {
            Toasts.dismiss(criticalToast);
            criticalToast = null;
            Toasts.show("Charging", actionName ? actionName + " called off" : "The battery is charging", "power", "ok", -1, "panel:battery");
        }
    }

    Timer {
        id: tick

        interval: 1000
        repeat: true
        onTriggered: {
            if (!root.draining) {
                root.stand();
                return;
            }
            root.countdown -= 1;
            if (root.countdown > 0) {
                root.showCountdown();
                return;
            }
            stop();
            root.critical = false;
            if (root.criticalToast)
                Toasts.dismiss(root.criticalToast);
            root.criticalToast = null;
            if (root.action === "hibernate")
                Session.hibernate();
            else if (root.action === "suspend")
                Session.suspend();
            else if (root.action === "shutdown")
                Session.shutdown();
        }
    }

    onPercentChanged: check()
    onDrainingChanged: check()
    Component.onCompleted: check()
}
