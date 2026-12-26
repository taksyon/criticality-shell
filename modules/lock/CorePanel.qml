// modules/lock/CorePanel.qml
import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components

// CORE MONITOR beside the console: the plant keeps running while the
// operator is away.
Panel {
    id: root

    title: "Core Monitor"
    tag: Config.plant.unitName
    accent: Colours.coolant
    padding: Tokens.s(22)

    component Reading: RowLayout {
        property string name
        property string value
        property color colour: Colours.text

        Layout.fillWidth: true

        Txt {
            Layout.fillWidth: true
            text: parent.name
            label: true
        }
        Txt {
            text: parent.value
            fades: false
            color: parent.colour
            font.pixelSize: Tokens.font.large
            font.weight: Font.Bold
        }
    }

    ColumnLayout {
        width: Tokens.s(300)
        spacing: Tokens.s(14)

        CoreView {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: Tokens.s(260)
            Layout.preferredHeight: Tokens.s(260)
            activity: Plant.activity
            scram: Plant.overTemp
        }

        Txt {
            Layout.alignment: Qt.AlignHCenter
            text: Plant.regimeName
            fades: false
            label: true
            color: Plant.regimeColour
            font.pixelSize: Tokens.font.body
            font.letterSpacing: Tokens.font.trackingWide
        }

        Divider {
            Layout.fillWidth: true
        }

        Reading {
            name: "k eff"
            value: Plant.keff.toFixed(3)
            colour: Colours.coolant
        }
        Reading {
            name: "Thermal power"
            value: Math.round(Plant.power * 100) + " %"
        }
        Reading {
            visible: Plant.hasTemperature
            name: "Core outlet"
            value: Math.round(Plant.temperature) + " °C"
            colour: Plant.overTemp ? Colours.accent : Colours.text
        }
        Reading {
            name: "Primary press."
            value: Math.round(Plant.pressure * 100) + " %"
        }
    }
}
