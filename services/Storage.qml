// services/Storage.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality

// The spent fuel pool: what fills a filesystem. STORAGE POOL LEVEL HI says
// one is nearly full; this says with what. The mounts come from df; a
// directory is measured with du, one level at a time (du -x, so it stays on
// the one filesystem, --max-depth=1, in KiB), niced and ioniced and tied to
// the shell (setpriv --pdeathsig), and a scan under way can be stopped.
// What du says of a directory is kept while the window is open, so going
// back up or down again is at once; closing the window forgets it.
//   crit-shell ipc call storage toggle | open [mount] | close
Singleton {
    id: root

    property bool open: false
    // the directory looked at, and the mount it is on
    property string path: ""
    property string mount: ""
    // [{ target, source, size, used, avail, pcent }] in KiB, from df
    // (avail: what can still be written, less the blocks kept for root)
    property var mounts: []
    // by directory: { total, children: [{ path, name, size }] }, KiB
    property var cache: ({})
    readonly property var current: cache[path] ?? null
    readonly property bool scanning: scan.running
    property string scanningPath: ""
    property string error: ""

    onOpenChanged: {
        if (open) {
            refreshMounts();
        } else {
            cancel();
            cache = {};
        }
    }

    function show(where: string): void {
        // (through its keeper: open elsewhere, it comes to you)
        Windows.summon("storage", false);
        if (where)
            go(where);
    }

    // What comes back with the window after a restart of the shell
    // (ShellApp.carries): the directory, and what du said of it, as a scan
    // can take minutes and is not to start by itself. One with too many
    // directories in it to write down each time comes back unread.
    readonly property int mostKept: 400
    function carried(): var {
        const c = {
            path: path,
            mount: mount
        };
        if (current && current.children.length <= mostKept)
            c.read = current;
        return c;
    }
    function resume(c: var): void {
        const was = String(c.path ?? ""), on = String(c.mount ?? "") || "/";
        // (gone since: the pool it was in, unread. With no directory at all
        // the fullest pool would be scanned as the window opens)
        const p = [was, on, "/"].find(d => d.startsWith("/") && FileFacts.exists(d));
        path = p;
        mount = p === "/" ? "/" : on;
        if (p === was && Array.isArray(c.read?.children) && c.read.total >= 0) {
            const known = {};
            known[p] = c.read;
            cache = known;
        }
    }

    function refreshMounts(): void {
        if (!df.running)
            df.running = true;
    }

    // the mount a path is on: the longest target that holds it
    function mountOf(p: string): string {
        let best = "";
        for (const m of mounts)
            if ((p === m.target || p.startsWith(m.target === "/" ? "/" : m.target + "/")) && m.target.length > best.length)
                best = m.target;
        return best || "/";
    }

    function go(p: string): void {
        if (!p)
            return;
        p = p.length > 1 ? p.replace(/\/+$/, "") : p;
        path = p;
        mount = mountOf(p);
        error = "";
        if (!cache[p])
            measure(p);
    }

    function up(): void {
        if (path === mount || path === "/")
            return;
        go(path.slice(0, path.lastIndexOf("/")) || "/");
    }

    // measure again, forgetting what was kept under it
    function rescan(): void {
        if (!path)
            return;
        const c = {};
        for (const k in cache)
            if (!(k === path || k.startsWith(path === "/" ? "/" : path + "/")))
                c[k] = cache[k];
        cache = c;
        measure(path);
    }

    // one scan at a time: a new one stops the old and starts when it is gone
    property string pending: ""
    function measure(p: string): void {
        pending = p;
        if (scan.running)
            scan.signal(15);
        else
            start();
    }
    function start(): void {
        const p = pending;
        pending = "";
        if (!p || !open)
            return;
        scanningPath = p;
        stopped = false;
        scan.command = ["setpriv", "--pdeathsig", "TERM", "nice", "-n", "19", "ionice", "-c", "3", "du", "-x", "-k", "--max-depth=1", "--", p];
        scan.running = true;
    }

    // stop the scan under way (what it had read is thrown away)
    property bool stopped: false
    function cancel(): void {
        pending = "";
        if (scan.running) {
            stopped = true;
            scan.signal(15);
        }
    }

    function openInFiles(p: string): void {
        if (p)
            Files.openFolder(p);
    }

    function size(kib: real): string {
        let n = kib * 1024;
        if (!(n > 0))
            return "0 B";
        const units = ["B", "KB", "MB", "GB", "TB"];
        let i = 0;
        while (n >= 1000 && i < units.length - 1) {
            n /= 1000;
            i++;
        }
        return (n >= 100 || i === 0 ? Math.round(n) : n.toFixed(1)) + " " + units[i];
    }

    // a df stuck on a mount that has stopped answering (NFS, sshfs) is
    // let go, or no df would ever be read again
    Timer {
        interval: 10000
        running: df.running
        onTriggered: df.running = false
    }
    Process {
        id: df

        // as the alarm's probe reads it, less what can't fill up
        command: ["df", "-k", "--output=source,fstype,size,used,avail,pcent,target", "-x", "tmpfs", "-x", "devtmpfs", "-x", "efivarfs", "-x", "overlay", "-x", "squashfs", "-x", "iso9660", "-x", "ramfs"]
        stdout: StdioCollector {
            onStreamFinished: {
                const seen = new Set();
                const out = [];
                for (const line of text.split("\n").slice(1)) {
                    const m = line.trim().match(/^(\S+)\s+(\S+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)%\s+(.+)$/);
                    // one line per device: a btrfs subvolume or a bind mount once
                    if (!m || seen.has(m[1]))
                        continue;
                    seen.add(m[1]);
                    out.push({
                        source: m[1],
                        fstype: m[2],
                        size: Number(m[3]),
                        used: Number(m[4]),
                        avail: Number(m[5]),
                        pcent: Number(m[6]),
                        target: m[7]
                    });
                }
                out.sort((a, b) => b.pcent - a.pcent);
                root.mounts = out;
                // nothing picked yet: the fullest (with the window open:
                // read for the file manager's disks alone, no du is started)
                if (root.open && !root.path && out.length > 0)
                    root.go(out[0].target);
                else if (root.path)
                    root.mount = root.mountOf(root.path);
            }
        }
    }

    Process {
        id: scan

        onRunningChanged: {
            if (!running && root.pending)
                root.start();
        }
        // du ends with the directory itself; a directory it can't read is
        // said on stderr and leaves it out (and exits 1), the rest still holds
        stdout: StdioCollector {
            onStreamFinished: {
                // a stopped scan said only part of it
                if (root.stopped || root.pending)
                    return;
                const p = root.scanningPath;
                // and its last line is the directory itself: one that isn't
                // was another scan's, ended late
                if (!text.replace(/\s+$/, "").endsWith("\t" + p))
                    return;
                const children = [];
                let total = 0;
                for (const line of text.split("\n")) {
                    const tab = line.indexOf("\t");
                    if (tab < 0)
                        continue;
                    const kib = Number(line.slice(0, tab));
                    const q = line.slice(tab + 1);
                    if (q === p)
                        total = kib;
                    else
                        children.push({
                            path: q,
                            name: q.slice(q.lastIndexOf("/") + 1),
                            size: kib
                        });
                }
                if (total === 0 && children.length === 0)
                    return;
                children.sort((a, b) => b.size - a.size);
                const c = Object.assign({}, root.cache);
                c[p] = {
                    total: total,
                    children: children
                };
                root.cache = c;
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n").filter(l => !!l);
                root.error = lines.length > 0 ? `${lines.length} unreadable` : "";
            }
        }
    }

    IpcHandler {
        target: "storage"

        // the spent fuel pool window: what fills a filesystem, as a du treemap
        // of a mount
        function toggle(): void {
            if (root.open)
                Windows.summon("storage", true);
            else
                root.show("");
        }
        function close(): void {
            root.open = false;
        }
        // open it, straight to a mount or a directory ("" as it was)
        function open(path: string): void {
            root.show(path);
        }
    }
}
