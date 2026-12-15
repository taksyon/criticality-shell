import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components

// The generator's wattmeter: what the machine draws, as the plant's output
// in MWe (a megawatt to the watt; services/Generator.qml). With no reading,
// on mains, it shows what the charger is putting in (CHG), or stands at
// dashes. Hidden where nothing can be read at all. Not on the bar unless
// "output" is put in bar.entries: the battery's panel (power supply) has
// the same reading, and this is for a machine without a battery lamp.
// Hover for that panel; click to pin it.
Item {
    id: root

    required property Item popouts
    readonly property string popoutName: "battery"
    readonly property bool shown: Generator.available

    readonly property bool charge: !Generator.reading && Generator.charging && Generator.chargeWatts > 0

    implicitWidth: Tokens.bar.inner
    implicitHeight: column.implicitHeight + 12

    Plate {
        anchors.fill: parent
    }

    Column {
        id: column

        anchors.horizontalCenter: parent.horizontalCenter
        y: 6
        spacing: 3

        Display {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Tokens.bar.inner - 10
            padX: 2
            padY: 4
            cut: 3

            SevenSegment {
                anchors.horizontalCenter: parent.horizontalCenter
                height: 17
                width: implicitWidth
                text: Alarms.lampTest ? "888" : Generator.reading ? Generator.figure(Generator.watts) : root.charge ? Generator.figure(Generator.chargeWatts) : "--"
                color: Generator.reading ? Colours.displayUranium : root.charge ? Colours.displayCoolant : Colours.displayLabel
                glow: 5
            }
        }
        Txt {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Generator.reading ? "MWe" : root.charge ? "CHG" : "GRID"
            label: true
            // the unit keeps its case
            font.capitalization: Font.MixedCase
            color: Generator.reading ? Colours.label : Colours.engraving
            font.pixelSize: Tokens.font.tiny - 1
            font.letterSpacing: 1
        }
    }

    HoverHandler {
        onHoveredChanged: if (hovered)
            root.popouts.hoverOpen(root.popoutName, root)
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.popouts.openPinned(root.popoutName, root)
    }
}
