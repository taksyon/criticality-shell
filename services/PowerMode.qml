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
// changes, whoever changed it (toasts.powerProfile). `shown` is the mode to
// show: the change as soon as it is asked for.
Singleton {
    id: root

    // the firmware's: "low-power", "balanced", "performance"; "" without one
    property string platform: ""
    // everything reports its state as it comes up; only changes after that
    property bool armed: false
    // the profile on its way to the daemon (the key's, or a pick made
    // here), -1 for none: the daemon takes a moment to say it has it
    property int pending: -1
    // what to show as the mode: without the wait
    readonly property int shown: pending >= 0 ? pending : PowerProfiles.profile

    // a pick from the panel
    function choose(profile: int): void {
        root.pending = profile;
        settle.stop();
        PowerProfiles.profile = profile;
        forget.restart();
    }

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
        if (!root.armed || !was || now === was)
            return;
        // The daemon sets the firmware's too, and says so a moment after:
        // wait to see whether the two agree before taking this for the
        // key. Shown at once all the same; fast presses of the key land
        // here again and only the last is passed on.
        const want = root.fromPlatform[now];
        if (Config.battery.followPlatformProfile && want !== undefined && root.allowed(want))
            root.pending = want;
        settle.restart();
    }

    function allowed(profile: int): bool {
        return profile !== PowerProfile.Performance || PowerProfiles.hasPerformanceProfile;
    }

    function follow(): void {
        const want = root.fromPlatform[root.platform];
        if (!Config.battery.followPlatformProfile || want === undefined || !root.allowed(want) || PowerProfiles.profile === want) {
            root.pending = -1;
            return;
        }
        root.pending = want;
        PowerProfiles.profile = want;
        forget.restart();
    }

    Timer {
        id: settle

        interval: 350
        onTriggered: root.follow()
    }
    // the daemon never answered
    Timer {
        id: forget

        interval: 3000
        onTriggered: root.pending = -1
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
            if (!settle.running && (root.pending < 0 || root.pending === PowerProfiles.profile)) {
                root.pending = -1;
                forget.stop();
            }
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
