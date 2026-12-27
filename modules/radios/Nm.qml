// modules/radios/Nm.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import qs.services

// NetworkManager as nmcli reports it, for the network window: devices with
// their addresses, and the saved connection profiles. Read while `running`
// (every few seconds, and after each change), and changed through `run`:
// one nmcli command at a time, a failure reported as a toast. A password
// goes through `runSecrets` instead: never on a command line, which every
// program on the machine can read.
QtObject {
    id: root

    property bool running: false
    property var devices: []
    property var profiles: []
    property string connectivity: ""
    property bool networking: true
    // the profile the editor shows, read in full (`load`)
    property var detail: null
    property bool busy: actor.running || queue.length > 0
    // looking for the profile of the network to join
    readonly property bool seeking: seeker.running
    // what each of the profile's settings may be set to, where nmcli says
    // (its own completion): {"ipv4.method": ["auto", "manual", ...]}.
    // Learnt once for the profile shown.
    property var choices: ({})
    property string choicesFor: ""

    property var queue: []

    // nmcli -t escapes ':' and '\' in values with a backslash
    function split(line: string): var {
        const out = [];
        let cur = "";
        for (let i = 0; i < line.length; i++) {
            const c = line[i];
            if (c === "\\" && i + 1 < line.length) {
                cur += line[++i];
            } else if (c === ":") {
                out.push(cur);
                cur = "";
            } else {
                cur += c;
            }
        }
        out.push(cur);
        return out;
    }

    function refresh(): void {
        if (!reader.running)
            reader.running = true;
    }

    // an nmcli command (its arguments); `then` after it has gone
    function run(args: var, what: string): void {
        queue = queue.concat([
            {
                args: args,
                what: what
            }
        ]);
        next();
    }

    // a setting that is a password or a key (not its -flags)
    function isSecret(key: string): bool {
        return /^802-11-wireless-security\.(psk|wep-key\d|leap-password)$|^802-1x\.(pin|(.+-)?password(-raw)?)$|^(gsm|cdma|pppoe|adsl)\.(password|pin)$|^(vpn\.secrets|wireguard\.private-key|wireguard\.peers|macsec\.mka-cak)$/.test(key);
    }

    // {setting: value} as lines for nmcli's own profile editor, where a
    // `set` with no value asks for it on the next line, spaces and all
    function sets(values: var): string {
        let lines = "";
        for (const k in values) {
            // (the ones that are lists would be added to)
            if (k === "vpn.secrets" || k === "wireguard.peers")
                lines += "set " + k + "\n\n";
            // (no control characters: a line's end would be a command)
            lines += "set " + k + "\n" + values[k].replace(/[\x00-\x1f\x7f]/g, "") + "\n";
        }
        return lines;
    }

    // Set secrets, {setting: value}, none empty (`connection modify` clears
    // one, with nothing to hide): typed to the profile editor on its stdin.
    // `joins`: the profile is brought up once it has them.
    function runSecrets(uuid: string, secrets: var, what: string, joins = false): void {
        queue = queue.concat([
            {
                args: ["connection", "edit", "uuid", uuid],
                what: what,
                lines: sets(secrets) + "save\nquit\n",
                hide: Object.values(secrets),
                joins: joins
            }
        ]);
        next();
    }

    // Join a hidden network with a password. `device wifi connect` takes
    // one on its command line only, so this does what that does by steps:
    // the profile saved for the network takes the password, or a new one is
    // made with it, and is brought up; a new one that will not come up is
    // deleted again.
    function join(ssid: string, psk: string): void {
        const ids = [];
        for (const p of profiles)
            if (p.type === "802-11-wireless")
                ids.push("uuid", p.uuid);
        if (ids.length === 0) {
            joinNew(ssid, psk);
            return;
        }
        seeker.ssid = ssid;
        seeker.psk = psk;
        seeker.command = ["nmcli", "-t", "-f", "connection.uuid,802-11-wireless.ssid,802-11-wireless-security.key-mgmt", "connection", "show"].concat(ids);
        seeker.running = true;
    }
    function joinNew(ssid: string, psk: string): void {
        // "wpa-psk" joins WPA3 too, but takes 8 to 63 bytes (or the key
        // itself, 64 hex digits): any other length can only be WPA3's
        const bytes = encodeURIComponent(psk).replace(/%../g, "x").length;
        const wpa = bytes >= 8 && bytes <= 63 || /^[0-9a-f]{64}$/i.test(psk);
        queue = queue.concat([
            {
                args: ["connection", "edit", "type", "wifi"],
                what: "Couldn't join " + ssid,
                // (yes: it may connect by itself, which `save` asks about)
                lines: sets({
                    "connection.id": ssid,
                    "802-11-wireless.ssid": ssid,
                    "802-11-wireless.hidden": "yes",
                    "802-11-wireless-security.key-mgmt": wpa ? "wpa-psk" : "sae",
                    "802-11-wireless-security.psk": psk
                }) + "save\nyes\nquit\n",
                hide: [psk],
                joins: true
            }
        ]);
        next();
    }
    function joinSaved(uuid: string, ssid: string, psk: string): void {
        const what = "Couldn't join " + ssid;
        // (the flag first and apart: the editor does not take that one)
        run(["connection", "modify", "uuid", uuid, "802-11-wireless.hidden", "yes", "802-11-wireless-security.psk-flags", "0"], what);
        runSecrets(uuid, {
            "802-11-wireless-security.psk": psk
        }, what, true);
    }
    function next(): void {
        if (actor.running || queue.length === 0)
            return;
        const job = queue[0];
        queue = queue.slice(1);
        actor.what = job.what;
        actor.lines = job.lines ?? "";
        actor.hide = job.hide ?? [];
        actor.joins = job.joins ?? false;
        actor.made = job.made ?? "";
        actor.stdinEnabled = actor.lines !== "";
        // (Its words are read below. The editor keeps all it is told,
        // passwords too, in nmcli-history in the cache directory, which any
        // program can read: it gets none to keep it in.)
        actor.environment = actor.lines !== "" ? ({
                LC_ALL: "C.UTF-8",
                XDG_CACHE_HOME: "/dev/null"
            }) : ({});
        actor.command = ["nmcli"].concat(job.args);
        actor.running = true;
    }

    function load(uuid: string): void {
        detailReader.uuid = uuid;
        detailReader.command = ["nmcli", "-t", "connection", "show", "uuid", uuid];
        detailReader.running = true;
    }

    function learn(uuid: string, keys: var): void {
        if (chooser.running || choicesFor === uuid || keys.length === 0)
            return;
        chooser.uuid = uuid;
        // (in an empty directory: for a setting that is a file, nmcli
        // completes file names)
        chooser.command = ["sh", "-c", "d=$(mktemp -d) && cd \"$d\" || exit 1; u=$1; shift; for k; do printf '%s\\t' \"$k\"; nmcli --complete-args connection modify uuid \"$u\" \"$k\" '' 2>/dev/null | tr '\\n' ' '; echo; done; cd /; rmdir \"$d\"", "sh", uuid].concat(keys);
        chooser.running = true;
    }

    property Process chooser: Process {
        property string uuid
        stdout: StdioCollector {
            onStreamFinished: {
                const out = {};
                for (const l of text.split("\n")) {
                    const i = l.indexOf("\t");
                    if (i <= 0)
                        continue;
                    const list = l.slice(i + 1).trim().split(/\s+/).filter(v => v.length > 0);
                    if (list.length > 0 && list.length <= 24)
                        out[l.slice(0, i)] = list;
                }
                root.choices = out;
                root.choicesFor = root.chooser.uuid;
            }
        }
    }

    property Process seeker: Process {
        property string ssid
        property string psk
        stdout: StdioCollector {
            onStreamFinished: {
                // (the values are not escaped here; one profile a block)
                const mine = text.split("\n\n").map(b => b.split("\n")).find(b => b.includes("802-11-wireless.ssid:" + root.seeker.ssid) && b.some(l => /^802-11-wireless-security\.key-mgmt:(wpa-psk|sae)$/.test(l)));
                const uuid = mine?.find(l => l.startsWith("connection.uuid:"))?.slice(16);
                if (uuid)
                    root.joinSaved(uuid, root.seeker.ssid, root.seeker.psk);
                else
                    root.joinNew(root.seeker.ssid, root.seeker.psk);
                root.seeker.psk = "";
            }
        }
    }

    property Timer ticker: Timer {
        interval: 3000
        repeat: true
        running: root.running
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    property Process reader: Process {
        command: ["sh", "-c", "nmcli -t -f NAME,UUID,TYPE,DEVICE,AUTOCONNECT,AUTOCONNECT-PRIORITY,ACTIVE connection show; echo '@@'; nmcli -t -f GENERAL.DEVICE,GENERAL.TYPE,GENERAL.HWADDR,GENERAL.MTU,GENERAL.STATE,GENERAL.CONNECTION,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,IP6.ADDRESS,IP6.GATEWAY device show; echo '@@'; nmcli -t -f CONNECTIVITY,NETWORKING general"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.split("@@\n");
                const profiles = [];
                for (const l of (parts[0] ?? "").split("\n")) {
                    if (!l)
                        continue;
                    const f = root.split(l);
                    profiles.push({
                        name: f[0],
                        uuid: f[1],
                        type: f[2],
                        device: f[3],
                        autoconnect: f[4] === "yes",
                        priority: Number(f[5]) || 0,
                        active: f[6] === "yes"
                    });
                }
                const devices = [];
                let d = null;
                for (const l of (parts[1] ?? "").split("\n")) {
                    if (!l) {
                        d = null;
                        continue;
                    }
                    const i = l.indexOf(":");
                    const key = l.slice(0, i).replace(/\[\d+\]$/, "");
                    const val = l.slice(i + 1);
                    if (key === "GENERAL.DEVICE") {
                        d = {
                            name: val,
                            ip4: [],
                            dns: [],
                            ip6: []
                        };
                        devices.push(d);
                    }
                    if (!d)
                        continue;
                    switch (key) {
                    case "GENERAL.TYPE":
                        d.type = val;
                        break;
                    case "GENERAL.HWADDR":
                        d.mac = val;
                        break;
                    case "GENERAL.MTU":
                        d.mtu = val;
                        break;
                    case "GENERAL.STATE":
                        d.state = val.replace(/^\d+ \((.*)\)$/, "$1");
                        d.up = val.startsWith("100");
                        break;
                    case "GENERAL.CONNECTION":
                        d.connection = val;
                        break;
                    case "IP4.ADDRESS":
                        d.ip4.push(val);
                        break;
                    case "IP4.GATEWAY":
                        d.gw4 = val;
                        break;
                    case "IP4.DNS":
                        d.dns.push(val);
                        break;
                    case "IP6.ADDRESS":
                        d.ip6.push(val);
                        break;
                    case "IP6.GATEWAY":
                        d.gw6 = val;
                        break;
                    }
                }
                const g = root.split((parts[2] ?? "").trim());
                root.profiles = profiles;
                root.devices = devices.filter(x => x.type !== "loopback");
                root.connectivity = g[0] ?? "";
                root.networking = g[1] !== "disabled";
            }
        }
    }

    property Process detailReader: Process {
        property string uuid
        stdout: StdioCollector {
            onStreamFinished: {
                const out = {
                    uuid: root.detailReader.uuid
                };
                for (const l of text.split("\n")) {
                    const i = l.indexOf(":");
                    if (i > 0)
                        out[l.slice(0, i)] = l.slice(i + 1).replace(/\\(.)/g, "$1");
                }
                root.detail = out;
                root.learn(out.uuid, Object.keys(out).filter(k => /^[a-z0-9]/.test(k) && k !== "uuid"));
            }
        }
    }

    property Process actor: Process {
        property string what
        // what the profile editor is told, and the secrets in it
        property string lines
        property var hide: []
        // the profile is to be brought up next; or it was made to join a
        // network, and goes again if this fails
        property bool joins
        property string made
        readonly property bool edits: command[2] === "edit"
        // (its stdout is not read: the editor echoes there what it is told)
        stderr: StdioCollector {
            id: err
        }
        onStarted: if (lines !== "") {
            write(lines);
            lines = "";
            stdinEnabled = false;
        }
        onExited: code => {
            // The editor exits with 0 whatever happened: it has to say
            // that it saved, and nothing of an error. An error can quote
            // the value it would not take.
            const said = err.text.trim().split("\n");
            const saved = said.map(l => /\(([0-9a-f-]{36})\) successfully (saved|updated)\.$/.exec(l)).find(m => m);
            const wrong = edits ? said.find(l => l.startsWith("Error:")) ?? (saved ? "" : "nmcli did not save it") : code !== 0 ? said.find(l => l.startsWith("Error:")) ?? (said.pop() || "nmcli failed, exit " + code) : "";
            if (wrong !== "")
                Toasts.show(what || "Network", hide.reduce((t, h) => t.split(h).join("•••"), wrong).replace(/^Error: /, "").replace(/^Failed to save .* connection: /, ""), "lan", "warn", -1, "app:network");
            hide = [];
            // (ahead of what else waits)
            if (joins && wrong === "")
                root.queue = [
                    {
                        args: ["connection", "up", "uuid", saved[1]],
                        what: what,
                        made: saved[2] === "saved" ? saved[1] : ""
                    }
                ].concat(root.queue);
            else if (made !== "" && wrong !== "")
                root.queue = [
                    {
                        args: ["connection", "delete", "uuid", made],
                        what: what
                    }
                ].concat(root.queue);
            root.refresh();
            if (root.detail)
                root.load(root.detail.uuid);
            Qt.callLater(root.next);
        }
    }
}
