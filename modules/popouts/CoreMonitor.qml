import QtQuick
import QtQuick.Layouts
import Criticality
import qs.config
import qs.services
import qs.components

// CORE MONITOR: the machine read as a reactor (see services/Plant.qml).
Item {
    id: root

    // hand the drawer to another panel (unused since the fuel channels
    // fold out of this one; Popouts still listens)
    signal go(string name)

    // the fuel channels fold out to the right, from their key
    property bool channelsOpen: false
    onChannelsOpenChanged: Sounds.move(channelsOpen ? "tray-out" : "tray-in")
    // how far the tray is out past the panel's edge
    readonly property real reach: channelsOpen ? fold.width : 0
    property real shown: reach
    // what of it is past the panel, for Popouts: the drawer's plate stays
    // the panel's size and only the tray sticks out
    readonly property rect overhang: Qt.rect(main.width, tray.y, shown, tray.height)
    // the drawer's plate past the panel: Popouts' gap, which it passes in
    property real rim: Math.max(Tokens.s(12), Tokens.border.thickness + Tokens.s(4))

    Behavior on shown {
        Anim {
            duration: Tokens.anim.normal
        }
    }

    implicitWidth: main.implicitWidth
    implicitHeight: main.implicitHeight

    readonly property real gib: 1024 * 1024 * 1024
    // the radiation monitor's colour: lit on the display, by alarm level
    readonly property color radColour: [Colours.displayUranium, Colours.displayHazard, Colours.displayAccent][Radiation.level]
    property bool detFlash: false

    // the tube counts fast while this is open
    Component.onCompleted: {
        Radiation.listeners++;
        Channels.listeners++;
    }
    Component.onDestruction: {
        Radiation.listeners--;
        Channels.listeners--;
    }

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

    // The tray: a plate of its own, half the panel's height, that ejects
    // from the drawer's right edge like a disc drive's, level with the key
    // that works it. It is machined like the drawer (MachinedPlate) and
    // braced into the panel's edge with gussets the way the drawer is
    // braced into the bar, so the two read as one machine. Clipped at the
    // panel's edge: it comes out from inside, over the drawer's rim, so the
    // two plates overlap there (starting at the rim's outer edge left the
    // rim's keyed notch as a hole between them).
    Item {
        id: tray

        readonly property real rim: root.rim

        x: main.width
        y: Math.max(0, main.height - height - Tokens.s(6))
        width: fold.width
        height: fold.height
        clip: true
        visible: root.shown > 0

        MachinedPlate {
            id: fold

            // (never past the stop: the servo's rebound would pull it off
            // the panel and show a gap)
            x: Math.min(0, root.shown - width)
            edge: "left"
            gusset: Tokens.s(10)
            cutStart: Tokens.s(14)
            cutEnd: Tokens.s(8)
            along: Math.max(Math.round(main.height / 2) - gusset * 2, foldLoader.height + Tokens.s(28))
            out: Tokens.s(452) + tray.rim
            accent: Colours.coolant

            // only while it's out: the list holds timers and hover state
            Loader {
                id: foldLoader

                x: Tokens.s(18) + tray.rim
                y: fold.gusset + Tokens.s(14)
                width: fold.width - x - Tokens.s(16)
                active: root.channelsOpen || root.shown > 0

                sourceComponent: ChannelsList {}
            }
        }
    }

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

                    CoreView {
                        fluid: true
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
                            color: Plant.regimeColour
                            font.pixelSize: Tokens.font.px(34)
                            font.weight: Font.Bold
                        }
                    }

                    RodBar {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Tokens.s(6)
                        cells: 24
                        value: Plant.power
                        colour: Plant.regimeColour
                    }

                    Txt {
                        Layout.fillWidth: true
                        Layout.topMargin: Tokens.s(4)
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

            // ---- fuel channels: the hottest; the rest fold out ---------------
            Item {
                id: channelKey

                readonly property var hottest: Channels.hottest

                Layout.fillWidth: true
                implicitHeight: Tokens.s(34)

                Rectangle {
                    anchors.fill: parent
                    color: channelMouse.containsMouse ? Colours.plateRaised : Colours.alpha(Colours.crust, 0.6)
                    border.color: channelMouse.containsMouse || root.channelsOpen ? Colours.coolant : Colours.edgeStrong
                    border.width: 1
                }
                Rectangle {
                    width: Tokens.s(3)
                    height: parent.height
                    color: Colours.coolant
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Tokens.s(12)
                    anchors.rightMargin: Tokens.s(6)
                    spacing: Tokens.s(8)

                    Txt {
                        text: "FUEL CHANNELS"
                        label: true
                        color: Colours.text
                        font.pixelSize: Tokens.font.tiny
                    }
                    Txt {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignRight
                        text: channelKey.hottest ? "HOTTEST  " + channelKey.hottest.name : ""
                        label: true
                        font.capitalization: Font.MixedCase
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                        font.letterSpacing: 1
                        elide: Text.ElideRight
                    }
                    Txt {
                        text: channelKey.hottest ? Math.round(channelKey.hottest.cpu * 100) + "%" : ""
                        color: Colours.coolant
                        font.pixelSize: Tokens.font.small
                        font.weight: Font.Bold
                    }
                    Icon {
                        text: "chevron_right"
                        size: 18
                        color: channelMouse.containsMouse || root.channelsOpen ? Colours.coolant : Colours.label
                        rotation: root.channelsOpen ? 180 : 0

                        Behavior on rotation {
                            Anim {}
                        }
                    }
                }
                MouseArea {
                    id: channelMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.channelsOpen = !root.channelsOpen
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
        property real shown: value

        Layout.fillWidth: true
        implicitHeight: Tokens.s(128)

        Behavior on shown {
            Anim { duration: 900 }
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
