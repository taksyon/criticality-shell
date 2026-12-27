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

    // Set secrets, {setting: value}, none empty (`connection modify` clears
    // one, with nothing to hide): typed to nmcli's own profile editor on
    // its stdin, where a `set` with no value asks for it on the next line,
    // spaces and all.
    function runSecrets(uuid: string, secrets: var, what: string): void {
        let lines = "";
        for (const k in secrets) {
            // (the ones that are lists would be added to)
            if (k === "vpn.secrets" || k === "wireguard.peers")
                lines += "set " + k + "\n\n";
            // (no control characters: a line's end would be a command)
            lines += "set " + k + "\n" + secrets[k].replace(/[\x00-\x1f\x7f]/g, "") + "\n";
        }
        queue = queue.concat([
            {
                args: ["connection", "edit", "uuid", uuid],
                what: what,
                lines: lines + "save\nquit\n",
                hide: Object.values(secrets)
            }
        ]);
        next();
    }
    function next(): void {
        if (actor.running || queue.length === 0)
            return;
        const job = queue[0];
        queue = queue.slice(1);
        actor.what = job.what;
        actor.lines = job.lines ?? "";
        actor.hide = job.hide ?? [];
        actor.stdinEnabled = actor.lines !== "";
        // (its words are read below)
        actor.environment = actor.lines !== "" ? ({
                LC_ALL: "C.UTF-8"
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
            const wrong = edits ? said.find(l => l.startsWith("Error:")) ?? (said.some(l => l.includes("successfully updated")) ? "" : "nmcli did not save it") : code !== 0 ? said.pop() || "nmcli failed, exit " + code : "";
            if (wrong !== "")
                Toasts.show(what || "Network", hide.reduce((t, h) => t.split(h).join("•••"), wrong).replace(/^Error: /, "").replace(/^Failed to save .* connection: /, ""), "lan", "warn", -1, "app:network");
            hide = [];
            root.refresh();
            if (root.detail)
                root.load(root.detail.uuid);
            Qt.callLater(root.next);
        }
    }
}
