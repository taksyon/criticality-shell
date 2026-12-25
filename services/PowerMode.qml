// services/PowerMode.qml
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
// show: the change as soon as it is asked for. When the charger going in
// or out changes the mode (TLP does), its toast sounds the charger's sound
// in place of its own. The auto saver (battery.autoSaver) puts power saver
// on when the charger comes out, and the mode before back when it goes in.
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

    // The daemon is asked up to three times, a second and a half apart; if
    // it still hasn't taken the profile, the mode shown goes back to the
    // one it has. `refused`: that happened for the key's change, so the
    // firmware and the daemon now stand apart (the annunciator's LOAD
    // DISPATCH window, until they agree again).
    readonly property int attempts: 3
    property int tries: 0
    property bool refused: false
    readonly property bool apart: {
        const want = root.fromPlatform[root.platform];
        return root.armed && want !== undefined && root.allowed(want) && want !== PowerProfiles.profile;
    }
    function name(profile: int): string {
        return profile === PowerProfile.PowerSaver ? "saver" : profile === PowerProfile.Performance ? "boost" : "balanced";
    }

    function send(profile: int): void {
        root.pending = profile;
        root.tries = 1;
        root.refused = false;
        PowerProfiles.profile = profile;
        answer.restart();
    }

    // when the charger last went in or out, and when a mode was last
    // picked here: a change since the charger's, and soon after, is its
    property real chargerAt: 0
    property real pickedAt: 0

    Connections {
        target: UPower

        function onOnBatteryChanged(): void {
            root.charger(UPower.onBattery, !!UPower.displayDevice?.isLaptopBattery);
        }
    }

    // the charger went in or out (UPower's word, or a rig's)
    function charger(onBattery: bool, laptop: bool): void {
        root.chargerAt = Date.now();
        // not UPower coming up as the shell starts: that is no unplugging
        if (!root.armed)
            return;
        // the mode as it was before the charger changed it (TLP switches
        // it on its own, a moment after)
        if (onBattery)
            root.beforeBattery = PowerProfiles.profile;
        root.autoOnBattery = onBattery;
        if (Config.battery.autoSaver && laptop)
            autoSave.restart();
    }

    // a pick from the panel
    function choose(profile: int): void {
        root.pickedAt = Date.now();
        settle.stop();
        autoSave.stop();
        held.stop();
        root.savedFrom = -1;
        root.savingUntil = 0;
        root.send(profile);
    }

    // ---- the auto saver (battery.autoSaver) ----------------------------------
    // Off the charger, power saver; back on it, the mode it had before. It
    // waits a moment after the charger goes in or out, so that what TLP
    // switches by itself comes first, and for a while after puts power saver
    // back if something else takes it away. A mode picked by hand on battery
    // is kept, and isn't undone on the charger.
    readonly property bool autoSaver: Config.battery.autoSaver
    // the mode before the charger last came out
    property int beforeBattery: -1
    // the mode power saver was put over, to go back to; -1 for none
    property int savedFrom: -1
    // until when a change away from power saver is undone (ms since epoch)
    property real savingUntil: 0
    // on battery, as the auto saver last heard it
    property bool autoOnBattery: false
    // how long power saver is held after it is first asked for
    readonly property int holdFor: 8000

    // (from the panel's switch or IPC: written to shell.json)
    function setAutoSaver(on: bool): string {
        const why = ShellJson.put("battery.autoSaver", on);
        return why !== "" ? why : "auto saver " + (on ? "on" : "off");
    }
    // turned on while on battery: now, not at the next unplugging (but not
    // as the shell starts, over a mode picked before)
    onAutoSaverChanged: {
        if (!autoSaver) {
            autoSave.stop();
            held.stop();
            savedFrom = -1;
            savingUntil = 0;
        } else if (armed && UPower.onBattery && UPower.displayDevice?.isLaptopBattery) {
            autoOnBattery = true;
            autoSave.restart();
        }
    }

    function autoStep(): void {
        if (!Config.battery.autoSaver)
            return;
        if (root.autoOnBattery) {
            if (PowerProfiles.profile === PowerProfile.PowerSaver && root.pending < 0)
                return;
            if (root.savedFrom < 0) {
                root.savedFrom = root.beforeBattery >= 0 && root.beforeBattery !== PowerProfile.PowerSaver ? root.beforeBattery : PowerProfiles.profile;
                root.savingUntil = Date.now() + root.holdFor;
                held.restart();
            }
            // its own toast and sound, not the charger's again
            root.pickedAt = Date.now();
            root.send(PowerProfile.PowerSaver);
        } else {
            const back = root.savedFrom;
            root.savedFrom = -1;
            root.savingUntil = 0;
            held.stop();
            // (TLP may already have set one of its own: that stands)
            if (back >= 0 && PowerProfiles.profile === PowerProfile.PowerSaver && root.allowed(back)) {
                root.pickedAt = Date.now();
                root.send(back);
            }
        }
    }

    Timer {
        id: autoSave

        interval: 2500
        onTriggered: root.autoStep()
    }
    // The hold over: a power-mode key pressed in it wasn't followed (its
    // firmware change was taken for TLP's), so follow the firmware once now
    // if it still stands apart from the daemon.
    Timer {
        id: held

        interval: root.holdFor + 100
        onTriggered: {
            if (root.apart && Config.battery.followPlatformProfile && root.pending < 0)
                settle.restart();
        }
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
        root.refused = false;
        // TLP writes the firmware's profile itself as it takes power saver
        // away: that is the auto saver's to answer, not the key's
        if (Date.now() < root.savingUntil)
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
        root.send(want);
    }

    Timer {
        id: settle

        interval: 350
        onTriggered: root.follow()
    }
    // has the daemon taken it?
    Timer {
        id: answer

        interval: 1500
        onTriggered: {
            const want = root.pending;
            if (want < 0 || PowerProfiles.profile === want) {
                root.pending = -1;
                return;
            }
            if (root.tries < root.attempts) {
                root.tries++;
                PowerProfiles.profile = want;
                restart();
                return;
            }
            // back to what it has
            root.pending = -1;
            root.refused = root.apart;
            Toasts.show("Power mode", `Still ${root.name(PowerProfiles.profile)}: the power profiles daemon didn't take ${root.name(want)}`, "power_off", "warn", -1, "panel:battery");
        }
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
            root.refused = false;
            // the auto saver's power saver, taken away soon after it was set
            // (one of its own still on the way is asked for again by `answer`)
            if (root.autoOnBattery && Date.now() < root.savingUntil && PowerProfiles.profile !== PowerProfile.PowerSaver && root.pending !== PowerProfile.PowerSaver && !autoSave.running)
                autoSave.restart();
            if (!settle.running && (root.pending < 0 || root.pending === PowerProfiles.profile)) {
                root.pending = -1;
                answer.stop();
            }
            if (!root.armed || !Config.toasts.powerProfile)
                return;
            // the charger's sound, unless it is still ringing from the
            // charger itself (then the toast's is kept quiet)
            const since = Date.now() - root.chargerAt;
            if (Config.toasts.enabled && since < 10000 && root.chargerAt > root.pickedAt && UPower.displayDevice?.isLaptopBattery) {
                if (since < 800)
                    Sounds.toastQuietUntil = Date.now() + 200;
                else
                    Sounds.over(UPower.onBattery ? "charger-out" : "charger-in");
            }
            const p = PowerProfiles.profile;
            // each mode has a recorded sound of its own (power-saver, peaking-boost,
            // power-balanced), in place of the toast's note (unless the charger's is sounding)
            const quiet = !Config.toasts.enabled || Date.now() < Sounds.toastQuietUntil;
            if (p === PowerProfile.PowerSaver) {
                if (!quiet)
                    Sounds.over("power-saver");
                Toasts.show("Power mode", "Base load · saver", "energy_savings_leaf", "ok", -1, "panel:battery");
            } else if (p === PowerProfile.Performance) {
                if (!quiet)
                    Sounds.over("peaking-boost");
                Toasts.show("Power mode", "Peaking · boost", "bolt", "warn", -1, "panel:battery");
            } else {
                if (!quiet)
                    Sounds.over("power-balanced");
                Toasts.show("Power mode", "Load follow · balanced", "balance", "info", -1, "panel:battery");
            }
        }
    }
}
