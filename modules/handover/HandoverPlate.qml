// modules/handover/HandoverPlate.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The shift handover: what the shift before left, on a plate driven up out
// of the bottom frame, where the launcher comes out. A line each for the
// work orders that hang open, what is left on the checklist and the alarms
// since the login before (services/Handover.qml says them); a press on a
// line, or its number, leads to its place (the shift log, the checklist's
// plate, the annunciator) and puts the plate away. Any other key, DISMISS
// or a click elsewhere puts it away and leads nowhere.
//
// It comes by itself once a login (handover.atLogin), and whenever it is
// asked for: `ipc call handover open`. Its lines are read while it is out
// and follow what they say; put away, it reads nothing.
Item {
    id: root

    required property real leftEdge
    required property real thickness

    property bool isOpen: false
    readonly property bool wantsKeyboard: isOpen
    readonly property alias hitbox: clipper
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    readonly property real frameEdge: height - thickness
    readonly property real centreX: Math.round(Math.max(width / 2, leftEdge + bodyWidth / 2 + gusset + 2))

    // 0 in the frame .. 1 out; driven by `Drive`, never bound
    property real reveal: 0
    readonly property real past: Math.max(0, reveal - 1) * bodyHeight
    // as wide as reads well at the text's size, and no wider than the
    // frame has room for
    readonly property real bodyWidth: Math.min(Tokens.s(400) + Tokens.t(220), width - leftEdge - thickness - gusset * 2 - Tokens.s(24))
    readonly property real bodyHeight: console_.height + gap * 2

    // what it says, while it is out (and on its way in)
    readonly property var lines: isOpen || reveal > 0 ? Handover.lines() : []

    onIsOpenChanged: Handover.out = isOpen

    function open(): void {
        isOpen = true;
        Stacking.raise("handover");
        keys.forceActiveFocus();
    }

    function close(): void {
        isOpen = false;
    }

    function toggle(): void {
        if (isOpen)
            close();
        else
            open();
    }

    // to a line's place, the plate away first (its place may be a plate
    // that this one would lie over)
    function go(key: string): void {
        close();
        Handover.lead(key);
    }

    Drive {
        target: root
        sound: "handover"
        soundOut: Sounds.pick("launcher-out", "servo")
        soundIn: Sounds.pick("launcher-in", "drawer-in")
        open: root.isOpen
        stroke: Tokens.anim.launcherStroke
        kick: kick
        axis: "y"
        outward: -1
        onLanded: lock.hit()
        onReleased: lock.release()
    }

    Item {
        id: clipper

        x: root.centreX - root.bodyWidth / 2 - root.gusset - 1
        y: root.frameEdge + 1 - height
        width: root.bodyWidth + root.gusset * 2 + 2
        height: (root.bodyHeight + 2) * root.reveal
        clip: true
        visible: root.reveal > 0

        Item {
            id: drawer

            x: 1
            y: root.frameEdge - root.bodyHeight * root.reveal - clipper.y
            width: root.bodyWidth + root.gusset * 2
            height: root.bodyHeight + root.past

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the plate joins it (only
            // over an opaque frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                y: root.bodyHeight + root.past - 0.25
                width: parent.width
                height: 1.5
                color: Colours.frame
            }
            // and keeps the frame's own row the frame's colour while the
            // plate knocks at its end stop
            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                y: root.frameEdge - clipper.y - drawer.y - kick.y
                width: parent.width
                height: 1
                color: Colours.frame
            }

            MachinedPlate {
                id: slab

                edge: "bottom"
                along: root.bodyWidth
                out: root.bodyHeight + root.past
                gusset: root.gusset
                cutStart: Tokens.s(12)
                cutEnd: Tokens.s(26)
                notchAt: 0.22
                accent: Colours.coolant
            }

            // (a press on the plate is not a click elsewhere)
            MouseArea {
                anchors.fill: parent
            }

            Column {
                id: console_

                x: root.gusset + root.gap
                y: root.gap
                width: root.bodyWidth - root.gap * 2
                spacing: Tokens.s(10)

                // SHIFT HANDOVER ............................ THU 31 DEC
                Item {
                    width: parent.width
                    height: Math.max(Tokens.s(26), title.implicitHeight)

                    Rectangle {
                        width: Tokens.s(3)
                        height: Tokens.s(20)
                        anchors.verticalCenter: parent.verticalCenter
                        color: Colours.coolant
                    }
                    Txt {
                        id: title

                        x: Tokens.s(12)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "SHIFT HANDOVER"
                        color: Colours.text
                        font.pixelSize: Tokens.font.body
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Txt {
                        objectName: "handoverCause"
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, parent.width - title.x - title.implicitWidth - Tokens.s(12))
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideRight
                        label: true
                        text: Handover.cause === "login" ? "Logged in " + Handover.stamp(Handover.began) : "As it stands"
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                // ---- the lines
                Column {
                    width: parent.width
                    spacing: Tokens.s(4)

                    Repeater {
                        model: root.lines.length

                        delegate: Item {
                            id: line

                            required property int index
                            readonly property var said: root.lines[index] ?? null
                            readonly property bool quiet: (said?.count ?? 0) === 0
                            readonly property color tone: quiet ? Colours.label : said.tone === "alarm" ? Colours.accent : said.tone === "warn" ? Colours.hazard : Colours.text
                            readonly property string key: said?.key ?? ""

                            objectName: "handoverLine"
                            width: parent.width
                            height: words.implicitHeight + Tokens.s(14)

                            CutBox {
                                anchors.fill: parent
                                tl: Tokens.s(6)
                                br: Tokens.s(6)
                                color: press.containsMouse ? Colours.alpha(Colours.coolant, 0.1) : Colours.frame
                                borderColor: press.containsMouse ? Colours.alpha(Colours.coolant, 0.6) : Colours.edge
                            }
                            // the number that leads there
                            Txt {
                                id: number

                                x: Tokens.s(10)
                                anchors.verticalCenter: parent.verticalCenter
                                text: String(line.index + 1)
                                label: true
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                            }
                            Icon {
                                id: glyph

                                x: number.x + number.implicitWidth + Tokens.s(8)
                                anchors.verticalCenter: parent.verticalCenter
                                text: line.said?.icon ?? ""
                                size: 20
                                color: line.quiet ? Colours.label : line.tone
                            }
                            Column {
                                id: words

                                x: glyph.x + glyph.width + Tokens.s(10)
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - x - arrow.width - Tokens.s(14)
                                spacing: Tokens.s(2)

                                Txt {
                                    objectName: "handoverLegend"
                                    width: parent.width
                                    label: true
                                    text: line.said?.legend ?? ""
                                    font.pixelSize: Tokens.font.tiny
                                    elide: Text.ElideRight
                                }
                                Txt {
                                    objectName: "handoverSays"
                                    width: parent.width
                                    text: line.said?.says ?? ""
                                    color: line.tone
                                    font.pixelSize: Tokens.font.body
                                    wrapMode: Text.Wrap
                                    verticalAlignment: Text.AlignTop
                                }
                                Txt {
                                    objectName: "handoverDetail"
                                    visible: text !== ""
                                    width: parent.width
                                    text: line.said?.detail ?? ""
                                    color: Colours.label
                                    font.pixelSize: Tokens.font.small
                                    elide: Text.ElideRight
                                    maximumLineCount: 2
                                    wrapMode: Text.Wrap
                                    verticalAlignment: Text.AlignTop
                                }
                            }
                            Icon {
                                id: arrow

                                anchors.right: parent.right
                                anchors.rightMargin: Tokens.s(6)
                                anchors.verticalCenter: parent.verticalCenter
                                text: "chevron_right"
                                size: 20
                                color: press.containsMouse ? Colours.coolant : Colours.engraving
                            }
                            MouseArea {
                                id: press

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play("tick");
                                    root.go(line.key);
                                }
                            }
                        }
                    }
                }

                // ---- what the keys do, and the key that puts it away
                Item {
                    width: parent.width
                    height: dismissKey.height

                    Txt {
                        x: Tokens.s(12)
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, dismissKey.x - x - Tokens.s(8))
                        elide: Text.ElideRight
                        label: true
                        text: "1 2 3 go there   any other key dismisses"
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    Key {
                        id: dismissKey

                        objectName: "handoverDismiss"
                        anchors.right: parent.right
                        height: Tokens.s(30)
                        text: "DISMISS"
                        fontSize: Tokens.font.tiny
                        onClicked: root.close()
                    }
                }
            }

            RailLock {
                id: lock

                x: root.gusset
                width: root.bodyWidth
                height: drawer.height
                plate: slab
                tone: Colours.coolant
                fade: drawer
            }
        }
    }

    // has the keyboard while the plate is out: a line's number leads
    // there, and any other key that types something, or Escape, Enter,
    // Backspace, Delete or Tab, puts the plate away. Not Shift or Super
    // alone, nor a volume or brightness key: those are not meant for it.
    Item {
        id: keys

        focus: root.isOpen

        Keys.onPressed: event => {
            if (!root.isOpen)
                return;
            const n = event.key - Qt.Key_1;
            if (n >= 0 && n < root.lines.length && !(event.modifiers & ~Qt.KeypadModifier)) {
                Sounds.play("tick");
                root.go(root.lines[n].key);
            } else if (event.text !== "" || [Qt.Key_Escape, Qt.Key_Return, Qt.Key_Enter, Qt.Key_Backspace, Qt.Key_Delete, Qt.Key_Tab].includes(event.key)) {
                root.close();
            } else {
                return;
            }
            event.accepted = true;
        }
    }
}
