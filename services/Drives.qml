// services/Drives.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// Removable drives ("cask handling"): USB sticks, card readers, external
// disks, as UDisks sees them, less the system's own disks (UDisks' system
// hint) and what it says to ignore. Each drive with its volumes: label,
// filesystem, size, where it is mounted and how full; an encrypted one
// (LUKS) with whether it is unlocked.
//
// Mounting, unmounting, unlocking and powering a drive off go through
// UDisks, as a file manager's do: it mounts under /run/media/$USER, and for
// a removable drive the session's user needs no password (polkit's
// allow_active); where polkit does ask, the shell's agent puts the question
// (Polkit.qml). UDisks is read again whenever udev sees a block device come,
// go or change, after each action, and every few seconds while the panel is
// open (a mount by another program makes no udev event).
//
// Taking one out (unmount, eject, lock) is a DriveOut's work, one for each
// drive on its way: it gets whatever uses the drive off it first, and asks
// when something could be lost. The drives panel puts the question.
//   crit-shell ipc call drives list | mount <dev> | unmount <dev> | eject <dev>
//                              | yes <dev> | cancel <dev>
Singleton {
    id: root

    readonly property bool enabled: Config.drives.enabled
    // [{ path, model, vendor, bus, size, removable, ejectable, canPowerOff,
    //    volumes: [{ path, device, label, fsType, size, readOnly,
    //                mountPoints, encrypted, unlocked, clear (the unlocked
    //                volume's own path), used, total }] }]
    property var drives: []
    readonly property int mounted: drives.reduce((n, d) => n + d.volumes.filter(v => v.mountPoints.length > 0).length, 0)
    // the panel is out: read UDisks more often
    property bool watching: false
    // an action under way, by device: "mount", "unmount", "unlock", ...
    property var busy: ({})
    property bool scanned: false
    // a volume just unlocked, to mount once it shows unlocked
    property string mountAfterUnlock: ""

    readonly property string udisks: "org.freedesktop.UDisks2"

    // a D-Bus byte string (with its NUL), as text
    function bytes(a: var): string {
        if (!Array.isArray(a))
            return "";
        let s = "";
        for (const b of a) {
            if (b === 0)
                break;
            s += "%" + (b < 16 ? "0" : "") + b.toString(16);
        }
        try {
            return decodeURIComponent(s);
        } catch (e) {
            return s.replace(/%([0-9a-f]{2})/g, (m, h) => String.fromCharCode(parseInt(h, 16)));
        }
    }

    function size(n: real): string {
        return n > 0 ? Format.size(n) : "";
    }

    function refresh(): void {
        if (!enabled)
            return;
        if (probe.running)
            again = true;
        else
            probe.running = true;
    }
    // asked for while a read was under way: read once more after it
    property bool again: false

    function take(text: string): void {
        let objects;
        try {
            objects = JSON.parse(text).data[0];
        } catch (e) {
            return;
        }
        const B = udisks + ".Block", D = udisks + ".Drive", F = udisks + ".Filesystem", E = udisks + ".Encrypted";
        const byDrive = {};
        const cleartext = {};
        // unlocked volumes first: they hang off the encrypted one
        for (const path in objects) {
            const b = objects[path][B];
            const backing = b?.CryptoBackingDevice?.data;
            if (b && backing && backing !== "/")
                cleartext[backing] = path;
        }
        for (const path in objects) {
            const o = objects[path];
            const b = o[B];
            if (!b || b.HintIgnore?.data || b.HintSystem?.data)
                continue;
            const drivePath = b.Drive?.data;
            if (!drivePath || drivePath === "/" || !objects[drivePath]?.[D])
                continue;
            // a volume unlocked from another is shown with that one
            if ((b.CryptoBackingDevice?.data ?? "/") !== "/")
                continue;
            const fs = o[F];
            const enc = o[E];
            if (!fs && !enc)
                continue;
            const clearPath = enc ? cleartext[path] ?? "" : "";
            const clear = clearPath ? objects[clearPath] : null;
            const mounts = ((clear ?? o)[F]?.MountPoints?.data ?? []).map(m => bytes(m)).filter(m => !!m);
            const cb = clear?.[B];
            const vol = {
                path: path,
                device: bytes(b.PreferredDevice?.data) || bytes(b.Device?.data),
                label: (cb?.IdLabel?.data || b.IdLabel?.data || ""),
                fsType: enc ? (cb?.IdType?.data ? "luks · " + cb.IdType.data : "luks") : (b.IdType?.data ?? ""),
                size: b.Size?.data ?? 0,
                readOnly: !!b.ReadOnly?.data,
                mountPoints: mounts,
                encrypted: !!enc,
                unlocked: !!clearPath,
                clear: clearPath,
                // a filesystem in it to mount (an unlocked volume's)
                mountable: enc ? !!clear?.[F] : true,
                used: 0,
                total: 0
            };
            (byDrive[drivePath] = byDrive[drivePath] ?? []).push(vol);
        }
        const out = [];
        for (const dp in byDrive) {
            const d = objects[dp][D];
            out.push({
                path: dp,
                model: d.Model?.data || "",
                vendor: d.Vendor?.data || "",
                bus: d.ConnectionBus?.data || "",
                size: d.Size?.data ?? 0,
                removable: !!d.Removable?.data || !!d.MediaRemovable?.data,
                ejectable: !!d.Ejectable?.data,
                canPowerOff: !!d.CanPowerOff?.data,
                volumes: byDrive[dp].sort((a, b) => a.device.localeCompare(b.device))
            });
        }
        out.sort((a, b) => a.path.localeCompare(b.path));
        // new since the last look: say so (and mount, with drives.automount)
        if (scanned) {
            const was = new Set(drives.map(d => d.path));
            for (const d of out)
                if (!was.has(d.path))
                    arrived(d);
            const now = new Set(out.map(d => d.path));
            for (const d of drives)
                if (!now.has(d.path))
                    Logger.info("drives", `gone: ${name(d)}`);
        }
        scanned = true;
        // keep the fill readings from before until df has been again
        const before = {};
        for (const d of drives)
            for (const v of d.volumes)
                before[v.path] = v;
        for (const d of out)
            for (const v of d.volumes) {
                v.used = before[v.path]?.used ?? 0;
                v.total = before[v.path]?.total ?? 0;
            }
        drives = out;
        measure();
        if (mountAfterUnlock) {
            const v = find(mountAfterUnlock);
            if (v?.unlocked) {
                mountAfterUnlock = "";
                if (v.mountable && v.mountPoints.length === 0)
                    mount(v, false);
            }
        }
    }

    function name(d: var): string {
        const s = [d.vendor, d.model].filter(x => !!x).join(" ").trim();
        return s || "Drive";
    }
    function volumeName(v: var): string {
        return v.label || v.device.replace(/^\/dev\//, "") || "Volume";
    }

    function arrived(d: var): void {
        Logger.info("drives", `in: ${name(d)} (${d.volumes.map(v => v.device).join(", ")})`);
        if (Config.drives.toast) {
            const t = Toasts.show("Cask received", name(d) + (d.size ? " · " + size(d.size) : "") + " · click to open", "usb", "info", -1);
            if (t)
                t.action = () => browse(d.path);
        }
        if (!Config.drives.automount)
            return;
        // the stick somebody carries from port to port behind the machine is
        // to be pulled out again at each (Ports.deskWizard); at the last one
        // too, which it no longer listens at once it is heard
        if (Hardware.open && Ports.deskWizard.step === "empty") {
            Logger.info("drives", "not mounted by itself: the ports are being gone round with it");
            return;
        }
        for (const v of d.volumes)
            if (!v.encrypted && v.mountPoints.length === 0)
                mount(v, false);
    }

    // how full each mounted volume is, by df
    function measure(): void {
        const points = [];
        for (const d of drives)
            for (const v of d.volumes)
                if (v.mountPoints.length > 0 && !outs[d.path])
                    points.push(v.mountPoints[0]);
        if (points.length === 0 || df.running)
            return;
        df.command = ["df", "-B1", "--output=target,size,used", ...points];
        df.running = true;
    }

    // ---- actions ----------------------------------------------------------

    function find(dev: string): var {
        for (const d of drives)
            for (const v of d.volumes)
                if (v.device === dev || v.path === dev || v.device.replace(/^\/dev\//, "") === dev)
                    return v;
        return null;
    }
    function findDrive(dev: string): var {
        for (const d of drives)
            if (d.path === dev || d.volumes.some(v => v.device === dev || v.device.replace(/^\/dev\//, "") === dev))
                return d;
        return null;
    }
    function setBusy(key: string, what: string): void {
        const b = Object.assign({}, busy);
        if (what)
            b[key] = what;
        else
            delete b[key];
        busy = b;
    }

    // a UDisks method, by busctl: `then` gets the output on success; a
    // failure is a toast
    // (unless `fail`, given why, says it has seen to it)
    function call(key: string, what: string, path: string, iface: string, method: string, sig: string, args: var, then: var, fail: var): void {
        setBusy(key, what);
        const p = actionComp.createObject(root, {
            command: ["busctl", "--system", "call", "--timeout=600", udisks, path, udisks + "." + iface, method, sig, ...args],
            key: key,
            what: what,
            then: then ?? null,
            fail: fail ?? null
        });
        p.running = true;
    }

    // open a drive in the file manager: its first mounted volume, else the
    // first it can mount, mounted first (looked up again by path: by the
    // time a toast is clicked the drive's record has been replaced)
    function browse(drivePath: string): void {
        const d = drives.find(x => x.path === drivePath);
        if (!d) {
            Files.openFolder(Files.home);
            return;
        }
        const on = d.volumes.find(v => v.mountPoints.length > 0);
        if (on) {
            open(on.mountPoints[0]);
            return;
        }
        const v = d.volumes.find(v => v.mountable);
        if (v)
            mount(v, true);
        else
            Files.openFolder(Files.home);
    }

    function mount(v: var, thenOpen: bool): void {
        if (!v || !v.mountable)
            return;
        call(v.device, "mount", v.unlocked ? v.clear : v.path, "Filesystem", "Mount", "a{sv}", ["0"], out => {
            const at = (out.match(/"(.*)"/) ?? [])[1] ?? "";
            Logger.info("drives", `mounted ${v.device} at ${at}`);
            // (files still open in the editor from when it was last in)
            if (at && Procedures.shown)
                Procedures.readmit([at]);
            if (at && (thenOpen || Config.drives.openOnMount))
                open(at);
        });
    }
    // ---- out ---------------------------------------------------------------
    // the drives on their way out, by the drive's path: a DriveOut each
    property var outs: ({})
    // the folders a drive about to go was mounted at: whoever shows one of
    // them goes elsewhere (the file manager's panes)
    signal leaving(var folders)

    function takeOut(d: var, volumes: var, locks: bool, power: bool): void {
        const now = outs[d.path];
        if (now) {
            // (asked for again while it waits for an answer: show it)
            if (now.asks)
                asked(now);
            return;
        }
        const o = outComp.createObject(root, {
            drive: d,
            volumes: volumes,
            locks: locks,
            power: power
        });
        outs = Object.assign({}, outs, {
            [d.path]: o
        });
        if (power)
            setBusy(d.path, "eject");
        for (const v of volumes)
            setBusy(v.device, power ? "eject" : "unmount");
        leaving(o.folders);
        o.begin();
    }
    function outOver(o: var, done: bool): void {
        const left = Object.assign({}, outs);
        delete left[o.drive.path];
        outs = left;
        setBusy(o.drive.path, "");
        for (const v of o.volumes)
            setBusy(v.device, "");
        if (done && o.power) {
            Logger.info("drives", `ejected: ${name(o.drive)}`);
            if (Config.drives.toast)
                Toasts.show("Cask released", name(o.drive) + " · safe to remove", "eject", "ok", -1, "panel:drives");
        }
        o.destroy();
        settleEditor();
        refresh();
    }
    // it has a question: the panel comes out with it; with no lamp on the
    // bar to hang it from, a toast says what is in the way
    function asked(o: var): void {
        if (Config.bar.status.drives && !ShellState.barHidden)
            ShellState.showRequested("drives");
        else
            Toasts.show(name(o.drive) + ": " + o.heading.toLowerCase(), o.lines.map(l => [l.name, l.does].filter(s => s !== "").join(" ")).join("\n"), "eject", "warn", -1);
    }
    Component {
        id: outComp

        DriveOut {
            id: way

            onEnded: done => root.outOver(way, done)
        }
    }

    function unmount(v: var): void {
        const d = v ? findDrive(v.device) : null;
        if (d)
            takeOut(d, [v], false, false);
    }

    // ---- the editor put away -------------------------------------------------
    // Its files stay open in it, and so would its language servers and its
    // terminal, which keeps a drive busy for whoever unmounts it by other
    // means than ours. With the editor out of sight those on a drive are
    // stopped; brought back, they start again.
    readonly property string mountedAt: JSON.stringify(drives.filter(d => !outs[d.path]).reduce((all, d) => all.concat(d.volumes.reduce((at, v) => at.concat(v.mountPoints), [])), []))
    onMountedAtChanged: settleEditor()
    Connections {
        target: Procedures

        function onShownChanged(): void {
            // (moved from the window to the bench, it is away for a moment)
            away.restart();
        }
    }
    Timer {
        id: away

        interval: Procedures.shown ? 1 : 3000
        onTriggered: root.settleEditor()
    }
    function settleEditor(): void {
        const at = JSON.parse(mountedAt);
        if (at.length === 0)
            return;
        if (Procedures.shown)
            Procedures.readmit(at);
        else if (!away.running)
            Procedures.park(at);
    }
    // a LUKS volume: the passphrase goes on udisksctl's stdin, never on a
    // command line (anyone can read those)
    function unlock(v: var, passphrase: string): void {
        if (!v || !v.encrypted || v.unlocked)
            return;
        setBusy(v.device, "unlock");
        const p = actionComp.createObject(root, {
            command: ["udisksctl", "unlock", "-b", v.device, "--key-file", "/dev/stdin"],
            key: v.device,
            what: "unlock",
            secret: passphrase,
            // and mount what it opens, once UDisks shows it
            then: () => root.mountAfterUnlock = v.device
        });
        p.running = true;
    }
    function lock(v: var): void {
        if (!v || !v.unlocked)
            return;
        if (v.mountPoints.length > 0)
            takeOut(findDrive(v.device), [v], true, false);
        else
            call(v.device, "lock", v.path, "Encrypted", "Lock", "a{sv}", ["0"], null);
    }
    // Everything on the drive unmounted (and locked), then the drive powered
    // off (or the media ejected): safe to pull.
    function eject(d: var): void {
        if (d)
            takeOut(d, d.volumes, true, true);
    }
    function open(dir: string): void {
        if (dir)
            Files.openFolder(dir);
    }

    Component {
        id: actionComp

        // one call; done once it has exited and both its streams are read
        // (the output may come in after the exit)
        Process {
            id: act

            property string key
            property string what
            property string secret: ""
            property var then
            property var fail
            property int code: -1
            property int streams: 0

            function finish(): void {
                if (code < 0 || streams < 2)
                    return;
                root.setBusy(key, "");
                if (code === 0) {
                    if (then)
                        then(actOut.text);
                } else {
                    // busctl says "Call failed: <why>"; udisksctl "Error ...: <why>"
                    const why = actErr.text.trim().split("\n").pop().replace(/^Call failed:\s*/, "").replace(/^Error [^:]*:\s*/, "").replace(/^GDBus\.Error:[\w.]+:\s*/, "") || "exit " + code;
                    Logger.warn("drives", `${what} ${key}: ${why}`);
                    if (!fail || !fail(why))
                        Toasts.show(what.charAt(0).toUpperCase() + what.slice(1) + " failed", why, "usb_off", "error", -1, "panel:drives");
                }
                root.refresh();
                destroy();
            }

            stdinEnabled: secret !== ""
            stdout: StdioCollector {
                id: actOut

                onStreamFinished: {
                    act.streams++;
                    act.finish();
                }
            }
            stderr: StdioCollector {
                id: actErr

                onStreamFinished: {
                    act.streams++;
                    act.finish();
                }
            }
            onStarted: if (secret !== "") {
                write(secret);
                secret = "";
                stdinEnabled = false;
            }
            onExited: c => {
                code = c;
                finish();
            }
        }
    }

    // ---- reading UDisks ---------------------------------------------------

    Process {
        id: probe

        command: ["busctl", "--system", "--json=short", "call", root.udisks, "/org/freedesktop/UDisks2", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects"]
        stdout: StdioCollector {
            onStreamFinished: root.take(text)
        }
        onExited: if (root.again) {
            root.again = false;
            running = true;
        }
    }

    Process {
        id: df

        stdout: StdioCollector {
            onStreamFinished: {
                const fill = {};
                for (const line of text.split("\n").slice(1)) {
                    const m = line.trim().match(/^(.*\S)\s+(\d+)\s+(\d+)$/);
                    if (m)
                        fill[m[1]] = {
                            total: Number(m[2]),
                            used: Number(m[3])
                        };
                }
                const out = root.drives.map(d => Object.assign({}, d, {
                        volumes: d.volumes.map(v => {
                            const f = fill[v.mountPoints[0]];
                            return f ? Object.assign({}, v, f) : v;
                        })
                    }));
                root.drives = out;
            }
        }
    }

    // block devices coming, going and changing (media in a card reader)
    Process {
        running: root.enabled
        command: ["sh", "-c", "command -v udevadm >/dev/null || exit 0; exec setpriv --pdeathsig TERM udevadm monitor --udev --subsystem-match=block"]
        stdout: SplitParser {
            onRead: line => {
                if (/\b(add|remove|change)\b/.test(line))
                    settle.restart();
            }
        }
    }
    // (a drive comes with a burst of events: once they have stopped)
    Timer {
        id: settle

        interval: 600
        onTriggered: root.refresh()
    }
    readonly property alias poll: polling
    Timer {
        id: polling

        running: root.enabled && root.watching && Idle.watched
        interval: 3000
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
    onEnabledChanged: refresh()
    Component.onCompleted: refresh()

    IpcHandler {
        target: "drives"

        // removable drives and their volumes
        function list(): string {
            if (root.drives.length === 0)
                return "no removable drives";
            const lines = [];
            for (const d of root.drives) {
                lines.push(`${root.name(d)}  ${root.size(d.size)}  ${d.bus}${d.canPowerOff || d.ejectable ? "" : "  (can't be ejected)"}`);
                const o = root.outs[d.path];
                if (o)
                    lines.push("  " + (o.asks ? [o.heading.toLowerCase(), ...o.lines.map(l => [l.name, l.does].filter(s => s !== "").join(" "))].join("; ") : "on its way out: " + o.stage));
                for (const v of d.volumes)
                    lines.push(`  ${v.device}  ${v.label || "-"}  ${v.fsType}  ${root.size(v.size)}  ${v.encrypted ? (v.unlocked ? "unlocked" : "locked") + "  " : ""}${v.mountPoints.join(", ") || "not mounted"}`);
            }
            return lines.join("\n");
        }
        // mount or unmount a volume, as /dev/sdb1 or sdb1
        function mount(device: string): string {
            const v = root.find(device);
            if (!v)
                return "no such volume: " + device;
            root.mount(v, false);
            return "mounting " + v.device;
        }
        function unmount(device: string): string {
            const v = root.find(device);
            if (!v)
                return "no such volume: " + device;
            root.unmount(v);
            return "unmounting " + v.device;
        }
        // a drive, by it or one of its volumes
        function eject(device: string): string {
            const d = root.findDrive(device);
            if (!d)
                return "no such drive: " + device;
            root.eject(d);
            return "ejecting " + root.name(d);
        }
        // what a drive on its way out waits for: do what its panel offers
        // (save the files, close what uses it, or try again)
        function yes(device: string): string {
            const o = root.outs[root.findDrive(device)?.path ?? ""];
            if (!o || !o.asks || o.answer === "")
                return "nothing is asked about " + device;
            const said = o.answer.toLowerCase();
            o.yes();
            return said;
        }
        // or leave the drive in
        function cancel(device: string): string {
            const o = root.outs[root.findDrive(device)?.path ?? ""];
            if (!o || !o.asks)
                return "nothing is asked about " + device;
            o.cancel();
            return "it stays in";
        }
        // read the drives again
        function refresh(): void {
            root.refresh();
        }
    }
}
