// modules/launcher/ColourChooser.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The colour selector behind `:wallpaper colour`: a hue and saturation
// wheel, a level rod beside it, and what they come to: the colour next to
// the one that is on, its hex and the three readings. It only holds the
// colour; CommandDeck previews it on the wallpaper and stores it.
Item {
    id: root

    // degrees, 0..1, 0..1
    property real hue: 0
    property real saturation: 0
    property real level: 1
    // moved since it opened, by hand or by a hex typed on the line
    property bool dirty: false
    // the colour it opened on: the one that is on
    property string base: "#000000"
    readonly property string hex: hexOf(hue, saturation, level)

    // worked by hand (not by a typed hex)
    signal touched

    function hexOf(h: real, s: real, v: real): string {
        const part = n => {
            const k = (n + h / 60) % 6;
            return Math.round((v - v * s * Math.max(0, Math.min(k, 4 - k, 1))) * 255);
        };
        return "#" + [part(5), part(3), part(1)].map(x => x.toString(16).padStart(2, "0")).join("");
    }
    // "#rrggbb" as [hue, saturation, level]; a grey has no hue, so it
    // keeps the one given
    function hsvOf(c: string, keep: real): var {
        const r = parseInt(c.slice(1, 3), 16) / 255, g = parseInt(c.slice(3, 5), 16) / 255, b = parseInt(c.slice(5, 7), 16) / 255;
        const hi = Math.max(r, g, b), d = hi - Math.min(r, g, b);
        let h = keep;
        if (d > 0)
            h = 60 * (hi === r ? ((g - b) / d + 6) % 6 : hi === g ? (b - r) / d + 2 : (r - g) / d + 4);
        return [h, hi > 0 ? d / hi : 0, hi];
    }

    // go to a colour, "#rrggbb"
    function load(c: string): void {
        const to = hsvOf(c, hue);
        hue = to[0];
        saturation = to[1];
        level = to[2];
    }
    function put(h: real, s: real, v: real): void {
        hue = ((h % 360) + 360) % 360;
        saturation = Math.max(0, Math.min(1, s));
        level = Math.max(0, Math.min(1, v));
        dirty = true;
        touched();
    }
    // by so many degrees, and hundredths of the other two
    // (only the axis that moves is rounded, so a level step leaves the
    // hue and saturation exactly where they were)
    function nudge(dh: real, ds: real, dv: real): void {
        put(dh ? Math.round(hue + dh) : hue, ds ? Math.round(saturation * 100 + ds) / 100 : saturation, dv ? Math.round(level * 100 + dv) / 100 : level);
    }

    // The keys: the arrows turn the hue and run the saturation in and out,
    // with Shift (or Page Up and Down) they set the level; Ctrl makes the
    // steps fine. In Vim's normal mode h j k l do the same. False for a
    // key that isn't one of these.
    function key(k: int, mods: int, vim: bool): bool {
        const step = (mods & Qt.ControlModifier) ? 1 : 5;
        const shift = (mods & Qt.ShiftModifier) !== 0;
        const up = k === Qt.Key_Up || (vim && k === Qt.Key_K), down = k === Qt.Key_Down || (vim && k === Qt.Key_J);
        if (k === Qt.Key_Left || (vim && k === Qt.Key_H))
            nudge(-step, 0, 0);
        else if (k === Qt.Key_Right || (vim && k === Qt.Key_L))
            nudge(step, 0, 0);
        else if (k === Qt.Key_PageUp || (up && shift))
            nudge(0, 0, step);
        else if (k === Qt.Key_PageDown || (down && shift))
            nudge(0, 0, -step);
        else if (up)
            nudge(0, step, 0);
        else if (down)
            nudge(0, -step, 0);
        else
            return false;
        return true;
    }

    readonly property real side: Math.max(0, Math.min(height, Math.round(width * 0.5)))
    readonly property real bezel: Tokens.s(12)

    // the wheel turned by a mouse's own: the level, 2% a notch. A
    // touchpad's small steps add up to notches, as the launcher list's do
    MouseArea {
        property real owed: 0

        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        cursorShape: undefined
        onWheel: w => {
            owed += w.angleDelta.y;
            const notches = owed > 0 ? Math.floor(owed / 120) : Math.ceil(owed / 120);
            if (notches === 0)
                return;
            owed -= notches * 120;
            root.nudge(0, 0, notches * 2);
        }
    }

    ColourWheel {
        id: wheel

        width: root.side
        height: root.side
        bezel: root.bezel
        hue: root.hue
        saturation: root.saturation
        value: root.level
        onMoved: (h, s) => root.put(h, s, root.level)
    }

    // ---- the level: a rod as tall as the disc ---------------------------
    Item {
        id: rod

        readonly property real track: Tokens.s(18)

        x: wheel.width + Tokens.s(12)
        y: root.bezel
        width: track + Tokens.s(10) + scaleTop.implicitWidth
        height: Math.max(0, root.side - root.bezel * 2)

        Rectangle {
            width: rod.track
            height: parent.height
            border.width: 1
            border.color: Colours.edgeStrong
            color: Colours.crust

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                gradient: Gradient {
                    GradientStop {
                        position: 0
                        color: root.hexOf(root.hue, root.saturation, 1)
                    }
                    GradientStop {
                        position: 1
                        color: "black"
                    }
                }
            }
        }
        // its scale
        Repeater {
            model: 11

            Rectangle {
                required property int index

                x: rod.track + Tokens.s(2)
                y: Math.round(index / 10 * (rod.height - 1))
                width: index % 5 === 0 ? Tokens.s(6) : Tokens.s(3)
                height: 1
                color: index % 5 === 0 ? Colours.label : Colours.edgeStrong
            }
        }
        Txt {
            id: scaleTop

            x: rod.track + Tokens.s(10)
            y: 0
            text: "100"
            font.pixelSize: Tokens.font.tiny
            color: Colours.engraving
        }
        Txt {
            x: scaleTop.x
            y: Math.round((rod.height - height) / 2)
            text: "50"
            font.pixelSize: Tokens.font.tiny
            color: Colours.engraving
        }
        Txt {
            x: scaleTop.x
            y: rod.height - height
            text: "0"
            font.pixelSize: Tokens.font.tiny
            color: Colours.engraving
        }
        // the carriage, standing proud of the track either side
        Rectangle {
            x: -Tokens.s(4)
            y: Math.round((1 - root.level) * (rod.height - 2))
            width: rod.track + Tokens.s(4) * 2
            height: 2
            color: Colours.bright

            Rectangle {
                z: -1
                anchors.fill: parent
                anchors.margins: -1
                color: "transparent"
                border.width: 1
                border.color: Colours.crust
            }
        }
        // wider than the track, for a finger
        MouseArea {
            x: -Tokens.s(8)
            y: -root.bezel
            width: rod.width + Tokens.s(8)
            height: rod.height + root.bezel * 2
            preventStealing: true
            cursorShape: Qt.SizeVerCursor

            function put(m): void {
                root.put(root.hue, root.saturation, rod.height > 2 ? 1 - (m.y - root.bezel - 1) / (rod.height - 2) : root.level);
            }
            onPressed: m => {
                Sounds.play("tick");
                put(m);
            }
            onPositionChanged: m => {
                if (pressed)
                    put(m);
            }
        }
    }

    component Reading: Item {
        id: reading

        required property string name
        required property string figure

        width: parent.width
        height: digits.implicitHeight

        Txt {
            anchors.left: parent.left
            anchors.right: digits.left
            anchors.rightMargin: Tokens.s(6)
            anchors.baseline: digits.baseline
            text: reading.name
            elide: Text.ElideRight
            label: true
            font.pixelSize: Tokens.font.tiny
            color: Colours.engraving
        }
        Txt {
            id: digits

            anchors.right: parent.right
            text: reading.figure
            color: Colours.text
        }
    }

    // ---- what it comes to ------------------------------------------------
    Item {
        id: panel

        // room for the three readings under the hex
        readonly property bool full: height >= legend.height + code.height + readings.height + Tokens.s(8) * 3 + Tokens.s(40)

        anchors.left: rod.right
        anchors.leftMargin: Tokens.s(14)
        anchors.right: parent.right
        anchors.rightMargin: Tokens.s(8)
        y: root.bezel
        height: rod.height

        Txt {
            id: legend

            width: parent.width
            text: "ON NOW  /  SELECTED"
            elide: Text.ElideRight
            label: true
            font.pixelSize: Tokens.font.tiny
            color: Colours.engraving
        }
        // the colour that is on, and the one picked, side by side
        Rectangle {
            id: swatch

            anchors.top: legend.bottom
            anchors.topMargin: Tokens.s(6)
            anchors.bottom: code.top
            anchors.bottomMargin: Tokens.s(6)
            width: parent.width
            color: root.hex
            border.width: 1
            border.color: Colours.edgeStrong

            Rectangle {
                x: 1
                y: 1
                width: Math.round(parent.width * 0.28)
                height: parent.height - 2
                color: root.base

                Rectangle {
                    anchors.right: parent.right
                    width: 1
                    height: parent.height
                    color: Colours.edgeStrong
                }
                // back to it
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Sounds.play("reset");
                        root.load(root.base);
                        root.dirty = true;
                        root.touched();
                    }
                }
            }
        }
        Txt {
            id: code

            anchors.bottom: panel.full ? readings.top : parent.bottom
            anchors.bottomMargin: panel.full ? Tokens.s(6) : 0
            width: parent.width
            text: root.hex.toUpperCase()
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: Tokens.font.tiny
            font.pixelSize: Tokens.font.huge
            font.weight: Font.Bold
            color: Colours.bright
        }
        Column {
            id: readings

            visible: panel.full
            anchors.bottom: parent.bottom
            width: parent.width
            spacing: 2

            Reading {
                name: "HUE"
                figure: Math.round(root.hue) % 360 + "°"
            }
            Reading {
                name: "SATURATION"
                figure: Math.round(root.saturation * 100) + " %"
            }
            Reading {
                name: "LEVEL"
                figure: Math.round(root.level * 100) + " %"
            }
        }
    }
}
