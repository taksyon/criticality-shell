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
//   CAPS / NUM   lit amber / teal while on (from the keyboard LEDs)
//   audio, mic   lit red / amber when muted; click mutes, wheel sets volume
//   network      lit red when disconnected
//   bluetooth    teal when a device is connected
//   battery      a vertical rod; flashes red when low and discharging
Item {
    id: root

    required property Item popouts
    readonly property string popoutName: ""
    // Which lamps are fitted. `shown` must come from these and not from the
    // lamps' `visible`: an item inside a hidden one reads as not visible, so
    // once the whole block was hidden (every lamp off while services were
    // still starting) it could never show again.
    readonly property bool capsOn: Config.bar.status.lockKeys && locks.capsLock
    readonly property bool numOn: Config.bar.status.lockKeys && locks.numLock
    readonly property bool kbOn: Config.bar.status.kbLayout && Hypr.kbLayout.length > 0
    readonly property bool audioOn: Config.bar.status.audio && Audio.ready
    readonly property bool micOn: Config.bar.status.microphone && !!Audio.source?.ready
    readonly property bool netOn: Config.bar.status.network && Network.devices.length > 0
    readonly property bool btOn: Config.bar.status.bluetooth && !!Bluetooth.defaultAdapter
    readonly property bool batteryOn: Config.bar.status.battery && UPower.displayDevice.isLaptopBattery
    readonly property bool shown: capsOn || numOn || kbOn || audioOn || micOn || netOn || btOn || batteryOn

    function anchorFor(name: string): Item {
        return ({ audio: audioLamp, network: netLamp, bluetooth: btLamp, battery: battery, kblayout: kbLamp })[name] ?? null;
    }

    implicitWidth: Tokens.bar.inner
    implicitHeight: column.implicitHeight + 10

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

        anchors.horizontalCenter: parent.horizontalCenter
        y: 5
        spacing: 3

        Lamp {
            visible: root.capsOn
            text: "CAPS"
            lit: true
            lampColour: Colours.hazard
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen("", null)
        }
        Lamp {
            visible: root.numOn
            text: "NUM"
            lit: true
            lampColour: Colours.coolant
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen("", null)
        }
        Lamp {
            id: kbLamp

            visible: root.kbOn
            text: Hypr.kbLayout
            colour: Colours.label
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen("kblayout", kbLamp)
        }
        Lamp {
            id: audioLamp

            visible: root.audioOn
            icon: Audio.volumeIcon(Audio.volume, Audio.muted)
            lit: Audio.muted
            lampColour: Colours.accent
            onClicked: Audio.toggleMute()
            onWheel: w => {
                if (!Config.bar.scroll.volume)
                    return;
                if (w.angleDelta.y > 0)
                    Audio.increment();
                else if (w.angleDelta.y < 0)
                    Audio.decrement();
            }
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen("audio", audioLamp)
        }
        Lamp {
            id: micLamp

            visible: root.micOn
            icon: Audio.sourceMuted ? "mic_off" : "mic"
            lit: Audio.sourceMuted
            lampColour: Colours.hazard
            onClicked: Audio.toggleSourceMute()
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen("audio", micLamp)
        }
        Lamp {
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
            id: btLamp

            readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter
            readonly property bool anyConnected: Bluetooth.devices.values.some(d => d.connected)

            visible: root.btOn
            icon: !adapter?.enabled ? "bluetooth_disabled" : anyConnected ? "bluetooth_connected" : "bluetooth"
            colour: !adapter?.enabled ? Colours.engraving : anyConnected ? Colours.coolant : Colours.label
            onClicked: if (adapter)
                adapter.enabled = !adapter.enabled
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen("bluetooth", btLamp)
        }
        BatteryRod {
            id: battery

            visible: root.batteryOn
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen("battery", battery)
        }
    }
}
