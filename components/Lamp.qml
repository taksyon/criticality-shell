// components/Lamp.qml
import QtQuick
import qs.config
import qs.services

// An annunciator window in the bar. The panel runs "dark": in the normal
// state the lamp is unlit and only the legend shows, so anything abnormal
// (muted, disconnected, Caps Lock on) stands out by lighting up. `alarm`
// flashes until the state clears, as unacknowledged alarms do. The
// annunciator's TEST key (Alarms.lampTest) lights every lamp while held.
Item {
    id: root

    property string icon
    property string text
    property color colour: Colours.coolant   // the legend's normal colour
    property color lampColour: Colours.accent // the colour when lit
    property bool lit: false
    property bool alarm: false
    property bool hovered: mouse.containsMouse
    property real iconFill: 1
    property int iconSize: 17
    // on the bar: flash in a small window of its own
    property bool lift: false
    // the hand over it: it does something on a click
    property bool pointing: true
    // flash with the annunciator's horn (Alarms.beat), not on its own
    property bool onHorn: false

    readonly property bool glowing: lit || Alarms.lampTest
    readonly property bool flashing: lit && alarm
    readonly property bool showLit: Alarms.lampTest || (lit && (!alarm || (onHorn ? Alarms.beat : flash.phase)))

    signal clicked(var mouse)
    signal wheel(var event)

    implicitWidth: Tokens.bar.inner - Tokens.s(3) * 2
    implicitHeight: Tokens.s(28)

    // on the bar (`lift`), a flashing lamp is drawn by a small window of
    // its own, so each flash redraws that and not the screen (see Lift)
    Lift {
        anchors.fill: parent
        active: root.lift && root.flashing
        face: Component {
            Item {
                Rectangle {
                    anchors.fill: parent
                    color: root.showLit ? Colours.lampFill(root.lampColour) : root.hovered ? Colours.plateRaised : "transparent"
                    border.color: root.showLit ? root.lampColour : root.hovered ? Colours.edgeStrong : "transparent"
                    border.width: 1

                    // only while shown: hidden, they would still redraw the window. A
                    // flash is a hard switch, as an annunciator's is: a fade on each
                    // phase would turn a 2 Hz blink into ~20 full-window redraws a second
                    Behavior on color {
                        enabled: root.visible && !root.flashing
                        CAnim {
                            duration: Tokens.anim.fast
                        }
                    }
                    Behavior on border.color {
                        enabled: root.visible && !root.flashing
                        CAnim {
                            duration: Tokens.anim.fast
                        }
                    }
                }

                Icon {
                    anchors.centerIn: parent
                    visible: root.icon.length > 0
                    text: root.icon
                    size: root.iconSize
                    fill: root.iconFill
                    color: root.glowing ? Qt.lighter(root.lampColour, 1.15) : root.colour
                }

                Txt {
                    anchors.centerIn: parent
                    visible: root.text.length > 0
                    // never wider than the window: large text shrinks to fit
                    width: Math.min(implicitWidth, root.width - Tokens.s(4))
                    horizontalAlignment: Text.AlignHCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 6
                    text: root.text
                    color: root.glowing ? Qt.lighter(root.lampColour, 1.2) : root.colour
                    font.pixelSize: Tokens.font.tiny
                    font.weight: Font.Bold
                    font.letterSpacing: 1
                }
            }
        }
    }

    Timer {
        id: flash

        property bool phase: true

        running: root.flashing && !root.onHorn
        interval: 520
        repeat: true
        onRunningChanged: phase = true
        onTriggered: phase = !phase
    }

    // left over between touchpad scroll events, for Scroll.notches(lamp, w)
    property real owed: 0

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: root.pointing ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: m => root.clicked(m)
        onWheel: w => root.wheel(w)
    }
}
