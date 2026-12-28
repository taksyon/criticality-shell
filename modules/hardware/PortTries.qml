// modules/hardware/PortTries.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// What to plug in while the ports are being placed: a line for each kind of
// port the machine seems to have.
Column {
    id: root

    spacing: Tokens.t(4)

    Txt {
        text: "Things that work"
        label: true
        color: Colours.label
        font.pixelSize: Tokens.font.tiny
    }
    Repeater {
        model: Ports.wizard.kinds

        Item {
            id: line

            required property string modelData

            width: root.width
            height: what.height

            Icon {
                id: glyph

                text: Ports.typeOf(line.modelData).icon
                size: Tokens.ti(15)
                color: Colours.ion
            }
            Txt {
                id: kind

                x: Tokens.t(24)
                width: Tokens.t(96)
                text: Ports.typeOf(line.modelData).l
                color: Colours.bright
                font.pixelSize: Tokens.font.small
                elide: Text.ElideRight
            }
            Txt {
                id: what

                x: kind.x + kind.width + Tokens.t(6)
                width: parent.width - x
                text: Ports.tries[line.modelData] ?? ""
                wrapMode: Text.Wrap
                color: Colours.text
                font.pixelSize: Tokens.font.small
            }
        }
    }
    Txt {
        width: parent.width
        text: "One device for each shape of port is enough: move it from port to port. Use the touchpad, as a mouse stops when its dongle is out."
        wrapMode: Text.Wrap
        color: Colours.label
        font.pixelSize: Tokens.font.small
    }
}
