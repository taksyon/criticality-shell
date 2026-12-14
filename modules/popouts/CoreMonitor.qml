import QtQuick
import QtQuick.Layouts
import Criticality
import qs.config
import qs.services
import qs.components

// CORE MONITOR: the machine read as a reactor (see services/Plant.qml).
Panel {
    id: root

    title: "Core Monitor"
    tag: Config.plant.unitName + " · LOOP A"
    accent: Plant.regimeColour

    readonly property real gib: 1024 * 1024 * 1024

    ColumnLayout {
        width: 420
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 16

            ColumnLayout {
                Layout.alignment: Qt.AlignTop
                spacing: 2

                CoreView {
                    fluid: true
                    Layout.preferredWidth: 118
                    Layout.preferredHeight: 118
                    activity: Plant.activity
                    scram: Plant.overTemp
                }
                // the shell's own process, for kill / top / debugging
                Txt {
                    Layout.alignment: Qt.AlignHCenter
                    text: "PID " + Plant.monitor.shellPid
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: 1
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true

                    // k_eff, set like the boot screens' legend
                    Row {
                        Layout.alignment: Qt.AlignBottom
                        Txt {
                            text: "k"
                            color: Colours.label
                            font.pixelSize: Tokens.font.px(26)
                            font.italic: true
                        }
                        Txt {
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: -2
                            text: "eff"
                            color: Colours.label
                            font.pixelSize: Tokens.font.px(13)
                        }
                    }
                    Item {
                        Layout.fillWidth: true
                    }
                    Txt {
                        text: Plant.keff.toFixed(3)
                        color: Plant.regimeColour
                        font.pixelSize: Tokens.font.px(34)
                        font.weight: Font.Bold
                    }
                }

                RodBar {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 6
                    cells: 24
                    value: Plant.power
                    colour: Plant.regimeColour
                }

                Txt {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    text: Plant.regimeName
                    color: Plant.regimeColour
                    font.pixelSize: Tokens.font.small
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    Layout.fillWidth: true
                    text: Plant.regimeDetail
                    label: true
                    font.pixelSize: Tokens.font.tiny
                    elide: Text.ElideRight
                }
                Txt {
                    Layout.fillWidth: true
                    text: Plant.monitor.cpuModel
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: 0.5
                    elide: Text.ElideRight
                }
            }
        }

        Divider {
            Layout.fillWidth: true
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Gauge {
                value: Plant.power * 100
                to: 100
                warn: Config.plant.loadWarn * 100
                readout: Math.round(Plant.power * 100)
                unit: "%"
                label: "THERMAL POWER"
            }
            Gauge {
                value: Plant.temperature
                to: Config.plant.tempMax
                warn: Config.plant.tempWarn
                readout: Plant.hasTemperature ? Math.round(Plant.temperature) : "—"
                unit: "°C"
                label: "CORE OUTLET"
                colour: Colours.coolant
            }
            Gauge {
                value: Plant.monitor.memUsed / root.gib
                to: Math.max(1, Plant.monitor.memTotal / root.gib)
                warn: Plant.monitor.memTotal / root.gib * 0.9
                readout: (Plant.monitor.memUsed / root.gib).toFixed(1)
                unit: "GiB"
                label: "PRIMARY PRESS"
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            RowLayout {
                Layout.fillWidth: true

                Txt {
                    text: "NEUTRON FLUX · CPU · " + Math.round(Config.plant.interval / 1000 * Plant.fluxCapacity / 60) + " MIN"
                    label: true
                    font.pixelSize: Tokens.font.tiny
                }
                Item {
                    Layout.fillWidth: true
                }
                Txt {
                    text: (Plant.power * 100).toFixed(1) + "%"
                    color: Colours.coolant
                    font.pixelSize: Tokens.font.small
                    font.weight: Font.Bold
                }
            }
            StripChart {
                Layout.fillWidth: true
                Layout.preferredHeight: 70
                capacity: Plant.fluxCapacity
                lo: 0
                hi: 1
                samples: Plant.flux
                filled: true
                color: Colours.lit(Colours.coolant)
                penColor: Colours.lit(Colours.hazard)
                gridColor: Colours.displayGrid
                backgroundColor: Colours.display
                borderColor: Colours.displayEdge
                nominal: Config.plant.loadWarn
                nominalColor: Colours.alpha(Colours.displayAccent, 0.5)
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 4
            columnSpacing: 10
            rowSpacing: 2

            Stat {
                label: "LOAD"
                value: Plant.monitor.load1.toFixed(2) + " " + Plant.monitor.load5.toFixed(2)
            }
            Stat {
                label: "ON LINE"
                value: Time.duration(Plant.monitor.uptime)
            }
            Stat {
                label: "RODS · CORES"
                value: Plant.monitor.coreCount + " · " + (Plant.monitor.cpuFrequency > 0 ? (Plant.monitor.cpuFrequency / 1000).toFixed(2) + " GHz" : "— GHz")
            }
            Stat {
                label: "PROCS"
                value: Plant.monitor.processes
            }
        }
    }

    component Gauge: Item {
        id: g

        property real value
        property real to: 100
        property real warn: 1e9
        property var readout
        property string unit
        property string label
        property color colour: Colours.coolant
        property real shown: value

        Layout.fillWidth: true
        implicitHeight: 128

        Behavior on shown {
            Anim { duration: 900 }
        }

        ArcGauge {
            id: dial

            anchors.horizontalCenter: parent.horizontalCenter
            width: 112
            height: 96
            value: g.shown
            to: g.to
            warn: g.warn
            color: g.colour
            warnColor: Colours.hazard
            trackColor: Colours.surface1
            tickColor: Colours.overlay0
            needleColor: Colours.bright
            hubColor: Colours.accent
            lineWidth: 4
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            y: dial.height - 16
            spacing: 3

            Txt {
                text: g.readout
                color: dial.hot ? Colours.hazard : Colours.bright
                font.pixelSize: Tokens.font.px(17)
                font.weight: Font.Bold
            }
            Txt {
                anchors.baseline: parent.children[0].baseline
                text: g.unit
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }
        }
        Txt {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            text: g.label
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
    }

    component Stat: Column {
        property string label
        property var value

        Layout.fillWidth: true
        spacing: 1

        Txt {
            text: parent.label
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny - 1
        }
        Txt {
            text: parent.value
            color: Colours.text
            font.pixelSize: Tokens.font.small
        }
    }
}
