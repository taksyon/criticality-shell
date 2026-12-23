// services/Perimeter.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// THE PERIMETER: the two feeds the effluent monitor (services/NetMon,
// modules/netmon) can't read from sockets, followed as they are written,
// with nothing polled.
//
//   detector  Suricata's alerts (netmon.ids): `tail -F` on its eve.json,
//             keeping the event_type "alert" lines. Each names a signature,
//             a category and a severity (1 the worst, 3 the least). An
//             alert at netmon.ids.minSeverity or worse trips the
//             annunciator's PERIMETER INTRUSION window (alarms: `ids`):
//             red for severity 1, amber otherwise. A connection to an
//             address an alert named is marked `ids` in the monitor.
//   firewall  the kernel's "refused connection: " lines (netmon.firewall;
//             NixOS networking.firewall.logRefusedConnections), from
//             `journalctl -k -f`. netmon.firewall.burst refused from one
//             source inside netmon.firewall.window seconds trips the
//             CONTAINMENT PRESSURE HI window (alarms: `firewall`, amber):
//             a port scan, or something knocking.
//
// An alert or a burst is a thing that happened: ACK puts it to rest, and
// the same signature from the same address (or the same source knocking)
// rings again only `hold` minutes later. A feed that can't be read (no
// file, no leave to read it, Suricata not running) only shows OFFLINE in
// the monitor: it never rings.
//   crit-shell ipc call perimeter status
Singleton {
    id: root

    readonly property bool idsOn: Config.netmon.ids.enabled
    readonly property bool fwOn: Config.netmon.firewall.enabled
    readonly property string home: Quickshell.env("HOME")
    readonly property string evePath: {
        const p = Config.netmon.ids.eve;
        return p.startsWith("~/") ? home + p.slice(1) : p;
    }
    readonly property int keep: 200

    // What Suricata captures on (written by the system's suricata-start):
    // with a VPN up and its tunnel not among them, the detector reads only
    // the encrypted outer packets on the physical link and can match next to
    // nothing. Normally a NetworkManager hook restarts it onto the tunnel.
    property var capturing: []
    readonly property bool ciphertextOnly: idsOn && Network.vpnUp && !Network.vpnBusy && capturing.length > 0 && !!Network.vpnActive?.device && !capturing.includes(Network.vpnActive.device)
    FileView {
        path: "/run/suricata-capture"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.capturing = text().split("\n").map(l => l.trim()).filter(l => l.length > 0)
        onLoadFailed: root.capturing = []
    }
    readonly property real idsHoldMs: Math.max(1, Config.netmon.ids.hold) * 60000
    readonly property real fwHoldMs: Math.max(1, Config.netmon.firewall.hold) * 60000

    // "off", "live" or "offline", and why it is offline
    property string idsState: "off"
    property string idsWhy: ""
    property string fwState: "off"
    property string fwWhy: ""

    // the alerts, newest first:
    // { id, at, sev, sig, sid, cat, proto, src, sport, dst, dport, rip, rport, key, count, line }
    property var alerts: []
    // the refused, newest first: { id, at, iface, src, dst, proto, sport, dport }
    property var refused: []
    // source -> { at: [times], ports: { port: true } } inside the window
    property var knocks: ({})
    // the sources over the burst: { src, count, ports, first, last, key, line }
    property var bursts: []

    // what ACK has seen: key -> when
    property var idsSeen: ({})
    property var fwSeen: ({})
    property real now: Date.now()
    // each alert and refused connection's id
    property int serial: 0

    // remote address -> the worst recent alert naming it, for the marks
    property var idsHosts: ({})

    // the alerts that ring: bad enough, recent, not put to rest
    readonly property var idsOpen: {
        const t = now;
        const min = Config.netmon.ids.minSeverity;
        // signatures that are listed but never ring: part of the name, or
        // the rule's number
        const quiet = Config.netmon.ids.quiet.map(q => String(q).toLowerCase().trim()).filter(q => q.length > 0);
        const out = [];
        const done = {};
        for (const a of alerts) {
            if (done[a.key] || a.sev > min || t - a.at > idsHoldMs)
                continue;
            if (quiet.some(q => String(a.sid) === q || String(a.sig).toLowerCase().includes(q)))
                continue;
            done[a.key] = true;
            const s = idsSeen[a.key];
            if (s !== undefined && a.at - s < idsHoldMs)
                continue;
            out.push(a);
        }
        return out.sort((x, y) => x.sev - y.sev || y.at - x.at);
    }
    readonly property bool idsRed: idsOpen.some(a => a.sev <= 1)
    readonly property var idsLines: idsOpen.map(a => a.line)

    readonly property var fwOpen: {
        const t = now;
        return bursts.filter(b => {
            if (t - b.last > fwHoldMs)
                return false;
            const s = fwSeen[b.key];
            return s === undefined || b.last - s >= fwHoldMs;
        });
    }
    readonly property var fwLines: fwOpen.map(b => b.line)

    function ackIds(): void {
        const seen = Object.assign({}, idsSeen);
        const t = Date.now();
        for (const a of idsOpen)
            seen[a.key] = t;
        idsSeen = seen;
    }
    function ackFw(): void {
        const seen = Object.assign({}, fwSeen);
        const t = Date.now();
        for (const b of fwOpen)
            seen[b.key] = t;
        fwSeen = seen;
    }

    // an alert or burst ages out: once a minute, only while one is held
    Timer {
        running: root.alerts.length > 0 || root.bursts.length > 0
        interval: 60000
        repeat: true
        onTriggered: root.age()
    }

    function age(): void {
        const t = Date.now();
        now = t;
        const hold = Math.max(idsHoldMs, fwHoldMs);
        if (alerts.some(a => t - a.at > idsHoldMs * 4))
            alerts = alerts.filter(a => t - a.at <= idsHoldMs * 4);
        if (bursts.some(b => t - b.last > fwHoldMs))
            bursts = bursts.filter(b => t - b.last <= fwHoldMs);
        const k = {};
        let changed = false;
        for (const src in knocks) {
            if (t - knocks[src].last > fwWindowMs()) {
                changed = true;
                continue;
            }
            k[src] = knocks[src];
        }
        if (changed)
            knocks = k;
        for (const m of [idsSeen, fwSeen])
            for (const key in m)
                if (t - m[key] > hold * 2)
                    delete m[key];
        hostsFrom();
    }

    function fwWindowMs(): real {
        return Math.max(1, Config.netmon.firewall.window) * 1000;
    }

    function clock(at: real): string {
        return Qt.formatTime(new Date(at), "HH:mm:ss");
    }

    function addr(ip: string, port: int): string {
        if (!port)
            return ip;
        return ip.indexOf(":") >= 0 ? `[${ip}]:${port}` : `${ip}:${port}`;
    }

    // ---- the detector ----------------------------------------------------

    function eve(line: string): void {
        // most of eve.json is flows, DNS, TLS: cheap to pass by
        if (line.indexOf('"alert"') < 0)
            return;
        let e;
        try {
            e = JSON.parse(line);
        } catch (err) {
            return;
        }
        if (e.event_type !== "alert" || !e.alert)
            return;
        const t = Date.now();
        const src = String(e.src_ip ?? ""), dst = String(e.dest_ip ?? "");
        const sport = parseInt(e.src_port) || 0, dport = parseInt(e.dest_port) || 0;
        // the far end: the one that isn't on the internet's side of us is ours
        const srcNet = NetMon.scope(src) === "net", dstNet = NetMon.scope(dst) === "net";
        const farIsSrc = srcNet && !dstNet;
        const rip = farIsSrc ? src : dst;
        const rport = farIsSrc ? sport : dport;
        const sig = String(e.alert.signature ?? "unnamed signature");
        const sev = Math.max(1, Math.min(4, parseInt(e.alert.severity) || 3));
        const key = sig + "|" + rip;
        const prev = alerts.find(a => a.key === key);
        const a = {
            id: String(++serial),
            at: t,
            stamp: String(e.timestamp ?? ""),
            sev: sev,
            sig: sig,
            sid: parseInt(e.alert.signature_id) || 0,
            cat: String(e.alert.category ?? ""),
            action: String(e.alert.action ?? ""),
            proto: String(e.proto ?? "").toLowerCase(),
            src: src,
            sport: sport,
            dst: dst,
            dport: dport,
            rip: rip,
            rport: rport,
            key: key,
            count: (prev?.count ?? 0) + 1,
            line: `${sig} · ${addr(src, sport)} → ${addr(dst, dport)} (severity ${sev})`
        };
        // one row a signature and address: the newest, counted
        alerts = [a].concat(alerts.filter(x => x.key !== key)).slice(0, keep);
        now = t;
        hostsFrom();
        if (idsState !== "live") {
            idsState = "live";
            idsWhy = "";
        }
    }

    function hostsFrom(): void {
        const h = {};
        const t = Date.now();
        for (const a of alerts) {
            if (t - a.at > idsHoldMs || !a.rip)
                continue;
            if (!h[a.rip] || a.sev < h[a.rip].sev)
                h[a.rip] = a;
        }
        const was = Object.keys(idsHosts).sort().join(",") + Object.values(idsHosts).map(a => a.sev).join("");
        const is = Object.keys(h).sort().join(",") + Object.values(h).map(a => a.sev).join("");
        if (was !== is)
            idsHosts = h;
    }

    Process {
        id: eveTail

        property bool cycling: false
        onRunningChanged: if (running) {
            root.idsState = "live";
            root.idsWhy = "";
        }
        stdout: SplitParser {
            onRead: line => root.eve(line)
        }
        // tail -F says when the file goes and comes back
        stderr: SplitParser {
            onRead: line => {
                if (/has appeared|has become accessible|following new file|has been replaced/.test(line)) {
                    root.idsState = "live";
                    root.idsWhy = "";
                } else if (/cannot open|inaccessible|No such file|Permission denied|has been removed/.test(line)) {
                    root.idsState = "offline";
                    root.idsWhy = /Permission denied/.test(line) ? "no leave to read " + root.evePath : root.evePath + " isn't there: is Suricata running?";
                }
            }
        }
        onExited: if (cycling) {
            cycling = false;
            root.startEve();
        } else if (root.idsOn) {
            root.idsState = "offline";
            root.idsWhy = "the tail on " + root.evePath + " stopped";
            eveAgain.start();
        }
    }
    // (once a minute, only after a tail that stopped)
    Timer {
        id: eveAgain

        interval: 60000
        onTriggered: root.startEve()
    }

    // ---- the firewall ----------------------------------------------------

    readonly property string prefix: "refused connection: "

    // "... refused connection: IN=wlan0 OUT= MAC=.. SRC=1.2.3.4 DST=.. LEN=60 .. PROTO=TCP SPT=5 DPT=22 .."
    function kernel(line: string): void {
        const i = line.indexOf(prefix);
        if (i < 0)
            return;
        const f = {};
        for (const w of line.slice(i + prefix.length).split(/\s+/)) {
            const eq = w.indexOf("=");
            if (eq > 0)
                f[w.slice(0, eq)] = w.slice(eq + 1);
        }
        const src = f.SRC ?? "", dst = f.DST ?? "";
        const dport = parseInt(f.DPT) || 0;
        if (!src)
            return;
        if (ignored(dst, dport))
            return;
        const t = Date.now();
        const r = {
            id: String(++serial),
            at: t,
            iface: f.IN ?? "",
            src: src,
            dst: dst,
            proto: (f.PROTO ?? "").toLowerCase(),
            sport: parseInt(f.SPT) || 0,
            dport: dport
        };
        refused = [r].concat(refused).slice(0, keep);
        knock(r);
        if (fwState !== "live") {
            fwState = "live";
            fwWhy = "";
        }
    }

    // the LAN's chatter: mDNS, SSDP, DHCP, NetBIOS, LLMNR (by port), and
    // anything sent to many (multicast, broadcast)
    function ignored(dst: string, dport: int): bool {
        if (Array.from(Config.netmon.firewall.ignorePorts).includes(dport))
            return true;
        if (dst === "255.255.255.255" || /\.255$/.test(dst))
            return true;
        const a = NetMon.v4(dst);
        if (a && a[0] >= 224 && a[0] < 240)
            return true;
        return /^ff[0-9a-f]{2}:/i.test(dst);
    }

    function knock(r: var): void {
        const span = fwWindowMs();
        const k = Object.assign({}, knocks);
        const o = k[r.src] ?? {
            at: [],
            ports: {}
        };
        const times = o.at.filter(x => r.at - x <= span).concat([r.at]);
        const ports = Object.assign({}, o.ports);
        ports[r.dport] = true;
        k[r.src] = {
            at: times,
            ports: ports,
            last: r.at
        };
        knocks = k;
        const burst = Math.max(2, Config.netmon.firewall.burst);
        if (times.length < burst)
            return;
        const n = Object.keys(ports).length;
        const what = n >= 3 ? "a port scan?" : "something knocking";
        const prev = bursts.find(b => b.key === r.src);
        const b = {
            key: r.src,
            src: r.src,
            count: times.length,
            ports: n,
            first: prev?.first ?? times[0],
            last: r.at,
            line: `${r.src}: ${times.length} refused in ${Math.round(span / 1000)} s, ${n} port${n === 1 ? "" : "s"} (${what})`
        };
        bursts = [b].concat(bursts.filter(x => x.key !== r.src));
        now = r.at;
    }

    Process {
        id: kTail

        command: ["setpriv", "--pdeathsig", "TERM", "journalctl", "-k", "-f", "-n", "0", "-q", "--no-pager", "-o", "cat"]
        onRunningChanged: if (running) {
            root.fwState = "live";
            root.fwWhy = "";
        }
        stdout: SplitParser {
            onRead: line => root.kernel(line)
        }
        // not in the systemd-journal (or wheel, adm) group: the kernel's
        // messages are closed to the user
        stderr: SplitParser {
            onRead: line => {
                if (/insufficient permissions|not seeing messages|No journal files/.test(line)) {
                    root.fwState = "offline";
                    root.fwWhy = "the kernel's journal is closed to you: join the systemd-journal group";
                }
            }
        }
        onExited: if (root.fwOn) {
            root.fwState = "offline";
            root.fwWhy = "journalctl stopped";
            kAgain.start();
        }
    }
    Timer {
        id: kAgain

        interval: 60000
        onTriggered: root.startFw()
    }

    // the tails start with the shell, and follow their settings
    function startEve(): void {
        eveAgain.stop();
        if (!idsOn || !evePath) {
            idsState = "off";
            idsWhy = "";
            return;
        }
        if (eveTail.running) {
            // a new path: the old tail goes first, and onExited starts this
            eveTail.cycling = true;
            eveTail.running = false;
            return;
        }
        eveTail.command = ["setpriv", "--pdeathsig", "TERM", "tail", "-F", "-n", "0", evePath];
        eveTail.running = true;
    }
    function startFw(): void {
        kAgain.stop();
        if (!fwOn) {
            fwState = "off";
            fwWhy = "";
            return;
        }
        if (!kTail.running)
            kTail.running = true;
    }

    Component.onCompleted: {
        startEve();
        startFw();
    }
    onEvePathChanged: startEve()
    onIdsOnChanged: {
        if (!idsOn) {
            eveTail.running = false;
            alerts = [];
            idsHosts = {};
        }
        startEve();
    }
    onFwOnChanged: {
        if (!fwOn) {
            kTail.running = false;
            refused = [];
            knocks = {};
            bursts = [];
        }
        startFw();
    }

    IpcHandler {
        target: "perimeter"

        // the effluent monitor's perimeter feeds, the intrusion detector and
        // the firewall's log: their state, and what is ringing on each
        function status(): string {
            const ids = `detector ${root.idsState}${root.idsWhy ? " (" + root.idsWhy + ")" : ""}: ${root.alerts.length} alerts, ${root.idsOpen.length} ringing`;
            const fw = `firewall ${root.fwState}${root.fwWhy ? " (" + root.fwWhy + ")" : ""}: ${root.refused.length} refused, ${root.fwOpen.length} bursts ringing`;
            return [ids].concat(root.idsOpen.map(a => "  " + a.line), [fw], root.fwOpen.map(b => "  " + b.line)).join("\n");
        }
    }
}
