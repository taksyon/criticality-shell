// modules/hardware/PortSocket.qml
import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services

// One socket of a desktop's port map, in the outline its plug has, about
// the middle of this item: filled with something in it, else hollow, and
// dashed where nobody has confirmed it.
Item {
    id: root

    property string type: "other"
    property int turn: 0
    // px a millimetre
    property real grain: 1
    property color ink: Colours.label
    property bool live: false
    property bool sure: true
    property bool lit: false

    readonly property var size: Ports.sockets[type] ?? Ports.sockets.other
    // (a small one stays big enough to know, and to press)
    readonly property real by: Math.max(grain, Tokens.t(10) / Math.max(size[0], size[1]))

    width: 0
    height: 0

    Shape {
        id: shape

        readonly property real w: root.size[0] * root.by
        readonly property real h: root.size[1] * root.by

        x: -w / 2
        y: -h / 2
        width: w
        height: h
        rotation: root.turn
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: root.live ? root.ink : Colours.base
            strokeColor: root.ink
            strokeWidth: root.lit ? 2.5 : 1.5
            strokeStyle: root.sure ? ShapePath.SolidLine : ShapePath.DashLine
            dashPattern: [2.5, 1.5]

            PathSvg {
                path: root.outline(shape.w, shape.h)
            }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: root.live ? Colours.crust : root.ink
            strokeWidth: 1

            PathSvg {
                path: root.inner(shape.w, shape.h)
            }
        }
    }

    function round(x: real, y: real, r: real): string {
        return `M${x - r} ${y}a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0z`;
    }
    function outline(w: real, h: real): string {
        switch (type) {
        case "usb-c":
            return `M${h / 2} 0H${w - h / 2}a${h / 2} ${h / 2} 0 0 1 0 ${h}H${h / 2}a${h / 2} ${h / 2} 0 0 1 0 ${-h}z`;
        case "hdmi":
            return `M0 0H${w}V${h * 0.5}L${w * 0.88} ${h}H${w * 0.12}L0 ${h * 0.5}z`;
        case "displayport":
            return `M0 0H${w}V${h}H${w * 0.14}L0 ${h * 0.55}z`;
        case "vga":
        case "serial":
            return `M0 0H${w}L${w * 0.88} ${h}H${w * 0.12}z`;
        case "power":
            return `M0 0H${w}V${h * 0.6}L${w * 0.8} ${h}H${w * 0.2}L0 ${h * 0.6}z`;
        case "optical":
            return `M${w * 0.22} 0H${w * 0.78}L${w} ${h * 0.22}V${h}H0V${h * 0.22}z`;
        case "audio":
        case "ps2":
            return round(w / 2, h / 2, w / 2);
        }
        return `M0 0H${w}V${h}H0z`;
    }
    // what is seen in it
    function inner(w: real, h: real): string {
        switch (type) {
        case "usb-a":
            return `M${w * 0.14} ${h * 0.36}H${w * 0.86}`;
        case "usb-c":
        case "hdmi":
        case "displayport":
        case "sd":
            return `M${w * 0.26} ${h * 0.5}H${w * 0.74}`;
        case "dvi":
            return `M${w * 0.1} ${h * 0.5}H${w * 0.62}M${w * 0.72} ${h * 0.5}H${w * 0.9}M${w * 0.81} ${h * 0.25}V${h * 0.75}`;
        case "vga":
        case "serial":
            return `M${w * 0.2} ${h * 0.35}H${w * 0.8}M${w * 0.26} ${h * 0.68}H${w * 0.74}`;
        case "ethernet":
            return `M${w * 0.2} ${h}V${h * 0.62}H${w * 0.36}V${h * 0.38}H${w * 0.64}V${h * 0.62}H${w * 0.8}V${h}`;
        case "audio":
            return round(w / 2, h / 2, w * 0.2);
        case "ps2":
            return round(w / 2, h * 0.62, w * 0.12) + `M${w * 0.25} ${h * 0.4}H${w * 0.35}M${w * 0.65} ${h * 0.4}H${w * 0.75}`;
        case "optical":
            return `M${w * 0.32} ${h * 0.4}H${w * 0.68}V${h * 0.76}H${w * 0.32}z`;
        case "power":
            return `M${w * 0.5} ${h * 0.2}V${h * 0.45}M${w * 0.28} ${h * 0.4}V${h * 0.65}M${w * 0.72} ${h * 0.4}V${h * 0.65}`;
        }
        return "";
    }
}
