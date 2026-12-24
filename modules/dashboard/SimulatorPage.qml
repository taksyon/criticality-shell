// modules/dashboard/SimulatorPage.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.simulator

// SIMULATOR: the training simulator (services/Simulator.qml). Hold k-eff at
// one with the rod bank and the coolant pump while faults come in; the
// score is the time held in the band (k-eff within 0.002, power 80-120 %,
// core under 330 °C), and the best is kept. Over-temperature, over-power
// or a short period trips the reactor and ends the run, as does SCRAM.
//
// Its alarms are its own: a small annunciator on the page and the horn
// sound, never the shell's real annunciator. The model only steps while
// this page is in view.
Item {
    id: root

    property bool live: false
    readonly property real inner: width - Tokens.s(14) * 2
    readonly property bool running: Simulator.phase === "run"

    // the windows: [legend, lit, colour]
    readonly property var windows: [
        ["PUMP TRIP", Simulator.has("PUMP TRIP"), Colours.accent],
        ["ROD STUCK", Simulator.has("ROD STUCK"), Colours.hazard],
        ["FEEDWATER LOSS", Simulator.has("FEEDWATER LOSS"), Colours.hazard],
        ["SENSOR DRIFT", Simulator.has("SENSOR DRIFT"), Colours.hazard],
        ["HIGH CORE TEMP", Simulator.highTemp, Colours.accent],
        ["HIGH FLUX", Simulator.highFlux, Colours.accent],
        ["SHORT PERIOD", Simulator.shortPeriod, Colours.hazard],
        ["LOW FLOW", Simulator.lowFlow, Colours.hazard],
        ["IN BAND", Simulator.inBand && root.running, Colours.coolant],
        ["REACTOR TRIP", Simulator.phase === "tripped", Colours.accent]
    ]
    // (re-read as the faults change: `has` alone isn't a binding on them)
    readonly property var faults: Simulator.faults

    implicitHeight: panel.implicitHeight

    // one count per screen's page that shows it, so one page leaving
    // doesn't stop another's run
    onLiveChanged: Simulator.viewers += live ? 1 : -1
    Component.onCompleted: if (live)
        Simulator.viewers++
    Component.onDestruction: if (live)
        Simulator.viewers--

    function fmt(s: real): string {
        const m = Math.floor(s / 60);
        const r = Math.floor(s % 60);
        return m + ":" + (r < 10 ? "0" : "") + r;
    }

    // the windows' blink, only while one is lit and not acknowledged
    Timer {
        id: blink

        property bool phase: true

        interval: 400
        repeat: true
        running: root.live && wins.unacked
        onTriggered: phase = !phase
        onRunningChanged: if (!running)
            phase = true
    }

    Panel {
        id: panel

        width: root.width
        title: "Training Simulator"
        tag: root.running ? "RUN  //  " + root.fmt(Simulator.elapsed) : Simulator.phase === "tripped" ? "TRIPPED  //  " + Simulator.tripCause : "STANDBY"
        accent: Colours.ion

        Column {
            width: root.inner
            spacing: Tokens.s(14)

            Row {
                spacing: Tokens.s(18)

                // ---- the rod bank: a vertical track, demand set by
                // dragging, the bank's real place under it
                Column {
                    spacing: Tokens.s(6)

                    Txt {
                        text: "RODS"
                        label: true
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                    Row {
                        spacing: Tokens.s(6)
                        anchors.horizontalCenter: parent.horizontalCenter

                        RodBar {
                            width: Tokens.s(22)
                            height: Tokens.s(200)
                            vertical: true
                            cells: 20
                            interactive: root.running
                            detents: true
                            step: 0.02
                            marker: true
                            value: Simulator.rodDemand
                            colour: Colours.hazard
                            onMoved: v => Simulator.rodDemand = Math.max(0, Math.min(1, v))
                        }
                        RodBar {
                            width: Tokens.s(8)
                            height: Tokens.s(200)
                            vertical: true
                            cells: 20
                            value: Simulator.rods
                            colour: Simulator.has("ROD STUCK") ? Colours.accent : Colours.label
                        }
                    }
                    Txt {
                        text: Math.round(Simulator.rods * 100) + "% OUT"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                }

                // ---- the gauges, with the pump under them
                Column {
                    spacing: Tokens.s(10)

                    Row {
                        spacing: Tokens.s(8)

                        Dial {
                            // 0.99 .. 1.01 across the face, 1 at the middle
                            value: (Simulator.keff - 0.99) * 5000
                            readout: Simulator.keff.toFixed(4)
                            label: "K-EFF"
                            colour: Simulator.inBand ? Colours.coolant : Colours.hazard
                            dim: !root.running
                        }
                        Dial {
                            value: Simulator.n * 100
                            to: 160
                            warn: 125
                            readout: Math.round(Simulator.n * 100)
                            unit: "%"
                            label: "POWER"
                            colour: Simulator.highFlux ? Colours.accent : Colours.coolant
                            dim: !root.running
                        }
                        Dial {
                            value: Simulator.tempShown - 250
                            to: 130
                            warn: 85
                            readout: Math.round(Simulator.tempShown)
                            unit: "°C"
                            label: "CORE TEMP"
                            colour: Simulator.highTemp ? Colours.accent : Colours.coolant
                            dim: !root.running
                        }
                        Dial {
                            // shortest at the right: 1/period, clamped
                            value: Simulator.period > 0 && isFinite(Simulator.period) ? Math.min(100, 400 / Simulator.period) : 0
                            warn: 400 / 12
                            readout: !isFinite(Simulator.period) || Math.abs(Simulator.period) > 999 ? "∞" : Math.round(Simulator.period)
                            unit: "s"
                            label: "PERIOD"
                            colour: Simulator.shortPeriod ? Colours.hazard : Colours.coolant
                            dim: !root.running
                        }
                    }

                    Row {
                        spacing: Tokens.s(10)

                        Txt {
                            text: "PUMP"
                            label: true
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        RodBar {
                            width: Tokens.s(300)
                            height: Tokens.s(14)
                            interactive: root.running
                            detents: true
                            step: 0.02
                            marker: true
                            value: Simulator.pumpDemand
                            onMoved: v => Simulator.pumpDemand = Math.max(0, Math.min(1, v))
                        }
                        Txt {
                            text: "FLOW " + Math.round(Simulator.flow * 100) + "%"
                            label: true
                            color: Simulator.lowFlow ? Colours.hazard : Colours.label
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    Row {
                        spacing: Tokens.s(18)

                        Txt {
                            text: "HELD " + root.fmt(Simulator.score)
                            color: Colours.bright
                        }
                        Txt {
                            text: "BEST " + root.fmt(Simulator.best)
                            color: Colours.label
                        }
                    }
                }
            }

            // ---- the annunciator and the keys
            Row {
                spacing: Tokens.s(14)

                Grid {
                    id: wins

                    property bool unacked: false

                    function check(): void {
                        let any = false;
                        for (let i = 0; i < rep.count; i++) {
                            const w = rep.itemAt(i);
                            if (w && w.on && !w.acked)
                                any = true;
                        }
                        unacked = any;
                    }

                    columns: 5
                    spacing: Tokens.s(6)

                    Repeater {
                        id: rep

                        model: root.windows

                        SimWindow {
                            required property var modelData

                            // the five across share what the keys leave
                            width: Math.min(implicitWidth, Math.floor((root.inner - Tokens.s(14) - simKeys.width - wins.spacing * (wins.columns - 1)) / wins.columns))

                            text: modelData[0]
                            on: modelData[1]
                            colour: modelData[2]
                            flash: blink.phase
                            onOnChanged: wins.check()
                            onAckedChanged: wins.check()
                        }
                    }
                }

                Grid {
                    id: simKeys

                    // the four keys share one width: the widest legend's
                    readonly property real keyWidth: Math.max(Tokens.s(78), ...Array.from(children).map(c => c.implicitWidth ?? 0))

                    columns: 2
                    spacing: Tokens.s(6)

                    Key {
                        width: simKeys.keyWidth
                        text: root.running ? "SCRAM" : "START"
                        lamp: root.running ? Colours.accent : Colours.coolant
                        led: true
                        lit: root.running
                        onClicked: {
                            if (root.running) {
                                Sounds.play("rod-scram");
                                Simulator.scram("MANUAL SCRAM");
                            } else {
                                Sounds.play("power-on");
                                Simulator.start();
                            }
                        }
                    }
                    Key {
                        width: simKeys.keyWidth
                        text: "ACK"
                        onClicked: {
                            Sounds.play("ack");
                            for (let i = 0; i < rep.count; i++) {
                                const w = rep.itemAt(i);
                                if (w && w.on)
                                    w.acked = true;
                            }
                        }
                    }
                    Key {
                        width: simKeys.keyWidth
                        text: "PUMP RST"
                        enabled: root.running && root.faults["PUMP TRIP"] !== undefined
                        onClicked: {
                            Sounds.play("reset");
                            Simulator.reset("PUMP TRIP");
                        }
                    }
                    Key {
                        width: simKeys.keyWidth
                        text: "RECAL"
                        enabled: root.running && root.faults["SENSOR DRIFT"] !== undefined
                        onClicked: {
                            Sounds.play("reset");
                            Simulator.reset("SENSOR DRIFT");
                        }
                    }
                }
            }
        }
    }
}
