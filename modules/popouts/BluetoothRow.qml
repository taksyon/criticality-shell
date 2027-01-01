// modules/popouts/BluetoothRow.qml
import QtQuick
import qs.services
import qs.components

// A device's row on the Bluetooth panel: what it is, its name, its state,
// and at the right a connected one's battery in percent where it reports
// one (Radios.battery). The charge is amber when low and in the alarm colour
// when nearly out; with none reported the row ends bare.
ListRow {
    id: root

    // a BluetoothDevice (or, in the rig, a plain object shaped like one)
    required property var device
    readonly property string kind: device?.icon ?? ""
    // 0 to 100, -1 unknown
    readonly property int charge: Radios.battery(device)

    icon: kind.includes("headset") || kind.includes("audio") ? "headphones" : kind.includes("phone") ? "smartphone" : kind.includes("input") ? "keyboard" : "bluetooth"
    text: device?.name || (device?.address ?? "")
    detail: device?.connected ? "CONNECTED" : device?.pairing ? "PAIRING" : device?.paired ? "PAIRED" : "AVAILABLE"
    trailing: charge < 0 ? "" : charge + "%"
    trailingIcon: Radios.batteryIcon(charge)
    // with no charge the busy dots keep the row's own colour
    trailingColour: charge < 0 ? (active ? accent : Colours.engraving) : charge <= Radios.batteryOut ? Colours.accent : charge <= Radios.batteryLow ? Colours.hazard : Colours.blue
    active: !!device?.connected
    accent: Colours.blue
}
