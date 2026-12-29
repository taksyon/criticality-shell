// modules/popouts/BatteryPanel.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// POWER SUPPLY: the battery and the generator on one panel.
//   the charge on a 7-segment readout, a fuel track, time to empty or
//   full (and a key to work it out again now), the energy held and the battery's health (where there is one);
//   GRID INPUT while a USB-C charger feeds it: whether it speaks Power
//   Delivery, and the watts, volts and amps of its contract;
//   GROSS OUTPUT: the power the machine draws, read as the plant's
//   electrical output, a megawatt to the watt (services/Generator.qml):
//   the reading and what it covers, a dial, three minutes of trace, the
//   peak, mean and energy since the shell started, and each part that
//   meters itself;
//   the switches, each with its name on a label plate over it, lit in a
//   colour of its own while it is on, and what it does on hover:
//   ALWAYS-ON USB and TURBO (services/PowerSwitches.qml), AUTO SAVER
//   (PowerMode's battery.autoSaver), and CONSERVATION, Lenovo's charge
//   limit; or the battery's charge threshold as keys
//   (services/ChargeLimit.qml), where there is one;
//   CHARGE HISTORY: UPower's record of the charge over 6 hours, a day or a
//   week;
//   LOAD DISPATCH: the power profile.
Panel {
    id: root

    readonly property UPowerDevice dev: UPower.displayDevice
    readonly property bool hasBattery: !!dev?.isLaptopBattery
    readonly property real level: dev?.percentage ?? 0
    readonly property bool charging: dev?.state === UPowerDeviceState.Charging
    readonly property bool full: dev?.state === UPowerDeviceState.FullyCharged
    readonly property color tone: !hasBattery ? Colours.uranium : charging || full ? Colours.coolant : level < 0.15 ? Colours.accent : level < 0.3 ? Colours.hazard : Colours.uranium
    readonly property color outputTone: Generator.reading ? Colours.uranium : Colours.engraving

    title: "Power Supply"

    Component.onCompleted: {
        ChargeLimit.read();
        PowerSwitches.read();
        ChargeLimit.fetch();
    }
    tag: UPower.onBattery ? "ISLAND MODE" : "GRID"
    accent: root.tone

    function hm(seconds: real): string {
        if (!seconds || seconds <= 0)
            return "—";
        const all = Math.round(seconds / 60);
        const h = Math.floor(all / 60);
        const m = all % 60;
        return h > 0 ? `${h} h ${Time.pad(m)} min` : `${m} min`;
    }

    ColumnLayout {
        // (wider when the dispatch keys need it: the text grows before the
        // plates do)
        width: Math.max(Tokens.s(340), modes.need, switches.need)
        spacing: Tokens.s(12)

        // ---- the battery ---------------------------------------------------
        RowLayout {
            visible: root.hasBattery
            Layout.fillWidth: true
            spacing: Tokens.s(14)

            Display {
                padX: Tokens.s(10)
                padY: Tokens.s(7)

                Row {
                    spacing: Tokens.s(4)

                    SevenSegment {
                        height: Tokens.s(46)
                        width: implicitWidth
                        text: Alarms.lampTest ? "888" : String(Math.round(root.level * 100)).padStart(3, " ")
                        color: Colours.lit(root.tone)
                        glow: Tokens.sf(9)
                    }
                    Txt {
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 2
                        text: "%"
                        color: Colours.lit(root.tone)
                        font.pixelSize: Tokens.font.large
                    }
                }
            }
            Item {
                Layout.fillWidth: true
            }
            Column {
                Layout.alignment: Qt.AlignVCenter
                spacing: 2

                Txt {
                    anchors.right: parent.right
                    text: root.full ? "FULLY CHARGED" : root.charging ? "CHARGING" : "DISCHARGING"
                    color: root.tone
                    font.pixelSize: Tokens.font.small
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.tracking
                }
                Txt {
                    objectName: "batteryTime"
                    anchors.right: parent.right
                    text: root.charging ? "FULL IN " + root.hm(Generator.timeLeft) : root.full ? "" : root.hm(Generator.timeLeft) + " LEFT"
                    label: true
                    font.pixelSize: Tokens.font.tiny
                }
            }
            // the time worked out again now, at the draw of this moment
            Key {
                objectName: "batteryAgain"
                visible: !root.full
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: Tokens.s(34)
                Layout.preferredHeight: Tokens.s(34)
                icon: "refresh"
                iconSize: Tokens.s(18)
                tip: root.charging ? "Work out the time to full again, at the rate it charges now" : "Work out the time left again, at the power drawn now"
                lit: said.running
                lamp: root.tone
                onClicked: {
                    if (Generator.reckon())
                        said.restart();
                }

                // alight for a moment: the figure may come out the same
                Timer {
                    id: said

                    interval: 700
                }
            }
        }

        RodBar {
            visible: root.hasBattery
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.s(10)
            cells: 24
            value: root.level
            colour: root.tone
        }

        GridLayout {
            visible: root.hasBattery
            Layout.fillWidth: true
            columns: 3
            columnSpacing: Tokens.s(10)

            Stat {
                label: "ENERGY"
                value: (root.dev?.energy ?? 0).toFixed(1) + " / " + (root.dev?.energyCapacity ?? 0).toFixed(0) + " Wh"
            }
            Stat {
                label: "HEALTH"
                value: root.dev?.healthSupported ? Math.round(root.dev.healthPercentage) + "%" : "—"
            }
            Stat {
                // on the grid with power going into the battery, whatever
                // the battery calls its state
                readonly property bool filling: root.charging || (!UPower.onBattery && !root.full && Math.abs(root.dev?.changeRate ?? 0) >= 0.1)

                label: filling ? "CHARGING AT" : "BUS"
                value: filling ? Math.abs(root.dev?.changeRate ?? 0).toFixed(1) + " W" : UPower.onBattery ? "BATTERY" : "GRID"
            }
        }

        // ---- the switches: always-on USB, the auto saver, turbo, and the
        // charge limit where it is Lenovo's conservation mode ----------------
        RowLayout {
            id: switches

            readonly property list<Switch> shown: [usb, autoSaver, turbo, conserve].filter(x => x.visible)
            // all as wide as the longest word of any needs, so that the
            // plates are one size and the levers evenly apart
            readonly property real each: shown.reduce((a, x) => Math.max(a, x.least), 0)
            readonly property real need: each * shown.length + spacing * Math.max(0, shown.length - 1)
            // the label plates are one height: the one with the most
            // lines', so that the levers stand in a line under them
            readonly property real plateHeight: shown.reduce((a, x) => Math.max(a, x.writing), 0) + Tokens.s(4) * 2

            // (not the switches' own `visible`: they are hidden while this is)
            visible: PowerSwitches.hasUsb || PowerSwitches.hasTurbo || root.hasBattery
            Layout.fillWidth: true
            spacing: Tokens.s(8)

            Switch {
                id: usb

                objectName: "switchUsb"
                visible: PowerSwitches.hasUsb
                title: "ALWAYS-ON USB"
                tip: "The always-on USB port keeps giving power while the laptop sleeps or is off, to charge a phone from it. Off saves a little battery while it sleeps."
                checked: PowerSwitches.usbOn
                busy: PowerSwitches.writing === "usb"
                colour: Colours.hazard
                onToggled: c => PowerSwitches.setUsb(c)
            }
            Switch {
                id: autoSaver

                objectName: "switchSaver"
                visible: root.hasBattery
                title: "AUTO SAVER"
                tip: "Power saver when the charger comes out, and the mode it had before back when the charger goes in. A mode picked by hand on battery is kept."
                checked: PowerMode.autoSaver
                colour: Colours.uranium
                onToggled: c => PowerMode.setAutoSaver(c)
            }
            Switch {
                id: turbo

                objectName: "switchTurbo"
                visible: PowerSwitches.hasTurbo
                title: "TURBO"
                tip: "Lets the processor run past its base clock when there is work for it. Off runs cooler, quieter and longer on battery, and slower under load."
                checked: PowerSwitches.turboOn
                busy: PowerSwitches.writing === "turbo"
                colour: Colours.coolant
                onToggled: c => PowerSwitches.setTurbo(c)
            }
            Switch {
                id: conserve

                objectName: "switchConservation"
                visible: root.hasBattery && ChargeLimit.kind === "conservation"
                title: "CONSERVATION"
                tip: "Stops charging short of full (about 60 to 80 %, as the firmware has it), which keeps the cells young on a laptop that lives plugged in. Off charges to full."
                checked: ChargeLimit.conserving
                colour: Colours.ion
                onToggled: c => ChargeLimit.setConservation(c)
            }
        }
        Txt {
            objectName: "switchNote"
            visible: text !== ""
            Layout.fillWidth: true
            text: {
                if (PowerSwitches.error)
                    return PowerSwitches.error;
                const want = [];
                if (PowerSwitches.hasUsb && !PowerSwitches.usbWritable)
                    want.push("ALWAYS-ON USB: programs.criticality-shell.chargeLimit.enable");
                if (PowerSwitches.hasTurbo && !PowerSwitches.turboWritable)
                    want.push("TURBO: programs.criticality-shell.turbo.enable");
                return want.length ? "READ-ONLY. THE NIXOS MODULE LETS THE SHELL SET THEM: " + want.join(" · ") : "";
            }
            label: true
            color: PowerSwitches.error ? Colours.accent : Colours.engraving
            font.pixelSize: Tokens.font.tiny - 1
            wrapMode: Text.WordWrap
        }
        ColumnLayout {
            visible: root.hasBattery && ChargeLimit.kind === "threshold"
            Layout.fillWidth: true
            spacing: Tokens.s(4)

            Txt {
                text: "CHARGE LIMIT · STOPS AT " + ChargeLimit.threshold + "%"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.s(6)

                Repeater {
                    model: [60, 80, 90, 100]

                    Key {
                        required property int modelData

                        Layout.fillWidth: true
                        height: Tokens.s(28)
                        text: modelData + "%"
                        lit: ChargeLimit.threshold === modelData
                        lamp: Colours.uranium
                        onClicked: ChargeLimit.setThreshold(modelData)
                    }
                }
            }
        }
        Txt {
            visible: root.hasBattery && ChargeLimit.available && (!ChargeLimit.writable || ChargeLimit.error !== "")
            Layout.fillWidth: true
            text: ChargeLimit.error || "READ-ONLY: THE NIXOS MODULE'S programs.criticality-shell.chargeLimit.enable LETS THE SHELL SET IT"
            label: true
            color: ChargeLimit.error ? Colours.accent : Colours.engraving
            font.pixelSize: Tokens.font.tiny - 1
            wrapMode: Text.WordWrap
        }

        // ---- the charge history ---------------------------------------------
        ColumnLayout {
            visible: root.hasBattery && ChargeLimit.history.length > 1
            Layout.fillWidth: true
            spacing: Tokens.s(4)

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.s(4)

                Txt {
                    Layout.fillWidth: true
                    text: "CHARGE HISTORY"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Repeater {
                    model: [[6, "6H"], [24, "24H"], [168, "7D"]]

                    Key {
                        required property var modelData

                        width: Tokens.s(40)
                        height: Tokens.s(20)
                        cut: Tokens.s(3)
                        text: modelData[1]
                        fontSize: Tokens.font.tiny
                        lit: ChargeLimit.span === modelData[0]
                        lamp: Colours.coolant
                        onClicked: ChargeLimit.span = modelData[0]
                    }
                }
            }
            StripChart {
                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.s(56)
                capacity: ChargeLimit.points
                lo: 0
                hi: 100
                samples: ChargeLimit.history
                filled: true
                color: Colours.lit(Colours.coolant)
                penColor: Colours.lit(Colours.coolant)
                gridColor: Colours.displayGrid
                backgroundColor: Colours.display
                borderColor: Colours.displayEdge
                gridRows: 4
                gridColumns: ChargeLimit.span === 168 ? 7 : ChargeLimit.span === 24 ? 4 : 6
                nominal: ChargeLimit.kind === "threshold" ? ChargeLimit.threshold : NaN
                nominalColor: Colours.alpha(Colours.uranium, 0.5)
            }
            Txt {
                Layout.fillWidth: true
                text: (ChargeLimit.span === 168 ? "7 DAYS AGO" : ChargeLimit.span + " H AGO") + " → NOW · UPOWER'S RECORD"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny - 1
                horizontalAlignment: Text.AlignRight
            }
        }

        // the grid connection: the charger's contract with the port, where
        // the port says (services/Charger.qml). What it offers, not what
        // flows.
        GridLayout {
            visible: Charger.known
            Layout.fillWidth: true
            columns: 3
            columnSpacing: Tokens.s(10)

            Stat {
                label: "GRID INPUT"
                value: Charger.kind
            }
            Stat {
                label: "RATED"
                value: Charger.watts > 0 ? Charger.watts.toFixed(Charger.watts < 100 ? 1 : 0).replace(/\.0$/, "") + " W" : "NOT GIVEN"
            }
            Stat {
                label: "CONTRACT"
                value: [Charger.volts > 0 ? Charger.volts.toFixed(1).replace(/\.0$/, "") + " V" : "", Charger.amps > 0 ? Charger.amps.toFixed(2).replace(/\.?0+$/, "") + " A" : ""].filter(s => s).join(" · ") || "—"
            }
        }

        Divider {
            visible: root.hasBattery
            Layout.fillWidth: true
        }

        // ---- the generator: what the machine draws -------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.s(12)

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.s(6)

                Txt {
                    text: "GROSS OUTPUT"
                    label: true
                    font.pixelSize: Tokens.font.tiny
                }
                Display {
                    padX: Tokens.s(10)
                    padY: Tokens.s(7)

                    Row {
                        spacing: Tokens.s(6)

                        // a fixed field, so the figures don't shift as
                        // they change: "  8.4", " 23.1", "117.0"
                        SevenSegment {
                            height: Tokens.s(40)
                            width: implicitWidth
                            text: Alarms.lampTest ? "888.8" : Generator.reading ? Generator.watts.toFixed(1).padStart(5, " ") : "  -.-"
                            color: Colours.lit(root.outputTone)
                            glow: Tokens.sf(8)
                        }
                        Txt {
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 2
                            text: "MWe"
                            color: Colours.displayText
                            font.pixelSize: Tokens.font.small
                            font.weight: Font.Bold
                        }
                    }
                }
                Txt {
                    Layout.fillWidth: true
                    text: Generator.sourceName
                    label: true
                    color: Generator.reading ? Colours.label : Colours.hazard
                    font.pixelSize: Tokens.font.tiny - 1
                    font.letterSpacing: 1
                    elide: Text.ElideRight
                }
            }

            Item {
                implicitWidth: Tokens.s(112)
                implicitHeight: Tokens.s(110)

                ArcGauge {
                    id: dial

                    property real shown: Generator.watts

                    width: Tokens.s(112)
                    height: Tokens.s(96)
                    value: shown
                    to: Generator.scale
                    // no limit to mark: the scale follows the peak
                    warn: Generator.scale * 2
                    color: Colours.uranium
                    warnColor: Colours.hazard
                    trackColor: Colours.surface1
                    tickColor: Colours.overlay0
                    needleColor: Colours.bright
                    hubColor: Colours.accent
                    lineWidth: Tokens.s(4)

                    Behavior on shown {
                        Anim {
                            duration: 900
                        }
                    }
                }
                Txt {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: dial.height - 2
                    text: "0 – " + Generator.scale + " W"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny - 1
                    font.letterSpacing: 0.5
                }
            }
        }

        // nothing to read on mains: say so
        Txt {
            visible: !Generator.reading
            Layout.fillWidth: true
            text: root.hasBattery ? "On the grid the wattmeter has nothing to read: the battery meters the plant only while it discharges." : "No wattmeter this machine will let the shell read."
            color: Colours.label
            font.pixelSize: Tokens.font.tiny
            wrapMode: Text.WordWrap
        }

        StripChart {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.s(56)
            capacity: Generator.traceCapacity
            lo: 0
            hi: Generator.scale
            samples: Generator.trace
            filled: true
            color: Colours.lit(Colours.uranium)
            penColor: Colours.lit(Colours.hazard)
            gridColor: Colours.displayGrid
            backgroundColor: Colours.display
            borderColor: Colours.displayEdge
            gridRows: 3
            nominal: Generator.mean
            nominalColor: Colours.alpha(Colours.displayText, 0.35)
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 3
            columnSpacing: Tokens.s(10)

            Stat {
                label: "PEAK"
                value: Generator.metered > 0 ? Generator.peak.toFixed(1) + " W" : "—"
            }
            Stat {
                label: "MEAN"
                value: Generator.metered > 0 ? Generator.mean.toFixed(1) + " W" : "—"
            }
            Stat {
                label: "GENERATED"
                value: Generator.metered > 0 ? (Generator.energy < 10 ? Generator.energy.toFixed(2) : Generator.energy.toFixed(1)) + " Wh" : "—"
            }
        }

        // the parts that meter themselves (RAPL zones, a GPU)
        ColumnLayout {
            visible: Generator.meter.parts.length > 0
            Layout.fillWidth: true
            spacing: Tokens.s(4)

            Repeater {
                model: Generator.meter.parts

                RowLayout {
                    id: partRow

                    required property var modelData

                    Layout.fillWidth: true
                    spacing: Tokens.s(8)

                    Txt {
                        Layout.preferredWidth: Tokens.s(86)
                        text: partRow.modelData.name
                        label: true
                        font.pixelSize: Tokens.font.tiny
                        font.letterSpacing: 1
                        elide: Text.ElideRight
                    }
                    RodBar {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Tokens.s(6)
                        cells: 24
                        value: partRow.modelData.watts / Generator.scale
                        colour: Colours.uranium
                    }
                    Txt {
                        Layout.preferredWidth: Tokens.s(52)
                        horizontalAlignment: Text.AlignRight
                        text: partRow.modelData.watts.toFixed(1) + " W"
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }
        }

        Divider {
            Layout.fillWidth: true
        }

        Txt {
            text: "LOAD DISPATCH"
            label: true
            font.pixelSize: Tokens.font.tiny
        }

        RowLayout {
            id: modes

            // the keys stay one width: the widest legend's, for each shown
            readonly property int shown: peaking.visible ? 3 : 2
            readonly property real need: Math.max(saver.need, balanced.need, peaking.need) * shown + spacing * (shown - 1)

            Layout.fillWidth: true
            spacing: Tokens.s(6)

            Mode {
                id: saver

                profile: PowerProfile.PowerSaver
                text: "BASE LOAD"
                detail: "SAVER"
                colour: Colours.uranium
            }
            Mode {
                id: balanced

                profile: PowerProfile.Balanced
                text: "LOAD FOLLOW"
                detail: "BALANCED"
                colour: Colours.coolant
            }
            Mode {
                id: peaking

                visible: PowerProfiles.hasPerformanceProfile
                profile: PowerProfile.Performance
                text: "PEAKING"
                detail: "BOOST"
                colour: Colours.hazard
            }
        }
    }

    component Stat: Column {
        property string label
        property string value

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
            font.pixelSize: Tokens.font.small
        }
    }

    component Mode: Item {
        id: mode

        property int profile
        property string text
        property string detail
        property color colour
        readonly property bool active: PowerMode.shown === profile
        // its legend, clear of the border
        readonly property real need: legend.implicitWidth + Tokens.s(8) * 2

        Layout.fillWidth: true
        implicitHeight: Tokens.s(42)

        Rectangle {
            anchors.fill: parent
            color: mode.active ? Colours.lampFill(mode.colour) : modeMouse.containsMouse ? Colours.plateRaised : Colours.crust
            border.color: mode.active ? mode.colour : Colours.edgeStrong
            border.width: 1
        }
        Column {
            id: legend

            anchors.centerIn: parent
            spacing: Tokens.s(3)

            Txt {
                anchors.horizontalCenter: parent.horizontalCenter
                text: mode.text
                label: true
                color: mode.active ? mode.colour : Colours.label
                font.pixelSize: Tokens.font.tiny
                font.weight: Font.Bold
                font.letterSpacing: 1
            }
            Txt {
                anchors.horizontalCenter: parent.horizontalCenter
                text: mode.detail
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny - 2
                font.letterSpacing: 1
            }
        }
        MouseArea {
            id: modeMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: PowerMode.choose(mode.profile)
        }
    }

    // a switch of the row: its name on a label plate over the lever, what
    // it does on hover
    component Switch: ColumnLayout {
        id: sw

        property string title
        property string tip
        property bool checked
        property bool busy
        property color colour
        // how high its name is, wrapped
        readonly property real writing: plate.writing

        signal toggled(bool checked)

        // what its lever and the longest word of its name need
        readonly property real least: Math.max(lever.implicitWidth, Math.ceil(word.advanceWidth) + plate.margin * 2 + Tokens.s(2))

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.minimumWidth: switches.each
        Layout.alignment: Qt.AlignBottom
        spacing: Tokens.s(6)

        HoverHandler {
            id: hover
        }

        TextMetrics {
            id: word

            font: heading.font
            text: sw.title.split(" ").reduce((a, w) => w.length > a.length ? w : a, "")
        }
        // an engraved plate, a rivet at each end, lit while the switch is on
        Rectangle {
            id: plate

            property alias text: heading.text
            readonly property real writing: heading.implicitHeight
            // the rivets' room at the sides
            readonly property real margin: Tokens.s(8)

            objectName: "switchPlate"
            Layout.fillWidth: true
            implicitHeight: switches.plateHeight
            radius: 2
            color: sw.checked ? Colours.lampFill(sw.colour) : Colours.crust
            border.width: 1
            border.color: sw.checked ? Colours.alpha(sw.colour, 0.7) : Colours.edgeStrong

            Repeater {
                model: [Tokens.s(3), plate.width - Tokens.s(3) - 2]

                Rectangle {
                    required property real modelData

                    x: modelData
                    y: Math.round((plate.height - height) / 2)
                    width: 2
                    height: 2
                    radius: 1
                    color: sw.checked ? sw.colour : Colours.engraving
                }
            }
            Txt {
                id: heading

                anchors.centerIn: parent
                width: parent.width - plate.margin * 2
                text: sw.title
                label: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: sw.checked ? sw.colour : Colours.label
                font.pixelSize: Tokens.font.tiny - 2
                font.letterSpacing: 0.5
            }
        }
        LeverSwitch {
            id: lever

            Layout.alignment: Qt.AlignHCenter
            bare: true
            checked: sw.checked
            busy: sw.busy
            colour: sw.colour
            plateColour: sw.colour
            onToggled: c => sw.toggled(c)
        }
        SetTip {
            want: sw.tip !== ""
            source: hover
            text: sw.tip
        }
    }
}
