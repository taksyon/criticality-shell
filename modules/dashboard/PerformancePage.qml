// modules/dashboard/PerformancePage.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Services.UPower
import Criticality
import qs.config
import qs.services
import qs.components

// PERFORMANCE: the instrumentation board. Dials across the top; per-core
// fuel-assembly rods and the flux recorder; then the network recorder,
// storage and the station battery, and the GPUs. A GPU that's runtime-suspended shows
// STANDBY and isn't read (reading would wake it).
//
// Each system keeps one colour on every instrument that reads it: CPU
// coolant teal, memory ion violet, GPU hazard amber, network blue/peach,
// storage white; the battery takes its charge's colour, as on the power
// supply panel. Each section's title is in its system's colour.
Item {
    id: root

    property bool live: false
    // the fuel channels' tray, out of the dashboard's right edge
    property bool channelsOpen: false
    signal channelsRequested
    readonly property real gib: 1024 * 1024 * 1024
    // The GPU bays: PRIMARY and SECONDARY, always both; a machine with one
    // GPU has an empty second bay (null). The dedicated card goes first:
    // an NVIDIA or an Intel off the chipset's own slot (Arc), then AMD
    // (of two, the one the firmware didn't boot the screen on: a laptop's
    // panel hangs off the integrated one), then Intel's integrated.
    function gpuRank(g: var): int {
        if (g.vendor === "nvidia")
            return 4;
        if (g.vendor === "intel")
            return g.id.endsWith(":00:02.0") ? 0 : 4;
        return g.boot ? 2 : 3;
    }
    readonly property var gpuBays: {
        const bays = Array.from(tele.gpus).sort((a, b) => gpuRank(b) - gpuRank(a));
        while (bays.length < 2)
            bays.push(null);
        return bays;
    }
    // the dials: the first bay that reads, so a dedicated card wins over
    // the integrated one when both do
    // an Intel card's clock (0 while its GT sleeps) and, off RAPL, the
    // chip's power less its cores and memory: the GPU and the uncore
    function gpuClock(u: var): string {
        const clock = u.mhz > 0 ? (u.mhz >= 1000 ? (u.mhz / 1000).toFixed(2) + " GHZ" : Math.round(u.mhz) + " MHZ") : "CLOCK  ASLEEP";
        return u.offCoreWatts >= 0 ? clock + "  ·  ≈" + u.offCoreWatts.toFixed(1) + " W OFF-CORE" : clock;
    }
    readonly property var gpu: gpuBays.find(g => g && g.state === "active" && g.busy >= 0) ?? gpuBays[0]

    readonly property color cpuColour: Colours.coolant
    readonly property color memColour: Colours.ion
    readonly property color gpuColour: Colours.hazard
    readonly property color rxColour: Colours.blue
    readonly property color txColour: Colours.peach
    readonly property color diskColour: Colours.bright

    property list<real> rxHistory: []
    property list<real> txHistory: []
    property list<real> gpuHistory: []
    readonly property int historyLength: 60
    // the cores and the flux recorder beside them share a height: enough
    // for a readable channel per core, when the cores get channels
    readonly property real cpuHeight: {
        const n = Plant.monitor.coreUsage.length;
        return n > 0 && n <= 12 ? Math.max(Tokens.s(92), n * (Tokens.font.tiny + 4) + (n - 1) * 2) : Tokens.s(92);
    }
    readonly property real netPeak: Math.max(64 * 1024, ...rxHistory, ...txHistory) * 1.15

    implicitHeight: panel.implicitHeight

    function hm(seconds: real): string {
        if (!seconds || seconds <= 0)
            return "—";
        const all = Math.round(seconds / 60);
        const h = Math.floor(all / 60);
        const m = all % 60;
        return h > 0 ? `${h} h ${Time.pad(m)} min` : `${m} min`;
    }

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
            const g = root.gpu;
            root.gpuHistory = push(root.gpuHistory, g && g.state === "active" && g.busy >= 0 ? g.busy / 100 : 0);
        }
    }

    // a small recorder with its legend and reading over it
    component Trace: Column {
        property string title
        property string value
        property color colour
        property color pen
        property int capacity
        property list<real> samples

        width: parent?.width ?? 0
        spacing: Tokens.s(3)
        topPadding: Tokens.s(4)

        Item {
            width: parent.width
            height: Tokens.font.small + 4

            FitTxt {
                room: parent.width - traceValue.implicitWidth - Tokens.s(10)
                anchors.verticalCenter: parent.verticalCenter
                text: parent.parent.title
                label: true
                color: parent.parent.colour
                px: Tokens.font.tiny
            }
            Txt {
                id: traceValue

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: parent.parent.value
                color: parent.parent.colour
                font.pixelSize: Tokens.font.small
                font.weight: Font.Bold
            }
        }
        StripChart {
            width: parent.width
            height: Tokens.s(36)
            capacity: parent.capacity
            lo: 0
            hi: 1
            samples: parent.samples
            filled: true
            color: Colours.lit(parent.colour)
            penColor: Colours.lit(parent.pen)
            gridColor: Colours.displayGrid
            backgroundColor: Colours.display
            borderColor: Colours.displayEdge
        }
    }

    component Section: Column {
        property string title
        property string value
        property color valueColour: Colours.coolant
        property color titleColour: valueColour

        spacing: Tokens.s(8)

        Item {
            width: parent.width
            height: Tokens.font.small + 6

            FitTxt {
                room: parent.width - sectionValue.implicitWidth - Tokens.s(10)
                anchors.verticalCenter: parent.verticalCenter
                text: parent.parent.title
                label: true
                color: parent.parent.titleColour
                px: Tokens.font.tiny
            }
            Txt {
                id: sectionValue

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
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
            width: parent.width
            spacing: Tokens.s(14)

            // ---- dials ------------------------------------------------
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Tokens.s(10)

                Dial {
                    animate: root.live
                    value: Plant.power * 100
                    warn: Config.plant.loadWarn * 100
                    readout: Math.round(Plant.power * 100)
                    unit: "%"
                    label: "THERMAL POWER"
                    tag: "CPU LOAD"
                    colour: root.cpuColour
                }
                Dial {
                    animate: root.live
                    value: Plant.temperature
                    to: Config.plant.tempMax
                    warn: Plant.tempWarn
                    readout: Plant.hasTemperature ? Math.round(Plant.temperature) : "—"
                    unit: "°C"
                    label: "CORE OUTLET"
                    tag: "CPU TEMP"
                    colour: root.cpuColour
                    dim: !Plant.hasTemperature
                }
                Dial {
                    animate: root.live
                    value: Plant.monitor.memUsed / root.gib
                    to: Math.max(1, Plant.monitor.memTotal / root.gib)
                    warn: Plant.monitor.memTotal / root.gib * 0.9
                    readout: (Plant.monitor.memUsed / root.gib).toFixed(1)
                    unit: "GiB"
                    label: "PRIMARY PRESS"
                    tag: "RAM"
                    colour: root.memColour
                }
                Dial {
                    animate: root.live
                    value: Plant.monitor.swapUsage * 100
                    warn: 60
                    readout: Plant.monitor.swapTotal > 0 ? Math.round(Plant.monitor.swapUsage * 100) : "—"
                    unit: "%"
                    label: "RELIEF TANK"
                    tag: "SWAP"
                    colour: root.memColour
                    dim: Plant.monitor.swapTotal <= 0
                }
                Dial {
                    animate: root.live
                    readonly property bool on: root.gpu?.state === "active" && root.gpu.busy >= 0
                    value: on ? root.gpu.busy : 0
                    warn: 90
                    readout: on ? Math.round(root.gpu.busy) : root.gpu ? "STBY" : "—"
                    unit: on ? "%" : ""
                    label: "AUX TURBINE"
                    tag: "GPU LOAD"
                    colour: root.gpuColour
                    dim: !on
                }
                Dial {
                    animate: root.live
                    readonly property bool on: root.gpu?.state === "active" && root.gpu.temp >= 0
                    value: on ? root.gpu.temp : 0
                    to: 100
                    warn: 85
                    readout: on ? Math.round(root.gpu.temp) : "—"
                    unit: on ? "°C" : ""
                    label: "TURBINE TEMP"
                    tag: "GPU TEMP"
                    colour: root.gpuColour
                    dim: !on
                }
            }

            // ---- fuel channels: the hottest; the rest eject on a tray -----
            Item {
                id: channelKey

                readonly property var hottest: Channels.hottest

                width: parent.width
                height: Tokens.s(30)

                // (the hottest is only known while the list is sampled:
                // while the page is on show)
                readonly property bool counted: root.live
                onCountedChanged: Channels.listeners += counted ? 1 : -1
                Component.onDestruction: if (counted)
                    Channels.listeners--

                Rectangle {
                    anchors.fill: parent
                    color: channelMouse.containsMouse ? Colours.plateRaised : Colours.alpha(Colours.crust, 0.6)
                    border.color: channelMouse.containsMouse || root.channelsOpen ? root.cpuColour : Colours.edgeStrong
                    border.width: 1
                }
                Rectangle {
                    width: Tokens.s(3)
                    height: parent.height
                    color: root.cpuColour
                }
                Txt {
                    id: channelLegend

                    x: Tokens.s(12)
                    anchors.verticalCenter: parent.verticalCenter
                    text: "FUEL CHANNELS · PROCESSES"
                    label: true
                    color: Colours.text
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    anchors.right: channelLoad.left
                    anchors.rightMargin: Tokens.s(8)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, channelLoad.x - Tokens.s(8) - channelLegend.x - channelLegend.implicitWidth - Tokens.s(16))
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
                    id: channelLoad

                    anchors.right: channelChevron.left
                    anchors.rightMargin: Tokens.s(8)
                    anchors.verticalCenter: parent.verticalCenter
                    text: channelKey.hottest ? Math.round(channelKey.hottest.cpu * 100) + "%" : ""
                    color: root.cpuColour
                    font.pixelSize: Tokens.font.small
                    font.weight: Font.Bold
                }
                Icon {
                    id: channelChevron

                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.s(6)
                    anchors.verticalCenter: parent.verticalCenter
                    text: "chevron_right"
                    size: 18
                    color: channelMouse.containsMouse || root.channelsOpen ? root.cpuColour : Colours.label
                    rotation: root.channelsOpen ? 180 : 0

                    Behavior on rotation {
                        Anim {}
                    }
                }
                MouseArea {
                    id: channelMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.channelsRequested()
                }
            }

            // ---- cores and flux ---------------------------------------
            Row {
                width: parent.width
                spacing: Tokens.s(24)

                // Up to 12 cores, each core gets its own channel on a
                // multichannel recorder: its load over time, one strip per
                // core. More than that and the strips would be slivers, so
                // the cores stand as a row of fuel rods, widened to fill.
                Section {
                    id: cores

                    readonly property var load: Plant.monitor.coreUsage
                    readonly property int count: load.length
                    readonly property bool channels: count > 0 && count <= 12
                    readonly property real channelHeight: (root.cpuHeight - (count - 1) * 2) / Math.max(1, count)

                    width: Math.floor((parent.width - Tokens.s(24)) / 2)
                    title: "FUEL ASSEMBLIES · " + Plant.monitor.coreCount + " CORES"
                    value: Plant.monitor.cpuFrequency > 0 ? (Plant.monitor.cpuFrequency / 1000).toFixed(2) + " GHz" : ""

                    Column {
                        id: channelStack

                        visible: cores.channels
                        width: parent.width
                        spacing: 2

                        Repeater {
                            model: cores.channels ? cores.count : 0

                            Item {
                                id: channel

                                required property int index
                                readonly property real load: cores.load[index] ?? 0
                                readonly property bool hot: load > Config.plant.loadWarn

                                width: channelStack.width
                                height: cores.channelHeight

                                Txt {
                                    id: channelName

                                    width: Tokens.font.px(26)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "C" + channel.index.toString().padStart(2, "0")
                                    label: true
                                    fades: root.live
                                    color: channel.hot ? Colours.accent : Colours.engraving
                                    font.pixelSize: Tokens.font.tiny
                                    font.letterSpacing: 0.5
                                }
                                StripChart {
                                    x: channelName.width + Tokens.s(6)
                                    width: parent.width - x - channelLoad.width - Tokens.s(8)
                                    height: parent.height
                                    capacity: Plant.fluxCapacity
                                    lo: 0
                                    hi: 1
                                    samples: Plant.coreFlux[channel.index] ?? []
                                    filled: true
                                    color: Colours.lit(channel.hot ? Colours.accent : root.cpuColour)
                                    penColor: Colours.lit(channel.hot ? Colours.pink : Colours.sky)
                                    gridColor: Colours.displayGrid
                                    gridRows: 1
                                    gridColumns: 15
                                    backgroundColor: Colours.display
                                    borderColor: Colours.displayEdge
                                    lineWidth: 1
                                }
                                Txt {
                                    id: channelLoad

                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Tokens.font.px(30)
                                    horizontalAlignment: Text.AlignRight
                                    text: Math.round(channel.load * 100) + "%"
                                    fades: root.live
                                    color: channel.hot ? Colours.accent : root.cpuColour
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                        }
                    }

                    Row {
                        id: rods

                        readonly property real rodWidth: Math.max(Tokens.s(4), Math.min(Tokens.s(24), (width - cores.count * spacing) / Math.max(1, cores.count)))

                        visible: !cores.channels
                        width: parent.width
                        spacing: Tokens.s(3)
                        height: root.cpuHeight

                        Repeater {
                            model: cores.channels ? 0 : cores.count

                            Column {
                                required property int index

                                spacing: Tokens.s(3)

                                RodBar {
                                    vertical: true
                                    width: rods.rodWidth
                                    height: rods.height - Tokens.s(3) - rodLabel.height
                                    cells: 12
                                    gap: 1
                                    // (slid out of view, each sample would
                                    // still have the whole window redrawn
                                    // at the full rate for the fades)
                                    animate: root.live
                                    value: cores.load[index] ?? 0
                                    colour: (cores.load[index] ?? 0) > Config.plant.loadWarn ? Colours.accent : root.cpuColour
                                }
                                Txt {
                                    id: rodLabel

                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: index
                                    label: true
                                    color: Colours.engraving
                                    font.pixelSize: Tokens.font.px(9)
                                    font.letterSpacing: 0
                                }
                            }
                        }
                    }
                }

                Section {
                    width: Math.floor((parent.width - Tokens.s(24)) / 2)
                    title: "NEUTRON FLUX · CPU"
                    value: (Plant.power * 100).toFixed(1) + " %"

                    StripChart {
                        width: parent.width
                        height: root.cpuHeight
                        capacity: Plant.fluxCapacity
                        lo: 0
                        hi: 1
                        samples: Plant.flux
                        filled: true
                        color: Colours.lit(root.cpuColour)
                        penColor: Colours.lit(Colours.sky)
                        gridColor: Colours.displayGrid
                        backgroundColor: Colours.display
                        borderColor: Colours.displayEdge
                        nominal: Config.plant.loadWarn
                        nominalColor: Colours.alpha(Colours.displayAccent, 0.5)
                    }
                }
            }

            // ---- network, storage, gpus -------------------------------
            Row {
                width: parent.width
                spacing: Tokens.s(24)

                Section {
                    width: Tokens.s(300)
                    title: "COOLANT LOOP · NETWORK"
                    value: "▼ " + root.bytes(tele.rxRate) + "/s"
                    valueColour: root.rxColour

                    StripChart {
                        width: parent.width
                        height: Tokens.s(40)
                        capacity: root.historyLength
                        lo: 0
                        hi: root.netPeak
                        samples: root.rxHistory
                        filled: true
                        color: Colours.lit(root.rxColour)
                        penColor: Colours.lit(Colours.sapphire)
                        gridColor: Colours.displayGrid
                        backgroundColor: Colours.display
                        borderColor: Colours.displayEdge
                    }
                    Item {
                        width: parent.width
                        height: Tokens.font.small + 4

                        Txt {
                            text: "OUTFLOW"
                            label: true
                            color: root.txColour
                            font.pixelSize: Tokens.font.tiny
                        }
                        Txt {
                            anchors.right: parent.right
                            text: "▲ " + root.bytes(tele.txRate) + "/s"
                            color: root.txColour
                            font.pixelSize: Tokens.font.small
                            font.weight: Font.Bold
                        }
                    }
                    StripChart {
                        width: parent.width
                        height: Tokens.s(40)
                        capacity: root.historyLength
                        lo: 0
                        hi: root.netPeak
                        samples: root.txHistory
                        filled: true
                        color: Colours.lit(root.txColour)
                        penColor: Colours.lit(Colours.rosewater)
                        gridColor: Colours.displayGrid
                        backgroundColor: Colours.display
                        borderColor: Colours.displayEdge
                    }

                    // the link: what it's on, how strong, and how much
                    // has gone through since boot
                    Item {
                        width: parent.width
                        height: Tokens.font.small + 4

                        Icon {
                            id: linkIcon

                            anchors.verticalCenter: parent.verticalCenter
                            text: Network.icon
                            size: 14
                            color: Network.connected ? root.rxColour : Colours.engraving
                        }
                        Txt {
                            x: linkIcon.width + Tokens.s(6)
                            width: parent.width - x - linkState.implicitWidth - Tokens.s(8)
                            anchors.verticalCenter: parent.verticalCenter
                            text: Network.connected ? (Network.name || "Connected") : "No link"
                            elide: Text.ElideRight
                            color: Colours.text
                            font.pixelSize: Tokens.font.small
                        }
                        Txt {
                            id: linkState

                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: !Network.connected ? "OFFLINE" : Network.ethernet ? "WIRED" : Math.round(Network.strength * 100) + " % SIGNAL"
                            label: true
                            color: Network.connected ? root.rxColour : Colours.hazard
                            font.pixelSize: Tokens.font.tiny
                            font.letterSpacing: 0.5
                        }
                    }
                    RodBar {
                        width: parent.width
                        height: Tokens.s(6)
                        cells: 30
                        value: !Network.connected ? 0 : Network.ethernet ? 1 : Network.strength
                        colour: root.rxColour
                    }
                    Item {
                        width: parent.width
                        height: Tokens.font.small + 2

                        FitTxt {
                            room: parent.width - netPeak.implicitWidth - Tokens.s(8)
                            anchors.verticalCenter: parent.verticalCenter
                            text: "▼ " + root.bytes(tele.rxTotal) + "  ▲ " + root.bytes(tele.txTotal)
                            label: true
                            caps: false
                            px: Tokens.font.tiny
                            tracking: 0.5
                            least: 0
                        }
                        Txt {
                            id: netPeak

                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: "PEAK " + root.bytes(Math.max(0, ...root.rxHistory, ...root.txHistory)) + "/s"
                            label: true
                            font.capitalization: Font.MixedCase
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                            font.letterSpacing: 0.5
                        }
                    }
                }

                Section {
                    width: Tokens.s(270)
                    title: "CONTAINMENT · STORAGE"
                    value: tele.disks.length + (tele.disks.length === 1 ? " VOLUME" : " VOLUMES")
                    valueColour: root.diskColour

                    // By count, each row reading its volume by index: a new
                    // array at every sample would have every row built again
                    // every 2 s.
                    Repeater {
                        model: Math.min(4, tele.disks.length)

                        Column {
                            id: disk

                            // (the rig finds the rows by it)
                            objectName: "diskRow"
                            required property int index
                            readonly property var volume: tele.disks[index] ?? ({})
                            readonly property real share: volume.size > 0 ? volume.used / volume.size : 0

                            width: parent.width
                            spacing: Tokens.s(3)

                            Item {
                                width: parent.width
                                height: Tokens.font.small + 4

                                Txt {
                                    // (gives way to the figures beside it)
                                    width: Math.min(Tokens.s(150), parent.width - diskUse.implicitWidth - Tokens.s(8))
                                    elide: Text.ElideMiddle
                                    text: disk.volume.mount
                                    color: Colours.text
                                    font.pixelSize: Tokens.font.small
                                }
                                Txt {
                                    id: diskUse

                                    anchors.right: parent.right
                                    text: root.bytes(disk.volume.used) + " / " + root.bytes(disk.volume.size)
                                    label: true
                                    font.pixelSize: Tokens.font.tiny
                                    font.letterSpacing: 0.5
                                }
                            }
                            RodBar {
                                width: parent.width
                                height: Tokens.s(6)
                                cells: 30
                                value: disk.share
                                colour: disk.share > 0.9 ? Colours.accent : root.diskColour
                            }
                        }
                    }

                    // the station battery: its charge, how long it lasts,
                    // and what the plant draws (services/Generator.qml)
                    Column {
                        id: battery

                        readonly property UPowerDevice dev: UPower.displayDevice
                        readonly property bool present: !!dev?.isLaptopBattery
                        readonly property real level: dev?.percentage ?? 0
                        readonly property bool charging: dev?.state === UPowerDeviceState.Charging
                        readonly property bool full: dev?.state === UPowerDeviceState.FullyCharged
                        readonly property color tone: !present ? Colours.uranium : charging || full ? Colours.coolant : level < 0.15 ? Colours.accent : level < 0.3 ? Colours.hazard : Colours.uranium

                        width: parent.width
                        spacing: Tokens.s(3)
                        topPadding: Tokens.s(4)

                        Item {
                            width: parent.width
                            height: Tokens.font.small + 4

                            FitTxt {
                                room: parent.width - batteryLevel.implicitWidth - Tokens.s(10)
                                anchors.verticalCenter: parent.verticalCenter
                                text: battery.present ? "STATION BATTERY" : "STATION BATTERY · NONE"
                                label: true
                                color: battery.tone
                                px: Tokens.font.tiny
                            }
                            Txt {
                                id: batteryLevel

                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: battery.present ? Math.round(battery.level * 100) + " %" : UPower.onBattery ? "BATTERY" : "GRID"
                                color: battery.tone
                                font.pixelSize: Tokens.font.small
                                font.weight: Font.Bold
                            }
                        }
                        RodBar {
                            visible: battery.present
                            width: parent.width
                            height: Tokens.s(6)
                            cells: 30
                            value: battery.level
                            colour: battery.tone
                        }
                        Item {
                            visible: battery.present
                            width: parent.width
                            height: Tokens.font.small + 2

                            Txt {
                                anchors.verticalCenter: parent.verticalCenter
                                text: battery.full ? "FULLY CHARGED" : battery.charging ? "FULL IN " + root.hm(Generator.timeLeft) : root.hm(Generator.timeLeft) + " LEFT"
                                label: true
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: 0.5
                            }
                            Txt {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: (battery.dev?.energy ?? 0).toFixed(1) + " / " + (battery.dev?.energyCapacity ?? 0).toFixed(0) + " Wh"
                                label: true
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: 0.5
                            }
                        }
                        Trace {
                            title: "GROSS OUTPUT · DRAW"
                            value: Generator.reading ? Generator.watts.toFixed(1) + " W" : "—"
                            colour: Colours.uranium
                            pen: Colours.hazard
                            capacity: Generator.traceCapacity
                            samples: Generator.trace.map(w => w / Math.max(1, Generator.scale))
                        }
                    }
                }

                Section {
                    width: parent.width - Tokens.s(300) - Tokens.s(270) - Tokens.s(24) * 2
                    title: "AUX TURBINES · GPU"
                    value: tele.gpus.length ? "" : "NONE"
                    valueColour: Colours.label
                    titleColour: root.gpuColour

                    // by count, as the disks are: the bays are sorted into a
                    // new array at every sample
                    Repeater {
                        model: root.gpuBays.length

                        Column {
                            id: gpuRow

                            required property int index
                            // null: nothing in this bay
                            readonly property var unit: root.gpuBays[index] ?? null
                            readonly property string bay: ["PRIMARY", "SECONDARY"][index] ?? "AUX " + (index + 1)
                            readonly property bool on: unit?.state === "active"
                            readonly property bool hasVram: (unit?.vramTotal ?? 0) > 0
                            readonly property real vram: hasVram ? unit.vramUsed / unit.vramTotal : 0
                            // the sampler's view of an Intel card: each engine class
                            // busy, its clock, and the rest of the chip's power
                            readonly property var engines: on ? unit?.engines ?? null : null

                            width: parent.width
                            spacing: Tokens.s(3)

                            Item {
                                width: parent.width
                                height: Tokens.font.small + 6

                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Tokens.s(6)
                                    height: Tokens.s(6)
                                    rotation: 45
                                    color: gpuRow.on ? Colours.uranium : Colours.surface2
                                }
                                Txt {
                                    id: bayName

                                    x: Tokens.s(14)
                                    text: gpuRow.bay
                                    label: true
                                    color: gpuRow.unit ? root.gpuColour : Colours.engraving
                                    font.pixelSize: Tokens.font.tiny
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Txt {
                                    x: bayName.x + bayName.implicitWidth + Tokens.s(8)
                                    width: parent.width - x - bayState.implicitWidth - Tokens.s(8)
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: !!gpuRow.unit
                                    text: gpuRow.unit?.name ?? ""
                                    elide: Text.ElideRight
                                    color: Colours.text
                                    font.pixelSize: Tokens.font.small
                                    font.weight: Font.Bold
                                }
                                Txt {
                                    id: bayState

                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: !gpuRow.unit ? "OFFLINE" : !gpuRow.on ? "STANDBY" : gpuRow.unit.busy >= 0 ? Math.round(gpuRow.unit.busy) + " %" : gpuRow.unit.sampling ? "SAMPLING" : "NO TELEMETRY"
                                    label: true
                                    color: gpuRow.on ? Colours.hazard : Colours.engraving
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                            RodBar {
                                visible: !!gpuRow.unit
                                width: parent.width
                                height: Tokens.s(6)
                                cells: 24
                                value: gpuRow.vram
                                colour: root.gpuColour
                                opacity: gpuRow.hasVram ? 1 : 0.5
                            }
                            // an empty bay: taped off
                            HazardStripes {
                                visible: !gpuRow.unit
                                width: parent.width
                                height: Tokens.s(6)
                                stripe: Tokens.s(5)
                                colour: Colours.surface2
                                opacity: 0.8
                            }
                            Txt {
                                // with the sampler, the shared-VRAM note gives way to the
                                // clock and the rest of the chip's power
                                text: !gpuRow.unit ? "NO UNIT FITTED" : gpuRow.hasVram ? "VRAM  " + root.bytes(gpuRow.unit.vramUsed) + " / " + root.bytes(gpuRow.unit.vramTotal) : gpuRow.engines ? root.gpuClock(gpuRow.unit) : gpuRow.on ? "VRAM  SHARED WITH THE PLANT" : "VRAM  —"
                                width: parent.width
                                elide: Text.ElideRight
                                label: true
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: 0.5
                            }
                            Txt {
                                visible: !!gpuRow.engines
                                width: parent.width
                                elide: Text.ElideRight
                                text: {
                                    const e = gpuRow.engines;
                                    return e ? [["RENDER", e.render], ["VIDEO", e.video], ["COMPUTE", e.compute]].filter(p => p[1] >= 0).map(p => p[0] + " " + Math.round(p[1]) + "%").join("  ") : "";
                                }
                                label: true
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: 0.5
                            }
                            // the load graph sits under the bay the dial follows, so it
                            // reads as that unit's and not the bay listed above it
                            Item {
                                visible: !!gpuRow.unit && gpuRow.unit.id === root.gpu?.id
                                width: parent.width
                                height: Tokens.s(4)
                            }
                            Trace {
                                visible: !!gpuRow.unit && gpuRow.unit.id === root.gpu?.id
                                width: parent.width
                                title: "TURBINE LOAD · " + (root.gpu?.name ?? "GPU")
                                value: root.gpu?.state === "active" && root.gpu.busy >= 0 ? Math.round(root.gpu.busy) + " %" : "STANDBY"
                                colour: root.gpuColour
                                pen: Colours.rosewater
                                capacity: root.historyLength
                                samples: root.gpuHistory
                            }
                        }
                    }
                }
            }
        }
    }
}
