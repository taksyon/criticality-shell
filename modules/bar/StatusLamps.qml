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
    readonly property bool shown: column.visibleChildren.length > 0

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
            visible: Config.bar.status.lockKeys && locks.capsLock
            text: "CAPS"
            lit: true
            lampColour: Colours.hazard
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen("", null)
        }
        Lamp {
            visible: Config.bar.status.lockKeys && locks.numLock
            text: "NUM"
            lit: true
            lampColour: Colours.coolant
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen("", null)
        }
        Lamp {
            id: kbLamp

            visible: Config.bar.status.kbLayout && Hypr.kbLayout.length > 0
            text: Hypr.kbLayout
            colour: Colours.label
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen("kblayout", kbLamp)
        }
        Lamp {
            id: audioLamp

            visible: Config.bar.status.audio && Audio.ready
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

            visible: Config.bar.status.microphone && !!Audio.source?.ready
            icon: Audio.sourceMuted ? "mic_off" : "mic"
            lit: Audio.sourceMuted
            lampColour: Colours.hazard
            onClicked: Audio.toggleSourceMute()
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen("audio", micLamp)
        }
        Lamp {
            id: netLamp

            visible: Config.bar.status.network && Network.devices.length > 0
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

            visible: Config.bar.status.bluetooth && !!adapter
            icon: !adapter?.enabled ? "bluetooth_disabled" : anyConnected ? "bluetooth_connected" : "bluetooth"
            colour: !adapter?.enabled ? Colours.engraving : anyConnected ? Colours.coolant : Colours.label
            onClicked: if (adapter)
                adapter.enabled = !adapter.enabled
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen("bluetooth", btLamp)
        }
        BatteryRod {
            id: battery

            visible: Config.bar.status.battery && UPower.displayDevice.isLaptopBattery
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen("battery", battery)
        }
    }
}
