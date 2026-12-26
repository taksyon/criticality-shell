// modules/shutter/Exposure.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.config
import qs.services
import qs.components

// One screen under the shutter: the frozen copy of the screen, and over it
// the sight. Until the copy is in, the window is fully transparent, so the
// copy is of the screen and not of this. The sight is never in the shot:
// only the copy is grabbed.
PanelWindow {
    id: win

    required property ShellScreen modelData
    required property var shutter

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(modelData)
    readonly property bool focusedHere: Hypr.focusedMonitor === monitor || !Hypr.available
    readonly property bool ready: frozen.hasContent
    // logical to buffer pixels, for the readouts
    readonly property real pxScale: frozen.sourceSize.width > 0 ? frozen.sourceSize.width / width : (modelData.devicePixelRatio || 1)

    property point pointer: Qt.point(-1, -1)
    property bool pointerIn: false
    property point pressAt
    property bool pressed: false
    property bool dragging: false
    property bool shot: false

    readonly property rect screenRect: Qt.rect(0, 0, width, height)
    readonly property rect dragRect: {
        const x = Math.max(0, Math.min(pressAt.x, pointer.x));
        const y = Math.max(0, Math.min(pressAt.y, pointer.y));
        return Qt.rect(x, y, Math.min(width, Math.max(pressAt.x, pointer.x)) - x, Math.min(height, Math.max(pressAt.y, pointer.y)) - y);
    }

    // The windows showing on this screen, topmost first: the special
    // workspace over the rest, floating over tiled, then the most recently
    // focused. Rects are clipped to the screen.
    readonly property var windows: {
        if (!Hypr.available || !monitor)
            return [];
        const shown = [monitor.activeWorkspace, Hypr.specialWorkspaceFor(monitor)].filter(w => !!w);
        const list = [];
        for (const t of Hyprland.toplevels.values) {
            const o = t.lastIpcObject;
            if (!shown.includes(t.workspace) || !o?.at || !o?.size || o.hidden || o.mapped === false)
                continue;
            const x = Math.max(0, o.at[0] - modelData.x);
            const y = Math.max(0, o.at[1] - modelData.y);
            const r = Qt.rect(x, y, Math.min(width, o.at[0] - modelData.x + o.size[0]) - x, Math.min(height, o.at[1] - modelData.y + o.size[1]) - y);
            if (r.width < 4 || r.height < 4)
                continue;
            list.push({
                rect: r,
                name: (o.class === "org.quickshell" ? t.title : "") || o.class || t.title || "WINDOW",
                special: Hypr.isSpecial(t.workspace),
                floating: !!o.floating,
                order: o.focusHistoryID ?? 1000,
                active: t === Hypr.activeToplevel
            });
        }
        return list.sort((a, b) => (b.special - a.special) || (b.floating - a.floating) || (a.order - b.order));
    }
    readonly property var hovered: pointerIn ? windows.find(w => pointer.x >= w.rect.x && pointer.x < w.rect.x + w.rect.width && pointer.y >= w.rect.y && pointer.y < w.rect.y + w.rect.height) ?? null : null

    // what a click (or a release) takes
    readonly property rect target: dragging ? dragRect : hovered ? hovered.rect : screenRect
    readonly property string kind: dragging ? "REGION" : hovered ? "WINDOW" : "FULL SCREEN"
    readonly property bool whole: !dragging && !hovered

    // A rect read from a property stays tied to it (Qt 6 value-type
    // references): copy one to keep what it says now.
    function copy(r: rect): rect {
        return Qt.rect(r.x, r.y, r.width, r.height);
    }

    function take(area: rect): void {
        const r = copy(area);
        if (shot || !ready || r.width < 2 || r.height < 2)
            return;
        shot = true;
        if (!shutter.shoot(frozen, frozen.sourceSize.width > 0 ? frozen.sourceSize : Qt.size(width * pxScale, height * pxScale), r, modelData)) {
            shot = false;
            return;
        }
        blades.rect = r;
        blades.start();
    }

    // screen / window shots: taken as soon as the copy is in, on the
    // focused screen, with no sight
    readonly property bool picking: shutter.auto === ""
    readonly property var activeWindow: windows.find(w => w.active) ?? null

    function autoTake(): void {
        if (picking || !ready || !focusedHere || shot)
            return;
        take(shutter.auto === "window" && activeWindow ? activeWindow.rect : screenRect);
    }

    onReadyChanged: autoTake()
    Component.onCompleted: autoTake()

    function pad(n: real, digits: int): string {
        return Math.round(n).toString().padStart(digits, "0");
    }

    screen: modelData
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }

    WlrLayershell.namespace: "criticality-shutter"
    WlrLayershell.layer: WlrLayer.Overlay
    // one keyboard for Escape / Enter: the focused screen's
    WlrLayershell.keyboardFocus: focusedHere ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    ScreencopyView {
        id: frozen

        anchors.fill: parent
        captureSource: win.modelData
        live: false
        paintCursor: false
    }

    Item {
        id: sight

        anchors.fill: parent
        visible: win.ready && win.picking
        opacity: win.ready && !win.shot ? 1 : 0
        focus: true

        Behavior on opacity {
            Anim {
                duration: Tokens.anim.fast
            }
        }

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape)
                win.shutter.disarm();
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                win.take(win.screenRect);
            else if (event.key === Qt.Key_Space)
                win.take(win.target);
            else
                return;
            event.accepted = true;
        }

        // ---- the shade around what's sighted ----------------------------
        Item {
            anchors.fill: parent
            visible: !win.whole

            readonly property color shade: Colours.alpha(Colours.shadow, 0.55)

            Rectangle {
                width: parent.width
                height: win.target.y
                color: parent.shade
            }
            Rectangle {
                y: win.target.y + win.target.height
                width: parent.width
                height: parent.height - y
                color: parent.shade
            }
            Rectangle {
                y: win.target.y
                width: win.target.x
                height: win.target.height
                color: parent.shade
            }
            Rectangle {
                x: win.target.x + win.target.width
                y: win.target.y
                width: parent.width - x
                height: win.target.height
                color: parent.shade
            }
        }

        // ---- crosshair, following the pointer ---------------------------
        Item {
            anchors.fill: parent
            visible: win.pointerIn && !win.dragging

            Rectangle {
                y: Math.round(win.pointer.y)
                width: parent.width
                height: 1
                color: Colours.alpha(Colours.accent, 0.3)
            }
            Rectangle {
                x: Math.round(win.pointer.x)
                width: 1
                height: parent.height
                color: Colours.alpha(Colours.accent, 0.3)
            }
            Txt {
                x: win.pointer.x + Tokens.s(12) + width > parent.width ? win.pointer.x - Tokens.s(12) - width : win.pointer.x + Tokens.s(12)
                y: win.pointer.y + Tokens.s(10) + height > parent.height ? win.pointer.y - Tokens.s(10) - height : win.pointer.y + Tokens.s(10)
                text: "X " + win.pad(win.pointer.x * win.pxScale, 4) + "  Y " + win.pad(win.pointer.y * win.pxScale, 4)
                label: true
                color: Colours.accent
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: 1
            }
        }

        // ---- the sight: hairline box and heavy corner brackets ----------
        Item {
            id: box

            readonly property real inset: win.whole ? Tokens.s(6) : 0

            x: win.target.x + inset
            y: win.target.y + inset
            width: win.target.width - inset * 2
            height: win.target.height - inset * 2

            Rectangle {
                anchors.fill: parent
                color: "transparent"
                border.width: 1
                border.color: Colours.alpha(Colours.accent, win.whole ? 0.35 : 0.8)
            }

            Repeater {
                model: 4

                Item {
                    id: corner

                    required property int index
                    readonly property bool atRight: index % 2 === 1
                    readonly property bool atBottom: index >= 2
                    readonly property real arm: Math.min(Tokens.s(18), box.width / 3, box.height / 3)

                    x: atRight ? box.width - arm + 2 : -2
                    y: atBottom ? box.height - arm + 2 : -2
                    width: arm
                    height: arm

                    Rectangle {
                        y: corner.atBottom ? parent.height - height : 0
                        width: parent.width
                        height: Tokens.s(3)
                        color: Colours.accent
                    }
                    Rectangle {
                        x: corner.atRight ? parent.width - width : 0
                        width: Tokens.s(3)
                        height: parent.height
                        color: Colours.accent
                    }
                }
            }

            // what's sighted and how big it is, on a tag under the box (or
            // inside it, if the box runs to the bottom of the screen)
            Item {
                id: tag

                readonly property bool inside: box.y + box.height + height + Tokens.s(10) > win.height

                // flush left, but kept on the screen; for the whole screen,
                // bottom centre, clear of the bar
                x: win.whole ? (box.width - width) / 2 : Math.max(-box.x, Math.min(0, win.width - box.x - width))
                y: win.whole ? box.height - height - Tokens.s(22) : inside ? box.height - height - Tokens.s(8) : box.height + Tokens.s(8)
                width: tagRow.implicitWidth + Tokens.s(24)
                height: tagRow.implicitHeight + Tokens.s(10)

                CutBox {
                    anchors.fill: parent
                    br: Tokens.s(7)
                    color: Colours.alpha(Colours.plate, 0.92)
                    borderColor: Colours.alpha(Colours.accent, 0.6)
                }
                Row {
                    id: tagRow

                    x: Tokens.s(12)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.s(10)

                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.kind
                        label: true
                        color: Colours.accent
                        font.pixelSize: Tokens.font.tiny
                    }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !!win.hovered && !win.dragging
                        text: win.hovered?.name ?? ""
                        color: Colours.bright
                        font.pixelSize: Tokens.font.small
                    }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Math.round(win.target.width * win.pxScale) + " × " + Math.round(win.target.height * win.pxScale)
                        color: Colours.text
                        font.pixelSize: Tokens.font.small
                    }
                }
            }
        }

        // ---- the legend plate, top centre --------------------------------
        // fades out of the way when the pointer comes near it
        Item {
            id: legend

            readonly property bool near: win.pointerIn && win.pointer.y < y + height + Tokens.s(48) && win.pointer.x > x - Tokens.s(48) && win.pointer.x < x + width + Tokens.s(48)

            anchors.horizontalCenter: parent.horizontalCenter
            y: Tokens.s(28)
            width: legendRow.implicitWidth + Tokens.s(40)
            height: Tokens.s(34)
            opacity: near || win.dragging ? 0.12 : 1

            Behavior on opacity {
                Anim {
                    duration: Tokens.anim.fast
                }
            }

            CutBox {
                anchors.fill: parent
                tl: Tokens.s(9)
                br: Tokens.s(9)
                color: Colours.alpha(Colours.plate, 0.94)
                borderColor: Colours.edgeStrong
            }
            Rectangle {
                width: Tokens.s(3)
                height: parent.height - Tokens.s(14)
                x: Tokens.s(10)
                anchors.verticalCenter: parent.verticalCenter
                color: Colours.accent
            }
            Row {
                id: legendRow

                x: Tokens.s(24)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.s(18)

                Txt {
                    text: "SHUTTER ARMED"
                    label: true
                    color: Colours.bright
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    text: ({
                            clip: "→ CLIPBOARD",
                            text: "→ TEXT (OCR)"
                        })[win.shutter.purpose] ?? "→ PREVIEW"
                    label: true
                    color: Colours.coolant
                    font.pixelSize: Tokens.font.tiny
                    anchors.verticalCenter: parent.verticalCenter
                }
                Repeater {
                    model: [["DRAG", "REGION"], ["CLICK", "WINDOW"], ["↵", "SCREEN"], ["ESC", "ABORT"]]

                    Row {
                        required property var modelData

                        spacing: Tokens.s(6)

                        Txt {
                            text: parent.modelData[0]
                            label: true
                            color: Colours.accent
                            font.pixelSize: Tokens.font.tiny
                        }
                        Txt {
                            text: parent.modelData[1]
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.CrossCursor

            onEntered: win.pointerIn = true
            onExited: win.pointerIn = false
            onPositionChanged: mouse => {
                win.pointerIn = true;
                win.pointer = Qt.point(mouse.x, mouse.y);
                if (win.pressed && !win.dragging && Math.hypot(mouse.x - win.pressAt.x, mouse.y - win.pressAt.y) > 4)
                    win.dragging = true;
            }
            onPressed: mouse => {
                if (mouse.button === Qt.RightButton) {
                    Sounds.play("dismiss");
                    win.shutter.disarm();
                    return;
                }
                win.pointer = win.pressAt = Qt.point(mouse.x, mouse.y);
                win.pressed = true;
            }
            onReleased: mouse => {
                if (mouse.button !== Qt.LeftButton || !win.pressed)
                    return;
                // a copy: `win.target` itself would be read again after
                // the drag ends, and give the window under the pointer
                const r = win.copy(win.target);
                win.pressed = false;
                win.dragging = false;
                win.take(r);
            }
        }
    }

    // ---- the shutter itself --------------------------------------------
    // two blades close over the shot and open again, then a flash; the
    // overlay goes once the flash is over and the pixels are in
    Item {
        id: blades

        property rect rect

        function start(): void {
            run.restart();
        }

        x: rect.x
        y: rect.y
        width: rect.width
        height: rect.height
        clip: true

        property real closed: 0

        Rectangle {
            width: parent.width
            height: parent.height / 2 * blades.closed
            color: Colours.shadow
        }
        Rectangle {
            y: parent.height - height
            width: parent.width
            height: parent.height / 2 * blades.closed
            color: Colours.shadow
        }
        Rectangle {
            id: flash

            anchors.fill: parent
            color: Colours.bright
            opacity: 0
        }

        SequentialAnimation {
            id: run

            NumberAnimation {
                target: blades
                property: "closed"
                to: 1
                duration: 70 * Tokens.anim.speed
                easing.type: Easing.InQuad
            }
            NumberAnimation {
                target: blades
                property: "closed"
                to: 0
                duration: 90 * Tokens.anim.speed
                easing.type: Easing.OutQuad
            }
            PropertyAction {
                target: flash
                property: "opacity"
                value: 0.7
            }
            NumberAnimation {
                target: flash
                property: "opacity"
                to: 0
                duration: 200 * Tokens.anim.speed
                easing.type: Easing.OutCubic
            }
            ScriptAction {
                script: win.shutter.flashed = true
            }
        }
    }
}
