// services/SharePicker.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Criticality
import qs.config

// What a program that asks to share the screen may see, asked in the
// shell's own plate (modules/sharepicker/SharePlate; recording.sharePicker,
// off by default).
//
// xdg-desktop-portal-hyprland runs its screencopy:custom_picker_binary,
// crit-share-picker (hypr/share-picker.sh), with what there is to share in
// its environment, and reads the choice from its output. The script puts
// the lists in a directory of its own in $XDG_RUNTIME_DIR
// (criticality-share-ask.XXXXXX), says so here (ask) and waits for a file
// `answer` in it. With the setting off, another request up, or no answer
// from the shell (it was restarted, say), the script runs Hyprland's own
// picker instead, so that sharing never depends on this.
//
// The lists, as the portal writes them (its 1.5.0, ScreencopyShared.cpp):
//   windows     <id>[HC>]<class>[HT>]<title>[HE>]<address, decimal>[HA>] …
//   outputs     <name's length>:<name>:<x>:<y>:<width>:<height>; …
//   workspaces  <name's length>:<name>:<id>; …
// (lengths in bytes), and the answer it takes:
//   [SELECTION]<r, to allow a restore token>/screen:<name>
//                                           /window:<id>
//                                           /workspace-id:<id>
//                                           /region:<name>@<x>,<y>,<w>,<h>
// (a region from the screen's own corner, in its logical px). Nothing is a
// refusal.
Singleton {
    id: root

    // the directory of the request that is up, "" for none
    property string asked: ""
    readonly property bool up: asked !== ""

    // what there is to share, an entry each: { pick, title, detail, icon,
    // source }, `pick` the answer it makes, `source` what its picture is
    // taken of (null: none to be had)
    property var screens: []
    property var windows: []
    property var workspaces: []
    // the region drawn: { pick, title }, or null
    property var region: null
    // what is picked, "" for nothing yet: nothing is at first, so that an
    // Enter meant for the program under the plate shares nothing
    property string picked: ""
    // the program may ask for the same again without the plate
    property bool token: false
    // a region is being drawn (slurp has the screen)
    readonly property bool drawing: slurp.running

    // the plate's card while it is up (modules/sharepicker/SharePlate)
    property Item card: null

    readonly property string runDir: Quickshell.env("XDG_RUNTIME_DIR") ?? ""

    function share(): void {
        if (up && picked !== "")
            answer(`[SELECTION]${token ? "r" : ""}/${picked}`);
    }
    function cancel(): void {
        if (up)
            answer("cancel");
    }
    function answer(text: string): void {
        // (a request whose script has gone is not written to: that would
        // make its directory again)
        if (alive(asked)) {
            reply.path = asked + "/answer";
            // (the request after it: a FileView doesn't write the text it
            // wrote last, so the same choice twice running was never told)
            reply.setText(text + "\n" + asked + "\n");
        }
        put();
    }
    // the plate down
    function put(): void {
        if (drawing)
            slurp.signal(15);
        asked = "";
        picked = "";
        region = null;
        screens = [];
        windows = [];
        workspaces = [];
    }
    function alive(dir: string): bool {
        return FileFacts.exists(dir + "/windows");
    }

    // a request's lists read, and the plate up. "up", or why not.
    function take(dir: string): string {
        if (!Config.recording.sharePicker)
            return "off";
        if (runDir === "" || !dir.startsWith(runDir + "/criticality-share-ask.") || !/^[A-Za-z0-9]+$/.test(dir.slice(runDir.length + 23)) || !alive(dir))
            return "no such request";
        if (up && alive(asked))
            return "busy";
        put();
        const outs = readOutputs(read(dir + "/outputs"));
        screens = outs.map(o => ({
                    pick: "screen:" + o.name,
                    title: o.name,
                    detail: `${o.width} × ${o.height}`,
                    icon: "",
                    source: Quickshell.screens.find(s => s.name === o.name) ?? null
                }));
        windows = readWindows(read(dir + "/windows"));
        workspaces = readWorkspaces(read(dir + "/workspaces"));
        token = FileFacts.exists(dir + "/token");
        asked = dir;
        return "up";
    }

    // ---- the lists --------------------------------------------------------
    function read(file: string): string {
        // (the script's own files: small, and never a pipe)
        if (FileFacts.plainSize(file) <= 0)
            return "";
        list.path = file;
        list.reload();
        const text = list.text();
        list.path = "";
        return text;
    }
    // the windows, the one last used first
    function readWindows(text: string): var {
        const out = [];
        const tops = Hyprland.toplevels.values;
        for (const entry of text.split("[HA>]")) {
            const m = /^(\d+)\[HC>\]([^]*?)\[HT>\]([^]*)\[HE>\](\d+)$/.exec(entry);
            if (!m)
                continue;
            const address = Number(m[4]).toString(16);
            const top = Number(m[4]) > 0 ? tops.find(t => t.address === address) : undefined;
            out.push({
                pick: "window:" + m[1],
                title: m[3].trim() || m[2] || "WINDOW",
                detail: m[2],
                icon: Quickshell.iconPath(DesktopEntries.heuristicLookup(m[2])?.icon ?? "", true),
                source: top?.wayland ?? null,
                last: top?.lastIpcObject?.focusHistoryID ?? 1e6
            });
        }
        return out.sort((a, b) => a.last - b.last);
    }
    // `<bytes>:<name>:` at the start of a string of bytes: [name, rest]
    function named(bytes: string): var {
        const m = /^(\d+):/.exec(bytes);
        const from = m?.[0].length ?? 0;
        const to = from + Number(m?.[1] ?? 0);
        if (!m || bytes[to] !== ":")
            return null;
        try {
            return [decodeURIComponent(escape(bytes.slice(from, to))), bytes.slice(to + 1)];
        } catch (e) {
            return null;
        }
    }
    function readList(text: string, tail: var): var {
        const out = [];
        let rest = unescape(encodeURIComponent(text));
        while (rest !== "") {
            const got = named(rest);
            const m = got ? tail.exec(got[1]) : null;
            if (!m)
                break;
            out.push([got[0], ...m.slice(1)]);
            rest = got[1].slice(m[0].length);
        }
        return out;
    }
    function readOutputs(text: string): var {
        return readList(text, /^(-?\d+):(-?\d+):(\d+):(\d+);/).map(o => ({
                    name: o[0],
                    width: Number(o[3]),
                    height: Number(o[4])
                }));
    }
    function readWorkspaces(text: string): var {
        return readList(text, /^(\d+);/).map(w => ({
                    pick: "workspace-id:" + w[1],
                    title: w[0],
                    detail: "WORKSPACE",
                    icon: "",
                    source: null
                }));
    }
    FileView {
        id: list

        preload: false
        blockAllReads: true
        printErrors: false
    }
    FileView {
        id: reply

        preload: false
        blockWrites: true
        atomicWrites: true
        printErrors: false
    }

    // ---- a region ---------------------------------------------------------
    function draw(): void {
        if (up && !drawing)
            slurp.running = true;
    }
    Process {
        id: slurp

        // (stdin from nothing, as the recorder's; the format is the one the
        // portal's own picker asks it for: the screen, then the box from
        // that screen's corner)
        command: ["sh", "-c", "exec slurp -f '%o %X %Y %W %H' </dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const m = /^(\S+) (\d+) (\d+) ([1-9]\d*) ([1-9]\d*)\s*$/.exec(text);
                // (Escape, or a click with no box: as it was)
                if (!m || !root.up || !root.screens.some(s => s.title === m[1]))
                    return;
                root.region = {
                    pick: `region:${m[1]}@${m[2]},${m[3]},${m[4]},${m[5]}`,
                    title: `${m[4]} × ${m[5]} on ${m[1]}, at ${m[2]}, ${m[3]}`
                };
                root.picked = root.region.pick;
            }
        }
    }

    // the script stopped meanwhile (the portal gave up): the plate goes
    Timer {
        running: root.up
        interval: 1000
        repeat: true
        onTriggered: if (!root.alive(root.asked))
            root.put()
    }

    IpcHandler {
        target: "sharePicker"

        // for crit-share-picker, the screen-share portal's picker: the
        // request in a directory of its own, asked in the shell's plate
        // (up), or why it is not (off: recording.sharePicker)
        function ask(request: string): string {
            return root.take(request);
        }
        // whether that request is still up (yes or no)
        function waiting(request: string): string {
            return root.up && root.asked === request ? "yes" : "no";
        }
        // refuse the request that is up, as CANCEL does
        function cancel(): void {
            root.cancel();
        }
    }
}
