// modules/mimic/MimicPanel.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.config
import qs.services
import qs.components

// MIMIC PANEL: every workspace as a board, the way a plant's mimic diagram
// shows every line at once. Each board holds its windows as live pictures
// where they really sit, scaled down. Click a board to go to that
// workspace, click a window to go to it, drag a window onto another board
// to move it there (you stay put). The last board is an empty one, the
// next workspace up, to drag a window out onto. Escape, or a click off the
// boards, closes it. One overlay per screen; only the focused screen's
// takes the keyboard.
//   crit-shell ipc call mimic toggle | open | close
Variants {
    model: Quickshell.screens

    PanelWindow {
        id: root

        required property ShellScreen modelData

        // the window being dragged: {target, ws} and where the ghost is
        property var dragging: null
        property point dragAt: Qt.point(0, 0)
        property string dropOn: ""

        // the workspaces as boards: {key, label, ws (dispatch name), mon, wins}
        // (the desk widgets are on none: they are not windows to carry about)
        readonly property var boards: {
            const all = Hyprland.workspaces.values;
            const normal = all.filter(w => w.id > 0).sort((a, b) => a.id - b.id);
            const special = all.filter(w => Hypr.isSpecial(w) && w.toplevels.values.some(t => !Hypr.isWidget(t)));
            const out = normal.map(w => ({
                        key: String(w.id),
                        label: w.name && w.name !== String(w.id) ? `${w.id} ${w.name}` : String(w.id),
                        ws: String(w.id),
                        mon: w.monitor,
                        live: w,
                        wins: w.toplevels.values.filter(t => !Hypr.isWidget(t))
                    }));
            const next = normal.length ? normal[normal.length - 1].id + 1 : 1;
            out.push({
                key: String(next),
                label: `${next} SPARE`,
                ws: String(next),
                mon: Hyprland.focusedMonitor,
                live: null,
                wins: []
            });
            for (const w of special)
                out.push({
                    key: w.name,
                    label: "S " + Hypr.trimSpecial(w.name).toUpperCase(),
                    ws: w.name.startsWith("special:") ? w.name : "special:" + Hypr.trimSpecial(w.name),
                    mon: w.monitor,
                    live: w,
                    wins: w.toplevels.values.filter(t => !Hypr.isWidget(t))
                });
            return out;
        }
        readonly property int columns: Math.max(1, Math.ceil(Math.sqrt(boards.length * 16 / 9 * height / Math.max(1, width))))
        readonly property int rows: Math.max(1, Math.ceil(boards.length / columns))
        readonly property real gap: Tokens.s(18)
        readonly property real boardWidth: Math.min((width - Tokens.s(120) - gap * (columns - 1)) / columns, ((height - Tokens.s(160) - gap * (rows - 1)) / rows - Tokens.s(24)) * 16 / 9)
        readonly property real boardHeight: boardWidth * 9 / 16

        function close(): void {
            Mimic.open = false;
        }
        function addressOf(t: HyprlandToplevel): string {
            return t?.address ? "address:" + (t.address.startsWith("0x") ? t.address : "0x" + t.address) : "";
        }
        // the board under a point of this window, by key ("" none)
        function boardAt(x: real, y: real): string {
            for (let i = 0; i < repeater.count; i++) {
                const b = repeater.itemAt(i);
                if (!b)
                    continue;
                const p = b.mapFromItem(null, x, y);
                if (p.x >= 0 && p.y >= 0 && p.x < b.width && p.y < b.height)
                    return b.modelData.key;
            }
            return "";
        }

        // positions only reach lastIpcObject on a refresh
        Component.onCompleted: Hyprland.refreshToplevels()

        screen: modelData
        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true
        exclusionMode: ExclusionMode.Ignore
        color: Colours.alpha(Colours.crust, 0.82)
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "criticality-mimic"
        WlrLayershell.keyboardFocus: modelData.name === Hyprland.focusedMonitor?.name ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        MouseArea {
            anchors.fill: parent
            onClicked: root.close()
        }

        Item {
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: root.close()
        }

        // MIMIC PANEL ............................ 6 WORKSPACES
        Item {
            id: header

            x: (root.width - grid.width) / 2
            y: grid.y - Tokens.s(40)
            width: grid.width
            height: Tokens.s(20)

            Rectangle {
                width: Tokens.s(3)
                height: parent.height
                color: Colours.accent
            }
            Txt {
                x: Tokens.s(12)
                anchors.verticalCenter: parent.verticalCenter
                text: "MIMIC PANEL"
                font.pixelSize: Tokens.font.large
                font.letterSpacing: Tokens.font.tracking
            }
            Txt {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                label: true
                text: root.dragging ? "DROP ON A BOARD TO MOVE" : `${root.boards.filter(b => b.live && b.live.id > 0).length} WORKSPACES · DRAG A WINDOW TO MOVE IT`
            }
        }

        Grid {
            id: grid

            anchors.centerIn: parent
            anchors.verticalCenterOffset: Tokens.s(16)
            columns: root.columns
            spacing: root.gap

            PowerOn {
                target: grid
                running: true
            }

            Repeater {
                id: repeater

                model: root.boards

                Item {
                    id: board

                    required property var modelData
                    readonly property bool here: modelData.live && Hyprland.focusedWorkspace === modelData.live
                    readonly property bool target: root.dropOn === modelData.key && root.dragging && root.dragging.ws !== modelData.key
                    // the monitor the workspace is on, in layout coordinates
                    readonly property var mon: modelData.mon?.lastIpcObject ?? ({})
                    readonly property bool turned: (mon.transform ?? 0) % 2 === 1
                    readonly property real monX: mon.x ?? 0
                    readonly property real monY: mon.y ?? 0
                    readonly property real monW: Math.max(1, (turned ? mon.height : mon.width) ?? 1920) / (mon.scale || 1)
                    readonly property real monH: Math.max(1, (turned ? mon.width : mon.height) ?? 1080) / (mon.scale || 1)
                    readonly property real k: Math.min(face.width / monW, face.height / monH)

                    width: root.boardWidth
                    height: root.boardHeight + Tokens.s(24)

                    Txt {
                        id: legend

                        label: true
                        height: Tokens.s(20)
                        color: board.here ? Colours.accent : Colours.label
                        text: board.modelData.label + (board.modelData.wins.length ? ` · ${board.modelData.wins.length}` : "")
                    }

                    Rectangle {
                        id: face

                        y: Tokens.s(24)
                        width: parent.width
                        height: root.boardHeight
                        color: Colours.frame
                        border.width: board.here || board.target ? 2 : 1
                        border.color: board.target ? Colours.coolant : board.here ? Colours.accent : (boardMouse.containsMouse ? Colours.edgeStrong : Colours.edge)
                        clip: true

                        MouseArea {
                            id: boardMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                Sounds.play("tab");
                                const m = board.modelData;
                                if (m.ws.startsWith("special:"))
                                    Hypr.toggleSpecial(m.ws);
                                else
                                    Hypr.focusWorkspace(m.ws);
                                root.close();
                            }
                        }

                        // the screen's own area within the board
                        Item {
                            id: area

                            anchors.centerIn: parent
                            width: board.monW * board.k
                            height: board.monH * board.k

                            Repeater {
                                model: board.modelData.wins

                                Item {
                                    id: win

                                    required property HyprlandToplevel modelData
                                    readonly property var ipc: modelData.lastIpcObject ?? ({})
                                    readonly property bool lifted: root.dragging && root.dragging.target === root.addressOf(modelData)

                                    x: ((ipc.at?.[0] ?? board.monX) - board.monX) * board.k
                                    y: ((ipc.at?.[1] ?? board.monY) - board.monY) * board.k
                                    width: Math.max(Tokens.s(12), (ipc.size?.[0] ?? board.monW / 2) * board.k)
                                    height: Math.max(Tokens.s(12), (ipc.size?.[1] ?? board.monH / 2) * board.k)
                                    z: ipc.floating ? 1 : 0
                                    opacity: lifted ? 0.35 : 1
                                    visible: !ipc.hidden

                                    Rectangle {
                                        anchors.fill: parent
                                        color: Colours.crust
                                    }
                                    ScreencopyView {
                                        id: shot

                                        anchors.fill: parent
                                        captureSource: win.modelData.wayland ?? null
                                        live: true
                                        paintCursor: false
                                        constraintSize: Qt.size(win.width, win.height)
                                    }
                                    Txt {
                                        anchors.centerIn: parent
                                        width: parent.width - Tokens.s(6)
                                        visible: !shot.hasContent
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                        label: true
                                        text: win.ipc.class ?? ""
                                    }
                                    Rectangle {
                                        anchors.fill: parent
                                        color: "transparent"
                                        border.width: 1
                                        border.color: winMouse.containsMouse ? Colours.accent : Colours.alpha(Colours.edge, 0.8)
                                    }

                                    MouseArea {
                                        id: winMouse

                                        property point from
                                        property bool dragged

                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                        onPressed: m => {
                                            from = Qt.point(m.x, m.y);
                                            dragged = false;
                                        }
                                        onPositionChanged: m => {
                                            if (!pressed)
                                                return;
                                            const p = mapToItem(null, m.x, m.y);
                                            if (!root.dragging && Math.hypot(m.x - from.x, m.y - from.y) > Tokens.s(6)) {
                                                root.dragging = {
                                                    target: root.addressOf(win.modelData),
                                                    ws: board.modelData.key,
                                                    w: win.width,
                                                    h: win.height,
                                                    picture: win.modelData.wayland ?? null
                                                };
                                                dragged = true;
                                                Sounds.play("lift");
                                            }
                                            if (root.dragging) {
                                                root.dragAt = p;
                                                root.dropOn = root.boardAt(p.x, p.y);
                                            }
                                        }
                                        onReleased: {
                                            const d = root.dragging;
                                            if (!d)
                                                return;
                                            const onto = root.boards.find(b => b.key === root.dropOn);
                                            root.dragging = null;
                                            root.dropOn = "";
                                            if (onto && onto.key !== d.ws) {
                                                Sounds.play("drop");
                                                Mimic.move(d.target, onto.ws);
                                            }
                                        }
                                        onCanceled: {
                                            root.dragging = null;
                                            root.dropOn = "";
                                        }
                                        onClicked: {
                                            if (dragged || root.dragging)
                                                return;
                                            Sounds.play("tab");
                                            const a = win.modelData.address;
                                            root.close();
                                            Hypr.focusWindow(a.startsWith("0x") ? a : "0x" + a);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // the window in hand, under the pointer
        Item {
            visible: !!root.dragging
            x: root.dragAt.x - width / 2
            y: root.dragAt.y - height / 2
            width: root.dragging?.w ?? 0
            height: root.dragging?.h ?? 0
            z: 10

            ScreencopyView {
                anchors.fill: parent
                captureSource: root.dragging?.picture ?? null
                live: true
                paintCursor: false
                constraintSize: Qt.size(parent.width, parent.height)
            }
            Rectangle {
                anchors.fill: parent
                color: "transparent"
                border.width: 2
                border.color: Colours.coolant
            }
        }
    }
}
