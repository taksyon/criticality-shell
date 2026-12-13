pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import qs.config
import qs.services
import qs.components

// The popout drawer. It slides out of the bar as a black extension of the
// frame (joined to it by concave fillets, as Caelestia's are) and holds one
// control panel at a time, centred on the bar item that opened it.
//
// Hover-opened popouts close shortly after the pointer leaves both the bar
// and the popout. Click-opened ("pinned") ones stay until dismissed: Escape,
// a click outside, or clicking their bar item again.
Item {
    id: root

    required property real barWidth
    required property real thickness
    required property ShellScreen screen
    property bool barHovered

    property string current: ""
    property Item anchorItem: null
    property var payload: null // e.g. the tray item for a tray menu
    property bool pinned: false

    readonly property bool isOpen: current !== ""
    readonly property alias hitbox: clipper
    readonly property real rounding: Math.max(6, Config.border.rounding)
    readonly property real gap: Math.max(6, thickness)

    readonly property real anchorY: {
        if (!anchorItem)
            return height / 2;
        // re-evaluate when the anchor moves (bar layout changes)
        anchorItem.y;
        anchorItem.height;
        return anchorItem.mapToItem(root, 0, anchorItem.height / 2).y;
    }

    property real reveal: isOpen ? 1 : 0

    function hoverOpen(name: string, item: Item): void {
        if (pinned)
            return;
        closeTimer.stop();
        if (!name) {
            current = "";
            return;
        }
        payload = null;
        anchorItem = item;
        current = name;
    }

    function openPinned(name: string, item: Item, data: var): void {
        closeTimer.stop();
        if (pinned && current === name && payload === (data ?? null)) {
            close();
            return;
        }
        anchorItem = item;
        payload = data ?? null;
        current = name;
        pinned = true;
    }

    function close(): void {
        closeTimer.stop();
        pinned = false;
        current = "";
    }

    function requestClose(): void {
        if (!pinned)
            closeTimer.restart();
    }

    onBarHoveredChanged: {
        if (barHovered)
            closeTimer.stop();
        else if (!popHover.hovered)
            requestClose();
    }

    Timer {
        id: closeTimer

        interval: 260
        onTriggered: {
            if (!root.barHovered && !popHover.hovered && !root.pinned)
                root.current = "";
        }
    }

    Behavior on reveal {
        Anim { duration: Tokens.anim.spatial }
    }

    // keeps the last content's size while sliding shut
    readonly property real contentWidth: Math.max(60, loader.item?.implicitWidth ?? 0)
    readonly property real contentHeight: Math.max(40, loader.item?.implicitHeight ?? 0)
    property real bodyWidth: contentWidth + gap * 2
    property real bodyHeight: contentHeight + gap * 2

    Behavior on bodyWidth {
        enabled: root.reveal > 0.99
        Anim { duration: Tokens.anim.normal }
    }
    Behavior on bodyHeight {
        enabled: root.reveal > 0.99
        Anim { duration: Tokens.anim.normal }
    }

    readonly property real bodyY: {
        const top = thickness + rounding;
        const bottom = height - thickness - rounding - bodyHeight;
        return Math.round(Math.max(top, Math.min(bottom, anchorY - bodyHeight / 2)));
    }
    property real animatedY: bodyY

    Behavior on animatedY {
        enabled: root.reveal > 0.99
        Anim { duration: Tokens.anim.normal }
    }

    // the visible window of the drawer; everything outside is clipped away,
    // which is what makes it look like it slides out from under the bar
    Item {
        id: clipper

        x: root.barWidth - 1
        y: root.animatedY - root.rounding
        width: (root.bodyWidth + 2) * root.reveal
        height: root.bodyHeight + root.rounding * 2
        clip: true
        visible: root.reveal > 0

        HoverHandler {
            id: popHover

            onHoveredChanged: {
                if (hovered)
                    closeTimer.stop();
                else if (!root.barHovered)
                    root.requestClose();
            }
        }

        Item {
            id: drawer

            x: 1 - root.bodyWidth * (1 - root.reveal)
            width: root.bodyWidth
            height: parent.height

            // hides the frame's hairline where the drawer joins it
            Rectangle {
                x: -1
                y: 0
                width: 1.5
                height: parent.height
                color: Colours.frame
            }

            // black body + fillets, in one path
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    id: bodyPath

                    readonly property real r: root.rounding
                    readonly property real w: root.bodyWidth
                    readonly property real h: root.bodyHeight

                    fillColor: Colours.frame
                    strokeWidth: -1
                    startX: 0
                    startY: 0

                    // top fillet, curving from the frame edge into the body
                    PathArc {
                        x: bodyPath.r
                        y: bodyPath.r
                        radiusX: bodyPath.r
                        radiusY: bodyPath.r
                        direction: PathArc.Counterclockwise
                    }
                    PathLine { x: bodyPath.w - bodyPath.r; y: bodyPath.r }
                    PathArc {
                        x: bodyPath.w
                        y: bodyPath.r * 2
                        radiusX: bodyPath.r
                        radiusY: bodyPath.r
                    }
                    PathLine { x: bodyPath.w; y: bodyPath.h }
                    PathArc {
                        x: bodyPath.w - bodyPath.r
                        y: bodyPath.h + bodyPath.r
                        radiusX: bodyPath.r
                        radiusY: bodyPath.r
                    }
                    PathLine { x: bodyPath.r; y: bodyPath.h + bodyPath.r }
                    // bottom fillet
                    PathArc {
                        x: 0
                        y: bodyPath.h + bodyPath.r * 2
                        radiusX: bodyPath.r
                        radiusY: bodyPath.r
                        direction: PathArc.Counterclockwise
                    }
                    PathLine { x: 0; y: 0 }
                }

                // hairline continuing the frame's inner edge round the drawer
                ShapePath {
                    id: linePath

                    readonly property real r: root.rounding
                    readonly property real w: root.bodyWidth
                    readonly property real h: root.bodyHeight

                    fillColor: "transparent"
                    strokeColor: Colours.edge
                    strokeWidth: 1
                    startX: -0.5
                    startY: 0

                    PathArc {
                        x: linePath.r
                        y: linePath.r - 0.5
                        radiusX: linePath.r + 0.5
                        radiusY: linePath.r + 0.5
                        direction: PathArc.Counterclockwise
                    }
                    PathLine { x: linePath.w - linePath.r; y: linePath.r - 0.5 }
                    PathArc {
                        x: linePath.w + 0.5
                        y: linePath.r * 2
                        radiusX: linePath.r + 0.5
                        radiusY: linePath.r + 0.5
                    }
                    PathLine { x: linePath.w + 0.5; y: linePath.h }
                    PathArc {
                        x: linePath.w - linePath.r
                        y: linePath.h + linePath.r + 0.5
                        radiusX: linePath.r + 0.5
                        radiusY: linePath.r + 0.5
                    }
                    PathLine { x: linePath.r; y: linePath.h + linePath.r + 0.5 }
                    PathArc {
                        x: -0.5
                        y: linePath.h + linePath.r * 2
                        radiusX: linePath.r + 0.5
                        radiusY: linePath.r + 0.5
                        direction: PathArc.Counterclockwise
                    }
                }
            }

            Loader {
                id: loader

                x: root.gap
                y: root.rounding + root.gap
                active: root.current !== "" || root.reveal > 0
                opacity: switching ? 0 : 1
                property bool switching: false
                property string shown: ""

                sourceComponent: {
                    switch (shown) {
                    case "core":
                        return coreComp;
                    case "audio":
                        return audioComp;
                    case "network":
                        return networkComp;
                    case "bluetooth":
                        return bluetoothComp;
                    case "battery":
                        return batteryComp;
                    case "clock":
                        return clockComp;
                    case "session":
                        return sessionComp;
                    case "traymenu":
                        return trayComp;
                    case "window":
                        return windowComp;
                    case "kblayout":
                        return kbComp;
                    }
                    return null;
                }

                Behavior on opacity {
                    Anim { duration: Tokens.anim.fast }
                }
            }
        }
    }

    // swap content with a quick fade, but only once the drawer is open; a
    // closing drawer keeps its last content so it slides away intact
    onCurrentChanged: {
        if (current === "")
            return;
        if (loader.shown === "" || reveal < 0.05) {
            loader.shown = current;
        } else if (loader.shown !== current) {
            loader.switching = true;
            swapTimer.restart();
        } else if (loader.item?.payloadChanged) {
            loader.item.payloadChanged();
        }
    }

    Timer {
        id: swapTimer

        interval: Tokens.anim.fast
        onTriggered: {
            loader.shown = root.current || loader.shown;
            loader.switching = false;
        }
    }

    Component {
        id: coreComp

        CoreMonitor {}
    }
    Component {
        id: audioComp

        AudioPanel {}
    }
    Component {
        id: networkComp

        NetworkPanel {}
    }
    Component {
        id: bluetoothComp

        BluetoothPanel {}
    }
    Component {
        id: batteryComp

        BatteryPanel {}
    }
    Component {
        id: clockComp

        CalendarPanel {}
    }
    Component {
        id: sessionComp

        SessionPanel {
            onDone: root.close()
        }
    }
    Component {
        id: trayComp

        TrayMenu {
            trayItem: root.payload
            onDone: root.close()
        }
    }
    Component {
        id: windowComp

        WindowPanel {}
    }
    Component {
        id: kbComp

        KbLayoutPanel {}
    }
}
