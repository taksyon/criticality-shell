// services/PdfReader.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality

// RECORDS ROOM, the PDF reader (modules/pdf): what the open document
// is, and its pages rendered to PNG by poppler's pdftocairo, one page at the
// width it is shown at, in a process of its own (never on the GUI thread),
// two at a time, only for the pages on view. The pictures are kept in
// $XDG_CACHE_HOME/criticality/pdf/<document>/, named by page and width,
// and the oldest go past CACHE_CAP pictures. pdfinfo reads the page count
// and sizes, pdftotext the text for SEARCH, once and only when asked.
// A PDF is untrusted: its name always comes after `--`, every tool runs
// under a timeout, and the page count and the picture size are capped.
//   crit-shell ipc call pdf toggle | open <path> | close
Singleton {
    id: root

    property bool open: false
    // the document: its absolute path, title (or file name), page count
    // (capped at PAGE_CAP) and the count it really has
    property string path: ""
    property string title: ""
    property int pages: 0
    property int allPages: 0
    // [{ w, h }] in points, as each page is shown (turned by its /Rotate)
    property var sizes: []
    // "" nothing open, "reading" pdfinfo running, "ready", "error"
    property string phase: ""
    property string error: ""
    // pdfinfo, pdftocairo and pdftotext, all found on PATH (null: not yet
    // looked)
    property var tools: null
    readonly property bool toolsMissing: tools === false

    // the reading mode, a shader over the page pictures (assets/shaders/
    // ink.frag): "normal", "dark", "sepia", "black" (high contrast, black
    // on white), "white" (white on black). Kept for the session.
    property string mode: "normal"
    readonly property var modes: ["normal", "dark", "sepia", "black", "white"]

    // the most pages read from one document, and the largest picture of a
    // page drawn: px wide, and px in all
    readonly property int pageCap: 5000
    readonly property int widthCap: 4096
    readonly property int areaCap: 24000000
    property int cacheCap: 600
    // (and it is held to that every so many pages drawn, while open)
    property int trimEvery: 100

    // the window's pane while it is up (modules/pdf/PdfPane)
    property var pane: null

    readonly property string cacheRoot: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/criticality/pdf"
    // this document's own folder: its path, size and time made one name,
    // so a changed file is never shown from an older picture
    property string docDir: ""

    // "page-width" names rendered and on disk; `renders` counts them, for
    // bindings to follow
    property var done: ({})
    property int renders: 0
    // "page-width" names that failed (shown as such, not asked again)
    property var failed: ({})
    // [{ page, width }] waiting, the newest asked first
    property var queue: []

    // the search: each page's text (null until pdftotext has run), and the
    // pages that hold the words looked for
    property var texts: null
    readonly property bool textReading: textRun.running
    property string query: ""
    // [{ page, line }] (1-based pages)
    property var hits: []

    function show(p: string): void {
        // (through its keeper: open elsewhere, it comes to you)
        Windows.summon("pdf", false);
        if (p)
            load(p);
    }

    // back after a restart of the shell (ShellApp.resumes); a file gone
    // since is not opened
    function resume(c: var): void {
        if (modes.includes(c.mode))
            mode = c.mode;
        const p = String(c.path ?? "");
        if (p.startsWith("/") && FileFacts.exists(p))
            load(p);
    }

    onOpenChanged: {
        if (open) {
            look.running = true;
        } else {
            queue = [];
            stopWorkers();
            trim();
        }
    }
    // a page being drawn for a document that is gone, or for a window that
    // is shut: stopped, not left to run to its time limit (a hostile PDF
    // held both workers for 30 s, and the next document drew nothing)
    function stopWorkers(): void {
        for (const w of workers) {
            w.job = "";
            w.running = false;
        }
    }
    // the cache held to its cap: when the window shuts, and every so many
    // pages while it is open (a long document read through left a picture
    // a page on disk until then)
    function trim(): void {
        if (prune.running)
            return;
        prune.command = ["sh", "-c", 'cd -- "$1" 2>/dev/null || exit 0; find . -name "*.png" -printf "%T@ %p\\n" | sort -rn | tail -n +"$2" | cut -d" " -f2- | xargs -r -d "\\n" rm -f --; find . -mindepth 1 -type d -empty -delete; [ -n "$3" ] && find "$3" -maxdepth 1 -name "*.png" -printf "%f\\n" 2>/dev/null; true', "sh", cacheRoot, String(cacheCap + 1), open ? docDir : ""];
        prune.running = true;
    }

    // a path made absolute (a relative one is the home folder's), so that
    // nothing a tool is handed can start with "-"
    function absolute(p: string): string {
        let s = String(p).trim();
        if (s.startsWith("file://"))
            s = decodeURIComponent(s.slice(7));
        if (s.startsWith("~/"))
            s = Quickshell.env("HOME") + s.slice(1);
        return s.startsWith("/") ? s : Quickshell.env("HOME") + "/" + s;
    }

    function load(p: string): void {
        const a = absolute(p);
        if (a === "")
            return;
        path = a;
        title = a.slice(a.lastIndexOf("/") + 1);
        pages = 0;
        allPages = 0;
        sizes = [];
        error = "";
        phase = "reading";
        done = {};
        failed = {};
        renders = 0;
        queue = [];
        stopWorkers();
        texts = null;
        hits = [];
        docDir = "";
        info.running = false;
        info.command = ["sh", "-c", 'for t in pdfinfo pdftocairo; do command -v "$t" >/dev/null || exit 127; done; stat -L -c "%s %Y" -- "$1" || exit 2; exec timeout 20 pdfinfo -f 1 -l "$2" -- "$1"', "sh", a, String(pageCap)];
        info.running = true;
    }

    // the width a page is drawn at, px: in steps of 128 (so a zoom near the
    // last reuses its pictures), capped in width and in area
    function widthFor(page: int, px: real): int {
        const s = sizes[page - 1];
        if (!s)
            return 0;
        const byArea = Math.floor(Math.sqrt(areaCap * s.w / s.h));
        return Math.max(128, Math.min(widthCap, byArea, Math.ceil(px / 128) * 128));
    }
    function nameOf(page: int, width: int): string {
        return page + "-" + width;
    }
    // the picture of a page at a width, or "" while it is not made (asks
    // for it); `renders` is read so a binding on this follows new pictures
    function picture(page: int, width: int, _renders: int): string {
        if (phase !== "ready" || width <= 0)
            return "";
        const n = nameOf(page, width);
        if (done[n])
            return "file://" + docDir + "/" + n + ".png";
        // (later, not inside the binding that called this: asking reads
        // and writes the queue, which a binding must not follow)
        // (Qt.callLater keeps only the last arguments of a function, so
        // the asks wait in a list it never notices change)
        if (!failed[n]) {
            asks.push([page, width]);
            Qt.callLater(flushAsks);
        }
        return "";
    }
    function broken(page: int, width: int, _renders: int): bool {
        return failed[nameOf(page, width)] === true;
    }
    readonly property var asks: []
    function flushAsks(): void {
        for (const a of asks.splice(0))
            ask(a[0], a[1]);
    }
    function ask(page: int, width: int): void {
        const n = nameOf(page, width);
        if (queue.some(j => j.name === n) || workers.some(w => w.job === n))
            return;
        queue = [
            {
                page: page,
                width: width,
                name: n
            }
        ].concat(queue);
        Qt.callLater(pump);
    }
    // a page scrolled out of view before its turn: not drawn after all
    function forget(page: int, width: int): void {
        const n = nameOf(page, width);
        if (queue.some(j => j.name === n))
            queue = queue.filter(j => j.name !== n);
        for (const w of workers) {
            if (w.job === n) {
                w.job = "";
                w.running = false;
            }
        }
    }
    function pump(): void {
        for (const w of workers) {
            if (w.running || queue.length === 0)
                continue;
            const j = queue[0];
            queue = queue.slice(1);
            // (a page asked for a document that has since gone)
            if (!sizes[j.page - 1])
                continue;
            w.job = j.name;
            w.dir = docDir;
            // Both sides are asked for, from the size the page is shown at
            // (read() holds a silly page to 1:8): with the height left to
            // pdftocairo a hair-thin page came out 1732 x 31176, twice the
            // cap in area, and a thinner one failed outright. The drawing
            // is a child of this shell and ends with it when the worker is
            // stopped; the folder is the user's alone.
            const s = sizes[j.page - 1];
            const high = Math.max(1, Math.round(j.width * s.h / s.w));
            w.command = ["sh", "-c", 'mkdir -p -m 700 -- "$1" || exit 1; trap \'kill "$c" 2>/dev/null\' TERM INT HUP; timeout 30 pdftocairo -png -singlefile -f "$3" -l "$3" -scale-to-x "$4" -scale-to-y "$6" -- "$2" "$1/$5.part" & c=$!; wait "$c" && mv -f -- "$1/$5.part.png" "$1/$5.png"', "sh", docDir, path, String(j.page), String(j.width), j.name, String(high)];
            w.running = true;
        }
    }
    function finished(w: var, code: int): void {
        const n = w.job;
        w.job = "";
        // (one for the document before this one is not this one's)
        if (n !== "" && phase === "ready" && w.dir === docDir) {
            if (code === 0) {
                done[n] = true;
            } else {
                failed[n] = true;
                if (code === 127)
                    tools = false;
            }
        }
        // (counted either way: a page that waited on this worker asks again)
        renders++;
        if (renders % trimEvery === 0)
            trim();
        pump();
    }

    // SEARCH: the words in any case, on every page; the text is read once
    function search(q: string): void {
        query = q.trim();
        if (query === "") {
            hits = [];
            return;
        }
        if (texts === null) {
            if (!textRun.running && phase === "ready") {
                textRun.command = ["sh", "-c", 'command -v pdftotext >/dev/null || exit 127; timeout 30 pdftotext -q -enc UTF-8 -l "$2" -- "$1" - | head -c 16000000', "sh", path, String(pageCap)];
                textRun.running = true;
            }
            return;
        }
        const ql = query.toLowerCase();
        const out = [];
        for (let i = 0; i < texts.length && out.length < 500; i++) {
            const t = texts[i];
            const at = t.toLowerCase().indexOf(ql);
            if (at < 0)
                continue;
            const from = t.lastIndexOf("\n", at) + 1;
            let to = t.indexOf("\n", at);
            if (to < 0)
                to = t.length;
            out.push({
                page: i + 1,
                line: t.slice(from, to).trim().slice(0, 160)
            });
        }
        hits = out;
    }

    readonly property var workers: [w0, w1]
    Process {
        id: w0

        property string job: ""
        property string dir: ""
        onExited: code => root.finished(w0, code)
    }
    Process {
        id: w1

        property string job: ""
        property string dir: ""
        onExited: code => root.finished(w1, code)
    }

    // are the tools there? (asked on every opening: installing poppler
    // while the window is shut is seen at once)
    Process {
        id: look

        command: ["sh", "-c", "command -v pdfinfo && command -v pdftocairo && command -v pdftotext"]
        onExited: code => root.tools = code === 0
    }

    Process {
        id: info

        property string said: ""
        stdout: StdioCollector {
            onStreamFinished: info.said = text
        }
        stderr: StdioCollector {
            id: infoErr
        }
        onExited: code => {
            if (code !== 0) {
                root.phase = "error";
                if (code === 127) {
                    root.tools = false;
                    root.error = "POPPLER'S TOOLS ARE NOT INSTALLED (pdfinfo, pdftocairo)";
                } else if (code === 124) {
                    root.error = "PDFINFO TOOK TOO LONG: THE FILE MAY BE BROKEN";
                } else {
                    const lines = (infoErr.text || "").trim().split("\n");
                    root.error = code === 2 ? "NO SUCH FILE" : "NOT A READABLE PDF: " + (lines[lines.length - 1] || "pdfinfo said no").slice(0, 160);
                }
                return;
            }
            FilePicker.opened("pdf", root.path);
            root.read(info.said);
        }
    }
    function read(out: string): void {
        const lines = out.split("\n");
        const stamp = lines.shift();
        const sizes = [];
        const rot = [];
        let count = 0;
        for (const l of lines) {
            let m = l.match(/^Pages:\s+(\d+)/);
            if (m)
                count = Number(m[1]);
            m = l.match(/^Title:\s+(.+)$/);
            if (m && m[1].trim() !== "")
                title = m[1].trim().slice(0, 200);
            m = l.match(/^Page\s+(\d+)\s+size:\s+([\d.]+) x ([\d.]+)/);
            if (m)
                sizes[Number(m[1]) - 1] = {
                    w: Number(m[2]),
                    h: Number(m[3])
                };
            m = l.match(/^Page\s+(\d+)\s+rot:\s+(\d+)/);
            if (m)
                rot[Number(m[1]) - 1] = Number(m[2]);
        }
        const n = Math.min(count, pageCap);
        const out2 = [];
        for (let i = 0; i < n; i++) {
            const s = sizes[i] ?? sizes[i - 1] ?? {
                w: 612,
                h: 792
            };
            // a silly page (a poster, a hair-thin strip) is shown no
            // wider than 1:8
            const w = Math.max(1, Math.min(s.w, s.h * 8)), h = Math.max(1, Math.min(s.h, s.w * 8));
            out2.push((rot[i] ?? 0) % 180 === 90 ? {
                w: h,
                h: w
            } : {
                w: w,
                h: h
            });
        }
        if (n === 0) {
            phase = "error";
            error = "THE DOCUMENT HAS NO PAGES";
            return;
        }
        allPages = count;
        root.sizes = out2;
        pages = n;
        docDir = cacheRoot + "/" + Qt.md5(path + " " + stamp);
        // what an earlier reading of this document left in the cache
        known.command = ["sh", "-c", 'cd -- "$1" 2>/dev/null || exit 0; find . -name "*.png" -exec touch -- {} +; ls', "sh", docDir];
        known.running = true;
    }
    Process {
        id: known

        stdout: StdioCollector {
            onStreamFinished: {
                const d = {};
                for (const f of text.split("\n"))
                    if (/^\d+-\d+\.png$/.test(f))
                        d[f.slice(0, -4)] = true;
                root.done = d;
                root.phase = "ready";
            }
        }
    }

    Process {
        id: textRun

        stdout: StdioCollector {
            onStreamFinished: {
                const t = text.split("\f");
                root.texts = t;
                root.search(root.query);
            }
        }
        onExited: code => {
            if (code === 127)
                root.tools = false;
        }
    }

    // the cache kept to CACHE_CAP pictures, the newest; run as the window
    // shuts
    Process {
        id: prune

        stdout: StdioCollector {
            // what is left of this document's pictures: a page whose
            // picture went is drawn again when next shown
            onStreamFinished: {
                if (!root.open)
                    return;
                const kept = {};
                for (const l of text.split("\n")) {
                    const n = l.slice(0, -4);
                    if (root.done[n])
                        kept[n] = true;
                }
                root.done = kept;
                root.renders++;
            }
        }
    }

    IpcHandler {
        target: "pdf"

        // records room, the PDF reader: pages drawn as you scroll,
        // zoom, fit, search, and dark, sepia and high-contrast modes
        function toggle(): void {
            if (root.open)
                Windows.summon("pdf", true);
            else
                root.show("");
        }
        function close(): void {
            root.open = false;
        }
        // open it, with a PDF ("" as it was)
        function open(path: string): void {
            root.show(path);
        }
    }
}
