// services/NetMon.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// THE EFFLUENT MONITOR (modules/netmon): what goes out of the plant and
// comes in, and what of it looks wrong. A control room watches the stack's
// effluent for radiation; this watches the machine's sockets for traffic
// that looks like something it shouldn't be.
//
// Read without privileges: `ss -tuanpiH` (every TCP and UDP socket; the
// process and pid only for the user's own, as anyone else's /proc/<pid>/fd
// is closed to us) and /proc/net/dev (bytes in and out of each interface),
// parsed here. Each socket's byte counts (ss -i: bytes_acked and
// bytes_received, TCP only) give its rate between two reads, summed by
// process. Read every `netmon.refresh` seconds while the window is open,
// every `netmon.interval` seconds when `netmon.watch` is on, and not at
// all otherwise.
//
// MARKS are heuristics, not detection: each says why, as amber (worth a
// look) or red (looks like trouble). Loopback traffic is never marked by
// what it talks to, and the LAN only by its port, as amber.
//   exe        the program runs from /tmp, /var/tmp, /dev/shm or ~/.cache,
//              or its file has been deleted (red; amber for a deleted file
//              in /nix/store, which an upgrade and a garbage collection
//              leave behind)
//   blocklist  the remote address is in netmon.blocklist (red)
//   port       the remote port is in netmon.ports: remote shells, IRC,
//              mining pools, the usual backdoor ports (red)
//   ssh        port 22 from a program that isn't an SSH client (amber)
//   listener   a port open on every interface that wasn't open before (TCP;
//              UDP below the ephemeral range) (amber)
//   talker     a program reaching the internet that never has before (amber)
//   ids        the remote address is one Suricata raised an alert on in
//              the last netmon.ids.hold minutes (services/Perimeter): red
//              for severity 1, amber otherwise
//   fanout     a program that talked to more than netmon.fanout internet
//              hosts in the last minute: scanning or beaconing (amber)
//   scan       a program opening connections (SYN-SENT) to ten or more
//              distinct host:ports at once, on two reads in a row (red)
//
// The first ten minutes of reading ever are the baseline: the ports open
// then and the programs talking then are taken as known, and marked from then on only
// when new. TRUST takes a mark's own key (the program and port, the port
// opened, the program), a remote address or a whole program as known too.
// All of it is kept in $XDG_STATE_HOME/criticality/netmon.json.
//
// With the watch on, a red mark that isn't trusted trips the annunciator's
// EFFLUENT RADIATION HI window (alarms: `netmon`).
//   crit-shell ipc call netmon toggle | open | close | status
Singleton {
    id: root

    property bool windowOpen: false
    property int listeners: 0
    readonly property bool watching: Config.netmon.watch
    readonly property bool live: listeners > 0 || watching
    readonly property int period: listeners > 0 ? Math.max(1, Config.netmon.refresh) * 1000 : Math.max(2, Config.netmon.interval) * 1000

    // every socket that isn't listening:
    // { id, proto, state, lip, lport, rip, rport, scope, name, pid, rate, marks }
    property var conns: []
    // every socket listening (TCP LISTEN, UDP bound with no peer):
    // { id, proto, lip, lport, wide, name, pid, marks }
    property var ports: []
    // by program: { key, name, pid, conns, hosts, rate, red, amber }
    property var programs: []
    // by interface: { name, rx, tx } in bytes a second
    property var ifaces: []
    // interface -> { rx: [], tx: [] }, newest last, while the window is open
    property var history: ({})
    readonly property int historyLength: 90
    // the marks that aren't trusted, and those that are
    property var marks: []
    property var trustedMarks: []
    readonly property int redCount: marks.filter(m => m.sev === "red").length
    // distinct red trust keys: one more socket to the same host isn't new
    readonly property int redKeys: new Set(marks.filter(m => m.sev === "red").map(m => m.trust)).size
    // SYN-SENT targets per pid on the last read (the scan rule wants two)
    property var lastSyn: ({})
    readonly property int amberCount: marks.length - redCount
    // the red ones, a line apiece: the annunciator's report
    readonly property var alarmLines: marks.filter(m => m.sev === "red").map(m => m.line)
    property real readAt: 0

    // the one picked in the window: a socket's id
    property string picked: ""
    // asked to open on one (the alarm's report): picked once it is read
    property string wanted: ""

    // what the user knows of, key -> when it was trusted (1: in the
    // baseline, learned on the first read)
    property var known: ({})
    property bool knownLoaded: false
    property bool hasBaseline: false
    readonly property int learnFor: 600000
    readonly property bool learning: hasBaseline && readAt - (known.baseline ?? 0) < learnFor

    // pid -> the program's file (readlink /proc/<pid>/exe)
    property var exes: ({})
    // ip -> the name it resolves back to ("" for none), while open
    property var names: ({})
    property var nameQueue: []
    // pid -> { ip: last seen } for the fanout
    property var seenHosts: ({})
    // socket id -> bytes, and when
    property var lastBytes: ({})
    property var lastDev: ({})
    property real lastAt: 0
    property int shellPid: -1
    readonly property string home: Quickshell.env("HOME")

    // the blocklist, parsed: [{ v6, net: [..words..], bits }]
    property var blocked: []

    // the SSH clients: port 22 from these isn't marked
    readonly property var sshClients: ["ssh", "scp", "sftp", "rsync", "git", "git-remote-http", "mosh-client", "sshfs", "autossh"]

    onListenersChanged: if (listeners <= 0) {
        history = {};
        names = {};
        nameQueue = [];
        if (!watching)
            clear();
    }
    onWatchingChanged: if (!live)
        clear()

    function clear(): void {
        conns = [];
        ports = [];
        programs = [];
        ifaces = [];
        marks = [];
        trustedMarks = [];
        lastSyn = {};
        lastBytes = {};
        lastDev = {};
        lastAt = 0;
        seenHosts = {};
        readAt = 0;
    }

    function show(id: string): void {
        // (through its keeper: open elsewhere, it comes to you)
        Windows.summon("netmon", false);
        if (id) {
            wanted = id;
            pickWanted();
        }
    }

    function pickWanted(): void {
        if (!wanted)
            return;
        const c = conns.find(x => x.id === wanted) ?? ports.find(x => x.id === wanted);
        if (c) {
            picked = wanted;
            wanted = "";
        }
    }

    // ---- addresses -------------------------------------------------------

    // "1.2.3.4:80", "[::1]:80", "10.0.0.2%wlan0:68", "*:5353", "[::ffff:1.2.3.4]:443"
    function splitAddr(s: string): var {
        const i = s.lastIndexOf(":");
        let host = i >= 0 ? s.slice(0, i) : s;
        const port = i >= 0 ? s.slice(i + 1) : "";
        // ss prints a scoped v6 address as "[fe80::1]%wlan0": scope first
        const pct = host.indexOf("%");
        if (pct >= 0)
            host = host.slice(0, pct);
        if (host.startsWith("[") && host.endsWith("]"))
            host = host.slice(1, -1);
        if (host.startsWith("::ffff:") && host.indexOf(".") > 0)
            host = host.slice(7);
        return {
            host: host,
            port: port === "*" ? 0 : parseInt(port) || 0
        };
    }

    function v4(ip: string): var {
        const p = ip.split(".");
        if (p.length !== 4)
            return null;
        const n = p.map(x => parseInt(x));
        return n.every(x => x >= 0 && x <= 255) ? n : null;
    }

    // an IPv6 address as eight 16-bit words
    function v6(ip: string): var {
        if (ip.indexOf(":") < 0)
            return null;
        const halves = ip.split("::");
        if (halves.length > 2)
            return null;
        const a = halves[0] ? halves[0].split(":") : [];
        const b = halves.length > 1 && halves[1] ? halves[1].split(":") : [];
        const fill = halves.length > 1 ? 8 - a.length - b.length : 0;
        const words = a.concat(new Array(Math.max(0, fill)).fill("0"), b).map(x => parseInt(x, 16));
        return words.length === 8 && words.every(x => x >= 0 && x <= 0xffff) ? words : null;
    }

    function wildcard(ip: string): bool {
        return ip === "*" || ip === "0.0.0.0" || ip === "::" || ip === "";
    }

    // "loop", "lan" (private, link-local, CGNAT and so Tailscale) or "net"
    function scope(ip: string): string {
        const a = v4(ip);
        if (a) {
            if (a[0] === 127)
                return "loop";
            if (a[0] === 10 || a[0] === 192 && a[1] === 168 || a[0] === 172 && a[1] >= 16 && a[1] < 32 || a[0] === 169 && a[1] === 254 || a[0] === 100 && a[1] >= 64 && a[1] < 128 || a[0] >= 224 || a[0] === 0)
                return "lan";
            return "net";
        }
        const w = v6(ip);
        if (w) {
            if (w.slice(0, 7).every(x => x === 0) && w[7] <= 1)
                return "loop";
            if ((w[0] & 0xfe00) === 0xfc00 || (w[0] & 0xffc0) === 0xfe80 || (w[0] & 0xff00) === 0xff00)
                return "lan";
            return "net";
        }
        return "lan";
    }

    // ---- the blocklist ---------------------------------------------------

    function parseBlocklist(text: string): void {
        const out = [];
        for (let l of text.split("\n")) {
            l = l.replace(/[#;].*$/, "").trim();
            if (!l)
                continue;
            const [addr, len] = l.split("/");
            const a = v4(addr);
            const w = a ? null : v6(addr);
            if (!a && !w)
                continue;
            const max = a ? 32 : 128;
            const bits = len === undefined ? max : Math.max(0, Math.min(max, parseInt(len)));
            if (isNaN(bits))
                continue;
            out.push({
                v6: !a,
                net: a ?? w,
                bits: bits
            });
        }
        blocked = out;
        blockSeen = ({});
    }

    // what isBlocked said for each address since the list was read: a list
    // of thousands of ranges, checked for every socket at every read
    property var blockSeen: ({})

    function inNet(words: var, size: int, net: var, bits: int): bool {
        for (let i = 0; i < words.length && bits > 0; i++) {
            const take = Math.min(size, bits);
            const mask = take === size ? (1 << size) - 1 : ((1 << take) - 1) << (size - take);
            if ((words[i] & mask) !== (net[i] & mask))
                return false;
            bits -= take;
        }
        return true;
    }

    function isBlocked(ip: string): bool {
        if (blocked.length === 0)
            return false;
        if (ip in blockSeen)
            return blockSeen[ip];
        return blockSeen[ip] = matchBlock(ip);
    }

    function matchBlock(ip: string): bool {
        const a = v4(ip);
        const w = a ? null : v6(ip);
        for (const b of blocked) {
            if (a && !b.v6 && inNet(a, 8, b.net, b.bits))
                return true;
            if (w && b.v6 && inNet(w, 16, b.net, b.bits))
                return true;
        }
        return false;
    }

    readonly property string blocklistPath: {
        const p = Config.netmon.blocklist;
        return p.startsWith("~/") ? home + p.slice(1) : p;
    }

    FileView {
        path: root.live ? root.blocklistPath : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.parseBlocklist(text())
        onLoadFailed: root.blocked = []
        onPathChanged: if (!path)
            root.blocked = []
    }

    // ---- reading ---------------------------------------------------------

    function bytes(b: real): string {
        const k = 1024;
        return b >= k * k * k ? (b / (k * k * k)).toFixed(1) + "G" : b >= k * k ? (b / (k * k)).toFixed(1) + "M" : b >= k ? Math.round(b / k) + "K" : Math.round(b) + "B";
    }
    function rate(b: real): string {
        return b < 1 ? "—" : bytes(b) + "/s";
    }

    function parse(text: string): void {
        const now = Date.now();
        const dt = lastAt > 0 ? (now - lastAt) / 1000 : 0;
        const parts = text.split("\n--dev--\n");
        const lines = parts[0].split("\n");
        shellPid = parseInt(lines.shift()) || -1;

        const userRe = /\("((?:[^"\\]|\\.)*)",pid=(\d+),fd=\d+\)/;
        const socks = [];
        let cur = null;
        for (const l of lines) {
            if (!l)
                continue;
            if (l[0] === " " || l[0] === "\t") {
                // ss -i: the socket above's TCP counters
                if (cur) {
                    const ack = /bytes_acked:(\d+)/.exec(l);
                    const rcv = /bytes_received:(\d+)/.exec(l);
                    if (ack || rcv)
                        cur.bytes = Number(ack?.[1] ?? 0) + Number(rcv?.[1] ?? 0);
                }
                continue;
            }
            const f = l.trim().split(/\s+/);
            if (f.length < 6)
                continue;
            const loc = splitAddr(f[4]);
            const rem = splitAddr(f[5]);
            const u = userRe.exec(f.slice(6).join(" "));
            cur = {
                proto: f[0],
                state: f[1],
                lip: loc.host,
                lport: loc.port,
                rip: rem.host,
                rport: rem.port,
                name: u ? u[1] : "",
                pid: u ? parseInt(u[2]) : 0,
                bytes: -1
            };
            socks.push(cur);
        }

        const nc = [];
        const np = [];
        const bytesNow = {};
        for (const s of socks) {
            const listening = s.state === "LISTEN" || s.proto === "udp" && s.state === "UNCONN" && (wildcard(s.rip) || s.rport === 0);
            if (listening) {
                np.push({
                    id: `${s.proto}|${s.lip}|${s.lport}|${s.pid}`,
                    proto: s.proto,
                    lip: s.lip,
                    lport: s.lport,
                    wide: wildcard(s.lip),
                    name: s.name,
                    pid: s.pid,
                    marks: []
                });
                continue;
            }
            const id = `${s.proto}|${s.lip}:${s.lport}|${s.rip}:${s.rport}`;
            let r = 0;
            if (s.bytes >= 0) {
                bytesNow[id] = s.bytes;
                const before = lastBytes[id];
                if (dt > 0 && before !== undefined && s.bytes >= before)
                    r = (s.bytes - before) / dt;
            }
            nc.push({
                id: id,
                proto: s.proto,
                state: s.state,
                lip: s.lip,
                lport: s.lport,
                rip: s.rip,
                rport: s.rport,
                scope: scope(s.rip),
                name: s.name,
                pid: s.pid,
                rate: r,
                marks: []
            });
        }
        lastBytes = bytesNow;

        // the interfaces
        const dev = {};
        const ifs = [];
        for (const l of (parts[1] ?? "").split("\n")) {
            const c = l.indexOf(":");
            if (c < 0)
                continue;
            const name = l.slice(0, c).trim();
            const f = l.slice(c + 1).trim().split(/\s+/);
            if (name === "lo" || f.length < 9)
                continue;
            const rx = Number(f[0]), tx = Number(f[8]);
            dev[name] = {
                rx: rx,
                tx: tx
            };
            const b = lastDev[name];
            ifs.push({
                name: name,
                rx: dt > 0 && b && rx >= b.rx ? (rx - b.rx) / dt : 0,
                tx: dt > 0 && b && tx >= b.tx ? (tx - b.tx) / dt : 0,
                total: rx + tx
            });
        }
        lastDev = dev;
        lastAt = now;
        ifs.sort((a, b) => b.total - a.total || a.name.localeCompare(b.name));
        ifaces = ifs;
        if (listeners > 0 && dt > 0) {
            const h = {};
            for (const i of ifs) {
                const o = history[i.name] ?? {
                    rx: [],
                    tx: []
                };
                h[i.name] = {
                    rx: o.rx.concat([i.rx]).slice(-historyLength),
                    tx: o.tx.concat([i.tx]).slice(-historyLength)
                };
            }
            history = h;
        }

        // the hosts each program reached in the last minute
        const seen = {};
        for (const c of nc) {
            if (!c.pid || c.scope !== "net")
                continue;
            const m = seen[c.pid] ?? Object.assign({}, seenHosts[c.pid] ?? {});
            m[c.rip] = now;
            seen[c.pid] = m;
        }
        for (const pid in seenHosts)
            if (!seen[pid])
                seen[pid] = seenHosts[pid];
        const alive = {};
        for (const c of nc.concat(np))
            if (c.pid)
                alive[c.pid] = true;
        for (const pid in seen) {
            if (!alive[pid]) {
                delete seen[pid];
                continue;
            }
            for (const ip in seen[pid])
                if (now - seen[pid][ip] > 60000)
                    delete seen[pid][ip];
        }
        seenHosts = seen;

        // the files of pids not seen before; those gone are forgotten
        const ex = {};
        const fresh = [];
        for (const pid in alive) {
            if (exes[pid] !== undefined)
                ex[pid] = exes[pid];
            else
                fresh.push(pid);
        }
        exes = ex;

        // The first ten minutes of reading ever are the baseline: what is
        // open and talking then is taken as known (a program that fetches
        // now and then would otherwise be marked once it next does)
        if (knownLoaded && (!hasBaseline || now - (known.baseline ?? 0) < learnFor)) {
            const k = Object.assign({}, known);
            let more = !hasBaseline;
            for (const p of np)
                if (p.wide && !k[listenerKey(p)]) {
                    k[listenerKey(p)] = 1;
                    more = true;
                }
            for (const c of nc)
                if (c.name && c.scope === "net" && !k["t:" + c.name]) {
                    k["t:" + c.name] = 1;
                    more = true;
                }
            if (!hasBaseline)
                k["baseline"] = now;
            if (more) {
                known = k;
                hasBaseline = true;
                saveTimer.restart();
            }
        }

        readAt = now;
        judge(nc, np);
        if (fresh.length > 0)
            readExes(fresh);
        pickWanted();
        if (listeners > 0 && Config.netmon.resolve)
            resolveSome();
    }

    function listenerKey(p: var): string {
        return `l:${p.proto}|${p.lport}|${p.name}`;
    }

    // ---- the marks -------------------------------------------------------

    function tempExe(exe: string): bool {
        return /^\/(tmp|var\/tmp|dev\/shm)\//.test(exe) || exe.startsWith(home + "/.cache/");
    }

    function exeMark(pid: int): var {
        const exe = exes[pid];
        if (!exe)
            return null;
        const deleted = exe.endsWith(" (deleted)");
        const path = deleted ? exe.slice(0, -10) : exe;
        // an AppImage runs from /tmp/.mount_<random>: amber, and trusted by
        // its name, since the mount changes on every launch
        const appimage = /^\/tmp\/\.mount_[^/]+\//.test(path);
        if (appimage && !deleted)
            return {
                sev: "amber",
                rule: "exe",
                reason: `Runs from an AppImage mount: ${path}`,
                trust: "x:appimage:" + path.slice(path.lastIndexOf("/") + 1)
            };
        if (tempExe(path))
            return {
                sev: "red",
                rule: "exe",
                reason: `Runs from a scratch directory: ${path}${deleted ? " (since deleted)" : ""}`,
                trust: "x:" + path
            };
        if (deleted)
            return {
                sev: path.startsWith("/nix/store/") ? "amber" : "red",
                rule: "exe",
                reason: path.startsWith("/nix/store/") ? `Its program file is gone from the store (an upgrade and garbage collection do this): ${path}` : `Its program file was deleted after it started: ${path}`,
                trust: "x:" + path
            };
        return null;
    }

    // the marks, on fresh copies of the sockets (a view bound to one sees
    // it change); from a new read, or the last one again
    function judge(c0: var, p0: var): void {
        const cs = (c0 ?? conns).map(c => Object.assign({}, c, {
                marks: []
            }));
        const ps = (p0 ?? ports).map(p => Object.assign({}, p, {
                marks: []
            }));
        const watched = Array.from(Config.netmon.ports);
        const fanout = Config.netmon.fanout;
        const shown = [];
        const quiet = [];
        // a mark, unless something the user trusts silences it
        const put = (o, m, who) => {
            m.id = o.id;
            m.name = o.name;
            m.pid = o.pid;
            m.where = who;
            m.key = m.trust + "@" + o.id;
            m.line = `${o.name || "unknown"}${o.pid ? " (" + o.pid + ")" : ""} · ${who}: ${m.reason}`;
            const by = [m.trust, o.rip ? "r:" + o.rip : "", o.name ? "a:" + o.name : ""].find(k => k && known[k]);
            m.trustedBy = by ?? "";
            o.marks.push(m);
            (by ? quiet : shown).push(m);
        };

        const exeDone = {};
        const syn = {};
        for (const c of cs) {
            // closed, and only waiting out stray packets: nothing to mark
            if (c.state === "TIME-WAIT")
                continue;
            const who = `${c.proto.toUpperCase()} ${c.rip}:${c.rport}`;
            if (c.pid) {
                const x = exeMark(c.pid);
                if (x)
                    put(c, x, who);
                exeDone[c.pid] = true;
                // distinct targets: retries to one host during a stall aren't a scan
                if (c.state === "SYN-SENT")
                    (syn[c.pid] ?? (syn[c.pid] = {}))[`${c.rip}|${c.rport}`] = true;
            }
            if (c.scope === "loop")
                continue;
            // internet addresses only: lists like FireHOL level 1 carry the
            // private and link-local ranges too (bogons), meant for traffic
            // coming in from outside, and would mark the whole LAN
            if (c.scope === "net" && isBlocked(c.rip))
                put(c, {
                    sev: "red",
                    rule: "blocklist",
                    reason: `${c.rip} is on the blocklist`,
                    trust: "r:" + c.rip
                }, who);
            // an address the packet detector (Suricata) raised an alert on
            const ids = Perimeter.idsHosts[c.rip];
            if (ids)
                put(c, {
                    sev: ids.sev <= 1 ? "red" : "amber",
                    rule: "ids",
                    reason: `The packet detector raised "${ids.sig}" on ${c.rip} (severity ${ids.sev}${ids.cat ? ", " + ids.cat : ""}) at ${Perimeter.clock(ids.at)}`,
                    trust: "i:" + ids.sig
                }, who);
            if (watched.includes(c.rport))
                put(c, {
                    sev: c.scope === "net" ? "red" : "amber",
                    rule: "port",
                    reason: `Port ${c.rport} is on the watch list (remote shells, IRC, mining pools, backdoors)`,
                    trust: `p:${c.name}|${c.rport}`
                }, who);
            else if (c.rport === 22 && c.name && !sshClients.includes(c.name))
                put(c, {
                    sev: "amber",
                    rule: "ssh",
                    reason: `${c.name} isn't an SSH client, but talks to port 22`,
                    trust: `p:${c.name}|22`
                }, who);
            if (c.scope === "net" && c.name && hasBaseline && !known["t:" + c.name])
                put(c, {
                    sev: "amber",
                    rule: "talker",
                    reason: `${c.name} hasn't reached the internet before`,
                    trust: "t:" + c.name
                }, who);
        }
        for (const p of ps) {
            const who = `listening ${p.proto.toUpperCase()} ${p.wide ? "*" : p.lip}:${p.lport}`;
            if (p.pid && !exeDone[p.pid]) {
                const x = exeMark(p.pid);
                if (x)
                    put(p, x, who);
            }
            // a UDP socket on a port from the ephemeral range is a client's
            // (DNS, QUIC, mDNS), not a service: those come and go
            if (p.wide && hasBaseline && !known[listenerKey(p)] && (p.proto === "tcp" || p.lport < 32768))
                put(p, {
                    sev: "amber",
                    rule: "listener",
                    reason: `Port ${p.lport} opened to every network${p.name ? " by " + p.name : ""}`,
                    trust: listenerKey(p)
                }, who);
        }
        // by program: the scan and the fanout go on its first socket
        // ten distinct targets on two reads in a row
        const synCount = {};
        for (const pid in syn)
            synCount[pid] = Object.keys(syn[pid]).length;
        const prevSyn = lastSyn;
        lastSyn = synCount;
        for (const pid in synCount) {
            if (synCount[pid] < 10 || (prevSyn[pid] ?? 0) < 10)
                continue;
            const c = cs.find(x => x.pid === Number(pid) && x.state === "SYN-SENT");
            put(c, {
                sev: "red",
                rule: "scan",
                reason: `${synCount[pid]} hosts or ports being opened at once: a port scan?`,
                trust: "s:" + c.name
            }, "many hosts");
        }
        for (const pid in seenHosts) {
            const n = Object.keys(seenHosts[pid]).length;
            if (fanout <= 0 || n <= fanout)
                continue;
            const c = cs.find(x => x.pid === Number(pid));
            if (c)
                put(c, {
                    sev: "amber",
                    rule: "fanout",
                    reason: `Reached ${n} internet hosts in the last minute (over ${fanout}): scanning or beaconing?`,
                    trust: "f:" + c.name
                }, "many hosts");
        }

        shown.sort((a, b) => (a.sev === "red" ? 0 : 1) - (b.sev === "red" ? 0 : 1));
        marks = shown;
        trustedMarks = quiet;

        // by program
        const by = {};
        for (const c of cs.concat(ps)) {
            const key = c.pid ? String(c.pid) : "?";
            const g = by[key] ?? (by[key] = {
                    key: key,
                    name: c.pid ? c.name : "not yours",
                    pid: c.pid,
                    conns: 0,
                    listening: 0,
                    hosts: {},
                    rate: 0,
                    red: 0,
                    amber: 0
                });
            if (c.rip !== undefined) {
                g.conns++;
                if (c.scope !== "loop")
                    g.hosts[c.rip] = true;
                g.rate += c.rate;
            } else {
                g.listening++;
            }
            for (const m of c.marks)
                if (!m.trustedBy)
                    m.sev === "red" ? g.red++ : g.amber++;
        }
        programs = Object.values(by).map(g => Object.assign(g, {
                hosts: Object.keys(g.hosts).length
            }));
        conns = cs;
        ports = ps;
    }

    // a new alert from the packet detector: the marks again, on the last read
    Connections {
        target: Perimeter

        function onIdsHostsChanged(): void {
            if (root.readAt > 0)
                root.judge();
        }
    }

    // ---- trust -----------------------------------------------------------

    function trust(key: string): void {
        if (!key || known[key])
            return;
        const k = Object.assign({}, known);
        k[key] = Date.now();
        known = k;
        saveTimer.restart();
        judge();
    }
    function untrust(key: string): void {
        if (!known[key])
            return;
        const k = Object.assign({}, known);
        delete k[key];
        known = k;
        saveTimer.restart();
        judge();
    }
    readonly property int trustCount: Object.keys(known).filter(k => k !== "baseline" && known[k] > 1).length

    Timer {
        id: saveTimer

        interval: 400
        onTriggered: {
            Quickshell.execDetached(["mkdir", "-p", Colours.stateDir]);
            store.setText(JSON.stringify({
                known: root.known
            }));
        }
    }

    FileView {
        id: store

        path: Colours.stateDir + "/netmon.json"
        printErrors: false
        onLoaded: {
            try {
                const k = JSON.parse(text()).known ?? {};
                root.known = k;
                root.hasBaseline = !!k.baseline;
            } catch (err) {}
            root.knownLoaded = true;
        }
        onLoadFailed: root.knownLoaded = true
    }

    // ---- the processes ---------------------------------------------------

    Timer {
        running: root.live && root.knownLoaded
        interval: root.period
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!reader.running)
            reader.running = true
    }

    // $PPID is the shell: its own sockets are listed, it isn't signalled
    Process {
        id: reader

        command: ["sh", "-c", "echo $PPID; ss -tuanpiH 2>/dev/null; echo --dev--; cat /proc/net/dev"]
        stdout: StdioCollector {
            onStreamFinished: if (root.live)
                root.parse(text)
        }
    }

    // pids go in as arguments, never into the script
    function readExes(pids: var): void {
        if (exeReader.running)
            return;
        exeReader.command = ["sh", "-c", "for p; do printf '%s\\t%s\\n' \"$p\" \"$(readlink \"/proc/$p/exe\" 2>/dev/null)\"; done", "sh"].concat(pids.map(p => String(parseInt(p))));
        exeReader.running = true;
    }

    Process {
        id: exeReader

        stdout: StdioCollector {
            onStreamFinished: {
                const ex = Object.assign({}, root.exes);
                for (const l of text.split("\n")) {
                    const t = l.indexOf("\t");
                    if (t > 0)
                        ex[l.slice(0, t)] = l.slice(t + 1);
                }
                root.exes = ex;
                root.judge();
            }
        }
    }

    // reverse DNS for the internet hosts shown, one at a time, cached
    function resolveSome(): void {
        const q = nameQueue.slice();
        for (const c of conns)
            if (c.scope === "net" && names[c.rip] === undefined && !q.includes(c.rip) && q.length < 64)
                q.push(c.rip);
        nameQueue = q;
        nextName();
    }
    function nextName(): void {
        if (resolver.running || nameQueue.length === 0)
            return;
        const ip = nameQueue[0];
        nameQueue = nameQueue.slice(1);
        if (!v4(ip) && !v6(ip))
            return nextName();
        resolver.ip = ip;
        resolver.command = ["timeout", "3", "getent", "hosts", ip];
        resolver.running = true;
    }

    Process {
        id: resolver

        property string ip
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim().split(/\s+/);
                const n = Object.assign({}, root.names);
                n[resolver.ip] = f.length > 1 ? f[1] : "";
                root.names = n;
            }
        }
        onExited: Qt.callLater(root.nextName)
    }

    // ---- actions ---------------------------------------------------------

    function copy(text: string): void {
        Quickshell.execDetached(["wl-copy", "--", text]);
        Toasts.show("Copied", text, "content_copy", "ok", -1);
    }

    // who owns an address, in the browser: only on asking
    function lookup(ip: string): void {
        if (!v4(ip) && !v6(ip))
            return;
        Quickshell.execDetached(["xdg-open", "https://bgp.he.net/ip/" + ip]);
    }

    function canSignal(pid: int): bool {
        return pid > 0 && pid !== shellPid;
    }

    // the processes window, on this one: its signals, KILL and all
    function signals(pid: int): void {
        ShellApps.find("processes").open();
        Processes.pick(pid);
    }

    function terminate(pid: int, name: string): void {
        if (!canSignal(pid) || killer.running)
            return;
        killer.pid = pid;
        killer.name = name;
        killer.command = ["kill", "-s", "TERM", String(pid)];
        killer.running = true;
    }

    Process {
        id: killer

        property int pid
        property string name

        stderr: StdioCollector {
            id: killErr
        }
        onExited: code => {
            if (code !== 0) {
                Toasts.show("Signal refused", `${name} (${pid}) wouldn't take SIGTERM: ${killErr.text.trim() || "gone"}`, "block", "warn", -1);
                return;
            }
            Sounds.over("rod-in");
            Logger.info("netmon", `SIGTERM to ${name} (${pid})`);
            Toasts.show("Signal sent", `${name} (${pid}) · SIGTERM`, "bolt", "ok", -1);
        }
    }

    IpcHandler {
        target: "netmon"

        // the effluent monitor: connections, ports and programs on the
        // network, with marks on suspicious traffic and why
        function toggle(): void {
            if (root.windowOpen)
                Windows.summon("netmon", true);
            else
                root.show("");
        }
        function open(): void {
            root.show("");
        }
        function close(): void {
            root.windowOpen = false;
        }
        // the counts and every mark, red first, a line apiece
        function status(): string {
            if (!root.live)
                return "not reading: open the window (netmon open) or turn on netmon.watch";
            if (root.readAt <= 0)
                return "no read yet";
            const head = `${root.conns.length} connections, ${root.ports.length} listening; ${root.redCount} red, ${root.amberCount} amber, ${root.trustedMarks.length} trusted`;
            return [head].concat(root.marks.map(m => `${m.sev.toUpperCase().padEnd(6)} ${m.rule.padEnd(10)} ${m.line}`)).join("\n");
        }
    }
}
