// modules/bar/LaunchKey.qml
import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// The launch key: a push key on the bar that brings the launcher up (and
// puts it away again), for a bar entry "launcher". Its legend is drawn, not
// a font's: a hex cell, as the workspaces are, with a launch chevron over a
// base line in it, the plate rising out of the frame. Lit in the accent
// while the launcher is up, on whichever screen.
//
// `dash` makes it the dashboard's key instead (the bar entry "dashboard",
// on a top bar, where the dashboard comes down from under the bar and has
// no hover strip): the same cap, with an instrument panel in the hex, bars
// hanging from a rail. Lit while the dashboard is down.
//
// Under a bottom bar the launcher comes up in the bottom-left corner (with
// the apparatus as its second tab), so the key is best first on the bar,
// by it.
Item {
    id: root

    required property Item popouts
    readonly property string popoutName: ""
    property bool dash: false
    readonly property bool shown: dash ? Config.dashboard.enabled : Config.launcher.enabled
    property bool horizontal: false

    readonly property bool lit: dash ? ShellState.dashboardOpen : ShellState.launcherOpen
    readonly property real skirt: Tokens.s(3)
    readonly property real cut: Tokens.s(6)
    readonly property real travel: mouse.pressed ? skirt : lit ? Math.round(skirt * 2 / 3) : 0

    // square on a top or bottom bar; up a side, across it and no taller
    // than a key
    implicitWidth: Tokens.bar.inner
    implicitHeight: horizontal ? Tokens.bar.inner : Math.min(Tokens.bar.inner, Tokens.s(40))

    // the pointer on it closes the hover popouts, as crossing the bar does
    HoverHandler {
        onHoveredChanged: if (hovered)
            root.popouts.hoverOpen("", null)
    }

    // the skirt the cap sits on
    CutBox {
        y: root.skirt
        width: parent.width
        height: parent.height - root.skirt
        tl: root.cut
        br: root.cut
        color: Colours.crust
        borderColor: Colours.edge
    }

    Item {
        id: cap

        width: parent.width
        height: parent.height - root.skirt
        y: root.travel

        Behavior on y {
            Anim { duration: Tokens.anim.fast }
        }

        CutBox {
            anchors.fill: parent
            tl: root.cut
            br: root.cut
            color: mouse.pressed ? Colours.surface0 : root.lit ? Colours.lampFill(Colours.accent) : Colours.plateRaised
            borderColor: root.lit ? Colours.accent : mouse.containsMouse ? Colours.edgeStrong : Colours.edge
        }

        // the legend
        Shape {
            id: glyph

            readonly property real cx: width / 2
            readonly property real cy: height / 2
            // the hex cell's corner radius, pointy at top and bottom
            readonly property real r: Math.min(width, height) * 0.36
            readonly property real hw: r * Math.sqrt(3) / 2
            readonly property color ink: root.lit ? Qt.lighter(Colours.accent, 1.15) : mouse.containsMouse ? Colours.bright : Colours.label
            readonly property real line: Math.max(1.2, Tokens.s(1.6))

            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            // the hex
            ShapePath {
                strokeColor: glyph.ink
                strokeWidth: glyph.line
                fillColor: root.lit ? Colours.alpha(Colours.accent, 0.18) : "transparent"
                joinStyle: ShapePath.MiterJoin

                PathPolyline {
                    path: [
                        Qt.point(glyph.cx, glyph.cy - glyph.r),
                        Qt.point(glyph.cx + glyph.hw, glyph.cy - glyph.r / 2),
                        Qt.point(glyph.cx + glyph.hw, glyph.cy + glyph.r / 2),
                        Qt.point(glyph.cx, glyph.cy + glyph.r),
                        Qt.point(glyph.cx - glyph.hw, glyph.cy + glyph.r / 2),
                        Qt.point(glyph.cx - glyph.hw, glyph.cy - glyph.r / 2),
                        Qt.point(glyph.cx, glyph.cy - glyph.r)
                    ]
                }
            }
            // the dashboard's: a rail, and three readouts hanging from it
            ShapePath {
                strokeColor: root.dash ? glyph.ink : "transparent"
                strokeWidth: glyph.line * 1.25
                fillColor: "transparent"
                capStyle: ShapePath.FlatCap

                startX: glyph.cx - glyph.r * 0.5
                startY: glyph.cy - glyph.r * 0.4

                PathLine {
                    x: glyph.cx + glyph.r * 0.5
                    y: glyph.cy - glyph.r * 0.4
                }
                PathMove {
                    x: glyph.cx - glyph.r * 0.32
                    y: glyph.cy - glyph.r * 0.4
                }
                PathLine {
                    x: glyph.cx - glyph.r * 0.32
                    y: glyph.cy + glyph.r * 0.12
                }
                PathMove {
                    x: glyph.cx
                    y: glyph.cy - glyph.r * 0.4
                }
                PathLine {
                    x: glyph.cx
                    y: glyph.cy + glyph.r * 0.46
                }
                PathMove {
                    x: glyph.cx + glyph.r * 0.32
                    y: glyph.cy - glyph.r * 0.4
                }
                PathLine {
                    x: glyph.cx + glyph.r * 0.32
                    y: glyph.cy - glyph.r * 0.04
                }
            }
            // the launch chevron, and the base line it rises from
            ShapePath {
                strokeColor: root.dash ? "transparent" : glyph.ink
                strokeWidth: glyph.line * 1.25
                fillColor: "transparent"
                capStyle: ShapePath.FlatCap
                joinStyle: ShapePath.MiterJoin

                PathPolyline {
                    path: [
                        Qt.point(glyph.cx - glyph.r * 0.44, glyph.cy + glyph.r * 0.1),
                        Qt.point(glyph.cx, glyph.cy - glyph.r * 0.36),
                        Qt.point(glyph.cx + glyph.r * 0.44, glyph.cy + glyph.r * 0.1)
                    ]
                }
            }
            ShapePath {
                strokeColor: root.dash ? "transparent" : glyph.ink
                strokeWidth: glyph.line * 1.25
                fillColor: "transparent"
                capStyle: ShapePath.FlatCap

                startX: glyph.cx - glyph.r * 0.44
                startY: glyph.cy + glyph.r * 0.42

                PathLine {
                    x: glyph.cx + glyph.r * 0.44
                    y: glyph.cy + glyph.r * 0.42
                }
            }
        }
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: Sounds.play("key-down")
        onReleased: Sounds.play("key-up")
        onClicked: root.dash ? ShellState.dashboardRequested(-1, true) : ShellState.launcherRequested(true)
    }
}
