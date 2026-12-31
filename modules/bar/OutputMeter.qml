// modules/bar/OutputMeter.qml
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
// Hover for that panel; click to pin it. Along the top or bottom of the
// screen (`horizontal`) the unit stands beside the reading.
Item {
    id: root

    required property Item popouts
    readonly property string popoutName: "battery"
    readonly property bool shown: Generator.available

    readonly property bool charge: !Generator.reading && Generator.charging && Generator.chargeWatts > 0
    property bool horizontal: false
    // the bar's size across its edge: its own bar's, since a screen can
    // have a bar of a size of its own (the bar hands it over)
    property int across: Tokens.bar.widthOf(horizontal)
    readonly property int inner: across - Tokens.s(6) * 2

    implicitWidth: horizontal ? column.implicitWidth + Tokens.s(6) * 2 : root.inner
    implicitHeight: horizontal ? root.inner : column.implicitHeight + Tokens.s(6) * 2

    Plate {
        anchors.fill: parent
    }

    // a column, or (lying along the bar) a row
    Grid {
        id: column

        x: root.horizontal ? Tokens.s(6) : (parent.width - width) / 2
        y: root.horizontal ? (parent.height - height) / 2 : Tokens.s(6)
        columns: root.horizontal ? 2 : 1
        spacing: Tokens.s(3)
        horizontalItemAlignment: Grid.AlignHCenter
        verticalItemAlignment: Grid.AlignVCenter

        Display {
            width: root.horizontal ? Tokens.s(52) : root.inner - Tokens.s(5) * 2
            padX: 2
            padY: Tokens.s(4)
            cut: Tokens.s(3)

            SevenSegment {
                anchors.horizontalCenter: parent.horizontalCenter
                height: Tokens.s(17)
                width: implicitWidth
                text: Alarms.lampTest ? "888" : Generator.reading ? Generator.figure(Generator.watts) : root.charge ? Generator.figure(Generator.chargeWatts) : "--"
                color: Generator.reading ? Colours.displayUranium : root.charge ? Colours.displayCoolant : Colours.displayLabel
                glow: Tokens.sf(5)
            }
        }
        FitTxt {
            room: root.inner - Tokens.s(4) * 2
            text: Generator.reading ? "MWe" : root.charge ? "CHG" : "GRID"
            label: true
            // the unit keeps its case
            capitals: Font.MixedCase
            color: Generator.reading ? Colours.label : Colours.engraving
            size: Tokens.font.tiny - 1
            tracking: 1
        }
    }

    HoverHandler {
        onHoveredChanged: if (hovered)
            root.popouts.hoverOpen(Config.bar.clickToOpen ? "" : root.popoutName, root)
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.popouts.openPinned(root.popoutName, root)
    }
}
