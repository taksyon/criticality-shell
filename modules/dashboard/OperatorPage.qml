// modules/dashboard/OperatorPage.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Criticality
import qs.config
import qs.services
import qs.components

// OPERATOR: the person on shift, as a plant's personnel record would have
// them, and the station they're at. Their credentials (photo, name, badge,
// clearance, session), the station's equipment register (its hardware, the
// way fastfetch lists it), their dosimetry (the TLD badge's change date,
// shift and year-to-date dose against the annual limit), the zones their
// keycard opens (one per Unix group), and the console keys to lock up or
// end the shift.
//
// The account details and the hardware are real; the dose, the badge
// serials and the due dates are a mock, steady for a given user (see
// services/Radiation.qml).
Item {
    id: root

    property bool live: false
    readonly property string user: Quickshell.env("USER") ?? ""
    property string uid: ""
    property list<string> groups: []
    property string kernel: ""
    readonly property int seed: Radiation.hash(user)
    readonly property date now: Time.now

    // The dosimeter's readings, taken only while the page is up and held
    // as they were otherwise: the tube counts every second, and a figure
    // changing on a closed page still has the whole frame window redrawn.
    property real shiftDose: 0
    property real doseRate: 0
    property int doseLevel: 0
    property real ytdDose: 0

    Binding {
        root.shiftDose: Radiation.shiftDose
        root.doseRate: Radiation.doseRate
        root.doseLevel: Radiation.level
        root.ytdDose: Radiation.ytdDose
        when: root.live
        restoreMode: Binding.RestoreNone
    }
    // the tube is counted only while some page shows it
    property bool watching: false
    function watch(): void {
        if (watching === live)
            return;
        watching = live;
        Radiation.watchers += live ? 1 : -1;
    }
    Component.onCompleted: watch()
    Component.onDestruction: if (watching)
        Radiation.watchers--
    readonly property int dayNum: Math.floor(now.getTime() / 86400000)
    readonly property real gap: Tokens.s(8)

    // the TLD is exchanged quarterly: issued at the start of the quarter,
    // read out at the start of the next
    readonly property int quarter: Math.floor(now.getMonth() / 3)
    readonly property date tldIssued: new Date(now.getFullYear(), quarter * 3, 1)
    readonly property date tldDue: new Date(now.getFullYear(), quarter * 3 + 3, 1)
    readonly property int tldDays: Math.max(0, Math.ceil((tldDue - now) / 86400000))

    // a status colour for something due in `days`
    function dueColour(days: int): color {
        return days <= 14 ? Colours.accent : days <= 45 ? Colours.hazard : Colours.uranium;
    }
    // a status colour for a fraction in use
    function useColour(f: real): color {
        return f >= 0.9 ? Colours.accent : f >= 0.7 ? Colours.hazard : Colours.uranium;
    }
    function gib(bytes: real): string {
        return (bytes / 1073741824).toFixed(bytes >= 107374182400 ? 0 : 1) + " GiB";
    }

    implicitHeight: column.implicitHeight

    onLiveChanged: {
        watch();
        if (live && uid === "") {
            info.running = true;
            hardware.running = true;
        }
    }

    Process {
        id: info

        command: ["sh", "-c", "id -u; id -Gn; uname -r"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                root.uid = lines[0] ?? "";
                root.groups = (lines[1] ?? "").split(/\s+/).filter(g => g.length > 0);
                root.kernel = lines[2] ?? "";
            }
        }
    }

    // the hardware, read once: what fastfetch would ask, minus what the
    // credentials already show. One key=value per line; pci= lines are
    // lspci -mm's, sorted out below.
    property var hw: ({})

    Process {
        id: hardware

        command: ["sh", "-c", ["d=/sys/devices/virtual/dmi/id", "for f in sys_vendor product_name product_version; do echo \"$f=$(cat $d/$f 2>/dev/null)\"; done", "echo \"cpu=$(lscpu 2>/dev/null | sed -n 's/^Model name: *//p' | head -n1)\"", "echo \"threads=$(nproc 2>/dev/null)\"", "echo \"khz=$(cat /sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq 2>/dev/null)\"", "lspci -mm 2>/dev/null | sed 's/^/pci=/'", "df -B1 --output=source,size,used / /home 2>/dev/null | tail -n +2 | sed 's/^/disk=/'", "for b in /sys/class/power_supply/BAT*; do [ -d \"$b\" ] || continue", "  r() { cat \"$b/$1\" 2>/dev/null; }", "  echo \"bat=$(r manufacturer)|$(r model_name)|$(r energy_full)$(r charge_full)|$(r energy_full_design)$(r charge_full_design)|$(r cycle_count)\"", "done"].join("\n")]
        stdout: StdioCollector {
            onStreamFinished: root.hw = root.parseHardware(text)
        }
    }

    // vendor names as fastfetch shortens them
    function shortVendor(v: string): string {
        // whole words: "Intel CorporATIon" is not ATI
        if (/\b(AMD|ATI)\b|Advanced Micro/i.test(v))
            return "AMD";
        if (/NVIDIA/i.test(v))
            return "NVIDIA";
        if (/Intel/i.test(v))
            return "Intel";
        return v.replace(/,?\s*(Semiconductor|Corporation|Corp\.?|Co\.?|Ltd\.?|Inc\.?|Technology|Technologies)\b.*$/i, "").trim();
    }

    function parseHardware(text: string): var {
        const h = {
            gpus: [],
            nets: [],
            disks: []
        };
        const seen = {};
        for (const line of text.split("\n")) {
            const eq = line.indexOf("=");
            if (eq < 0)
                continue;
            const key = line.slice(0, eq);
            const val = line.slice(eq + 1).trim();
            if (key === "pci") {
                // slot "class" "vendor" "device" ...
                const f = [];
                const quoted = /"([^"]*)"/g;
                for (let m = quoted.exec(val); m; m = quoted.exec(val))
                    f.push(m[1]);
                if (f.length < 3)
                    continue;
                const vendor = root.shortVendor(f[1]);
                if (/VGA|3D|Display/.test(f[0])) {
                    // "GA104M [GeForce RTX 3070 Mobile]": the bracketed name
                    const b = f[2].match(/\[([^\]]+)\]/);
                    const name = b ? b[1] : f[2];
                    h.gpus.push(name.startsWith(vendor) ? name : vendor + " " + name);
                } else if (/Network|Ethernet/.test(f[0])) {
                    const name = f[2].replace(/\s*\[[^\]]*\]/g, "").replace(/\s*(PCIe?|PCI Express)?\s*(Wireless|Wi-Fi)?\s*(Network)?\s*(Adapter|Controller|Connection)\b.*$/i, "");
                    h.nets.push(vendor + " " + name.trim());
                }
            } else if (key === "disk") {
                const [src, size, used] = val.split(/\s+/);
                if (!seen[src] && Number(size) > 0) {
                    seen[src] = true;
                    h.disks.push({
                        size: Number(size),
                        used: Number(used)
                    });
                }
            } else if (key === "bat") {
                const [maker, model, full, design, cycles] = val.split("|");
                h.battery = {
                    name: [maker, model].filter(x => x).join(" "),
                    health: Number(design) > 0 ? Number(full) / Number(design) : -1,
                    cycles: cycles
                };
            } else {
                h[key] = val;
            }
        }
        return h;
    }

    // a placeholder name from firmware that was never filled in
    function junk(s: string): bool {
        return !s || /^(none|default string|to be filled.*|system product name|not applicable|0+|\s*)$/i.test(s);
    }

    // the list: [label, value, extra, extra's colour]
    readonly property var specs: {
        const h = hw;
        const out = [];
        // a model name in product_version (Lenovo), the code in product_name
        const model = !junk(h.product_version) && /[a-z]/i.test(h.product_version) && h.product_version !== h.product_name ? h.product_version + (junk(h.product_name) ? "" : " (" + h.product_name + ")") : h.product_name ?? "";
        if (os.NAME || os.PRETTY_NAME)
            out.push(["SYSTEM", osLogo + "  " + (os.PRETTY_NAME || os.NAME)]);
        if (!junk(model))
            out.push(["HOST", (junk(h.sys_vendor) || model.toLowerCase().startsWith(h.sys_vendor.toLowerCase()) ? "" : h.sys_vendor.charAt(0) + h.sys_vendor.slice(1).toLowerCase() + " ") + model]);
        if (h.cpu) {
            const cpu = h.cpu.replace(/\((R|TM)\)/gi, "").replace(/\s+(w\/|with)\s.*$/i, "").replace(/\b(CPU|Processor|\d+-Core)\b/gi, "").replace(/\s+@.*$/, "").replace(/\s+/g, " ").trim();
            // (no-break spaces: a wrap puts the clock on the next line whole)
            const ghz = Number(h.khz) > 0 ? " @\u00a0" + (Number(h.khz) / 1e6).toFixed(2) + "\u00a0GHz" : "";
            out.push(["CPU", cpu + (h.threads ? " (" + h.threads + ")" : "") + ghz]);
        }
        (h.gpus ?? []).forEach(g => out.push(["GPU", g]));
        const mon = Plant.monitor;
        if (mon.memTotal > 0)
            out.push(["MEMORY", root.gib(mon.memUsed) + " / " + root.gib(mon.memTotal), Math.round(mon.memUsed / mon.memTotal * 100) + "%", root.useColour(mon.memUsed / mon.memTotal)]);
        if (mon.swapTotal > 0)
            out.push(["SWAP", root.gib(mon.swapUsed) + " / " + root.gib(mon.swapTotal), Math.round(mon.swapUsed / mon.swapTotal * 100) + "%", root.useColour(mon.swapUsed / mon.swapTotal)]);
        (h.disks ?? []).forEach((d, i) => out.push([i === 0 ? "DISK" : "HOME", root.gib(d.used) + " / " + root.gib(d.size), Math.round(d.used / d.size * 100) + "%", root.useColour(d.used / d.size)]));
        for (const m of Hypr.monitors.values) {
            const o = m.lastIpcObject ?? {};
            const w = o.width ?? m.width, ht = o.height ?? m.height;
            if (w > 0)
                out.push(["DISPLAY", w + "×" + ht + (o.refreshRate ? " @ " + Math.round(o.refreshRate) + " Hz" : "") + " · " + m.name]);
        }
        if (h.battery)
            out.push(["BATTERY", h.battery.name, h.battery.health > 0 ? Math.round(h.battery.health * 100) + "% HEALTH" : "", h.battery.health > 0 ? root.useColour(1 - h.battery.health) : Colours.text]);
        (h.nets ?? []).forEach(n => out.push(["NETWORK", n]));
        return out;
    }

    // The system, from os-release: its name, and its logo where Nerd Fonts
    // has one (the Font Logos set, drawn by the panel font when it's a Nerd
    // Font, as the bundled one is). Plant reads os-release.
    readonly property var os: Plant.os
    readonly property var osLogos: ({
            nixos: 0xf313,
            arch: 0xf303,
            debian: 0xf306,
            ubuntu: 0xf31b,
            fedora: 0xf30a,
            opensuse: 0xf314,
            gentoo: 0xf30d,
            alpine: 0xf300,
            void: 0xf32e,
            manjaro: 0xf312,
            linuxmint: 0xf30e,
            pop: 0xf32a,
            endeavouros: 0xf322,
            artix: 0xf31f,
            kali: 0xf327,
            raspbian: 0xf315,
            rhel: 0xf316,
            centos: 0xf304,
            rocky: 0xf32b,
            almalinux: 0xf31d,
            garuda: 0xf337,
            nobara: 0xf380,
            zorin: 0xf32f,
            elementary: 0xf309,
            slackware: 0xf318,
            freebsd: 0xf30c,
            openbsd: 0xf328,
            guix: 0xf325,
            vanilla: 0xf366,
            solus: 0xf32d,
            mx: 0xf33f,
            devuan: 0xf307,
            qubes: 0xf342,
            tails: 0xf343
        })
    // the system's own logo, else the one of what it's built on, else Tux
    readonly property string osLogo: {
        const ids = [os.ID ?? "", ...(os.ID_LIKE ?? "").split(/\s+/)].map(i => i.toLowerCase().replace(/^opensuse.*/, "opensuse"));
        const hit = ids.find(i => osLogos[i]);
        return String.fromCodePoint(hit ? osLogos[hit] : 0xf31a);
    }

    // keycard zones: one per group, lit if the operator is in it
    readonly property var zones: [
        {
            group: "wheel",
            name: "CONTAINMENT",
            icon: "shield"
        },
        {
            group: "input",
            name: "CONTROL DESK",
            icon: "keyboard"
        },
        {
            group: "networkmanager",
            name: "SWITCHYARD",
            icon: "bolt"
        },
        {
            group: "docker",
            name: "HOT CELL",
            icon: "science"
        },
        {
            group: "video",
            name: "CCTV",
            icon: "videocam"
        },
        {
            group: "audio",
            name: "PA SYSTEM",
            icon: "campaign"
        },
        {
            group: "vboxusers",
            name: "SIMULATOR",
            icon: "school"
        },
        {
            group: "lpadmin",
            name: "RECORDS",
            icon: "folder"
        }
    ]
    readonly property bool supervisor: groups.includes("wheel")

    component Field: Column {
        property string name
        property string value
        property color colour: Colours.text

        spacing: 2

        Txt {
            text: parent.name
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            text: parent.value
            color: parent.colour
            font.pixelSize: Tokens.font.body
            font.weight: Font.Bold
        }
    }

    Column {
        id: column

        width: parent.width
        spacing: root.gap

        // ---- row 1: credentials, station equipment ---------------------
        Row {
            spacing: root.gap

            Panel {
                id: creds

                width: Tokens.s(560)
                height: Math.max(implicitHeight, station.implicitHeight)
                title: "Operator Credentials"
                tag: root.supervisor ? "SHIFT SUPERVISOR" : "REACTOR OPERATOR"
                accent: Colours.coolant

                Column {
                    width: parent.width
                    spacing: Tokens.s(12)

                    OperatorBadge {
                        width: parent.width
                        height: Tokens.s(96)
                    }
                    Divider {
                        width: parent.width
                    }
                    Grid {
                        width: parent.width
                        columns: 3
                        columnSpacing: Tokens.s(18)
                        rowSpacing: Tokens.s(10)

                        Field {
                            width: Tokens.s(165)
                            name: "BADGE NO."
                            value: "CR-" + (root.uid || "----") + "-" + String(root.seed % 1000).padStart(3, "0")
                            colour: Colours.coolant
                        }
                        Field {
                            width: Tokens.s(165)
                            name: "CLEARANCE"
                            value: root.supervisor ? "LEVEL 3 · SRO" : "LEVEL 1 · RO"
                            colour: root.supervisor ? Colours.hazard : Colours.text
                        }
                        Field {
                            width: Tokens.s(165)
                            name: "STATION"
                            value: Plant.hostName.toUpperCase()
                        }
                        Field {
                            width: Tokens.s(165)
                            name: "SESSION"
                            value: ((Quickshell.env("XDG_SESSION_TYPE") ?? "") + " · " + (Quickshell.env("XDG_CURRENT_DESKTOP") ?? "")).toUpperCase()
                        }
                        Field {
                            width: Tokens.s(165)
                            name: "SHELL"
                            value: (Quickshell.env("SHELL") ?? "").replace(/.*\//, "")
                        }
                        Field {
                            width: Tokens.s(165)
                            name: "KERNEL"
                            value: root.kernel
                        }
                        Field {
                            width: Tokens.s(165)
                            name: "ON SHIFT SINCE"
                            value: Qt.formatTime(new Date(root.now.getTime() - Plant.monitor.uptime * 1000), Time.twentyFour ? "HH:mm" : "h:mm AP")
                        }
                        Field {
                            width: Tokens.s(165)
                            name: "TIME ON SHIFT"
                            value: Time.duration(Plant.monitor.uptime)
                        }
                        Field {
                            width: Tokens.s(165)
                            name: "CREW"
                            // a five-crew rotation, turning over weekly
                            value: "SHIFT " + "ABCDE"[Math.floor(root.dayNum / 7) % 5]
                        }
                    }
                }
            }

            Panel {
                id: station

                width: root.width - creds.width - root.gap
                height: creds.height
                title: "Station Equipment"
                tag: "INVENTORY"
                accent: Colours.ion

                Column {
                    width: parent.width
                    spacing: Tokens.s(5)

                    // (by count: a new list as the model would build every
                    // row again each time the memory figures move)
                    Repeater {
                        model: root.specs.length

                        Item {
                            id: spec

                            required property int index
                            readonly property var modelData: root.specs[index] ?? []

                            width: parent.width
                            height: Math.max(name.implicitHeight, value.implicitHeight)

                            Txt {
                                id: name

                                text: spec.modelData[0]
                                label: true
                                color: Colours.ion
                                font.pixelSize: Tokens.font.tiny
                                font.weight: Font.Bold
                            }
                            Txt {
                                id: value

                                x: Tokens.s(74)
                                width: parent.width - x - (extra.text ? extra.implicitWidth + Tokens.s(8) : 0)
                                text: spec.modelData[1]
                                color: Colours.text
                                font.pixelSize: Tokens.font.tiny
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                            Txt {
                                id: extra

                                anchors.right: parent.right
                                text: spec.modelData[2] ?? ""
                                color: spec.modelData[3] ?? Colours.text
                                font.pixelSize: Tokens.font.tiny
                                font.weight: Font.Bold
                            }
                        }
                    }

                    // fastfetch signs off with the terminal's colours; this
                    // is the scheme's
                    Grid {
                        topPadding: Tokens.s(4)
                        columns: 8
                        spacing: 0

                        Repeater {
                            model: [Colours.surface1, Colours.red, Colours.green, Colours.yellow, Colours.blue, Colours.mauve, Colours.teal, Colours.subtext1, Colours.surface2, Colours.pink, Colours.lavender, Colours.peach, Colours.sapphire, Colours.flamingo, Colours.sky, Colours.text]

                            Rectangle {
                                required property color modelData

                                width: Tokens.s(22)
                                height: Tokens.s(10)
                                color: modelData
                            }
                        }
                    }
                }
            }
        }

        // ---- row 2: dosimetry, zone access ---------------------------
        Row {
            spacing: root.gap

            Panel {
                id: dosimetry

                width: Tokens.s(560)
                height: Math.max(implicitHeight, access.implicitHeight)
                title: "Dosimetry"
                tag: "TLD · EPD"
                accent: Colours.uranium

                Row {
                    width: parent.width
                    spacing: Tokens.s(22)

                    // the TLD: how long until it's swapped
                    Column {
                        spacing: Tokens.s(8)

                        Display {
                            padX: Tokens.s(12)
                            padY: Tokens.s(8)

                            Row {
                                spacing: Tokens.s(8)

                                SevenSegment {
                                    height: Tokens.s(46)
                                    width: implicitWidth
                                    text: String(root.tldDays).padStart(2, " ")
                                    color: Colours.lit(root.dueColour(root.tldDays))
                                    glow: Tokens.s(9)
                                }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2

                                    Txt {
                                        text: "DAYS"
                                        color: Colours.displayText
                                        font.pixelSize: Tokens.font.small
                                        font.weight: Font.Bold
                                    }
                                    Txt {
                                        text: "TO TLD CHANGE"
                                        color: Colours.displayLabel
                                        font.pixelSize: Tokens.font.tiny
                                    }
                                }
                            }
                        }
                        Field {
                            name: "TLD SERIAL"
                            value: "TLD-" + String(root.seed % 100000).padStart(5, "0") + "-Q" + (root.quarter + 1)
                            colour: Colours.coolant
                        }
                        Row {
                            spacing: Tokens.s(18)

                            Field {
                                name: "ISSUED"
                                value: Qt.formatDate(root.tldIssued, "dd MMM").toUpperCase()
                            }
                            Field {
                                name: "CHANGE BY"
                                value: Qt.formatDate(root.tldDue, "dd MMM").toUpperCase()
                                colour: root.dueColour(root.tldDays)
                            }
                        }
                    }

                    // the dose: this shift (the EPD), and the year so far
                    Column {
                        width: parent.width - Tokens.s(22) - Tokens.s(210)
                        spacing: Tokens.s(10)

                        Row {
                            spacing: Tokens.s(24)

                            Field {
                                name: "SHIFT DOSE · EPD"
                                value: Radiation.formatDose(root.shiftDose)
                                colour: Colours.uranium
                            }
                            Field {
                                name: "AREA RATE"
                                value: root.doseRate.toFixed(2) + " µSv/h"
                                colour: [Colours.text, Colours.hazard, Colours.accent][root.doseLevel]
                            }
                        }

                        Column {
                            width: parent.width
                            spacing: Tokens.s(5)

                            Row {
                                width: parent.width

                                Txt {
                                    width: parent.width / 2
                                    text: "YEAR TO DATE"
                                    label: true
                                    color: Colours.engraving
                                    font.pixelSize: Tokens.font.tiny
                                }
                                Txt {
                                    width: parent.width / 2
                                    horizontalAlignment: Text.AlignRight
                                    text: Radiation.formatDose(root.ytdDose) + " / " + Radiation.formatDose(Radiation.annualLimit)
                                    color: Colours.text
                                    font.pixelSize: Tokens.font.small
                                    font.weight: Font.Bold
                                }
                            }
                            RodBar {
                                width: parent.width
                                height: Tokens.s(10)
                                cells: 40
                                value: root.ytdDose / Radiation.annualLimit
                                colour: root.ytdDose > Radiation.annualLimit * 0.8 ? Colours.accent : root.ytdDose > Radiation.annualLimit * 0.5 ? Colours.hazard : Colours.uranium
                            }
                            Txt {
                                text: (root.ytdDose / Radiation.annualLimit * 100).toFixed(1) + " % OF LIMIT  ·  " + Radiation.formatDose(Radiation.dailyDose) + " / DAY"
                                label: true
                                // the unit keeps its case: µSv, not MSV
                                font.capitalization: Font.MixedCase
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                            }
                        }

                        Txt {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            text: "Return the TLD to dosimetry by " + Qt.formatDate(root.tldDue, "dddd d MMMM") + " for read-out; collect the next quarter's badge at the access point."
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                }
            }

            Panel {
                id: access

                width: root.width - dosimetry.width - root.gap
                height: dosimetry.height
                title: "Zone Access"
                tag: "KEYCARD " + (root.uid || "----")
                accent: Colours.hazard

                Column {
                    id: keycard

                    width: parent.width
                    spacing: Tokens.s(10)

                    Grid {
                        columns: 2
                        columnSpacing: Tokens.s(6)
                        rowSpacing: Tokens.s(6)

                        Repeater {
                            model: root.zones

                            Rectangle {
                                id: zone

                                required property var modelData
                                readonly property bool granted: root.groups.includes(modelData.group)

                                width: Math.floor((keycard.width - Tokens.s(6)) / 2)
                                height: Tokens.s(30)
                                color: granted ? Colours.lampFill(Colours.coolant) : "transparent"
                                border.color: granted ? Colours.alpha(Colours.coolant, 0.7) : Colours.edge
                                border.width: 1

                                Icon {
                                    x: Tokens.s(8)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: zone.modelData.icon
                                    size: 15
                                    color: zone.granted ? Colours.coolant : Colours.engraving
                                }
                                Txt {
                                    x: Tokens.s(30)
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - Tokens.s(36)
                                    elide: Text.ElideRight
                                    text: zone.modelData.name
                                    label: true
                                    color: zone.granted ? Colours.bright : Colours.engraving
                                    font.pixelSize: Tokens.font.tiny
                                    font.letterSpacing: 1.2
                                }
                            }
                        }
                    }

                    Divider {
                        width: parent.width
                    }

                    // the console keys
                    Row {
                        spacing: Tokens.s(6)

                        Key {
                            width: Tokens.s(46)
                            height: Tokens.s(40)
                            icon: "lock"
                            tip: "Lock the screen"
                            iconSize: 18
                            onClicked: Session.lock()
                        }
                        HoldButton {
                            width: keycard.width - Tokens.s(6) - Tokens.s(46)
                            height: Tokens.s(40)
                            label: "END SHIFT"
                            detail: "LOG OUT · HOLD"
                            icon: "logout"
                            accent: Colours.accent
                            onActivated: Session.logout()
                        }
                    }
                }
            }
        }
    }
}
