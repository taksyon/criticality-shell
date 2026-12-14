pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Criticality
import qs.config
import qs.services
import qs.components

// Workspaces as fuel assemblies: a column of hex cells on a plate.
//   active    red hex, glowing, bright number
//   occupied  teal hex, with a pip per window
//   empty     dim outline
//   urgent    flashing amber
// A red rail on the plate's edge runs to the active cell, its leading end
// moving first and the trailing end following (Caelestia's stretch). It
// moves like a signal on a bad line, not a part: it steps in blocks, drops
// out, throws coolant-teal echoes beside itself, and stutters as it locks
// on.
// A special workspace shows as an amber cell below the rest.
Item {
    id: root

    required property HyprlandMonitor monitor
    required property Item popouts
    readonly property string popoutName: ""
    readonly property bool shown: Hypr.available

    readonly property int activeId: monitor?.activeWorkspace?.id ?? 1
    readonly property int shownCount: Math.max(1, Config.bar.workspaces.shown)
    readonly property HyprlandWorkspace special: Hypr.specialWorkspaceFor(monitor)

    readonly property list<int> ids: {
        if (Config.bar.workspaces.showEmpty) {
            const start = Math.floor((Math.max(1, activeId) - 1) / shownCount) * shownCount;
            return Array.from({ length: shownCount }, (_, i) => start + i + 1);
        }
        const perMon = Config.bar.workspaces.perMonitor;
        const list = Hypr.workspaces.values
            .filter(w => w.id > 0 && (!perMon || w.monitor === root.monitor) && (w.toplevels.values.length > 0 || w.id === root.activeId))
            .map(w => w.id)
            .sort((a, b) => a - b);
        if (!list.includes(activeId) && activeId > 0)
            list.push(activeId);
        return list.slice(0, Math.max(shownCount, list.indexOf(activeId) + 1));
    }

    readonly property int cellSize: 34
    readonly property int activeIndex: ids.indexOf(activeId)

    implicitWidth: Tokens.bar.inner
    implicitHeight: column.implicitHeight + 10 + (special ? specialCell.height + 6 : 0)

    Behavior on implicitHeight {
        Anim {}
    }

    Plate {
        anchors.fill: parent
        accent: Colours.accent
    }

    // the indicator rail
    Rectangle {
        id: rail

        property real railTop: 0
        property real railBottom: 0
        readonly property real targetTop: column.y + root.activeIndex * (root.cellSize + column.spacing) + 4

        // the rail is drawn on a coarse grid, so it jumps rather than glides
        readonly property real step: 5
        readonly property real shownTop: Math.round(railTop / step) * step
        readonly property real shownBottom: Math.max(shownTop + 2, Math.round(railBottom / step) * step)
        readonly property bool moving: topAnim.running || bottomAnim.running
        // re-rolled every few frames while moving; drives every glitch
        property real noise: 0
        property real noise2: 0

        visible: root.activeIndex >= 0 && !root.special
        x: 2
        y: shownTop
        width: 2
        height: shownBottom - shownTop
        color: Colours.accent
        // drops out now and then on the way, and stutters on arrival
        property real flicker: 1
        opacity: (moving && noise > 0.82 ? 0.15 : 1) * flicker

        onMovingChanged: if (!moving)
            lockOn.restart()

        Timer {
            interval: 40
            repeat: true
            running: rail.moving
            onTriggered: {
                rail.noise = Math.random();
                rail.noise2 = Math.random();
            }
        }

        // locking on: a short stutter once it arrives
        SequentialAnimation {
            id: lockOn

            PropertyAction { target: rail; property: "flicker"; value: 0.2 }
            PauseAnimation { duration: 35 }
            PropertyAction { target: rail; property: "flicker"; value: 1 }
            PauseAnimation { duration: 45 }
            PropertyAction { target: rail; property: "flicker"; value: 0.45 }
            PauseAnimation { duration: 30 }
            PropertyAction { target: rail; property: "flicker"; value: 1 }
        }

        property bool placed: false

        function move(): void {
            if (root.activeIndex < 0)
                return;
            // derived here, not in a binding: a binding on targetTop may not have
            // re-evaluated yet when targetTop's change handler runs
            const targetBottom = targetTop + root.cellSize - 8;
            if (!placed) {
                // first placement: no slide in from the top of the plate
                railTop = targetTop;
                railBottom = targetBottom;
                placed = true;
                return;
            }
            const down = targetTop > railTop;
            // the end in the direction of travel leads
            topAnim.duration = down ? Tokens.anim.spatial * 1.6 : Tokens.anim.spatial;
            bottomAnim.duration = down ? Tokens.anim.spatial : Tokens.anim.spatial * 1.6;
            topAnim.to = targetTop;
            bottomAnim.to = targetBottom;
            topAnim.restart();
            bottomAnim.restart();
        }

        onTargetTopChanged: move()
        Component.onCompleted: move()

        Anim {
            id: topAnim

            target: rail
            property: "railTop"
        }
        Anim {
            id: bottomAnim

            target: rail
            property: "railBottom"
        }
    }

    // the rail's glitches: a displaced teal echo of it, and a stray block
    // of signal left somewhere along the path
    Rectangle {
        visible: rail.visible && rail.moving && rail.noise > 0.3
        x: rail.noise2 > 0.5 ? 4 : 0
        y: rail.shownTop + Math.round((rail.noise - 0.5) * 4) * rail.step
        width: 2
        height: Math.max(2, rail.height * (0.35 + rail.noise2 * 0.5))
        color: Colours.alpha(Colours.coolant, 0.75)
    }
    Rectangle {
        visible: rail.visible && rail.moving && rail.noise2 < 0.45
        x: rail.noise > 0.6 ? 0 : 2
        y: Math.round((rail.shownTop + (rail.noise - 0.5) * 3 * root.cellSize) / rail.step) * rail.step
        width: rail.noise > 0.6 ? 6 : 2
        height: rail.step
        color: Colours.alpha(Colours.accent, 0.6)
    }

    Column {
        id: column

        y: 6
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 1

        Repeater {
            model: root.ids

            Cell {
                required property int modelData

                wsId: modelData
                ws: Hypr.workspaceById(modelData)
                active: modelData === root.activeId && !root.special
            }
        }
    }

    Cell {
        id: specialCell

        visible: !!root.special
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 6
        ws: root.special
        wsId: -99
        isSpecial: true
        active: true
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        onWheel: w => {
            if (!Config.bar.scroll.workspaces || w.angleDelta.y === 0)
                return;
            const sel = Config.bar.workspaces.showEmpty ? "r" : "e";
            Hypr.focusWorkspace(`${sel}${w.angleDelta.y > 0 ? "-" : "+"}1`);
        }
    }

    HoverHandler {
        onHoveredChanged: if (hovered)
            root.popouts.hoverOpen("", null)
    }

    component Cell: Item {
        id: cell

        property int wsId
        property HyprlandWorkspace ws
        property bool active
        property bool isSpecial: false

        readonly property int windows: ws?.toplevels?.values.length ?? 0
        readonly property bool occupied: windows > 0
        readonly property bool urgent: !!ws?.urgent
        readonly property bool elsewhere: !Config.bar.workspaces.perMonitor && !!ws?.monitor && ws.monitor !== root.monitor
        readonly property color tone: isSpecial ? Colours.hazard : urgent ? Colours.hazard : active ? Colours.accent : occupied ? (elsewhere ? Colours.overlay1 : Colours.coolant) : Colours.surface2
        property bool flash: true

        width: root.cellSize
        height: root.cellSize

        Timer {
            running: cell.urgent
            repeat: true
            interval: 520
            onTriggered: cell.flash = !cell.flash
            onRunningChanged: cell.flash = true
        }

        HexCell {
            anchors.fill: parent
            hexSize: 0.92
            color: cell.active || cell.isSpecial ? Colours.alpha(cell.tone, 0.18) : cell.occupied ? Colours.alpha(cell.tone, 0.10) : "transparent"
            borderColor: cell.urgent && !cell.flash ? Colours.surface2 : cell.tone
            borderWidth: cell.active ? 1.6 : 1.1
            glow: cell.active || cell.isSpecial ? 7 : 0
            glowStrength: 0.9
            opacity: cell.elsewhere && !cell.active ? 0.6 : 1

            Behavior on borderWidth {
                Anim { duration: Tokens.anim.fast }
            }
        }

        Txt {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: cell.occupied && Config.bar.workspaces.windowPips ? -2 : 0
            text: cell.isSpecial ? Hypr.trimSpecial(cell.ws?.name ?? "S").charAt(0).toUpperCase() : cell.wsId
            color: cell.active ? Colours.bright : cell.isSpecial ? Colours.hazard : cell.occupied ? Colours.sky : Colours.engraving
            font.pixelSize: Tokens.font.small + 1
            font.weight: Font.Bold
        }

        // a pip per window, like fuel pins
        Row {
            visible: cell.occupied && Config.bar.workspaces.windowPips
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: 8
            spacing: 2

            Repeater {
                model: Math.min(3, cell.windows)

                Rectangle {
                    width: 3
                    height: 2
                    color: cell.active ? Colours.accent : Colours.coolant
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (cell.isSpecial)
                    Hypr.toggleSpecial(cell.ws?.name ?? "special");
                else if (!cell.active)
                    Hypr.focusWorkspace(cell.wsId);
            }
        }
    }
}
