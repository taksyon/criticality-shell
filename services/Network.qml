// services/Network.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.SystemTray
import qs.config

// Summary of the NetworkManager state for the bar lamp and popout.
//
// And the VPNs NetworkManager has: WireGuard and VPN-plugin (OpenVPN and
// the like) profiles, plus the ones Proton VPN makes ("ProtonVPN …", on
// proton0 / pvpn* / tun). Read from nmcli, again each time `nmcli
// monitor` says something changed. `vpnTarget` is the one the levers
// bring up and down: the one up, else the one last picked, else the one
// used last. A VPN that goes down without a lever, and stays down for
// `vpnGrace`, is `vpnDropped` (the annunciator's VPN window) until one
// comes back up or the lever is thrown.
Singleton {
    id: root

    readonly property var devices: Networking.devices.values
    // NetworkManager can list more than one of each: a Wi-Fi card also has
    // a Wi-Fi Direct device (p2p-dev-wlp…), and VirtualBox or Docker add
    // ethernet-like ones (left unmanaged by NetworkManager, so skipped).
    // Take the one that's connected, else the first.
    function pick(type: int): var {
        const all = devices.filter(d => d.type === type && d.nmManaged !== false);
        return all.find(d => d.connected) ?? all.find(d => !d.name.startsWith("p2p-")) ?? all[0] ?? null;
    }
    readonly property var wifiDevice: pick(DeviceType.Wifi)
    readonly property var wiredDevice: pick(DeviceType.Wired)

    readonly property bool ethernet: !!wiredDevice?.connected
    readonly property var wifiNetworks: wifiDevice ? wifiDevice.networks.values : []
    readonly property var activeWifi: wifiNetworks.find(n => n.connected) ?? null
    readonly property bool connected: ethernet || !!activeWifi || !!wifiDevice?.connected
    readonly property real strength: activeWifi?.signalStrength ?? 0
    readonly property bool wifiEnabled: Networking.wifiEnabled
    readonly property string name: ethernet ? (wiredDevice?.name ?? "Ethernet") : (activeWifi?.name ?? "")

    function strengthIcon(s: real): string {
        if (s >= 0.75)
            return "signal_wifi_4_bar";
        if (s >= 0.5)
            return "network_wifi_3_bar";
        if (s >= 0.25)
            return "network_wifi_2_bar";
        return "network_wifi_1_bar";
    }

    readonly property string icon: ethernet ? "lan" : activeWifi ? strengthIcon(strength) : wifiEnabled ? "signal_wifi_statusbar_not_connected" : "signal_wifi_off"

    function setWifiEnabled(on: bool): void {
        Networking.wifiEnabled = on;
    }

    // scan while the popout is open
    function setScanning(on: bool): void {
        if (wifiDevice)
            wifiDevice.scannerEnabled = on;
    }

    // the saved profile (its uuid) the network window is to show next; the
    // window takes it as it opens, or at once, and empties this
    property string profileSought: ""
    function showProfile(uuid: string): void {
        profileSought = uuid;
        ShellApps.find("network").open();
    }

    // ---- VPNs ------------------------------------------------------------

    // [{ name, uuid, type, device, state, timestamp }], up ones first,
    // then by when last used
    property var vpns: []
    readonly property var vpnActive: vpns.find(v => v.state === "activated") ?? null
    readonly property bool vpnUp: !!vpnActive
    readonly property bool vpnBusy: vpnActor.running || protonPending || vpns.some(v => v.state === "activating" || v.state === "deactivating")
    // a lever to show: a NetworkManager profile, or Proton VPN running (its
    // app deletes its profile on disconnect, so between connections only its
    // tray icon is left to say it is there)
    readonly property bool vpnAvailable: vpns.length > 0 || !!protonTray

    // ---- Proton VPN, through its tray menu ---------------------------------
    // Its connections are made and torn down by its app (kill switch, server
    // choice), not by nmcli: the lever triggers the app's own "Quick Connect"
    // and "Disconnect" menu entries.
    readonly property var protonTray: SystemTray.items.values.find(i => /proton/i.test(i.id)) ?? null
    property bool protonPending: false
    // the lever thrown on with nothing to bring up, or the bring-up failed:
    // why, shown red on the VPN row until the lever goes back off
    property string vpnError: ""
    function protonEntry(re: var): var {
        return protonMenu.children.values.find(e => !e.isSeparator && re.test(e.text)) ?? null;
    }
    function protonOwns(v: var): bool {
        return !!protonTray && (!v || /proton/i.test(v.name) || /^(proton|pvpn)/.test(v.device ?? ""));
    }
    function protonSet(on: bool): bool {
        const e = protonEntry(on ? /quick\s*connect|^connect/i : /disconnect/i);
        if (!e) {
            if (!on)
                return false;
            // no entry to press: bring the app up and let it be picked there
            protonTray.activate();
            return true;
        }
        e.triggered();
        protonPending = true;
        protonSettle.restart();
        return true;
    }
    onVpnUpChanged: {
        protonPending = false;
        if (vpnUp)
            vpnError = "";
    }

    QsMenuOpener {
        id: protonMenu

        menu: root.protonTray?.menu ?? null
    }
    Timer {
        id: protonSettle

        interval: 30000
        onTriggered: root.protonPending = false
    }
    // the profile picked last (kept in $XDG_STATE_HOME/criticality/vpn.json)
    property string vpnPicked: ""
    readonly property var vpnTarget: vpnActive ?? vpns.find(v => v.uuid === vpnPicked) ?? vpns[0] ?? null
    readonly property string vpnName: vpnTarget?.name ?? ""

    property bool vpnDropped: false
    property string vpnDroppedName: ""
    property real vpnDroppedAt: 0
    readonly property int vpnGrace: 10000

    // read once at least: the first read is what was up already, not a change
    property bool vpnRead: false
    // the VPN up at the last read (uuid -> name), and the ones the levers
    // are taking down, so their going isn't a drop
    property var vpnWasUp: ({})
    property var vpnLetGo: ({})

    function isVpn(name: string, type: string, device: string): bool {
        if (/kill-?switch|ipv6-?leak/i.test(name))
            return false;
        if (type === "wireguard" || type === "vpn")
            return true;
        return type === "tun" && (/proton/i.test(name) || /^(proton|pvpn)/.test(device));
    }

    // (refused while vpn.json can't be read: nothing changes)
    function vpnPick(uuid: string): void {
        if (!vpnStore.canChange())
            return;
        vpnPicked = uuid;
        vpnStore.save({
            picked: uuid
        });
    }

    // the lever: bring `uuid` (or the target) up, or the one up down
    function setVpn(on: bool, uuid: string): void {
        if (vpnActor.running)
            return;
        vpnDropped = false;
        vpnError = "";
        if (on) {
            const v = vpns.find(x => x.uuid === uuid) ?? vpnTarget;
            if (protonOwns(v) && !vpnUp && protonSet(true))
                return;
            if (!v) {
                vpnError = "No VPN available: import a WireGuard or OpenVPN file in Network settings, or start Proton VPN";
                return;
            }
            vpnPick(v.uuid);
            // another one up first goes down, so there is one at a time
            const down = vpns.filter(x => x.uuid !== v.uuid && x.state === "activated");
            const lets = Object.assign({}, vpnLetGo);
            for (const x of down)
                lets[x.uuid] = true;
            vpnLetGo = lets;
            vpnActor.what = v.name;
            vpnActor.up = true;
            vpnActor.command = ["sh", "-c", 'up=$1; shift; for u; do nmcli connection down uuid "$u" >/dev/null; done; exec nmcli connection up uuid "$up"', "sh", v.uuid, ...down.map(x => x.uuid)];
        } else {
            const ups = vpns.filter(x => x.state === "activated" || x.state === "activating");
            if (ups.length === 0)
                return;
            const lets = Object.assign({}, vpnLetGo);
            for (const x of ups)
                lets[x.uuid] = true;
            vpnLetGo = lets;
            if (ups.every(x => protonOwns(x)) && protonSet(false))
                return;
            vpnActor.what = ups[0].name;
            vpnActor.up = false;
            vpnActor.command = ["sh", "-c", 'for u; do nmcli connection down uuid "$u" || exit; done', "sh", ...ups.map(x => x.uuid)];
        }
        vpnActor.running = true;
    }

    // nmcli -t escapes ':' and '\' in values with a backslash
    function nmSplit(line: string): var {
        const out = [];
        let cur = "";
        for (let i = 0; i < line.length; i++) {
            const c = line[i];
            if (c === "\\" && i + 1 < line.length)
                cur += line[++i];
            else if (c === ":") {
                out.push(cur);
                cur = "";
            } else
                cur += c;
        }
        out.push(cur);
        return out;
    }

    function vpnRefresh(): void {
        if (vpnReader.running)
            vpnAgain = true;
        else
            vpnReader.running = true;
    }
    property bool vpnAgain: false

    function vpnTake(list: var): void {
        list.sort((a, b) => ((b.state === "activated") - (a.state === "activated")) || (b.timestamp - a.timestamp));
        vpns = list;
        const up = {};
        for (const v of list)
            if (v.state === "activated")
                up[v.uuid] = v.name;
        if (Object.keys(up).length > 0) {
            vpnDropped = false;
            dropTimer.stop();
        } else if (vpnRead) {
            // went down since the last read, and not by a lever
            const gone = Object.keys(vpnWasUp).filter(u => !vpnLetGo[u]);
            if (gone.length > 0 && Config.network.vpn.alarm) {
                vpnDroppedName = vpnWasUp[gone[0]];
                dropTimer.restart();
            }
        }
        // let-go marks last until that VPN is down
        const lets = {};
        for (const u in vpnLetGo)
            if (list.some(v => v.uuid === u && v.state !== ""))
                lets[u] = true;
        vpnLetGo = lets;
        vpnWasUp = up;
        vpnRead = true;
    }

    Timer {
        id: dropTimer

        // Proton changing server takes one down before the next is up
        interval: root.vpnGrace
        onTriggered: if (!root.vpnUp && Config.network.vpn.alarm) {
            root.vpnDroppedAt = Date.now();
            root.vpnDropped = true;
        }
    }

    Process {
        id: vpnReader

        command: ["nmcli", "-t", "-f", "NAME,UUID,TYPE,DEVICE,STATE,TIMESTAMP", "connection", "show"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const list = [];
                for (const l of text.split("\n")) {
                    if (!l)
                        continue;
                    const f = root.nmSplit(l);
                    if (f.length < 6 || !root.isVpn(f[0], f[2], f[3]))
                        continue;
                    list.push({
                        name: f[0],
                        uuid: f[1],
                        type: f[2],
                        device: f[3],
                        state: f[4],
                        timestamp: Number(f[5]) || 0
                    });
                }
                root.vpnTake(list);
            }
        }
        onExited: if (root.vpnAgain) {
            root.vpnAgain = false;
            running = true;
        }
    }

    // anything NetworkManager says: read again, once things settle
    Process {
        id: vpnMonitor

        command: ["setpriv", "--pdeathsig", "TERM", "nmcli", "monitor"]
        running: true
        stdout: SplitParser {
            onRead: vpnSettle.restart()
        }
        onExited: vpnRestart.start()
    }
    Timer {
        id: vpnSettle

        interval: 300
        onTriggered: root.vpnRefresh()
    }
    Timer {
        id: vpnRestart

        // NetworkManager restarted, or nmcli missing: try again later
        interval: 30000
        onTriggered: {
            vpnMonitor.running = true;
            root.vpnRefresh();
        }
    }

    Process {
        id: vpnActor

        property string what
        property bool up

        stderr: StdioCollector {
            id: vpnErr
        }
        onExited: code => {
            if (code !== 0) {
                root.vpnLetGo = ({});
                if (up)
                    root.vpnError = what + " didn't come up: " + (vpnErr.text.trim().split("\n").pop() || "nmcli exit " + code);
                Toasts.show(up ? "VPN didn't come up" : "VPN didn't go down", what + ": " + (vpnErr.text.trim().split("\n").pop() || "nmcli exit " + code), "vpn_key_off", "warn", -1, "panel:network");
            }
            root.vpnRefresh();
        }
    }

    StateFile {
        id: vpnStore

        name: "vpn.json"
        tag: "vpn"
        onTaken: (value, outside) => {
            if (value || outside)
                root.vpnPicked = String(value?.picked ?? "");
        }
    }

    IpcHandler {
        target: "vpn"

        // bring up a VPN profile, by its uuid or its name ("" for the one
        // picked last, else the one used last)
        function up(which: string): string {
            const v = root.vpns.find(x => x.uuid === which || x.name === which) ?? (which ? null : root.vpnTarget);
            if (!v)
                return which ? "no VPN " + which : "no VPN profiles";
            root.setVpn(true, v.uuid);
            return "bringing up " + v.name;
        }
        // take the VPN that is up down
        function down(): string {
            if (!root.vpnUp)
                return "no VPN up";
            root.setVpn(false, "");
            return "taking down " + root.vpnActive.name;
        }
        // up or down
        function toggle(): string {
            return root.vpnUp ? down() : up("");
        }
        // the VPN profiles: state, type, device, name
        function status(): string {
            return root.vpns.map(v => `${(v.state || "down").padEnd(12)} ${v.type.padEnd(10)} ${(v.device || "-").padEnd(10)} ${v.name}`).join("\n") || "no VPN profiles";
        }
    }
}
