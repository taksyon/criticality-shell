// modules/storage/StoragePane.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components

// THE SPENT FUEL POOL: what fills a filesystem (services/Storage).
//   - The POOLS on the left: each mounted filesystem, fullest first, with
//     how full it is. Pick one to look in it.
//   - The directory looked at on the right, as a treemap: each directory
//     in it a block as big as what it holds (squarified, so the blocks stay
//     near square and can be compared). Click one to go into it; the path
//     along the top goes back up, as does UP or Backspace. What is in the
//     directory itself, not in a directory under it, is the hatched block.
//   - Hovering a block says its path and size. OPEN shows the directory in
//     the file manager.
//   crit-shell ipc call storage toggle | open [mount] | close
Item {
    id: pane

    // Escape with nothing of the pane's own left to back out of. No
    // window acts on it: Escape does not shut a window.
    signal dismissed

    Component.onCompleted: Storage.refreshMounts()

    readonly property var here: Storage.current
    // the blocks: the directories under this one, and what lies loose in it
    readonly property var items: {
        if (!here)
            return [];
        const out = here.children.filter(c => c.size > 0).map(c => ({
                    path: c.path,
                    name: c.name,
                    size: c.size,
                    loose: false
                }));
        const loose = here.total - here.children.reduce((n, c) => n + c.size, 0);
        if (loose > 0)
            out.push({
                path: Storage.path,
                name: "(files here)",
                size: loose,
                loose: true
            });
        out.sort((a, b) => b.size - a.size);
        return out;
    }
    // the hovered block, for the line along the bottom
    property var hovered: null

    // ---- squarified treemap (Bruls, Huizing, van Wijk) ----------------
    // Lay `list` (sizes, largest first) into w × h: fill rows along the
    // shorter side while that makes the worst aspect ratio in the row no
    // worse, then lay the row and go on in what is left.
    function squarify(list: var, w: real, h: real): var {
        const total = list.reduce((n, c) => n + c.size, 0);
        if (total <= 0 || w <= 0 || h <= 0)
            return [];
        const k = (w * h) / total;
        const areas = list.map(c => c.size * k);
        const out = [];
        let x = 0, y = 0, rw = w, rh = h;
        let i = 0;
        const worst = (row, side) => {
            const s = row.reduce((n, a) => n + a, 0);
            const mx = Math.max(...row), mn = Math.min(...row);
            return Math.max((side * side * mx) / (s * s), (s * s) / (side * side * mn));
        };
        while (i < areas.length) {
            const side = Math.min(rw, rh);
            let row = [areas[i]];
            let j = i + 1;
            while (j < areas.length && worst(row.concat([areas[j]]), side) <= worst(row, side)) {
                row.push(areas[j]);
                j++;
            }
            const sum = row.reduce((n, a) => n + a, 0);
            const thick = sum / side;
            let off = 0;
            for (let r = 0; r < row.length; r++) {
                const len = row[r] / thick;
                const it = list[i + r];
                if (rw >= rh)
                    out.push({
                        x: x,
                        y: y + off,
                        w: thick,
                        h: len,
                        item: it
                    });
                else
                    out.push({
                        x: x + off,
                        y: y,
                        w: len,
                        h: thick,
                        item: it
                    });
                off += len;
            }
            if (rw >= rh) {
                x += thick;
                rw -= thick;
            } else {
                y += thick;
                rh -= thick;
            }
            i = j;
        }
        return out;
    }

    // the crumbs from the mount down to here
    readonly property var crumbs: {
        const p = Storage.path, m = Storage.mount;
        if (!p)
            return [];
        const out = [
            {
                name: m,
                path: m
            }
        ];
        const rest = p.slice(m.length).split("/").filter(s => !!s);
        let at = m === "/" ? "" : m;
        for (const s of rest) {
            at += "/" + s;
            out.push({
                name: s,
                path: at
            });
        }
        return out;
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: pane.dismissed()
        Keys.onPressed: e => {
            if (e.key === Qt.Key_Backspace) {
                Storage.up();
                e.accepted = true;
            } else if (e.key === Qt.Key_F5) {
                Storage.rescan();
                e.accepted = true;
            }
        }

        // ---- header ------------------------------------------------------
        Item {
            id: header

            x: Tokens.t(20)
            y: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            height: Tokens.t(44)

            Rectangle {
                width: Tokens.t(4)
                height: parent.height
                color: Storage.scanning ? Colours.hazard : Colours.coolant
            }
            Column {
                x: Tokens.t(14)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(3)

                Txt {
                    text: "SPENT FUEL POOL"
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    text: Storage.scanning ? "SURVEYING " + Storage.scanningPath + "…" : pane.here ? [Storage.size(pane.here.total) + " IN " + Storage.path, pane.here.children.length + (pane.here.children.length === 1 ? " DIRECTORY" : " DIRECTORIES"), Storage.error].filter(s => !!s).join("  ·  ") : "PICK A POOL"
                    label: true
                    color: Storage.scanning ? Colours.hazard : Colours.coolant
                    font.pixelSize: Tokens.font.tiny
                }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(8)

                Key {
                    width: Tokens.t(64)
                    height: Tokens.t(36)
                    text: "UP"
                    enabled: !!Storage.path && Storage.path !== Storage.mount
                    onClicked: {
                        Sounds.play("tab");
                        Storage.up();
                    }
                }
                Key {
                    width: Tokens.t(84)
                    height: Tokens.t(36)
                    text: Storage.scanning ? "STOP" : "RESCAN"
                    lit: Storage.scanning
                    led: true
                    lamp: Colours.hazard
                    enabled: !!Storage.path
                    onClicked: {
                        Sounds.play("tab");
                        if (Storage.scanning)
                            Storage.cancel();
                        else
                            Storage.rescan();
                    }
                }
                Key {
                    width: Tokens.t(72)
                    height: Tokens.t(36)
                    text: "OPEN"
                    enabled: !!Storage.path
                    onClicked: {
                        Sounds.play("tab");
                        Storage.openInFiles(pane.hovered?.path ?? Storage.path);
                    }
                }
            }
        }

        // ---- the pools ---------------------------------------------------
        Column {
            id: pools

            x: Tokens.t(20)
            anchors.top: header.bottom
            anchors.topMargin: Tokens.t(16)
            width: Tokens.t(240)
            spacing: Tokens.t(6)

            Txt {
                text: "POOLS"
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }
            Repeater {
                model: Storage.mounts

                Rectangle {
                    id: pool

                    required property var modelData
                    readonly property bool chosen: Storage.mount === modelData.target
                    readonly property bool high: modelData.pcent >= Config.alarms.diskPercent

                    width: pools.width
                    height: Tokens.t(46)
                    color: chosen ? Colours.plate : "transparent"
                    border.width: 1
                    border.color: chosen ? Colours.coolant : poolMouse.containsMouse ? Colours.label : Colours.plate

                    Txt {
                        x: Tokens.t(8)
                        y: Tokens.t(5)
                        width: parent.width - Tokens.t(16)
                        elide: Text.ElideMiddle
                        text: pool.modelData.target
                        color: pool.chosen ? Colours.coolant : Colours.bright
                        font.pixelSize: Tokens.font.small
                    }
                    Txt {
                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.t(8)
                        y: Tokens.t(5)
                        text: pool.modelData.pcent + "%"
                        color: pool.high ? Colours.hazard : Colours.text
                        font.pixelSize: Tokens.font.small
                    }
                    // the level in the pool
                    Rectangle {
                        x: Tokens.t(8)
                        y: parent.height - Tokens.t(14)
                        width: parent.width - Tokens.t(16)
                        height: Tokens.t(6)
                        color: Colours.base
                        border.width: 1
                        border.color: Colours.plate

                        Rectangle {
                            width: parent.width * Math.min(1, pool.modelData.pcent / 100)
                            height: parent.height
                            color: pool.high ? Colours.hazard : Colours.coolant
                        }
                    }
                    MouseArea {
                        id: poolMouse

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Sounds.play("tab");
                            Storage.go(pool.modelData.target);
                        }
                    }
                }
            }
        }

        // ---- the path ----------------------------------------------------
        Flow {
            id: path

            anchors.left: pools.right
            anchors.leftMargin: Tokens.t(20)
            anchors.right: parent.right
            anchors.rightMargin: Tokens.t(20)
            anchors.top: header.bottom
            anchors.topMargin: Tokens.t(16)
            spacing: Tokens.t(4)

            Repeater {
                model: pane.crumbs

                Txt {
                    id: crumb

                    required property var modelData
                    required property int index
                    readonly property bool last: index === pane.crumbs.length - 1

                    text: (index > 0 ? "/ " : "") + modelData.name
                    color: last ? Colours.bright : crumbMouse.containsMouse ? Colours.coolant : Colours.label
                    font.pixelSize: Tokens.font.small

                    MouseArea {
                        id: crumbMouse

                        anchors.fill: parent
                        enabled: !crumb.last
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Sounds.play("tab");
                            Storage.go(crumb.modelData.path);
                        }
                    }
                }
            }
        }

        // ---- the treemap -------------------------------------------------
        Rectangle {
            id: map

            anchors.left: path.left
            anchors.right: path.right
            anchors.top: path.bottom
            anchors.topMargin: Tokens.t(10)
            anchors.bottom: hoverLine.top
            anchors.bottomMargin: Tokens.t(8)
            color: "transparent"
            border.width: 1
            border.color: Colours.plate

            readonly property var blocks: pane.squarify(pane.items, width - 2, height - 2)

            Repeater {
                model: map.blocks

                Rectangle {
                    id: block

                    required property var modelData
                    readonly property var item: modelData.item
                    readonly property bool hot: pane.hovered === item
                    // the biggest are warmest
                    readonly property real share: pane.here && pane.here.total > 0 ? item.size / pane.here.total : 0

                    x: 1 + modelData.x
                    y: 1 + modelData.y
                    width: Math.max(0, modelData.w)
                    height: Math.max(0, modelData.h)
                    color: item.loose ? Colours.base : Qt.tint(Colours.plate, Qt.alpha(share > 0.25 ? Colours.hazard : Colours.coolant, 0.12 + Math.min(0.4, share)))
                    border.width: 1
                    border.color: hot ? Colours.bright : Colours.base

                    HazardStripes {
                        anchors.fill: parent
                        anchors.margins: 1
                        visible: block.item.loose
                        opacity: 0.25
                    }
                    Column {
                        x: Tokens.t(6)
                        y: Tokens.t(4)
                        width: parent.width - Tokens.t(12)
                        visible: block.width > Tokens.t(60) && block.height > Tokens.t(36)
                        spacing: Tokens.t(2)

                        Txt {
                            width: parent.width
                            elide: Text.ElideRight
                            text: block.item.name
                            color: block.hot ? Colours.bright : Colours.text
                            font.pixelSize: Tokens.font.small
                        }
                        Txt {
                            width: parent.width
                            elide: Text.ElideRight
                            text: Storage.size(block.item.size)
                            label: true
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: block.item.loose ? Qt.ArrowCursor : Qt.PointingHandCursor
                        onEntered: pane.hovered = block.item
                        onExited: if (pane.hovered === block.item)
                            pane.hovered = null
                        onClicked: {
                            if (block.item.loose)
                                return;
                            Sounds.play("tab");
                            pane.hovered = null;
                            Storage.go(block.item.path);
                        }
                    }
                }
            }

            Txt {
                anchors.centerIn: parent
                visible: map.blocks.length === 0
                text: Storage.scanning ? "SURVEYING…" : !Storage.path ? "NO POOL PICKED" : "NOTHING READ HERE"
                label: true
                color: Colours.label
            }
        }

        // ---- what is under the pointer -----------------------------------
        Txt {
            id: hoverLine

            anchors.left: path.left
            anchors.right: path.right
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Tokens.t(14)
            elide: Text.ElideMiddle
            text: pane.hovered ? `${pane.hovered.loose ? pane.hovered.path + " (files in it)" : pane.hovered.path}  ·  ${Storage.size(pane.hovered.size)}` + (pane.here && pane.here.total > 0 ? `  ·  ${Math.round(pane.hovered.size * 100 / pane.here.total)}%` : "") : "CLICK A BLOCK TO GO INTO IT  ·  BACKSPACE GOES UP  ·  F5 RESCANS"
            label: !pane.hovered
            color: pane.hovered ? Colours.bright : Colours.label
            font.pixelSize: Tokens.font.small
        }
    }
}
