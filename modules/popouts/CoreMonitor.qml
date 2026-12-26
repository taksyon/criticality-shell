// modules/popouts/CoreMonitor.qml
import QtQuick
import QtQuick.Layouts
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.dashboard

// CORE MONITOR: the machine read as a reactor (see services/Plant.qml).
Item {
    id: root

    // hand the drawer to another panel (Popouts listens)
    signal go(string name)

    implicitWidth: main.implicitWidth
    implicitHeight: main.implicitHeight

    readonly property real gib: 1024 * 1024 * 1024
    // the radiation monitor's colour: lit on the display, by alarm level
    readonly property color radColour: [Colours.displayUranium, Colours.displayHazard, Colours.displayAccent][Radiation.level]
    property bool detFlash: false

    // the tube counts fast while this is open
    Component.onCompleted: Radiation.listeners++
    Component.onDestruction: Radiation.listeners--

    Connections {
        target: Radiation

        function onCounted(n: int): void {
            root.detFlash = true;
            detOff.restart();
        }
    }
    Timer {
        id: detOff

        interval: 45
        onTriggered: root.detFlash = false
    }

    // the drawer is all the way out and at rest (Popouts sets it): the
    // core goes into its own window only then
    property bool settled: false

    // the popout drawer's lock: the key is on the panel inside
    property alias lockable: main.lockable
    property alias locked: main.locked
    signal lockRequested(bool on)

    Panel {
        id: main

        onLockRequested: on => root.lockRequested(on)

        title: "Core Monitor"
        tag: Config.plant.unitName + " · LOOP A"
        accent: Plant.regimeColour

        ColumnLayout {
            // (wider when the dose line needs it: the text grows before the plates do)
            width: Math.max(Tokens.s(420), doseLine.implicitWidth)
            spacing: Tokens.s(14)

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.s(16)

                ColumnLayout {
                    Layout.alignment: Qt.AlignTop
                    spacing: 2

                    // Some thirty steps a second, in a small window of its
                    // own once the drawer is out and still (see
                    // modules/dashboard/OverviewCore.qml): turning in the
                    // frame it had the whole screen redrawn each frame.
                    // Held still while the drawer moves or strikes up.
                    OverviewCore {
                        objectName: "popoutCore"
                        plate: "popouts"
                        turning: root.settled && Config.appearance.animateCore && Idle.watched
                        Layout.preferredWidth: Tokens.s(118)
                        Layout.preferredHeight: Tokens.s(118)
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
                    spacing: Tokens.s(6)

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
                            fades: false
                            color: Plant.regimeColour
                            font.pixelSize: Tokens.font.px(34)
                            font.weight: Font.Bold
                        }
                    }

                    RodBar {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Tokens.s(6)
                        cells: 24
                        // (no fade a cell: that is a run of full-rate
                        // frames over the whole window at each sample)
                        animate: false
                        value: Plant.power
                        colour: Plant.regimeColour
                    }

                    Txt {
                        Layout.fillWidth: true
                        Layout.topMargin: Tokens.s(4)
                        text: Plant.regimeName
                        fades: false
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
                spacing: Tokens.s(6)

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
                    warn: Plant.tempWarn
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
                spacing: Tokens.s(6)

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
                    Layout.preferredHeight: Tokens.s(70)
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

            // ---- area radiation monitor ------------------------------------
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.s(6)

                RowLayout {
                    Layout.fillWidth: true

                    Txt {
                        text: "AREA RADIATION MONITOR · ARM-01 · GM"
                        label: true
                        font.pixelSize: Tokens.font.tiny
                    }
                    Item {
                        Layout.fillWidth: true
                    }
                    Txt {
                        text: Radiation.levelName
                        color: [Colours.uranium, Colours.hazard, Colours.accent][Radiation.level]
                        font.pixelSize: Tokens.font.small
                        font.weight: Font.Bold
                        font.letterSpacing: 1.5
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.s(10)

                    // the meter face: the reading, its unit and the count rate
                    Display {
                        padX: Tokens.s(10)
                        padY: Tokens.s(7)

                        Row {
                            spacing: Tokens.s(8)

                            SevenSegment {
                                height: Tokens.s(40)
                                width: implicitWidth
                                text: Radiation.doseRate < 10 ? Radiation.doseRate.toFixed(2) : Radiation.doseRate < 100 ? Radiation.doseRate.toFixed(1) : Math.round(Radiation.doseRate).toString()
                                color: root.radColour
                                glow: Tokens.sf(8)
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Tokens.s(3)

                                Txt {
                                    text: "µSv/h"
                                    color: Colours.displayText
                                    font.pixelSize: Tokens.font.small
                                    font.weight: Font.Bold
                                }
                                Txt {
                                    text: Math.round(Radiation.cpm) + " CPM"
                                    color: Colours.displayLabel
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.s(5)

                        // detector, alert and high lamps
                        Row {
                            spacing: Tokens.s(5)

                            RadLamp {
                                text: "DET"
                                lit: root.detFlash
                                colour: Colours.coolant
                            }
                            RadLamp {
                                text: "ALERT"
                                lit: Radiation.level >= 1
                                colour: Colours.hazard
                            }
                            RadLamp {
                                text: "HIGH"
                                lit: Radiation.level >= 2
                                colour: Colours.accent
                            }
                        }

                        // a log scale, 0.01 to 100 µSv/h, as survey meters read
                        RodBar {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Tokens.s(8)
                            cells: 32
                            animate: false
                            value: (Math.log10(Math.max(0.01, Radiation.doseRate)) + 2) / 4
                            colour: [Colours.uranium, Colours.hazard, Colours.accent][Radiation.level]
                        }
                        Item {
                            Layout.fillWidth: true
                            implicitHeight: Tokens.s(10)

                            Repeater {
                                model: ["0.01", "0.1", "1", "10", "100"]

                                Txt {
                                    required property string modelData
                                    required property int index

                                    x: index / 4 * (parent.width - width)
                                    text: modelData
                                    label: true
                                    color: Colours.engraving
                                    font.pixelSize: Tokens.font.tiny - 2
                                    font.letterSpacing: 0
                                }
                            }
                        }
                    }
                }

                // the trend: 3 min, log scale, the ALERT setpoint marked
                StripChart {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Tokens.s(44)
                    capacity: Radiation.traceCapacity
                    lo: -2
                    hi: 2
                    samples: Radiation.trace
                    filled: true
                    color: root.radColour
                    penColor: Colours.displayText
                    gridColor: Colours.displayGrid
                    backgroundColor: Colours.display
                    borderColor: Colours.displayEdge
                    gridRows: 4
                    nominal: Math.log10(Radiation.alertLevel)
                    nominalColor: Colours.alpha(Colours.displayHazard, 0.6)
                }

                RowLayout {
                    id: doseLine

                    Layout.fillWidth: true
                    // (either side of the filler: the least the two may be apart)
                    spacing: Tokens.s(8)

                    Txt {
                        text: "SHIFT DOSE  " + Radiation.formatDose(Radiation.shiftDose)
                        label: true
                        // the unit keeps its case: µSv, not MSV
                        font.capitalization: Font.MixedCase
                        color: Colours.text
                        font.pixelSize: Tokens.font.tiny
                    }
                    Item {
                        Layout.fillWidth: true
                    }
                    Txt {
                        text: "SETPOINTS  " + Radiation.alertLevel + " / " + Radiation.highLevel + " µSv/h"
                        label: true
                        font.capitalization: Font.MixedCase
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 4
                columnSpacing: Tokens.s(10)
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
        property real shown: 0

        Layout.fillWidth: true
        implicitHeight: Tokens.s(128)

        // The needle is eased to a new reading in a few steps, not every
        // display frame: this is drawn in the frame window, the whole of
        // which is drawn again each time, and three needles easing all the
        // way from sample to sample had it redrawn half the time. (All
        // three start at the same sample, so they step in the same frame.)
        Component.onCompleted: shown = value
        onValueChanged: if (Tokens.anim.speed > 0 && Idle.watched)
            needle.start()
        else
            shown = value
        Timer {
            id: needle

            interval: 100
            repeat: true
            onTriggered: {
                const left = g.value - g.shown;
                if (Math.abs(left) < g.to * 0.004) {
                    g.shown = g.value;
                    stop();
                } else {
                    g.shown += left * 0.5;
                }
            }
        }

        ArcGauge {
            id: dial

            anchors.horizontalCenter: parent.horizontalCenter
            width: Tokens.s(112)
            height: Tokens.s(96)
            value: g.shown
            to: g.to
            warn: g.warn
            color: g.colour
            warnColor: Colours.hazard
            trackColor: Colours.surface1
            tickColor: Colours.overlay0
            needleColor: Colours.bright
            hubColor: Colours.accent
            lineWidth: Tokens.s(4)
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            y: dial.height - Tokens.s(16)
            spacing: Tokens.s(3)

            Txt {
                text: g.readout
                fades: false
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

    // an annunciator window: dark until lit
    component RadLamp: Rectangle {
        property string text
        property bool lit
        property color colour

        // (wider when the legend needs it: the text grows before the plates do)
        width: Math.max(Tokens.s(46), legend.implicitWidth + Tokens.s(5) * 2)
        height: Tokens.s(18)
        color: lit ? Colours.lampFill(colour) : "transparent"
        border.color: lit ? colour : Colours.edge
        border.width: 1

        Txt {
            id: legend

            anchors.centerIn: parent
            text: parent.text
            label: true
            // (DET flashes at every count, shorter than a fade is)
            fades: false
            color: parent.lit ? parent.colour : Colours.engraving
            font.pixelSize: Tokens.font.tiny - 1
            font.letterSpacing: 1
            font.weight: parent.lit ? Font.Bold : Font.Normal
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
