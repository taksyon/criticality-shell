// modules/touchtest/TouchTestPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// TOUCH TEST: what a touchscreen's touches come to, for trying the panel,
// the gesture daemon and the on-screen keyboard without guessing.
//   - The pad on the left: every finger the shell is given while it is on
//     the pad, as a cross with its number and its place, and how many
//     there were at the most in the touch that last ended.
//   - GESTURES: what the gesture daemon last reported (its kind, how many
//     fingers, which way, when), from the file it writes
//     (touch.gestureFile) or `ipc call touch gesture`.
//   - EDGE ZONES: the frame's touch zones, which are lit at the edges of
//     every screen while this page is up, and what each made of a touch (a
//     tap, a stroke, or a hand that palm rejection turned down).
//   - KEYBOARD CUE: what the on-screen keyboard knows (services/Osk): what
//     was used last, whether a field has focus, when the screen was last
//     tapped and when the field last spoke.
// It reads only what changes: no clock runs here, and with the window shut
// nothing is watched (services/TouchTest).
//   crit-shell ipc call touchtest toggle | open | close
Item {
    id: pane

    // the fingers on the pad now: [{ n, x, y }], in the pad's own px
    property var fingers: []
    // the most at once in the touch under way, and in the one before
    property int most: 0
    property int lastMost: 0

    function took(points: var): void {
        const down = [];
        for (const p of points) {
            if (p.pressed)
                down.push({
                    n: p.pointId,
                    x: Math.round(p.x),
                    y: Math.round(p.y)
                });
        }
        if (down.length === 0 && fingers.length > 0) {
            lastMost = most;
            most = 0;
        } else {
            most = Math.max(most, down.length);
        }
        fingers = down;
    }

    function clock(at: real): string {
        return at > 0 ? Qt.formatTime(new Date(at), "HH:mm:ss") : "BEFORE";
    }

    // a name and what stands against it
    component Reading: Item {
        id: reading

        property string name
        property string value
        property color ink: Colours.text

        width: parent?.width ?? 0
        implicitHeight: Math.max(nameTxt.implicitHeight, valueTxt.implicitHeight)

        Txt {
            id: nameTxt

            width: Math.min(implicitWidth, parent.width * 0.6)
            elide: Text.ElideRight
            text: reading.name
            label: true
            color: Colours.label
            font.pixelSize: Tokens.font.small
        }
        Txt {
            id: valueTxt

            anchors.right: parent.right
            width: Math.min(implicitWidth, parent.width - nameTxt.width - Tokens.t(10))
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideMiddle
            text: reading.value
            color: reading.ink
            fades: false
            font.family: Tokens.font.fixed
            font.pixelSize: Tokens.font.small
        }
    }

    // a section of the readings: its name over a rule
    component Heading: Column {
        id: heading

        property string text
        property color tone: Colours.coolant

        width: parent?.width ?? 0
        spacing: Tokens.t(4)

        Txt {
            text: heading.text
            label: true
            color: heading.tone
            font.pixelSize: Tokens.font.small
            font.weight: Font.Bold
        }
        Rectangle {
            width: parent.width
            height: 1
            color: Colours.edge
        }
    }

    // what to do, where a list has nothing in it yet
    component Hint: Txt {
        width: parent?.width ?? 0
        wrapMode: Text.WordWrap
        color: Colours.label
        font.pixelSize: Tokens.font.small
    }

    WindowHeader {
        id: header

        title: "TOUCH TEST"
        line: (pane.fingers.length > 0 ? pane.fingers.length + (pane.fingers.length === 1 ? " FINGER" : " FINGERS") + " ON THE PAD" : pane.lastMost > 0 ? "LAST TOUCH: " + pane.lastMost + (pane.lastMost === 1 ? " FINGER" : " FINGERS") : "NO TOUCH YET") + (TouchTest.heldNames !== "" ? "  ·  ON THE ZONE " + TouchTest.heldNames.toUpperCase() : "")
        tone: pane.fingers.length > 0 || TouchTest.heldNames !== "" ? Colours.hazard : Colours.coolant
        status.objectName: "touchLine"

        SetButton {
            objectName: "touchClear"
            anchors.verticalCenter: parent.verticalCenter
            text: "Clear"
            tip: "Forget the gestures and the zones' touches listed"
            enabled: TouchTest.gestures.length > 0 || TouchTest.zones.length > 0 || pane.lastMost > 0
            onClicked: {
                TouchTest.clear();
                pane.lastMost = 0;
            }
        }
    }

    // ---- the pad ---------------------------------------------------------
    Display {
        id: glass

        objectName: "touchPad"
        x: Tokens.t(20)
        y: header.y + header.height + Tokens.t(14)
        width: Math.round((pane.width - Tokens.t(40) - Tokens.t(14)) * 0.56)
        height: pane.height - y - Tokens.t(20)
        padding: 0

        Txt {
            anchors.centerIn: parent
            width: parent.width - Tokens.t(60)
            visible: pane.fingers.length === 0
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.small
            text: "Put your fingers here. Each one the shell is given shows as a cross with its place. A mouse shows nothing: this is the touchscreen's."
        }

        MultiPointTouchArea {
            id: pad

            anchors.fill: parent
            mouseEnabled: false
            minimumTouchPoints: 1
            maximumTouchPoints: 10
            onTouchUpdated: points => pane.took(points)
            onCanceled: pane.took([])
        }

        Repeater {
            model: pane.fingers

            Item {
                id: mark

                required property var modelData

                x: modelData.x
                y: modelData.y

                Rectangle {
                    x: -Tokens.t(26)
                    y: -1
                    width: Tokens.t(52)
                    height: 2
                    color: Colours.displayCoolant
                }
                Rectangle {
                    x: -1
                    y: -Tokens.t(26)
                    width: 2
                    height: Tokens.t(52)
                    color: Colours.displayCoolant
                }
                Rectangle {
                    x: -width / 2
                    y: -height / 2
                    width: Tokens.t(14)
                    height: width
                    rotation: 45
                    color: "transparent"
                    border.width: 2
                    border.color: Colours.displayHazard
                }
                Txt {
                    // (clear of the finger: above it, and inside the glass)
                    x: Math.max(-mark.x + Tokens.t(4), Math.min(glass.width - mark.x - implicitWidth - Tokens.t(4), -implicitWidth / 2))
                    y: mark.y > Tokens.t(70) ? -Tokens.t(52) : Tokens.t(40)
                    text: "#" + mark.modelData.n + "  " + mark.modelData.x + ", " + mark.modelData.y
                    color: Colours.displayText
                    fades: false
                    font.family: Tokens.font.fixed
                    font.pixelSize: Tokens.font.small
                }
            }
        }

        Txt {
            x: Tokens.t(10)
            y: Tokens.t(8)
            text: "PAD " + Math.round(glass.width) + " × " + Math.round(glass.height)
            label: true
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.tiny
        }
    }

    // ---- the readings ----------------------------------------------------
    Flickable {
        id: readings

        x: glass.x + glass.width + Tokens.t(14)
        y: glass.y
        width: pane.width - x - Tokens.t(20)
        height: glass.height
        contentHeight: column.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        T.ScrollBar.vertical: SetScrollBar {}

        Column {
            id: column

            width: readings.width - Tokens.t(10)
            spacing: Tokens.t(6)

            Heading {
                text: "Gestures (the daemon)"
            }
            Hint {
                visible: TouchTest.gestures.length === 0
                text: "None yet. Three and four fingers are the gesture daemon's: a swipe, a pinch. It writes each one to " + TouchTest.gesturePath
            }
            Repeater {
                model: TouchTest.gestures

                Reading {
                    required property var modelData
                    required property int index

                    objectName: "touchGesture"
                    name: modelData.kind + (modelData.kind === "tap" ? "" : " " + modelData.fingers) + (modelData.direction ? " " + modelData.direction : "")
                    value: pane.clock(modelData.at) + (modelData.by === "ipc" ? "  IPC" : "")
                    ink: index === 0 ? Colours.coolant : Colours.text
                }
            }

            Item {
                width: 1
                height: Tokens.t(8)
            }
            Heading {
                text: "Edge zones (the frame)"
                tone: Colours.cyan
            }
            Hint {
                visible: TouchTest.zones.length === 0
                text: "None yet. The frame's touch zones are lit at the edges of the screen while this page is up: tap one, or stroke out of it."
            }
            Reading {
                visible: TouchTest.heldNames !== ""
                name: "A finger is on"
                value: TouchTest.heldNames
                ink: Colours.hazard
            }
            Repeater {
                model: TouchTest.zones

                Reading {
                    required property var modelData
                    required property int index

                    objectName: "touchZone"
                    name: modelData.zone + "  " + modelData.what
                    value: pane.clock(modelData.at)
                    ink: modelData.what === "hand" ? Colours.hazard : index === 0 ? Colours.cyan : Colours.text
                }
            }

            Item {
                width: 1
                height: Tokens.t(8)
            }
            Heading {
                text: "Keyboard cue"
                tone: Colours.ion
            }
            Hint {
                visible: !Osk.enabled
                text: "The on-screen keyboard is off (osk.enabled): the daemon's word of a tap is not read."
            }
            Reading {
                name: "Last used"
                value: Osk.lastInput
                ink: Osk.lastInput === "touch" ? Colours.coolant : Colours.text
            }
            Reading {
                name: "A field has focus"
                value: Osk.im.active ? "yes" : "no"
                ink: Osk.im.active ? Colours.coolant : Colours.text
            }
            Reading {
                name: "Keyboard"
                value: !Osk.enabled ? "off" : Osk.shown ? (Osk.pinned ? "up, by hand" : "up") : "down"
                ink: Osk.shown ? Colours.coolant : Colours.text
            }
            Reading {
                name: "Screen tapped"
                value: Osk.saidAt > 0 ? pane.clock(Osk.saidAt) : "not yet"
            }
            Reading {
                name: "Field spoke"
                value: Osk.fieldAt > 0 ? pane.clock(Osk.fieldAt) : "not since it was shut"
            }
            Reading {
                name: "Every tap told"
                value: Osk.everyTap ? "yes" : "not seen yet"
                ink: Osk.everyTap ? Colours.coolant : Colours.text
            }
            Reading {
                name: "Opens"
                value: Config.osk.show
            }
        }

        Coast {
            target: readings
        }
    }
}
