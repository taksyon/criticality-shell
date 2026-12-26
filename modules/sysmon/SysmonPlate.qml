// modules/sysmon/SysmonPlate.qml
pragma ComponentBehavior: Bound

import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// One plate of the parameter display (a SystemPlate of the plugin's
// SystemMonitor): its name, its chart with what each line was under the
// pointer, and its rows, a label and a value or a table's cells. A click on
// a row copies what it says. On the overview the plate's name goes to its
// tab.
Item {
    id: plate

    // the SystemPlate
    required property var facts
    // the SystemMonitor its histories are in
    required property SystemMonitor monitor

    signal copied(text: string)
    signal wanted(tab: string)

    readonly property bool table: facts.heads.length > 0
    readonly property bool charted: facts.traceKeys.length > 0
    readonly property bool leads: facts.tab !== ""
    // colours that tell the lines apart, the first the plate's own; amber
    // and red are kept for what wants a look
    readonly property list<color> tones: [Colours.displayCoolant, Colours.displayPeach, Colours.displayIon, Colours.displaySky, Colours.displayUranium, Colours.displayBlue]
    readonly property real rowHeight: Math.ceil(metrics.height) + Tokens.t(6)
    readonly property real inner: width - Tokens.t(28)
    // the longest table shown whole; past it the table scrolls by itself
    readonly property int rowsShown: 40

    implicitHeight: body.height + Tokens.t(22)

    function tone(level: int): color {
        return level >= 2 ? Colours.accent : level === 1 ? Colours.hazard : Colours.text;
    }

    FontMetrics {
        id: metrics

        font.family: Tokens.font.fixed
        font.pixelSize: Tokens.font.small
    }

    CutBox {
        anchors.fill: parent
        tr: Tokens.t(12)
        bl: Tokens.t(6)
        color: Colours.plate
        borderColor: headArea.containsMouse ? Colours.coolant : Colours.edge
    }

    Column {
        id: body

        x: Tokens.t(14)
        y: Tokens.t(11)
        width: plate.inner
        spacing: Tokens.t(7)

        // ---- its name
        Item {
            width: parent.width
            height: name.height

            Txt {
                id: name

                objectName: "sysmonName-" + plate.facts.key
                width: Math.min(implicitWidth, parent.width - Tokens.t(16))
                text: plate.facts.title
                color: headArea.containsMouse ? Colours.coolant : Colours.bright
                elide: Text.ElideRight
                font.pixelSize: Tokens.font.small
                font.weight: Font.Bold
                font.letterSpacing: Tokens.font.trackingWide
            }
            Txt {
                anchors.right: parent.right
                anchors.baseline: name.baseline
                width: Math.min(implicitWidth, Math.max(0, parent.width - name.width - Tokens.t(12)))
                text: plate.facts.tag + (plate.leads ? "  ›" : "")
                // (as written: a unit in it, or a drive's name)
                font.letterSpacing: Tokens.font.tracking
                elide: Text.ElideRight
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }
            MouseArea {
                id: headArea

                anchors.fill: parent
                anchors.margins: -Tokens.t(6)
                enabled: plate.leads
                hoverEnabled: plate.leads
                cursorShape: Qt.PointingHandCursor
                onClicked: plate.wanted(plate.facts.tab)
            }
        }

        // what the machine has not got, said plainly
        Txt {
            width: parent.width
            visible: plate.facts.note !== ""
            text: plate.facts.note + "."
            wrapMode: Text.Wrap
            color: Colours.label
            font.pixelSize: Tokens.font.small
        }

        // ---- its chart
        TraceChart {
            id: chart

            objectName: "sysmonChart"
            visible: plate.charted
            width: parent.width
            // (a band a processor: room for each, within reason)
            height: heat ? Math.min(Tokens.t(220), Math.max(Tokens.t(64), traces.length * Tokens.t(10))) : Tokens.t(72)
            monitor: plate.monitor
            traces: plate.facts.traceKeys
            tones: plate.tones
            unit: plate.facts.unit
            limit: plate.facts.top
            heat: plate.facts.heat
            lineWidth: Tokens.sf(1.4)
            gridColor: Colours.displayGrid
            backgroundColor: Colours.display
            borderColor: Colours.displayEdge
            markColor: Colours.displayLabel
            mark: pointer.hovered ? pointer.point.position.x : -1

            HoverHandler {
                id: pointer
            }
            // how high it goes
            Txt {
                x: Tokens.t(5)
                y: Tokens.t(3)
                visible: !chart.heat && !pointer.hovered
                text: chart.ceiling
                color: Colours.displayLabel
                font.pixelSize: Tokens.font.tiny
            }
            Txt {
                anchors.right: parent.right
                anchors.rightMargin: Tokens.t(5)
                y: Tokens.t(3)
                visible: pointer.hovered
                text: Math.round(chart.age) + " S AGO"
                label: true
                color: Colours.displayText
                font.pixelSize: Tokens.font.tiny
            }
        }

        // what each line is, and what it was under the pointer
        Flow {
            width: parent.width
            visible: plate.charted && !plate.facts.heat
            spacing: Tokens.t(12)

            Repeater {
                model: plate.charted && !plate.facts.heat ? plate.facts.traceNames : []

                Row {
                    id: entry

                    required property int index
                    required property string modelData

                    spacing: Tokens.t(5)

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Tokens.t(10)
                        height: Tokens.t(3)
                        color: plate.tones[entry.index % plate.tones.length]
                    }
                    Txt {
                        text: entry.modelData + (pointer.hovered ? "  " + (chart.marked[entry.index] ?? "") : "")
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }
        }
        // (the bands of a shaded chart: the one under the pointer)
        Txt {
            readonly property int band: Math.max(0, Math.min(chart.traces.length - 1, Math.floor(pointer.point.position.y / Math.max(1, chart.height) * chart.traces.length)))

            width: parent.width
            visible: plate.charted && plate.facts.heat
            elide: Text.ElideRight
            text: pointer.hovered ? "Processor " + (plate.facts.traceNames[band] ?? "") + "  " + (chart.marked[band] ?? "") : "A band a processor, brighter for busier"
            color: Colours.label
            font.pixelSize: Tokens.font.tiny
        }

        // ---- its rows
        Row {
            visible: plate.table && list.count > 0
            width: parent.width

            Repeater {
                model: plate.table ? plate.facts.heads : []

                Txt {
                    required property int index
                    required property string modelData

                    width: plate.span(index)
                    leftPadding: index === 0 ? Tokens.t(4) : 0
                    rightPadding: Tokens.t(4)
                    horizontalAlignment: index === 0 ? Text.AlignLeft : Text.AlignRight
                    text: modelData
                    label: true
                    elide: Text.ElideRight
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: 0
                }
            }
        }
        ListView {
            id: list

            objectName: "sysmonRows"
            width: parent.width
            height: Math.min(count, plate.rowsShown) * plate.rowHeight
            visible: count > 0
            interactive: count > plate.rowsShown
            clip: interactive
            boundsBehavior: Flickable.StopAtBounds
            model: plate.facts.rows

            Coast {
                target: list
            }

            delegate: SysmonRow {
                width: list.width
                height: plate.rowHeight
                ink: plate.tone(level)
                spans: plate.spans
                onPicked: text => plate.copied(text)
            }
        }
    }

    // a table's columns share the width as their longest texts do
    readonly property var spans: {
        const s = facts.shares;
        const all = s.reduce((a, b) => a + b, 0);
        return table && all > 0 ? s.map(v => inner * v / all) : [];
    }
    function span(i: int): real {
        return spans[i] ?? 0;
    }
}
