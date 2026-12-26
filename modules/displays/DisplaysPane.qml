// modules/displays/DisplaysPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// THE DISPLAYS: the screens Hyprland drives, in a window (services/Displays).
//   - The ARRANGEMENT on the left: each screen at its place and its size in
//     the layout (after scale and rotation). Drag one to move it: let go
//     near another's edge and it lands against it.
//   - The picked screen on the right: on or off, resolution, refresh,
//     scale, rotation, mirroring, adaptive sync, and its brightness (the
//     backlight for a built-in panel, DDC/CI for a monitor).
// Every change is made at once and kept only when KEEP is pressed; after
// displays.confirm seconds without it, the screens go back.
//   crit-shell ipc call displays toggle | open | close
Item {
    id: win

    // Escape with nothing of the pane's own left to back out of. No
    // window acts on it: Escape does not shut a window.
    signal dismissed

    Component.onCompleted: {
        Displays.refresh();
        Displays.probeDdc();
    }

    // the screen picked (its port), the focused one at first
    property string picked: ""
    readonly property var pickedMon: Displays.byName(picked)
    // what comes back with the window after a restart (AppWindow.shows)
    function leaves(): var {
        return {
            picked: picked
        };
    }
    function takes(c: var): void {
        // (one unplugged since gives way to the focused one, below)
        if (c.picked && (Displays.monitors.length === 0 || Displays.byName(c.picked)))
            picked = c.picked;
    }
    readonly property var pickedFields: pickedMon ? Displays.fields(pickedMon) : null
    Connections {
        target: Displays

        function onMonitorsChanged(): void {
            if (!Displays.byName(win.picked)) {
                const f = Displays.monitors.find(m => m.focused) ?? Displays.monitors[0];
                win.picked = f ? f.name : "";
            }
            win.dragged = {};
        }
    }

    // where a dragged screen was let go, until Hyprland says so too
    property var dragged: ({})

    // ---- the layout in logical pixels ----------------------------------
    function sizeOf(m: var): var {
        const s = Number(m.scale) || 1;
        const turned = (m.transform % 2) === 1;
        const w = Math.round((turned ? m.height : m.width) / s);
        const h = Math.round((turned ? m.width : m.height) / s);
        return {
            w: w,
            h: h
        };
    }
    // the screens drawn: on, and not showing another's picture
    readonly property var placed: Displays.monitors.filter(m => !m.disabled && (!m.mirrorOf || m.mirrorOf === "none")).map(m => {
        const sz = sizeOf(m);
        const d = dragged[m.name];
        return {
            name: m.name,
            x: d ? d.x : m.x,
            y: d ? d.y : m.y,
            w: sz.w,
            h: sz.h,
            mon: m
        };
    })
    readonly property var bounds: {
        if (placed.length === 0)
            return {
                x: 0,
                y: 0,
                w: 1,
                h: 1
            };
        const x0 = Math.min(...placed.map(p => p.x));
        const y0 = Math.min(...placed.map(p => p.y));
        const x1 = Math.max(...placed.map(p => p.x + p.w));
        const y1 = Math.max(...placed.map(p => p.y + p.h));
        return {
            x: x0,
            y: y0,
            w: Math.max(1, x1 - x0),
            h: Math.max(1, y1 - y0)
        };
    }

    // let go at (lx, ly): against the nearest edge within reach
    function drop(name: string, lx: real, ly: real): void {
        const me = placed.find(p => p.name === name);
        if (!me)
            return;
        const reach = Math.max(me.w, me.h) * 0.12;
        let bx = lx, by = ly, dx = reach, dy = reach;
        for (const o of placed) {
            if (o.name === name)
                continue;
            for (const c of [o.x + o.w, o.x - me.w, o.x, o.x + o.w - me.w])
                if (Math.abs(c - lx) < dx) {
                    dx = Math.abs(c - lx);
                    bx = c;
                }
            for (const c of [o.y + o.h, o.y - me.h, o.y, o.y + o.h - me.h])
                if (Math.abs(c - ly) < dy) {
                    dy = Math.abs(c - ly);
                    by = c;
                }
        }
        bx = Math.round(bx);
        by = Math.round(by);
        if (bx === me.mon.x && by === me.mon.y)
            return;
        const d = Object.assign({}, dragged);
        d[name] = {
            x: bx,
            y: by
        };
        dragged = d;
        const ch = {};
        ch[name] = {
            position: `${bx}x${by}`
        };
        Displays.apply(ch);
    }

    function change(field: string, value: var): void {
        if (!picked)
            return;
        const c = {};
        c[field] = value;
        const ch = {};
        ch[picked] = c;
        Displays.apply(ch);
    }

    // "2880x1800@120.00Hz" -> { res: "2880x1800", rate: 120 }
    function parseMode(s: string): var {
        const m = String(s).match(/^(\d+)x(\d+)@([\d.]+)/);
        return m ? {
            res: `${m[1]}x${m[2]}`,
            w: Number(m[1]),
            h: Number(m[2]),
            rate: Number(m[3])
        } : null;
    }
    readonly property var modes: (pickedMon?.availableModes ?? []).map(parseMode).filter(m => !!m)
    readonly property var resolutions: {
        const seen = [];
        for (const m of modes.slice().sort((a, b) => b.w * b.h - a.w * a.h))
            if (!seen.includes(m.res))
                seen.push(m.res);
        return seen;
    }
    readonly property string curRes: pickedMon ? `${pickedMon.width}x${pickedMon.height}` : ""
    readonly property var rates: modes.filter(m => m.res === curRes).map(m => m.rate).sort((a, b) => b - a)

    function pickRes(res: string): void {
        const best = modes.filter(m => m.res === res).sort((a, b) => b.rate - a.rate)[0];
        if (best)
            change("mode", `${res}@${best.rate.toFixed(2)}`);
    }

    readonly property var scales: {
        const list = [1, 1.25, 1.333333, 1.5, 1.6, 1.666667, 1.75, 2, 2.4, 2.5, 3];
        const now = Number(pickedMon?.scale ?? 1);
        if (!list.some(s => Math.abs(s - now) < 0.002))
            list.push(now);
        return list.sort((a, b) => a - b).map(s => ({
                    v: s,
                    l: Math.round(s * 100) + " %"
                }));
    }
    function nearScale(): var {
        const now = Number(pickedMon?.scale ?? 1);
        return scales.reduce((b, s) => Math.abs(s.v - now) < Math.abs(b.v - now) ? s : b, scales[0]).v;
    }

    readonly property int onCount: Displays.monitors.filter(m => !m.disabled).length

    Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: win.dismissed()
        Keys.onReturnPressed: Displays.keep()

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
                color: Displays.confirming ? Colours.hazard : Colours.coolant
            }
            Column {
                x: Tokens.t(14)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(3)

                Txt {
                    text: "DISPLAYS"
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    readonly property int kept: Displays.monitors.filter(m => !!Displays.saved[Displays.keyOf(m)]).length
                    text: !Displays.available ? "NEEDS HYPRLAND WITH A LUA CONFIG" : [Displays.monitors.length + (Displays.monitors.length === 1 ? " SCREEN" : " SCREENS"), win.onCount + " ON", kept > 0 ? kept + " KEPT HERE" : "AS THE CONFIG HAS THEM"].join("  ·  ")
                    label: true
                    color: Displays.available ? Colours.coolant : Colours.accent
                    font.pixelSize: Tokens.font.tiny
                }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(8)

                SetButton {
                    text: "FORGET KEPT"
                    glyph: "restart_alt"
                    tone: Colours.hazard
                    tip: "Forget the layouts kept here and reload Hyprland's config, which has its own monitor rules"
                    enabled: Object.keys(Displays.saved).length > 0 && !Displays.confirming
                    onClicked: Displays.reset()
                }
                SetButton {
                    glyph: "refresh"
                    text: "READ AGAIN"
                    onClicked: {
                        Displays.refresh();
                        Displays.probeDdc();
                    }
                }
            }
        }

        // ---- the arrangement ---------------------------------------------
        Item {
            id: left

            x: Tokens.t(20)
            y: header.y + header.height + Tokens.t(16)
            width: Math.round((parent.width - Tokens.t(60)) * 0.56)
            height: parent.height - y - Tokens.t(20)

            Txt {
                id: arrTitle

                text: "ARRANGEMENT  ·  DRAG A SCREEN TO MOVE IT"
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }

            Rectangle {
                id: field

                y: arrTitle.height + Tokens.t(8)
                width: parent.width
                height: parent.height - y - (confirmBar.visible ? confirmBar.height + Tokens.t(10) : 0) - (offRow.visible ? offRow.height + Tokens.t(10) : 0)
                color: Colours.display
                border.color: Colours.displayEdge
                border.width: 1

                // a faint grid, like a plotter's
                Repeater {
                    model: Math.max(0, Math.floor(field.width / Tokens.t(40)))
                    Rectangle {
                        required property int index
                        x: (index + 1) * Tokens.t(40)
                        width: 1
                        height: field.height
                        color: Colours.displayGrid
                        opacity: 0.5
                    }
                }
                Repeater {
                    model: Math.max(0, Math.floor(field.height / Tokens.t(40)))
                    Rectangle {
                        required property int index
                        y: (index + 1) * Tokens.t(40)
                        height: 1
                        width: field.width
                        color: Colours.displayGrid
                        opacity: 0.5
                    }
                }

                readonly property real margin: Tokens.t(40)
                readonly property real k: Math.min((width - margin * 2) / win.bounds.w, (height - margin * 2) / win.bounds.h)
                readonly property real ox: (width - win.bounds.w * k) / 2
                readonly property real oy: (height - win.bounds.h * k) / 2

                Repeater {
                    model: win.placed

                    Item {
                        id: scr

                        required property var modelData
                        readonly property bool chosen: win.picked === modelData.name
                        readonly property var mirrors: Displays.monitors.filter(m => m.mirrorOf && m.mirrorOf !== "none" && String(m.mirrorOf) === String(modelData.mon.id)).map(m => m.name)
                        property real dx: 0
                        property real dy: 0

                        x: field.ox + (modelData.x - win.bounds.x) * field.k + dx
                        y: field.oy + (modelData.y - win.bounds.y) * field.k + dy
                        width: Math.max(Tokens.t(30), modelData.w * field.k - 2)
                        height: Math.max(Tokens.t(24), modelData.h * field.k - 2)
                        z: drag.pressed ? 2 : chosen ? 1 : 0

                        CutBox {
                            anchors.fill: parent
                            tr: Tokens.t(8)
                            color: scr.chosen ? Colours.surface0 : drag.containsMouse ? Colours.plateRaised : Colours.plate
                            borderColor: scr.chosen ? Colours.coolant : Colours.edgeStrong
                        }
                        Column {
                            anchors.centerIn: parent
                            width: parent.width - Tokens.t(16)
                            spacing: Tokens.t(3)

                            Txt {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: scr.modelData.name
                                color: scr.chosen ? Colours.coolant : Colours.bright
                                font.pixelSize: Tokens.font.body
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                            }
                            Txt {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: (scr.modelData.mon.model || scr.modelData.mon.make || "").trim().toUpperCase()
                                visible: text !== "" && scr.height > Tokens.t(70)
                                label: true
                                color: Colours.label
                                font.pixelSize: Tokens.font.tiny
                                elide: Text.ElideRight
                            }
                            Txt {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: `${scr.modelData.mon.width}×${scr.modelData.mon.height} · ${Math.round(scr.modelData.mon.refreshRate)} HZ · ${Math.round(scr.modelData.mon.scale * 100)} %`
                                visible: scr.height > Tokens.t(50)
                                label: true
                                color: Colours.text
                                font.pixelSize: Tokens.font.tiny
                                elide: Text.ElideRight
                            }
                            Txt {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: "+ " + scr.mirrors.join(", ") + " MIRRORING"
                                visible: scr.mirrors.length > 0
                                label: true
                                color: Colours.ion
                                font.pixelSize: Tokens.font.tiny
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: drag

                            property point from

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            onPressed: mouse => {
                                Sounds.play("tick");
                                win.picked = scr.modelData.name;
                                from = mapToItem(field, mouse.x, mouse.y);
                            }
                            onPositionChanged: mouse => {
                                if (!pressed)
                                    return;
                                const p = mapToItem(field, mouse.x, mouse.y);
                                scr.dx = p.x - from.x;
                                scr.dy = p.y - from.y;
                            }
                            onReleased: {
                                const moved = Math.abs(scr.dx) > 3 || Math.abs(scr.dy) > 3;
                                const lx = scr.modelData.x + scr.dx / field.k;
                                const ly = scr.modelData.y + scr.dy / field.k;
                                scr.dx = 0;
                                scr.dy = 0;
                                if (moved && win.placed.length > 1) {
                                    Sounds.play("drop");
                                    win.drop(scr.modelData.name, lx, ly);
                                }
                            }
                        }
                    }
                }

                Txt {
                    anchors.centerIn: parent
                    visible: win.placed.length === 0
                    text: Displays.available ? "READING…" : "NO HYPRLAND"
                    label: true
                    color: Colours.displayLabel
                }
            }

            // the screens that are off, to pick and turn on
            Row {
                id: offRow

                readonly property var off: Displays.monitors.filter(m => m.disabled)

                anchors.bottom: confirmBar.visible ? confirmBar.top : parent.bottom
                anchors.bottomMargin: confirmBar.visible ? Tokens.t(10) : 0
                visible: off.length > 0
                spacing: Tokens.t(8)

                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "OFF"
                    label: true
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                }
                Repeater {
                    model: offRow.off

                    SetButton {
                        required property var modelData
                        text: modelData.name
                        glyph: "desktop_access_disabled"
                        tone: win.picked === modelData.name ? Colours.coolant : Colours.label
                        onClicked: win.picked = modelData.name
                    }
                }
            }

            // a change waiting to be kept
            Item {
                id: confirmBar

                anchors.bottom: parent.bottom
                width: parent.width
                height: Tokens.t(52)
                visible: Displays.confirming

                CutBox {
                    anchors.fill: parent
                    tr: Tokens.t(8)
                    color: Colours.plate
                    borderColor: Colours.hazard
                }
                HazardStripes {
                    width: Tokens.t(10)
                    height: parent.height
                }
                Column {
                    x: Tokens.t(22)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.t(2)

                    Txt {
                        text: "KEEP THESE SETTINGS?"
                        color: Colours.hazard
                        font.pixelSize: Tokens.font.body
                        font.weight: Font.Bold
                        font.letterSpacing: Tokens.font.tracking
                    }
                    Txt {
                        text: "PUT BACK IN " + Displays.confirmLeft + " S WITHOUT AN ANSWER"
                        label: true
                        color: Colours.text
                        font.pixelSize: Tokens.font.tiny
                    }
                }
                Row {
                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.t(10)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.t(8)

                    SetButton {
                        text: "PUT BACK"
                        glyph: "undo"
                        tone: Colours.accent
                        onClicked: Displays.revert()
                    }
                    SetButton {
                        text: "KEEP"
                        glyph: "check"
                        tone: Colours.uranium
                        onClicked: Displays.keep()
                    }
                }
            }
        }

        // ---- the picked screen -------------------------------------------
        Flickable {
            id: right

            Coast {
                target: right
            }

            x: left.x + left.width + Tokens.t(20)
            y: left.y
            width: parent.width - x - Tokens.t(20)
            height: left.height
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            T.ScrollBar.vertical: SetScrollBar {}

            Column {
                id: col

                width: right.width - Tokens.t(14)
                spacing: Tokens.t(14)

                Column {
                    width: parent.width
                    spacing: Tokens.t(3)

                    Txt {
                        width: parent.width
                        text: win.pickedMon ? win.pickedMon.name : "NO SCREEN"
                        color: Colours.bright
                        font.pixelSize: Tokens.font.large
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                    }
                    Txt {
                        width: parent.width
                        text: win.pickedMon ? (win.pickedMon.description || "").toUpperCase() : ""
                        label: true
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                        wrapMode: Text.Wrap
                    }
                    Txt {
                        width: parent.width
                        visible: Displays.error !== ""
                        text: "HYPRLAND SAYS: " + Displays.error
                        color: Colours.accent
                        font.pixelSize: Tokens.font.small
                        wrapMode: Text.Wrap
                    }
                }

                SetGroup {
                    width: parent.width
                    title: "PICTURE"
                    visible: !!win.pickedMon

                    Column {
                        spacing: Tokens.t(8)

                        Line {
                            text: "On"
                            SetSwitch {
                                checked: !(win.pickedMon?.disabled ?? true)
                                // the last screen on stays on
                                enabled: !checked || win.onCount > 1
                                onToggled: win.change("disabled", !checked)
                            }
                        }
                        Line {
                            text: "Resolution"
                            visible: !(win.pickedMon?.disabled ?? true)
                            SetCombo {
                                width: Tokens.t(200)
                                options: win.resolutions.map(r => ({
                                            v: r,
                                            l: r.replace("x", " × ")
                                        }))
                                value: win.curRes
                                onPicked: v => win.pickRes(v)
                            }
                        }
                        Line {
                            text: "Refresh"
                            visible: !(win.pickedMon?.disabled ?? true)
                            SetCombo {
                                width: Tokens.t(200)
                                options: win.rates.map(r => ({
                                            v: r.toFixed(2),
                                            l: r.toFixed(2) + " Hz"
                                        }))
                                value: Number(win.pickedMon?.refreshRate ?? 0).toFixed(2)
                                onPicked: v => win.change("mode", `${win.curRes}@${v}`)
                            }
                        }
                        Line {
                            text: "Adaptive sync"
                            visible: !(win.pickedMon?.disabled ?? true) && !!win.pickedMon?.hardwareDetails?.vrrCapable
                            SetSwitch {
                                checked: !!win.pickedMon?.vrr
                                onToggled: win.change("vrr", checked ? 1 : 0)
                            }
                        }
                    }
                }

                SetGroup {
                    width: parent.width
                    title: "LAYOUT"
                    visible: !!win.pickedMon && !win.pickedMon.disabled

                    Column {
                        spacing: Tokens.t(8)

                        Line {
                            text: "Scale"
                            SetCombo {
                                width: Tokens.t(200)
                                options: win.scales
                                value: win.nearScale()
                                onPicked: v => win.change("scale", v)
                            }
                        }
                        Line {
                            text: "Rotation"
                            SetCombo {
                                width: Tokens.t(200)
                                options: [
                                    {
                                        v: 0,
                                        l: "Upright"
                                    },
                                    {
                                        v: 1,
                                        l: "90°"
                                    },
                                    {
                                        v: 2,
                                        l: "180°"
                                    },
                                    {
                                        v: 3,
                                        l: "270°"
                                    },
                                    {
                                        v: 4,
                                        l: "Flipped"
                                    },
                                    {
                                        v: 5,
                                        l: "Flipped, 90°"
                                    },
                                    {
                                        v: 6,
                                        l: "Flipped, 180°"
                                    },
                                    {
                                        v: 7,
                                        l: "Flipped, 270°"
                                    }
                                ]
                                value: win.pickedMon?.transform ?? 0
                                onPicked: v => win.change("transform", v)
                            }
                        }
                        Line {
                            text: "Mirror"
                            visible: win.onCount > 1
                            SetCombo {
                                width: Tokens.t(200)
                                options: [
                                    {
                                        v: "",
                                        l: "Its own picture"
                                    }
                                ].concat(Displays.monitors.filter(m => !m.disabled && m.name !== win.picked).map(m => ({
                                            v: m.name,
                                            l: "Same as " + m.name
                                        })))
                                value: win.pickedFields?.mirror ?? ""
                                onPicked: v => win.change("mirror", v)
                            }
                        }
                        Line {
                            text: "Place"
                            Txt {
                                height: Tokens.t(26)
                                verticalAlignment: Text.AlignVCenter
                                text: win.pickedMon ? `${win.pickedMon.x}, ${win.pickedMon.y}` : ""
                                color: Colours.text
                                font.pixelSize: Tokens.font.small
                            }
                        }
                    }
                }

                SetGroup {
                    width: parent.width
                    title: "BRIGHTNESS"
                    visible: !!win.pickedMon && !win.pickedMon.disabled

                    Column {
                        id: bright

                        width: parent.width
                        spacing: Tokens.t(8)

                        readonly property bool internal: Displays.isInternal(win.picked)
                        readonly property var ddcInfo: Displays.ddc[win.picked] ?? null

                        Line {
                            visible: bright.internal && Brightness.available
                            text: "Backlight"
                            SetSlider {
                                width: Tokens.t(220)
                                from: 0
                                to: 1
                                stepSize: 0.01
                                number: Brightness.value
                                onPicked: v => Brightness.set(v)
                            }
                        }
                        Line {
                            visible: !bright.internal && !!bright.ddcInfo
                            text: "DDC/CI"
                            SetSlider {
                                width: Tokens.t(220)
                                from: 0
                                to: 1
                                stepSize: 0.01
                                number: bright.ddcInfo ? bright.ddcInfo.value / bright.ddcInfo.max : 0
                                onPicked: v => Displays.setDdc(win.picked, v)
                            }
                        }
                        Txt {
                            width: parent.width
                            visible: !bright.internal && !bright.ddcInfo
                            wrapMode: Text.Wrap
                            color: Colours.label
                            font.pixelSize: Tokens.font.small
                            text: {
                                switch (Displays.ddcState) {
                                case "probing":
                                    return "Asking the monitor over DDC/CI…";
                                case "missing":
                                    return "No ddcutil, so no brightness for monitors.";
                                case "denied":
                                    return "No access to the I2C buses: on NixOS set programs.criticality-shell.ddc.enable and join the i2c group.";
                                default:
                                    return "This monitor doesn't answer over DDC/CI (some turn it off in their own menu).";
                                }
                            }
                        }
                        Txt {
                            width: parent.width
                            visible: bright.internal && !Brightness.available
                            wrapMode: Text.Wrap
                            color: Colours.label
                            font.pixelSize: Tokens.font.small
                            text: "No backlight to set."
                        }
                    }
                }

                Txt {
                    width: parent.width
                    visible: !!win.pickedMon && (win.pickedMon.name in Displays.rotation)
                    wrapMode: Text.Wrap
                    color: Colours.ion
                    font.pixelSize: Tokens.font.small
                    text: "Turned for tablet mode, which the control panel holds or undoes: a rotation picked here takes over."
                }
            }
        }
    }

    component Line: Row {
        property alias text: name.text
        property real labelWidth: Tokens.t(130)
        default property alias control: holder.data

        spacing: Tokens.t(12)

        Txt {
            id: name

            width: parent.labelWidth
            anchors.verticalCenter: parent.verticalCenter
            color: Colours.text
            font.pixelSize: Tokens.font.small
            elide: Text.ElideRight
        }
        Item {
            id: holder

            implicitWidth: childrenRect.width
            implicitHeight: Math.max(Tokens.t(26), childrenRect.height)
            width: implicitWidth
            height: implicitHeight
        }
    }
}
