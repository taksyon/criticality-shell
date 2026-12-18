pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Services.UPower
import Criticality
import qs.config
import qs.services
import qs.components

// The annunciator: one window per status, dark when normal and lit when
// something needs a look. Hover a lamp for its panel.
//   alarms       the master alarm: flashes while an alarm on the annunciator
//                board waits to be acknowledged (red, or amber for a
//                warning), steady amber while acknowledged ones stand.
//                Click pins the board, right-click acknowledges
//   CAPS / NUM   lit amber / teal while on (from the keyboard LEDs)
//   layer        lit teal with the name of Hyprland's submap while one is
//                in force (a key layer locked on); click lets go of it
//   audio        one lamp for output and mic: lit red when the output is
//                muted, amber with a mic-off mark when only the mic is.
//                Click mutes the output, right- or middle-click the mic,
//                wheel sets the volume
//   network      lit red when disconnected
//   vpn          shown while NetworkManager has a VPN profile: lit teal
//                while one is up, flashing red when one dropped (see
//                services/Network.qml). Hover for the network panel
//   bluetooth    teal when a device is connected
//   updates      NixOS: lit amber while a rebuild (or a restart for a new
//                kernel) is pending. Hover for the flake's inputs and the
//                rebuild key; click pins it, right-click checks again
//   drives       a removable drive is in: lit teal while one is mounted.
//                Hover for cask handling (mount, unmount, eject); click
//                pins it
//   scripts'     lamps scripts light (services/Lamps.qml, `ipc call lamps
//                set`): teal, green, amber or a flashing red by level.
//                Hover for every one with what it says; right-click puts
//                one out
//   battery      a vertical rod; flashes red when low and discharging
//   notifications  lit amber while some wait unread, flashing red for a
//                critical one; a struck-out bell while silenced. Hover
//                for the latest few, click for the event log (the hover
//                panel goes), right-click to silence
Item {
    id: root

    required property Item popouts
    readonly property string popoutName: ""
    // Which lamps are fitted. `shown` must come from these and not from the
    // lamps' `visible`: an item inside a hidden one reads as not visible, so
    // once the whole block was hidden (every lamp off while services were
    // still starting) it could never show again.
    readonly property bool alarmsOn: Config.bar.status.alarms && Config.alarms.enabled
    readonly property bool capsOn: Config.bar.status.lockKeys && locks.capsLock
    readonly property bool numOn: Config.bar.status.lockKeys && locks.numLock
    readonly property bool layerOn: Config.bar.status.submap && Hypr.submap.length > 0
    readonly property bool kbOn: Config.bar.status.kbLayout && Hypr.kbLayout.length > 0
    readonly property bool audioOn: Config.bar.status.audio && Audio.ready
    readonly property bool micOn: Config.bar.status.microphone && !!Audio.source?.ready
    readonly property bool micMuted: micOn && Audio.sourceMuted
    readonly property bool netOn: Config.bar.status.network && Network.devices.length > 0
    readonly property bool vpnOn: Config.bar.status.vpn && Network.vpns.length > 0
    readonly property bool btOn: Config.bar.status.bluetooth && !!Bluetooth.defaultAdapter
    readonly property bool batteryOn: Config.bar.status.battery && UPower.displayDevice.isLaptopBattery
    readonly property bool notifsOn: Config.bar.status.notifications && Notifs.serving
    readonly property bool updatesOn: Config.bar.status.updates && Updates.available
    readonly property bool drivesOn: Config.bar.status.drives && Drives.enabled && Drives.drives.length > 0
    readonly property bool lampsOn: Config.bar.status.lamps && Lamps.lamps.length > 0
    readonly property bool shown: alarmsOn || capsOn || numOn || layerOn || kbOn || audioOn || micOn || netOn || vpnOn || btOn || batteryOn || notifsOn || updatesOn || drivesOn || lampsOn

    function anchorFor(name: string): Item {
        return ({ alarms: alarmLamp, notifs: notifLamp, audio: audioLamp, network: netLamp, vpn: vpnLamp, bluetooth: btLamp, battery: battery, kblayout: kbLamp, updates: updLamp, drives: drivesLamp, lamps: scriptLamps.itemAt(0) })[name] ?? null;
    }

    // A wide bar (bar.width) holds the lamps two abreast, each half the
    // width, once a half is as wide as a lamp on the usual bar; the battery
    // rod still runs the full width under them.
    readonly property int columns: (Tokens.bar.inner - Tokens.s(3) * 3) / 2 >= Tokens.s(34) ? 2 : 1
    readonly property real lampWidth: columns === 2 ? (Tokens.bar.inner - Tokens.s(3) * 3) / 2 : Tokens.bar.inner - Tokens.s(3) * 2
    // any lamp at all over the rod (the grid of none is left out, gap and all)
    readonly property bool anyLamp: alarmsOn || capsOn || numOn || layerOn || kbOn || audioOn || micOn || netOn || btOn || notifsOn || updatesOn || drivesOn || lampsOn

    implicitWidth: Tokens.bar.inner
    implicitHeight: column.implicitHeight + Tokens.s(5) * 2

    Behavior on implicitHeight {
        Anim { duration: Tokens.anim.fast }
    }

    LockKeys {
        id: locks
    }

    Plate {
        anchors.fill: parent
    }

    Column {
        id: column

        // held by its foot: when a lamp is fitted the block grows upward
        // (the bar's slack is above it), so the lamps under the new one
        // stay where they are and the ones over it ride up
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.s(5)
        spacing: Tokens.s(3)

        Grid {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.anyLamp
            columns: root.columns
            spacing: Tokens.s(3)

            Lamp {
                implicitWidth: root.lampWidth
                id: alarmLamp

                visible: root.alarmsOn
                icon: "warning"
                iconFill: Alarms.unacked > 0 || Alarms.standing > 0 ? 1 : 0
                colour: Colours.label
                lit: Alarms.unacked > 0 || Alarms.standing > 0
                alarm: Alarms.unacked > 0
                lampColour: Alarms.unacked > 0 && Alarms.severe ? Colours.accent : Colours.hazard
                onClicked: m => {
                    if (m.button === Qt.LeftButton)
                        root.popouts.openPinned("alarms", alarmLamp);
                    else
                        Alarms.ack();
                }
                onHoveredChanged: if (hovered)
                    root.popouts.hoverOpen("alarms", alarmLamp)
            }
            Lamp {
                implicitWidth: root.lampWidth
                visible: root.capsOn
                text: "CAPS"
                lit: true
                lampColour: Colours.hazard
                onHoveredChanged: if (hovered)
                    root.popouts.hoverOpen("", null)
            }
            Lamp {
                implicitWidth: root.lampWidth
                visible: root.numOn
                text: "NUM"
                lit: true
                lampColour: Colours.coolant
                onHoveredChanged: if (hovered)
                    root.popouts.hoverOpen("", null)
            }
            Lamp {
                implicitWidth: root.lampWidth
                visible: root.layerOn
                // as much of the name as the window holds
                text: Hypr.submap.toUpperCase().slice(0, 4)
                lit: true
                lampColour: Colours.coolant
                onClicked: Hypr.leaveSubmap()
                onHoveredChanged: if (hovered)
                    root.popouts.hoverOpen("", null)
            }
            Lamp {
                implicitWidth: root.lampWidth
                id: kbLamp

                visible: root.kbOn
                text: Hypr.kbLayout
                colour: Colours.label
                onHoveredChanged: if (hovered)
                    root.popouts.hoverOpen("kblayout", kbLamp)
            }
            Lamp {
                implicitWidth: root.lampWidth
                id: audioLamp

                // with the output lamp switched off, it stands in for the mic
                readonly property bool output: root.audioOn

                visible: root.audioOn || root.micOn
                icon: output ? Audio.volumeIcon(Audio.volume, Audio.muted) : Audio.sourceMuted ? "mic_off" : "mic"
                lit: (output && Audio.muted) || root.micMuted
                lampColour: output && Audio.muted ? Colours.accent : Colours.hazard
                onClicked: m => {
                    if (m.button !== Qt.LeftButton || !output)
                        Audio.toggleSourceMute();
                    else
                        Audio.toggleMute();
                }
                onWheel: w => {
                    if (!Config.bar.scroll.volume || !output)
                        return;
                    if (w.angleDelta.y > 0)
                        Audio.increment();
                    else if (w.angleDelta.y < 0)
                        Audio.decrement();
                }
                onHoveredChanged: if (hovered)
                    root.popouts.hoverOpen("audio", audioLamp)

                // the mic is muted: a small mark in the corner
                Icon {
                    visible: audioLamp.output && root.micMuted
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 1
                    text: "mic_off"
                    size: 10
                    fill: 1
                    color: Colours.hazard
                }
            }
            Lamp {
                implicitWidth: root.lampWidth
                id: netLamp

                visible: root.netOn
                icon: Network.icon
                lit: !Network.connected
                alarm: Network.wifiEnabled && !Network.connected
                lampColour: Colours.accent
                onHoveredChanged: if (hovered)
                    root.popouts.hoverOpen("network", netLamp)
            }
            Lamp {
                implicitWidth: root.lampWidth
                id: vpnLamp

                visible: root.vpnOn
                icon: Network.vpnUp ? "vpn_lock" : "vpn_key_off"
                lit: Network.vpnUp || Network.vpnDropped
                alarm: Network.vpnDropped
                lampColour: Network.vpnDropped ? Colours.accent : Colours.coolant
                onHoveredChanged: if (hovered)
                    root.popouts.hoverOpen("network", vpnLamp)
            }
            Lamp {
                implicitWidth: root.lampWidth
                id: btLamp

                readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter
                readonly property bool anyConnected: Bluetooth.devices.values.some(d => d.connected)

                visible: root.btOn
                icon: !adapter?.enabled ? "bluetooth_disabled" : anyConnected ? "bluetooth_connected" : "bluetooth"
                colour: !adapter?.enabled ? Colours.engraving : anyConnected ? Colours.coolant : Colours.label
                onClicked: if (adapter)
                    Radios.setBluetooth(!adapter.enabled)
                onHoveredChanged: if (hovered)
                    root.popouts.hoverOpen("bluetooth", btLamp)
            }
            Lamp {
                implicitWidth: root.lampWidth
                id: notifLamp

                visible: root.notifsOn
                icon: Notifs.silenced ? "notifications_off" : Notifs.unread > 0 ? "notifications_active" : "notifications"
                iconFill: Notifs.unread > 0 ? 1 : 0
                colour: Notifs.silenced ? Colours.engraving : Colours.label
                lit: Notifs.unread > 0
                alarm: Notifs.alarm
                lampColour: Notifs.alarm ? Colours.accent : Colours.hazard
                onClicked: m => {
                    if (m.button === Qt.LeftButton) {
                        root.popouts.close();
                        ShellState.logRequested(true);
                    } else {
                        Notifs.setSilenced(!Notifs.silenced);
                    }
                }
                onHoveredChanged: if (hovered && !Notifs.logOpen)
                    root.popouts.hoverOpen("notifs", notifLamp)

                // how many, in the corner
                Txt {
                    visible: Notifs.unread > 1
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: 2
                    anchors.bottomMargin: 0
                    text: Notifs.unread > 9 ? "9+" : Notifs.unread
                    color: Colours.bright
                    font.pixelSize: Tokens.font.px(9)
                    font.weight: Font.Bold
                }
            }
            Lamp {
                implicitWidth: root.lampWidth
                id: updLamp

                visible: root.updatesOn
                icon: Updates.reboot ? "restart_alt" : "system_update_alt"
                iconFill: Updates.pending || Updates.reboot ? 1 : 0
                colour: Colours.label
                lit: Updates.pending || Updates.reboot
                lampColour: Colours.hazard
                onClicked: m => {
                    if (m.button === Qt.LeftButton)
                        root.popouts.openPinned("updates", updLamp);
                    else
                        Updates.check();
                }
                onHoveredChanged: if (hovered)
                    root.popouts.hoverOpen("updates", updLamp)
            }
            Lamp {
                implicitWidth: root.lampWidth
                id: drivesLamp

                visible: root.drivesOn
                icon: Drives.drives.some(d => d.bus === "usb") ? "usb" : "sd_card"
                iconFill: Drives.mounted > 0 ? 1 : 0
                colour: Colours.label
                lit: Drives.mounted > 0
                lampColour: Colours.coolant
                onClicked: m => {
                    if (m.button === Qt.LeftButton)
                        root.popouts.openPinned("drives", drivesLamp);
                    else
                        Drives.refresh();
                }
                onHoveredChanged: if (hovered)
                    root.popouts.hoverOpen("drives", drivesLamp)

                // how many drives, in the corner
                Txt {
                    visible: Drives.drives.length > 1
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: 2
                    text: Drives.drives.length
                    color: Colours.bright
                    font.pixelSize: Tokens.font.px(9)
                    font.weight: Font.Bold
                }
            }
            // the lamps scripts light
            Repeater {
                id: scriptLamps

                model: root.lampsOn ? Lamps.lamps : []

                Lamp {
                implicitWidth: root.lampWidth
                    id: scriptLamp

                    required property var modelData

                    icon: modelData.icon
                    iconFill: 1
                    colour: Colours.label
                    lit: true
                    alarm: modelData.level === "error"
                    lampColour: modelData.level === "error" ? Colours.accent : modelData.level === "warn" ? Colours.hazard : modelData.level === "ok" ? Colours.uranium : Colours.coolant
                    onClicked: m => {
                        if (m.button === Qt.LeftButton)
                            root.popouts.openPinned("lamps", scriptLamp);
                        else
                            Lamps.clear(modelData.key);
                    }
                    onHoveredChanged: if (hovered)
                        root.popouts.hoverOpen("lamps", scriptLamp)
                }
            }
        }
        BatteryRod {
            id: battery

            visible: root.batteryOn
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen("battery", battery)
        }
    }
}
