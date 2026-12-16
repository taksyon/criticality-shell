pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.config

// The power mode, where two things keep one: the power-profiles daemon (what
// the power supply panel's keys set), and the laptop's firmware (the ACPI
// platform profile, which a power-mode key on the keyboard cycles by itself
// on some machines). The daemon sets the firmware's when it changes, but
// nothing tells the daemon when the key does, so the key would move only
// the firmware's half and leave the rest (the processor's energy policy,
// the GPU's limits) where it was. This passes the key's change on to the
// daemon (battery.followPlatformProfile), and raises a toast when the mode
// changes, whoever changed it (toasts.powerProfile).
Singleton {
    id: root

    // the firmware's: "low-power", "balanced", "performance"; "" without one
    property string platform: ""
    // everything reports its state as it comes up; only changes after that
    property bool armed: false
    // when the daemon's profile last changed: the firmware's follows it
    // within a moment, which is not the key
    property real daemonChanged: 0

    readonly property var fromPlatform: ({
            "low-power": PowerProfile.PowerSaver,
            "quiet": PowerProfile.PowerSaver,
            "cool": PowerProfile.PowerSaver,
            "balanced": PowerProfile.Balanced,
            "balanced-performance": PowerProfile.Performance,
            "performance": PowerProfile.Performance
        })

    function read(text: string): void {
        const now = text.trim();
        const was = root.platform;
        root.platform = now;
        // (the daemon writes the firmware's first and says so after: wait
        // to hear whether this was its doing)
        if (root.armed && was && now !== was)
            settle.restart();
    }

    function follow(): void {
        if (!Config.battery.followPlatformProfile || Date.now() - root.daemonChanged < 3000)
            return;
        const want = root.fromPlatform[root.platform];
        if (want === undefined || PowerProfiles.profile === want)
            return;
        if (want === PowerProfile.Performance && !PowerProfiles.hasPerformanceProfile)
            return;
        PowerProfiles.profile = want;
    }

    Timer {
        id: settle

        interval: 500
        onTriggered: root.follow()
    }

    Timer {
        running: true
        interval: 4000
        onTriggered: root.armed = true
    }

    FileView {
        id: file

        path: "/sys/firmware/acpi/platform_profile"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.read(text())
    }

    Connections {
        target: PowerProfiles

        function onProfileChanged(): void {
            root.daemonChanged = Date.now();
            if (!root.armed || !Config.toasts.powerProfile)
                return;
            const p = PowerProfiles.profile;
            if (p === PowerProfile.PowerSaver)
                Toasts.show("Power mode", "Base load · saver", "energy_savings_leaf", "info", -1);
            else if (p === PowerProfile.Performance)
                Toasts.show("Power mode", "Peaking · boost", "bolt", "warn", -1);
            else
                Toasts.show("Power mode", "Load follow · balanced", "balance", "info", -1);
        }
    }
}
