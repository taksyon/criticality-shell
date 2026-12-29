// modules/popouts/WindowPanel.qml
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.services
import qs.components

// ACTIVE LOAD: what's on the focused window, and keys to act on it: float,
// pin, fullscreen, move to a workspace, close. Every key names the window by
// its address, the one shown here, not whatever has focus by the time the
// key is pressed. CLOSE asks the window to go; the key beside it, held, kills
// the window's process, or shuts the window alone where that process is this
// shell.
Panel {
    id: root

    readonly property HyprlandToplevel w: Hypr.activeToplevel
    readonly property var ipc: w?.lastIpcObject ?? ({})
    // the window as Hyprland names it in a dispatcher ("address:0x...")
    readonly property string target: w?.address ? "address:" + (w.address.startsWith("0x") ? w.address : "0x" + w.address) : ""
    readonly property bool floating: !!ipc.floating
    readonly property bool pinned: !!ipc.pinned
    readonly property bool fullscreen: (ipc.fullscreen ?? 0) > 0
    property bool choosing: false
    // a window of the shell's own process, which has everything else of the
    // shell in it too: never to be signalled. (An app in a process of its
    // own, Hypr.appPids, is one to kill as any other.)
    readonly property bool inCore: ipc.pid === Quickshell.processId

    // The held key. The shell's own window is shut from inside, through its
    // app, as its own close does it (what is unsaved is kept or asked
    // about, and the app knows it is shut); one with no entry in the
    // registry (a file picker, the darkroom, a tool's) is asked to go. An
    // app in its own process is let go first, or its keeper would start it
    // again for the window it still wants.
    function end(): void {
        const pid = ipc.pid ?? 0;
        if (!(pid > 0) || !target)
            return;
        const app = Hypr.ours(pid) ? ShellApps.titled(w?.title ?? "") : null;
        if (app)
            app.close();
        if (pid !== Quickshell.processId)
            Quickshell.execDetached(["kill", "-KILL", String(pid)]);
        else if (!app)
            Hypr.closeWindow(target);
        refresh.restart();
    }

    // a window dispatcher on the shown window: `lua` the hl.dsp call with
    // the window put in as WIN, `legacy` the old dispatcher's line
    function act(lua: string, legacy: string): void {
        if (!target)
            return;
        Hypr.dispatch(Hyprland.usingLua ? lua.replace("WIN", Hypr.lua(target)) : legacy.replace("WIN", target));
        // lastIpcObject only moves on a refresh, so the keys catch up
        refresh.restart();
    }

    function moveTo(ws: string): void {
        act(`hl.dsp.window.move({ window = WIN, workspace = ${Hypr.lua(ws)}, follow = false })`, `movetoworkspacesilent ${ws},WIN`);
        choosing = false;
    }

    onWChanged: choosing = false
    // a hold is for the window it began on, never the next one in focus
    onTargetChanged: held.release()

    Timer {
        id: refresh

        interval: 120
        onTriggered: Hyprland.refreshToplevels()
    }

    title: "Active Load"
    tag: ipc.xwayland ? "XWAYLAND" : "WAYLAND"
    accent: Colours.coolant

    ColumnLayout {
        width: Tokens.s(320)
        spacing: Tokens.s(8)

        Txt {
            Layout.fillWidth: true
            text: String(root.ipc.class ?? "").toUpperCase()
            color: Colours.coolant
            font.pixelSize: Tokens.font.small
            font.weight: Font.Bold
            font.letterSpacing: Tokens.font.tracking
            elide: Text.ElideRight
        }
        Txt {
            Layout.fillWidth: true
            text: root.w?.title ?? ""
            color: Colours.bright
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
        }

        Divider {
            Layout.fillWidth: true
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 3
            columnSpacing: Tokens.s(10)
            rowSpacing: Tokens.s(6)

            Stat {
                label: "WORKSPACE"
                value: Hypr.isSpecial(root.w?.workspace) ? Hypr.trimSpecial(root.w.workspace.name) : (root.w?.workspace?.id ?? "—")
            }
            Stat {
                label: "PID"
                value: root.ipc.pid ?? "—"
            }
            Stat {
                label: "SIZE"
                value: root.ipc.size ? root.ipc.size[0] + "×" + root.ipc.size[1] : "—"
            }
            Stat {
                label: "MODE"
                value: root.ipc.fullscreen ? "FULLSCREEN" : root.ipc.floating ? "FLOATING" : "TILED"
            }
            Stat {
                label: "PINNED"
                value: root.ipc.pinned ? "YES" : "NO"
            }
            Stat {
                label: "GROUP"
                value: root.ipc.grouped?.length ? root.ipc.grouped.length : "—"
            }
        }

        Divider {
            Layout.fillWidth: true
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.s(6)
            enabled: root.target !== ""

            Key {
                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.s(34)
                text: "FLOAT"
                latch: true
                led: true
                lit: root.floating
                lamp: Colours.coolant
                onClicked: {
                    Sounds.play("key-down");
                    root.act("hl.dsp.window.float({ action = \"toggle\", window = WIN })", "togglefloating WIN");
                }
            }
            // pinning only holds for a floating window
            Key {
                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.s(34)
                text: "PIN"
                latch: true
                led: true
                lit: root.pinned
                lamp: Colours.coolant
                enabled: root.floating
                onClicked: {
                    Sounds.play("key-down");
                    root.act("hl.dsp.window.pin({ action = \"toggle\", window = WIN })", "pin WIN");
                }
            }
            Key {
                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.s(34)
                text: "FULL"
                latch: true
                led: true
                lit: root.fullscreen
                lamp: Colours.coolant
                onClicked: {
                    Sounds.play("key-down");
                    // the legacy dispatcher only knows the focused window
                    if (!Hyprland.usingLua)
                        Hypr.focusWindow(root.w.address);
                    root.act("hl.dsp.window.fullscreen({ mode = \"fullscreen\", window = WIN })", "fullscreen 0");
                }
            }
            Key {
                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.s(34)
                text: "MOVE"
                latch: true
                lit: root.choosing
                onClicked: {
                    Sounds.play("tab");
                    root.choosing = !root.choosing;
                }
            }
        }

        // the workspaces to send it to: the numbered ones, then the specials
        // that are open
        Flow {
            Layout.fillWidth: true
            visible: root.choosing
            spacing: Tokens.s(6)

            Repeater {
                model: {
                    const out = [];
                    for (let i = 1; i <= Math.max(1, Config.bar.workspaces.shown); i++)
                        out.push(String(i));
                    for (const ws of Hypr.workspaces.values)
                        if (Hypr.isSpecial(ws) && !out.includes(ws.name))
                            out.push(ws.name);
                    if (!out.includes("special:special"))
                        out.push("special:special");
                    return out;
                }

                Key {
                    required property string modelData

                    width: Tokens.s(modelData.startsWith("special:") ? 72 : 34)
                    height: Tokens.s(30)
                    text: modelData.startsWith("special:") ? Hypr.trimSpecial(modelData) : modelData
                    lit: modelData === (Hypr.isSpecial(root.w?.workspace) ? root.w.workspace.name : String(root.w?.workspace?.id ?? ""))
                    led: true
                    onClicked: {
                        Sounds.play("key-down");
                        root.moveTo(modelData);
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.s(6)
            enabled: root.target !== ""

            Key {
                Layout.preferredWidth: Tokens.s(80)
                Layout.preferredHeight: Tokens.s(40)
                text: "CLOSE"
                lamp: Colours.hazard
                onClicked: {
                    // the SCRAM has its own sound
                    if (!Hypr.scramOn || !Config.closeEffect.sound)
                        Sounds.play("dismiss");
                    if (root.target) {
                        Hypr.closeWindow(root.target);
                        refresh.restart();
                    }
                }
            }
            // for a window that won't close: SIGKILL to its process, but
            // never to the shell's own (`end`)
            HoldButton {
                id: held

                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.s(40)
                label: root.inCore ? "HOLD TO SHUT" : "HOLD TO KILL"
                detail: root.inCore ? "THIS WINDOW ONLY" : root.ipc.pid ? "SIGKILL · PID " + root.ipc.pid : "NO PID"
                icon: root.inCore ? "close" : "dangerous"
                accent: root.inCore ? Colours.hazard : Colours.red
                enabled: (root.ipc.pid ?? 0) > 0
                onActivated: root.end()
            }
        }
    }
}
