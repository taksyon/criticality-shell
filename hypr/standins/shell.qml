// hypr/standins/shell.qml
//@ pragma ShellId crit-standins
//@ pragma IgnoreSystemSettings
// The stand-ins' windows: over a restart of the shell, one for each of its
// app windows, with that window's picture, to hold its place on screen until
// the new shell has opened it again. A process of its own, since it has to
// outlive the old shell; hypr/restart.sh starts it (`crit-shell standins`)
// before that is stopped, and nothing else does.
//
// What Hyprland is to do with them is in standins.lua beside this: which
// windows there are, how the stand-ins change places with them, and when
// they go. This only takes the pictures and shows them, and asks for that
// again after a config reload, which wipes it.
//
// A picture is of the window alone (never of the screen, so never of a
// lock screen), as the window drew it: Hyprland puts its opacity, blur,
// border and corners round the stand-in as it did round the window. It is
// in this process's memory only, and goes with it.
//
//   CRITICALITY_STANDINS=pids     the old shell's processes, between spaces
//   CRITICALITY_STANDINS_FOR=pid  the script that runs this: soon after it
//                               has gone they go
//   CRITICALITY_STANDINS_LOCKED=1  the screen is locked: no pictures
//   CRITICALITY_STAND_INS_SETTLE=ms  how long a new window gets to draw
//                               itself behind its stand-in (standins.lua's
//                               SETTLE), for a machine too slow for that
//
// As little as can be is imported: it must be up in no time.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    // how long to live whatever happens: longer than restart.sh waits for
    // the new shell, which tells them to go, and than standins.lua then
    // waits for the windows that shell said would come
    readonly property int life: 32000 + 2 * patience
    // the longest to wait for the pictures: half of what restart.sh waits
    // for all of it
    readonly property int patience: (Number(Quickshell.env("CRITICALITY_STAND_INS_WAIT") ?? 0) || 3) * 500
    readonly property string lua: `dofile("${Quickshell.shellPath("standins.lua")}")`
    readonly property var pids: (Quickshell.env("CRITICALITY_STANDINS") ?? "").split(/\s+/).map(Number).filter(p => p > 0)
    readonly property bool locked: Quickshell.env("CRITICALITY_STANDINS_LOCKED") === "1"
    readonly property int settle: Number(Quickshell.env("CRITICALITY_STAND_INS_SETTLE") ?? 0) || 0

    // no pictures: a plain surface holds each place
    property bool plain: locked

    // the windows to stand in for (standins.lua's list)
    property var windows: []
    // the pictures by window, as each is there
    property var pictures: ({})
    property bool held: false
    property bool pictured: false
    // the windows are opened with their picture in them: not before
    readonly property bool open: held && pictured
    // the ones that show theirs
    property var drawn: []
    property int gone: 0

    function quoted(s: string): string {
        return `"${String(s).replace(/["\\\x00-\x1f]/g, c => "\\" + String(c.charCodeAt(0)).padStart(3, "0"))}"`;
    }
    function hold(): void {
        const slots = windows.map(w => "{" + Object.keys(w).map(k => `${k} = ${typeof w[k] === "string" ? quoted(w[k]) : w[k]}`).join(", ") + "}");
        holding.exec(["hyprctl", "eval", `${lua}.hold({ pid = ${Quickshell.processId}, pids = { ${pids.join(", ")} }, life = ${life}, drawn = { ${drawn.join(", ")} }, locked = ${locked}, settle = ${settle > 0 ? settle : "nil"}, slots = { ${slots.join(", ")} } })`]);
    }
    // (the result itself is kept: the image goes with it)
    function picture(n: int, result: var): void {
        const all = Object.assign({}, pictures);
        all[n] = result;
        pictures = all;
        if (Object.keys(all).length >= windows.length)
            pictured = true;
    }

    Component.onCompleted: {
        if (pids.length === 0)
            Qt.quit();
    }

    Process {
        running: root.pids.length > 0
        command: ["hyprctl", "repl", `return ${root.lua}.list({ ${root.pids.join(", ")} })`]
        stdout: StdioCollector {
            onStreamFinished: {
                let said = null;
                try {
                    said = JSON.parse(text.trim());
                } catch (e) {}
                if (!said || said.windows.length === 0) {
                    console.warn(`stand-ins: no window to stand in for (${text.trim()})`);
                    Qt.quit();
                    return;
                }
                if (said.ask)
                    root.plain = true;
                root.windows = said.windows;
                root.pictured = root.plain;
                root.hold();
            }
        }
    }
    Process {
        id: holding
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim() === "ok")
                    root.held = true;
                else {
                    console.warn(`stand-ins: ${text.trim()}`);
                    if (!root.held)
                        Qt.quit();
                }
            }
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "configreloaded" && root.windows.length > 0)
                root.hold();
        }
    }

    Timer {
        interval: root.life
        running: true
        onTriggered: Qt.quit()
    }
    // (the script gone, a window the new shell said would come may yet be on
    // its way: `due`)
    Process {
        running: Number(Quickshell.env("CRITICALITY_STANDINS_FOR")) > 0
        command: ["sh", "-c", `while kill -0 ${Number(Quickshell.env("CRITICALITY_STANDINS_FOR"))} 2>/dev/null; do sleep 0.5; done; sleep 4; i=0; ` + `while [ $i -lt 16 ] && [ "$(hyprctl eval 'assert(_G.criticalityStandIns and _G.criticalityStandIns.due())' 2>/dev/null)" = ok ]; do sleep 0.5; i=$((i + 1)); done`]
        onExited: Qt.quit()
    }
    Timer {
        interval: root.patience
        running: root.windows.length > 0
        onTriggered: root.pictured = true
    }

    // Where the pictures are taken: a view shows the window only as long as
    // the window is there, so what it shows is kept as an image. A surface
    // of one see-through point, for the views to have something to draw on.
    LazyLoader {
        active: root.windows.length > 0 && !root.pictured
        PanelWindow {
            id: panel

            WlrLayershell.namespace: "crit-standins"
            WlrLayershell.layer: WlrLayer.Background
            exclusionMode: ExclusionMode.Ignore
            implicitWidth: 1
            implicitHeight: 1
            anchors.top: true
            anchors.left: true
            color: "transparent"
            mask: Region {}

            Repeater {
                model: root.windows

                // What is kept is this item, one px of the window's to a px
                // of the image. An item is kept at its size times the scale,
                // rounded: a multiple of 120 comes out whole at any scale
                // (they go by 120ths). The rest of it is see-through.
                Item {
                    id: sheet

                    required property var modelData

                    width: Math.ceil(view.width / 120) * 120
                    height: Math.ceil(view.height / 120) * 120

                    ScreencopyView {
                        id: view

                        readonly property var toplevel: Hyprland.toplevels.values.find(t => `0x${t.address}` === sheet.modelData.address)

                        captureSource: toplevel?.wayland ?? null
                        width: sourceSize.width / panel.devicePixelRatio
                        height: sourceSize.height / panel.devicePixelRatio
                        onHasContentChanged: {
                            if (hasContent)
                                Qt.callLater(() => sheet.grabToImage(r => root.picture(sheet.modelData.n, r)));
                        }
                    }
                }
            }
        }
    }

    Variants {
        model: root.open ? root.windows : []

        FloatingWindow {
            id: win

            required property var modelData

            title: modelData.title + "\u2060".repeat(modelData.n)
            implicitWidth: modelData.w
            implicitHeight: modelData.h
            color: image.status === Image.Ready ? "transparent" : "#0b0e0d"
            onClosed: {
                root.gone++;
                if (root.gone >= root.windows.length)
                    Qt.quit();
            }

            // It opens at a guess of its monitor's scale and draws itself
            // again once Hyprland has said: the first frame after that is
            // the one to show
            property bool drawn: false
            Connections {
                target: image.Window.window
                enabled: !win.drawn
                function onFrameSwapped(): void {
                    if (Math.abs(win.devicePixelRatio - win.modelData.scale) > 0.01)
                        return;
                    win.drawn = true;
                    root.drawn = root.drawn.concat(win.modelData.n);
                    Quickshell.execDetached(["hyprctl", "eval", `_G.criticalityStandIns.drawn(${win.modelData.n})`]);
                }
            }

            Image {
                id: image

                // one px of the picture to a px of the window, whose size in
                // px is rounded: at a scale of 1.6 a width of 571 is 914 px
                width: implicitWidth * win.width / Math.max(1, Math.round(win.width * win.devicePixelRatio))
                height: implicitHeight * win.height / Math.max(1, Math.round(win.height * win.devicePixelRatio))
                source: root.pictures[win.modelData.n]?.url ?? ""
                asynchronous: false
                cache: false
            }
        }
    }
}
