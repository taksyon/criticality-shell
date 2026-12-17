pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// BLUETOOTH SETTINGS: what the Bluetooth popout leaves out, in a window of
// its own. The adapters down the left, each with its power, whether other
// devices can see it and pair with it (and for how long), and its name;
// every device it knows on the right, with pairing, trust, blocking,
// wake-up and a name of your own, and forgetting it.
//
//   criticality-shell ipc call bluetooth-window toggle | open | close
FloatingWindow {
    id: win

    title: "Bluetooth settings"
    color: Colours.base
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    implicitWidth: Math.max(minimumSize.width, Math.round((screen?.width ?? Tokens.t(2160)) * share))
    implicitHeight: Math.max(minimumSize.height, Math.round((screen?.height ?? Tokens.t(1480)) * share))
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(480))

    onClosed: {
        // a scan started here doesn't outlive the window
        if (scanned && adapter?.discovering)
            adapter.discovering = false;
        ShellState.bluetoothWindowOpen = false;
    }

    readonly property var adapters: Bluetooth.adapters.values
    property string adapterPath: ""
    readonly property BluetoothAdapter adapter: adapters.find(a => a.dbusPath === adapterPath) ?? Bluetooth.defaultAdapter
    readonly property var devices: (adapter?.devices.values ?? []).slice().sort((a, b) => (b.connected - a.connected) || (b.paired - a.paired) || (a.name || a.address).localeCompare(b.name || b.address))
    property bool scanned: false
    property string forgetArmed: ""
    property bool showUnnamed: false

    function deviceIcon(icon: string): string {
        if (icon.includes("headset") || icon.includes("headphone"))
            return "headphones";
        if (icon.includes("audio"))
            return "speaker";
        if (icon.includes("phone"))
            return "smartphone";
        if (icon.includes("keyboard"))
            return "keyboard";
        if (icon.includes("mouse"))
            return "mouse";
        if (icon.includes("gaming") || icon.includes("joystick"))
            return "sports_esports";
        if (icon.includes("computer"))
            return "computer";
        if (icon.includes("input"))
            return "keyboard";
        return "bluetooth";
    }
    function stateName(d: var): string {
        if (d.pairing)
            return "PAIRING";
        if (d.state === BluetoothDeviceState.Connecting)
            return "CONNECTING";
        if (d.state === BluetoothDeviceState.Disconnecting)
            return "DISCONNECTING";
        if (d.connected)
            return "CONNECTED";
        if (d.blocked)
            return "BLOCKED";
        return d.paired ? "PAIRED" : "IN RANGE";
    }

    // the adapter's own name: BlueZ's alias, set over D-Bus
    Process {
        id: rename

        property string to
        property string path
        command: ["busctl", "--system", "set-property", "org.bluez", path, "org.bluez.Adapter1", "Alias", "s", to]
        onExited: code => {
            if (code !== 0)
                Toasts.show("Bluetooth", "Couldn't rename the adapter", "bluetooth", "warn", -1);
        }
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: win.visible = false

        // ---- header ------------------------------------------------------
        Item {
            id: header

            x: Tokens.t(20)
            y: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            height: Tokens.t(44)

            Rectangle {
                width: Tokens.t(4)
                height: parent.height
                color: win.adapter?.enabled ? Colours.blue : Colours.surface2
            }
            Column {
                x: Tokens.t(14)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(3)

                Txt {
                    text: "BLUETOOTH SETTINGS"
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    text: !win.adapter ? "NO ADAPTER" : !win.adapter.enabled ? "POWERED DOWN" : win.devices.filter(d => d.connected).length + " CONNECTED  ·  " + win.devices.filter(d => d.paired).length + " PAIRED" + (win.adapter.discovering ? "  ·  SCANNING…" : "")
                    label: true
                    color: win.adapter?.enabled ? Colours.blue : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(14)

                SetSwitch {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !!win.adapter?.enabled
                    text: "SCAN"
                    tone: Colours.blue
                    checked: !!win.adapter?.discovering
                    onToggled: {
                        win.scanned = true;
                        win.adapter.discovering = checked;
                    }
                }
                SetCheck {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Unnamed devices"
                    checked: win.showUnnamed
                    onToggled: win.showUnnamed = checked
                }
                SetButton {
                    visible: Radios.blueman
                    anchors.verticalCenter: parent.verticalCenter
                    text: "SEND FILES"
                    glyph: "send"
                    enabled: !!win.adapter?.enabled
                    onClicked: Radios.open("sendto")
                }
            }
        }

        // ---- adapters ----------------------------------------------------
        Flickable {
            id: left

            x: Tokens.t(20)
            y: header.y + header.height + Tokens.t(16)
            width: Math.round((parent.width - Tokens.t(60)) * 0.36)
            height: parent.height - y - Tokens.t(20)
            contentHeight: adCol.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            T.ScrollBar.vertical: SetScrollBar {}

            Column {
                id: adCol

                width: left.width - Tokens.t(12)
                spacing: Tokens.t(10)

                Txt {
                    text: "ADAPTERS  ·  " + win.adapters.length
                    label: true
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                }

                Repeater {
                    model: win.adapters

                    SetGroup {
                        id: ad

                        required property BluetoothAdapter modelData
                        readonly property bool chosen: win.adapter === modelData

                        width: adCol.width
                        title: modelData.adapterId.toUpperCase() + (chosen && win.adapters.length > 1 ? "  ·  SHOWN" : "")
                        tone: chosen ? Colours.blue : Colours.label

                        Column {
                            spacing: Tokens.t(8)

                            Line {
                                text: "Name"
                                SetField {
                                    width: Math.max(Tokens.t(120), ad.availableWidth - Tokens.t(150))
                                    value: ad.modelData.name
                                    onPicked: t => {
                                        rename.path = ad.modelData.dbusPath;
                                        rename.to = t;
                                        rename.running = true;
                                    }
                                }
                            }
                            Line {
                                text: "Power"
                                SetSwitch {
                                    tone: Colours.blue
                                    checked: ad.modelData.enabled
                                    onToggled: {
                                        if (ad.modelData === Bluetooth.defaultAdapter)
                                            Radios.setBluetooth(checked);
                                        else
                                            ad.modelData.enabled = checked;
                                    }
                                }
                            }
                            Line {
                                text: "Visible to others"
                                SetSwitch {
                                    tone: Colours.blue
                                    enabled: ad.modelData.enabled
                                    checked: ad.modelData.discoverable
                                    onToggled: ad.modelData.discoverable = checked
                                }
                            }
                            Line {
                                text: "…for"
                                SetSpin {
                                    min: 0
                                    max: 3600
                                    step: 30
                                    unit: "s"
                                    number: ad.modelData.discoverableTimeout
                                    onPicked: n => ad.modelData.discoverableTimeout = Math.round(n)
                                }
                            }
                            Line {
                                text: "Pairable"
                                SetSwitch {
                                    tone: Colours.blue
                                    enabled: ad.modelData.enabled
                                    checked: ad.modelData.pairable
                                    onToggled: ad.modelData.pairable = checked
                                }
                            }
                            Line {
                                text: "…for"
                                SetSpin {
                                    min: 0
                                    max: 3600
                                    step: 30
                                    unit: "s"
                                    number: ad.modelData.pairableTimeout
                                    onPicked: n => ad.modelData.pairableTimeout = Math.round(n)
                                }
                            }
                            Txt {
                                text: "0 s: for as long as it is switched on"
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                            }
                            SetButton {
                                visible: win.adapters.length > 1
                                text: ad.chosen ? "SHOWN" : "SHOW ITS DEVICES"
                                enabled: !ad.chosen
                                onClicked: win.adapterPath = ad.modelData.dbusPath
                            }
                        }
                    }
                }

                Txt {
                    visible: win.adapters.length === 0
                    text: "NO BLUETOOTH ADAPTER FOUND"
                    label: true
                    color: Colours.accent
                    font.pixelSize: Tokens.font.tiny
                }
            }

            Coast {
                target: left
            }
        }

        // ---- devices -----------------------------------------------------
        Item {
            id: right

            x: left.x + left.width + Tokens.t(20)
            y: left.y
            width: parent.width - x - Tokens.t(20)
            height: left.height

            readonly property var shown: win.devices.filter(d => win.showUnnamed || d.paired || d.connected || (d.deviceName && d.deviceName !== d.address.replace(/:/g, "-")))

            Txt {
                id: devTitle

                text: "DEVICES  ·  " + right.shown.length + (right.shown.length < win.devices.length ? " OF " + win.devices.length : "")
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }

            Flickable {
                id: devList

                y: devTitle.height + Tokens.t(8)
                width: parent.width
                height: parent.height - y
                contentHeight: devCol.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                T.ScrollBar.vertical: SetScrollBar {}

                Column {
                    id: devCol

                    width: devList.width - Tokens.t(12)
                    spacing: Tokens.t(6)

                    Repeater {
                        model: right.shown

                        Item {
                            id: dev

                            required property BluetoothDevice modelData
                            readonly property bool open: win.forgetArmed === modelData.address || expand.checked
                            readonly property bool moving: modelData.pairing || modelData.state === BluetoothDeviceState.Connecting || modelData.state === BluetoothDeviceState.Disconnecting

                            width: devCol.width
                            height: devBody.height + Tokens.t(16)

                            CutBox {
                                anchors.fill: parent
                                tr: Tokens.t(8)
                                color: Colours.plate
                                borderColor: dev.modelData.connected ? Colours.blue : Colours.edge
                            }
                            Rectangle {
                                width: Tokens.t(3)
                                height: parent.height
                                color: dev.modelData.connected ? Colours.blue : dev.modelData.paired ? Colours.surface2 : Colours.surface1
                            }

                            Column {
                                id: devBody

                                x: Tokens.t(14)
                                y: Tokens.t(8)
                                width: parent.width - Tokens.t(24)
                                spacing: Tokens.t(8)

                                Item {
                                    width: parent.width
                                    height: Tokens.t(28)

                                    Icon {
                                        id: devIcon

                                        anchors.verticalCenter: parent.verticalCenter
                                        text: win.deviceIcon(dev.modelData.icon)
                                        size: Tokens.ti(18)
                                        color: dev.modelData.connected ? Colours.blue : Colours.label
                                    }
                                    Column {
                                        x: devIcon.width + Tokens.t(10)
                                        width: parent.width - x - devActs.width - Tokens.t(10)
                                        anchors.verticalCenter: parent.verticalCenter

                                        Txt {
                                            width: parent.width
                                            elide: Text.ElideRight
                                            text: dev.modelData.name || dev.modelData.address
                                            color: Colours.text
                                            font.pixelSize: Tokens.font.small
                                            font.weight: dev.modelData.connected ? Font.Bold : Font.Normal
                                        }
                                        Txt {
                                            width: parent.width
                                            elide: Text.ElideRight
                                            text: win.stateName(dev.modelData) + "  ·  " + dev.modelData.address + (dev.modelData.batteryAvailable ? "  ·  BATTERY " + Math.round(dev.modelData.battery * 100) + "%" : "")
                                            label: true
                                            color: dev.modelData.connected ? Colours.blue : Colours.engraving
                                            font.pixelSize: Tokens.font.tiny - 1
                                        }
                                    }
                                    Row {
                                        id: devActs

                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: Tokens.t(6)

                                        SetButton {
                                            visible: !dev.modelData.paired
                                            text: dev.modelData.pairing ? "CANCEL" : "PAIR"
                                            glyph: "handshake"
                                            tone: Colours.blue
                                            enabled: win.adapter?.enabled ?? false
                                            onClicked: dev.modelData.pairing ? dev.modelData.cancelPair() : dev.modelData.pair()
                                        }
                                        SetButton {
                                            text: dev.modelData.connected ? "DISCONNECT" : "CONNECT"
                                            glyph: dev.modelData.connected ? "link_off" : "link"
                                            tone: dev.modelData.connected ? Colours.accent : Colours.blue
                                            enabled: !dev.moving && (win.adapter?.enabled ?? false) && !dev.modelData.blocked
                                            onClicked: dev.modelData.connected ? dev.modelData.disconnect() : dev.modelData.connect()
                                        }
                                        SetToolButton {
                                            id: expand

                                            checkable: true
                                            glyph: checked ? "expand_less" : "expand_more"
                                            tip: "Its settings"
                                        }
                                    }
                                }

                                // its settings
                                Column {
                                    visible: dev.open
                                    spacing: Tokens.t(8)

                                    Line {
                                        text: "Name"
                                        SetField {
                                            width: Math.max(Tokens.t(140), devBody.width - Tokens.t(170))
                                            hint: dev.modelData.deviceName
                                            value: dev.modelData.name
                                            onPicked: t => dev.modelData.name = t
                                        }
                                    }
                                    Line {
                                        text: "Trusted"
                                        SetSwitch {
                                            tone: Colours.blue
                                            checked: dev.modelData.trusted
                                            onToggled: dev.modelData.trusted = checked
                                        }
                                    }
                                    Txt {
                                        x: Tokens.t(162)
                                        text: "connects by itself, without asking"
                                        color: Colours.engraving
                                        font.pixelSize: Tokens.font.tiny
                                    }
                                    Line {
                                        text: "Blocked"
                                        SetSwitch {
                                            tone: Colours.accent
                                            checked: dev.modelData.blocked
                                            onToggled: dev.modelData.blocked = checked
                                        }
                                    }
                                    Line {
                                        text: "May wake the machine"
                                        SetSwitch {
                                            tone: Colours.blue
                                            checked: dev.modelData.wakeAllowed
                                            onToggled: dev.modelData.wakeAllowed = checked
                                        }
                                    }
                                    Line {
                                        text: "Bonded"
                                        Txt {
                                            text: dev.modelData.bonded ? "YES: KEYS STORED" : "NO"
                                            label: true
                                            color: Colours.engraving
                                            font.pixelSize: Tokens.font.tiny
                                            y: Math.round((Tokens.t(26) - height) / 2)
                                        }
                                    }
                                    SetButton {
                                        text: win.forgetArmed === dev.modelData.address ? "AGAIN TO FORGET" : "FORGET"
                                        glyph: "delete"
                                        tone: Colours.accent
                                        tip: "Unpair it and remove it from the list"
                                        onClicked: {
                                            if (win.forgetArmed !== dev.modelData.address) {
                                                win.forgetArmed = dev.modelData.address;
                                                disarm.restart();
                                                return;
                                            }
                                            win.forgetArmed = "";
                                            dev.modelData.forget();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Txt {
                        visible: right.shown.length === 0
                        text: !win.adapter?.enabled ? "THE ADAPTER IS POWERED DOWN" : win.adapter.discovering ? "SCANNING…" : "NOTHING KNOWN YET: SWITCH ON SCAN"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                Coast {
                    target: devList
                }
            }
        }
    }

    Timer {
        id: disarm

        interval: 3000
        onTriggered: win.forgetArmed = ""
    }

    // a setting's row: its name, then its control
    component Line: Row {
        property alias text: name.text
        default property alias control: holder.data

        spacing: Tokens.t(12)

        Txt {
            id: name

            width: Tokens.t(150)
            anchors.verticalCenter: parent.verticalCenter
            color: Colours.text
            font.pixelSize: Tokens.font.small
            elide: Text.ElideRight
        }
        Item {
            id: holder

            implicitWidth: childrenRect.width
            implicitHeight: Math.max(Tokens.t(26), childrenRect.height)
            width: implicitWidth
            height: implicitHeight
        }
    }
}
