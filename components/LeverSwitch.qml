// components/LeverSwitch.qml
import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services

// A console toggle on its own tile: what it controls engraved on the left,
// and on the right a panel toggle switch as it sits on an old control desk:
// a chrome bat-handle lever through a threaded bushing and hex nut on a dark
// mounting block, a red ON plate above it and a black OFF plate below. The
// lever throws up for ON (the red plate lights) and down for OFF, and is
// foreshortened on the way through, as it points at you. The whole tile is
// the hit area. `busy` dims it while a change is under way. In the plain
// look it is a tile that is itself the switch (PlainToggle).
Item {
    id: root

    property bool checked: false
    property bool busy: false
    property string icon
    property string label
    property string onText: "On"
    property string offText: "Off"
    property color colour: Colours.coolant
    // the tile lit while on: plain, so a row of switches doesn't glare
    // (the icon and the legend's state carry `colour`)
    property color plateColour: Colours.text
    // a wide, low tile: the icon beside the legend instead of above it
    property bool inline: false
    // just the lever on its block, for a row that already says what it
    // switches (the network panel's VPN row)
    property bool bare: false

    readonly property LookSet look: Look.of(root)

    signal toggled(bool checked)

    function throwOver(): void {
        Sounds.play(checked ? "lever-off" : "lever-on");
        toggled(!checked);
    }

    // the keyboard's way to it, in the plain look
    activeFocusOnTab: look.plain && enabled
    Keys.enabled: look.plain
    Keys.onPressed: event => {
        if (Look.struck(event))
            throwOver();
    }

    implicitWidth: look.plain ? (bare ? Tokens.s(44) : look.tile) : bare ? lever.width + Tokens.s(24) : Tokens.s(170)
    // the icon on a line of its own, the legend under it: they never meet
    implicitHeight: look.plain ? (bare ? look.touch : look.tileRise) : bare ? lever.height + Tokens.s(14) : inline ? Math.max(lever.height + Tokens.s(14), legend.height + Tokens.s(24)) : Math.max(lever.height + Tokens.s(18), Tokens.s(12) + glyph.height + Tokens.s(8) + legend.height + Tokens.s(12))
    opacity: enabled ? (busy ? 0.7 : 1) : 0.4

    Loader {
        active: root.look.plain
        anchors.fill: parent
        sourceComponent: PlainToggle {
            checked: root.checked
            alarm: root.checked && Qt.colorEqual(root.colour, Colours.accent)
            hovered: mouse.containsMouse
            pressed: mouse.pressed
            focused: root.activeFocus
            inline: root.inline
            bare: root.bare
            icon: root.icon
            label: root.label
            status: root.checked ? root.onText : root.offText
        }
    }

    CutBox {
        visible: !root.look.plain
        anchors.fill: parent
        tl: Tokens.s(8)
        br: Tokens.s(8)
        color: root.checked ? Colours.lampFill(root.plateColour) : mouse.containsMouse ? Colours.plateRaised : Colours.plate
        borderColor: root.checked ? Colours.alpha(root.plateColour, 0.6) : mouse.containsMouse ? Colours.overlay0 : Colours.edgeStrong
    }

    Icon {
        id: glyph

        visible: !root.bare && !root.look.plain
        x: Tokens.s(14)
        y: root.inline ? (root.height - height) / 2 : Tokens.s(12)
        text: root.icon
        size: 22
        fill: root.checked ? 1 : 0
        color: root.checked ? root.colour : Colours.label
    }
    Column {
        id: legend

        visible: !root.bare && !root.look.plain
        x: root.inline ? glyph.x + glyph.width + Tokens.s(14) : Tokens.s(14)
        y: root.inline ? (root.height - height) / 2 : root.height - height - Tokens.s(12)
        width: lever.x - x - Tokens.s(4)
        spacing: Tokens.s(4)

        Txt {
            width: parent.width
            text: root.label
            label: true
            elide: Text.ElideRight
            color: root.checked ? Colours.bright : Colours.text
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            width: parent.width
            text: root.checked ? root.onText : root.offText
            label: true
            elide: Text.ElideRight
            color: root.checked ? root.colour : Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
    }

    // ---- the switch: ON plate, mounting block with nut and lever, OFF plate ----
    Item {
        id: lever

        visible: !root.look.plain
        // -1 thrown down (OFF) .. 1 thrown up (ON); in between it points
        // out of the panel at you
        property real throwPos: root.checked ? 1 : -1
        readonly property real pivotY: block.y + block.height / 2

        anchors.right: parent.right
        anchors.rightMargin: Tokens.s(12)
        anchors.verticalCenter: parent.verticalCenter
        // even, so what is centred on it lands on whole pixels
        width: Tokens.s(20) * 2
        height: offPlate.y + offPlate.height

        Behavior on throwPos {
            // a toggle snaps over centre
            NumberAnimation {
                duration: 110 * Tokens.anim.speed
                easing.type: Easing.InOutQuad
            }
        }

        LegendPlate {
            id: onPlate

            y: 0
            text: "ON"
            base: Qt.darker(Colours.accent, root.checked ? 1 : 1.9)
            ink: root.checked ? "#ffffff" : Qt.rgba(1, 1, 1, 0.55)
            glow: root.checked
        }

        // the mounting block
        Rectangle {
            id: block

            y: onPlate.height + Tokens.s(6)
            width: parent.width
            height: Tokens.s(20) * 2
            radius: 2
            border.color: "#0a0605"
            border.width: 1
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: "#33241b"
                }
                GradientStop {
                    position: 0.5
                    color: "#211710"
                }
                GradientStop {
                    position: 1
                    color: "#120c08"
                }
            }

            // a highlight along the top edge
            Rectangle {
                x: 2
                y: 1
                width: parent.width - 4
                height: 1
                color: Qt.rgba(1, 0.85, 0.7, 0.12)
            }
        }

        // the hex nut, and the threaded bushing through it
        Shape {
            id: nut

            readonly property real r: Tokens.s(13)
            readonly property real cx: lever.width / 2
            readonly property real cy: lever.pivotY

            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeColor: "#24272b"
                strokeWidth: 1
                fillGradient: LinearGradient {
                    x1: nut.cx - nut.r
                    y1: nut.cy - nut.r
                    x2: nut.cx + nut.r
                    y2: nut.cy + nut.r
                    GradientStop {
                        position: 0
                        color: "#f4f6f8"
                    }
                    GradientStop {
                        position: 0.35
                        color: "#a9aeb5"
                    }
                    GradientStop {
                        position: 0.55
                        color: "#e1e4e8"
                    }
                    GradientStop {
                        position: 1
                        color: "#5b6068"
                    }
                }

                PathPolyline {
                    path: {
                        const pts = [];
                        for (let i = 0; i <= 6; i++) {
                            const a = Math.PI / 6 + i * Math.PI / 3;
                            pts.push(Qt.point(nut.cx + nut.r * Math.cos(a), nut.cy + nut.r * Math.sin(a)));
                        }
                        return pts;
                    }
                }
            }
        }
        // the bushing: a threaded barrel end-on, two rings of thread
        Rectangle {
            x: nut.cx - width / 2
            y: nut.cy - height / 2
            width: Tokens.s(8) * 2
            height: width
            radius: width / 2
            border.color: "#3b3f45"
            border.width: 1
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: "#cfd3d8"
                }
                GradientStop {
                    position: 0.5
                    color: "#80868e"
                }
                GradientStop {
                    position: 1
                    color: "#d6dade"
                }
            }

            Repeater {
                model: [Tokens.s(6) * 2, Tokens.s(4) * 2]

                Rectangle {
                    required property int modelData

                    anchors.centerIn: parent
                    width: modelData
                    height: modelData
                    radius: modelData / 2
                    color: "transparent"
                    border.color: Qt.rgba(0.15, 0.16, 0.18, 0.55)
                    border.width: 1
                }
            }
            // the bore the lever comes out of
            Rectangle {
                anchors.centerIn: parent
                width: Tokens.s(5)
                height: Tokens.s(5)
                radius: width / 2
                color: "#16181b"
            }
        }

        // the lever's shadow on the block, then the lever: foreshortened by
        // how far it's thrown (Scale), with its rounded end seen face on as
        // it passes over centre
        Arm {
            x: 2
            y: Tokens.s(3)
            shade: true
            opacity: 0.4
        }
        Arm {}

        LegendPlate {
            id: offPlate

            y: block.y + block.height + Tokens.s(6)
            text: "OFF"
            base: "#0c0c0d"
            ink: root.checked ? Qt.rgba(1, 1, 1, 0.45) : "#f2f2f2"
            glow: false
        }
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.throwOver()
    }

    // a small label plate with a rivet at each end
    component LegendPlate: Rectangle {
        id: plate

        property alias text: legendText.text
        property color base
        property color ink
        property bool glow

        x: (lever.width - width) / 2
        width: Tokens.s(17) * 2
        height: Tokens.s(13)
        radius: 1.5
        color: base
        border.color: glow ? Qt.lighter(base, 1.4) : Qt.darker(base, 1.6)
        border.width: 1

        Behavior on color {
            CAnim {}
        }

        // a sheen across the top half
        Rectangle {
            x: 1
            y: 1
            width: parent.width - 2
            height: parent.height / 2 - 1
            color: Qt.rgba(1, 1, 1, plate.glow ? 0.16 : 0.07)
        }
        Repeater {
            model: [Tokens.s(3), plate.width - Tokens.s(3) - 2]

            Rectangle {
                required property real modelData

                x: modelData
                y: (plate.height - height) / 2
                width: 2
                height: 2
                radius: 1
                color: Qt.rgba(0, 0, 0, 0.55)
            }
        }
        Text {
            id: legendText

            textFormat: Text.PlainText
            anchors.centerIn: parent
            color: plate.ink
            font.family: Tokens.font.sans
            font.pixelSize: Tokens.font.px(8)
            font.weight: Font.Black
            font.letterSpacing: 0.6
            renderType: Zoom.renderType(legendText)
        }
    }

    // the bat handle, drawn thrown fully up from the pivot and scaled to
    // the throw (negative turns it down)
    component Arm: Item {
        id: arm

        property bool shade: false
        readonly property real length: Tokens.s(20)
        readonly property real bat: Tokens.s(9)
        // half the shaft's width at the bushing, and at the neck of the bat
        readonly property real foot: Tokens.sf(3.5)
        readonly property real neck: Tokens.sf(2.2)
        readonly property real t: lever.throwPos
        readonly property real cx: lever.width / 2
        readonly property real cy: lever.pivotY
        readonly property real fore: Math.abs(t)

        width: lever.width
        height: lever.height

        Item {
            id: rod

            width: parent.width
            height: parent.height
            transform: Scale {
                origin.x: arm.cx
                origin.y: arm.cy
                yScale: arm.t
            }

            // the shaft: tapers from the bushing to the neck of the bat
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    strokeColor: arm.shade ? "transparent" : "#33373c"
                    strokeWidth: arm.shade ? 0 : 0.8
                    fillGradient: arm.shade ? null : shaftChrome
                    fillColor: arm.shade ? "#000000" : "transparent"

                    PathPolyline {
                        path: [Qt.point(arm.cx - arm.foot, arm.cy), Qt.point(arm.cx - arm.neck, arm.cy - arm.length + arm.bat / 2), Qt.point(arm.cx + arm.neck, arm.cy - arm.length + arm.bat / 2), Qt.point(arm.cx + arm.foot, arm.cy), Qt.point(arm.cx - arm.foot, arm.cy)]
                    }
                }
            }
            // the bat: a swollen, rounded end
            Rectangle {
                x: arm.cx - width / 2
                y: arm.cy - arm.length - arm.bat / 2 + 2
                width: arm.bat
                height: arm.bat + 2
                radius: width / 2
                color: arm.shade ? "#000000" : "transparent"
                border.color: arm.shade ? "transparent" : "#33373c"
                border.width: arm.shade ? 0 : 0.8
                gradient: arm.shade ? null : batChrome
            }
        }

        // the end of the bat, face on, while it points at you
        Rectangle {
            x: arm.cx - width / 2
            y: arm.cy - arm.length * arm.t - height / 2
            width: arm.bat
            height: width
            radius: width / 2
            opacity: (1 - arm.fore) * (arm.shade ? 1 : 1)
            visible: arm.fore < 1
            color: arm.shade ? "#000000" : "#e9ecef"
            border.color: arm.shade ? "transparent" : "#4a4f56"
            border.width: 0.8
        }

        LinearGradient {
            id: shaftChrome

            x1: arm.cx - arm.foot
            y1: 0
            x2: arm.cx + arm.foot
            y2: 0
            GradientStop {
                position: 0
                color: "#4f545b"
            }
            GradientStop {
                position: 0.3
                color: "#f7f8fa"
            }
            GradientStop {
                position: 0.55
                color: "#b4b9bf"
            }
            GradientStop {
                position: 1
                color: "#43474d"
            }
        }
        Gradient {
            id: batChrome

            orientation: Gradient.Horizontal
            GradientStop {
                position: 0
                color: "#565b62"
            }
            GradientStop {
                position: 0.32
                color: "#ffffff"
            }
            GradientStop {
                position: 0.6
                color: "#b9bec4"
            }
            GradientStop {
                position: 1
                color: "#3f4349"
            }
        }
    }
}
