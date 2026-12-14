pragma ComponentBehavior: Bound

import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components

// PERFORMANCE: the instrumentation board. Dials across the top; per-core
// fuel-assembly rods and the flux recorder; then the network recorder,
// storage and the GPUs. A GPU that's runtime-suspended shows STANDBY and
// isn't read (reading would wake it).
Item {
    id: root

    property bool live: false
    readonly property real gib: 1024 * 1024 * 1024
    readonly property var gpu: tele.gpus.find(g => g.state === "active" && g.busy >= 0) ?? tele.gpus[0] ?? null

    property list<real> rxHistory: []
    property list<real> txHistory: []
    readonly property int historyLength: 60
    readonly property real netPeak: Math.max(64 * 1024, ...rxHistory, ...txHistory) * 1.15

    implicitHeight: panel.implicitHeight

    function bytes(n: real): string {
        const units = ["B", "KiB", "MiB", "GiB", "TiB"];
        let i = 0;
        while (n >= 1024 && i < units.length - 1) {
            n /= 1024;
            i++;
        }
        return (n >= 100 || i === 0 ? Math.round(n) : n.toFixed(1)) + " " + units[i];
    }

    Telemetry {
        id: tele

        running: root.live
        interval: Config.plant.interval
        onUpdated: {
            const push = (list, v) => {
                const l = list.slice();
                l.push(v);
                while (l.length > root.historyLength)
                    l.shift();
                return l;
            };
            root.rxHistory = push(root.rxHistory, rxRate);
            root.txHistory = push(root.txHistory, txRate);
        }
    }

    component Section: Column {
        property string title
        property string value
        property color valueColour: Colours.coolant

        spacing: 8

        Item {
            width: parent.width
            height: 14

            Txt {
                text: parent.parent.title
                label: true
                font.pixelSize: Tokens.font.tiny
            }
            Txt {
                anchors.right: parent.right
                text: parent.parent.value
                color: parent.parent.valueColour
                font.pixelSize: Tokens.font.small
                font.weight: Font.Bold
            }
        }
    }

    Panel {
        id: panel

        width: root.width
        title: "Instrumentation"
        tag: Plant.monitor.cpuModel.toUpperCase()
        accent: Plant.regimeColour

        Column {
            width: root.width - 28
            spacing: 14

            // ---- dials ------------------------------------------------
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 10

                Dial {
                    value: Plant.power * 100
                    warn: Config.plant.loadWarn * 100
                    readout: Math.round(Plant.power * 100)
                    unit: "%"
                    label: "THERMAL POWER"
                    colour: Plant.regimeColour
                }
                Dial {
                    value: Plant.temperature
                    to: Config.plant.tempMax
                    warn: Config.plant.tempWarn
                    readout: Plant.hasTemperature ? Math.round(Plant.temperature) : "—"
                    unit: "°C"
                    label: "CORE OUTLET"
                    dim: !Plant.hasTemperature
                }
                Dial {
                    value: Plant.monitor.memUsed / root.gib
                    to: Math.max(1, Plant.monitor.memTotal / root.gib)
                    warn: Plant.monitor.memTotal / root.gib * 0.9
                    readout: (Plant.monitor.memUsed / root.gib).toFixed(1)
                    unit: "GiB"
                    label: "PRIMARY PRESS"
                }
                Dial {
                    value: Plant.monitor.swapUsage * 100
                    warn: 60
                    readout: Plant.monitor.swapTotal > 0 ? Math.round(Plant.monitor.swapUsage * 100) : "—"
                    unit: "%"
                    label: "RELIEF TANK"
                    colour: Colours.ion
                    dim: Plant.monitor.swapTotal <= 0
                }
                Dial {
                    readonly property bool on: root.gpu?.state === "active" && root.gpu.busy >= 0
                    value: on ? root.gpu.busy : 0
                    warn: 90
                    readout: on ? Math.round(root.gpu.busy) : root.gpu ? "STBY" : "—"
                    unit: on ? "%" : ""
                    label: "AUX TURBINE"
                    colour: Colours.hazard
                    dim: !on
                }
                Dial {
                    readonly property bool on: root.gpu?.state === "active" && root.gpu.temp >= 0
                    value: on ? root.gpu.temp : 0
                    to: 100
                    warn: 85
                    readout: on ? Math.round(root.gpu.temp) : "—"
                    unit: on ? "°C" : ""
                    label: "TURBINE TEMP"
                    colour: Colours.hazard
                    dim: !on
                }
            }

            Divider {
                width: parent.width
            }

            // ---- cores and flux ---------------------------------------
            Row {
                width: parent.width
                spacing: 24

                Section {
                    width: (parent.width - 24) / 2
                    title: "FUEL ASSEMBLIES · " + Plant.monitor.coreCount + " CORES"
                    value: Plant.monitor.cpuFrequency > 0 ? (Plant.monitor.cpuFrequency / 1000).toFixed(2) + " GHz" : ""

                    Row {
                        id: rods

                        readonly property var load: Plant.monitor.coreUsage
                        readonly property real rodWidth: Math.max(4, Math.min(14, (width - load.length * 3) / Math.max(1, load.length)))
                        width: parent.width
                        spacing: 3
                        height: 92

                        Repeater {
                            model: rods.load.length

                            Column {
                                required property int index

                                spacing: 3

                                RodBar {
                                    vertical: true
                                    width: rods.rodWidth
                                    height: 78
                                    cells: 12
                                    gap: 1
                                    value: rods.load[index] ?? 0
                                    colour: (rods.load[index] ?? 0) > Config.plant.loadWarn ? Colours.accent : Colours.coolant
                                }
                                Txt {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: index
                                    label: true
                                    color: Colours.engraving
                                    font.pixelSize: 7
                                    font.letterSpacing: 0
                                }
                            }
                        }
                    }
                }

                Section {
                    width: (parent.width - 24) / 2
                    title: "NEUTRON FLUX · CPU"
                    value: (Plant.power * 100).toFixed(1) + " %"

                    StripChart {
                        width: parent.width
                        height: 92
                        capacity: Plant.fluxCapacity
                        lo: 0
                        hi: 1
                        samples: Plant.flux
                        filled: true
                        color: Colours.coolant
                        penColor: Colours.hazard
                        gridColor: Colours.surface0
                        backgroundColor: Colours.mantle
                        borderColor: Colours.edge
                        nominal: Config.plant.loadWarn
                        nominalColor: Colours.alpha(Colours.accent, 0.4)
                    }
                }
            }

            // ---- network, storage, gpus -------------------------------
            Row {
                width: parent.width
                spacing: 24

                Section {
                    width: 300
                    title: "COOLANT LOOP · NETWORK"
                    value: "▼ " + root.bytes(tele.rxRate) + "/s"

                    StripChart {
                        width: parent.width
                        height: 44
                        capacity: root.historyLength
                        lo: 0
                        hi: root.netPeak
                        samples: root.rxHistory
                        filled: true
                        color: Colours.coolant
                        penColor: Colours.sky
                        gridColor: Colours.surface0
                        backgroundColor: Colours.mantle
                        borderColor: Colours.edge
                    }
                    Item {
                        width: parent.width
                        height: 12

                        Txt {
                            text: "OUTFLOW"
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                        Txt {
                            anchors.right: parent.right
                            text: "▲ " + root.bytes(tele.txRate) + "/s"
                            color: Colours.hazard
                            font.pixelSize: Tokens.font.small
                            font.weight: Font.Bold
                        }
                    }
                    StripChart {
                        width: parent.width
                        height: 30
                        capacity: root.historyLength
                        lo: 0
                        hi: root.netPeak
                        samples: root.txHistory
                        filled: true
                        color: Colours.hazard
                        penColor: Colours.yellow
                        gridColor: Colours.surface0
                        backgroundColor: Colours.mantle
                        borderColor: Colours.edge
                    }
                }

                Section {
                    width: 270
                    title: "CONTAINMENT · STORAGE"
                    value: tele.disks.length + (tele.disks.length === 1 ? " VOLUME" : " VOLUMES")
                    valueColour: Colours.label

                    Repeater {
                        model: tele.disks.slice(0, 4)

                        Column {
                            id: disk

                            required property var modelData
                            readonly property real share: modelData.size > 0 ? modelData.used / modelData.size : 0

                            width: 270
                            spacing: 3

                            Item {
                                width: parent.width
                                height: 12

                                Txt {
                                    width: 150
                                    elide: Text.ElideMiddle
                                    text: disk.modelData.mount
                                    color: Colours.text
                                    font.pixelSize: Tokens.font.small
                                }
                                Txt {
                                    anchors.right: parent.right
                                    text: root.bytes(disk.modelData.used) + " / " + root.bytes(disk.modelData.size)
                                    label: true
                                    font.pixelSize: Tokens.font.tiny
                                    font.letterSpacing: 0.5
                                }
                            }
                            RodBar {
                                width: parent.width
                                height: 6
                                cells: 30
                                value: disk.share
                                colour: disk.share > 0.9 ? Colours.accent : disk.share > 0.75 ? Colours.hazard : Colours.coolant
                            }
                        }
                    }
                }

                Section {
                    width: parent.width - 300 - 270 - 48
                    title: "AUX TURBINES · GPU"
                    value: tele.gpus.length ? "" : "NONE"
                    valueColour: Colours.label

                    Repeater {
                        model: tele.gpus

                        Column {
                            id: gpuRow

                            required property var modelData
                            readonly property bool on: modelData.state === "active"
                            readonly property real vram: modelData.vramTotal > 0 ? modelData.vramUsed / modelData.vramTotal : 0

                            width: parent.width
                            spacing: 3

                            Item {
                                width: parent.width
                                height: 14

                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 6
                                    height: 6
                                    rotation: 45
                                    color: gpuRow.on ? Colours.uranium : Colours.surface2
                                }
                                Txt {
                                    x: 14
                                    text: gpuRow.modelData.name
                                    color: Colours.text
                                    font.pixelSize: Tokens.font.small
                                    font.weight: Font.Bold
                                }
                                Txt {
                                    anchors.right: parent.right
                                    text: !gpuRow.on ? "STANDBY" : gpuRow.modelData.busy >= 0 ? Math.round(gpuRow.modelData.busy) + " %" : "NO TELEMETRY"
                                    label: true
                                    color: gpuRow.on ? Colours.hazard : Colours.engraving
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                            RodBar {
                                visible: gpuRow.modelData.vramTotal > 0
                                width: parent.width
                                height: 6
                                cells: 24
                                value: gpuRow.vram
                                colour: Colours.ion
                            }
                            Txt {
                                visible: gpuRow.modelData.vramTotal > 0
                                text: "VRAM  " + root.bytes(gpuRow.modelData.vramUsed) + " / " + root.bytes(gpuRow.modelData.vramTotal)
                                label: true
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: 0.5
                            }
                        }
                    }
                }
            }
        }
    }
}
