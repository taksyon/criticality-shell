// modules/popouts/NetworkPanel.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
// qualified: its `Network` type would hide the Network service below
import Quickshell.Networking as QsNet
import qs.config
import qs.services
import qs.components

// NETWORK ("grid tie"): wired link, the Wi-Fi switch, and nearby networks by
// signal. Known and open networks connect on click. A new one with a
// password (WPA/WPA2/WPA3 personal) opens a key field under its row: type
// it and press Enter. A wrong key is forgotten again, so it isn't left
// saved. A saved network has a key at its end to its settings, where it can
// be changed or forgotten. While the key field is open the list stands still, whatever a
// scan finds. Enterprise and WEP networks open a terminal on nmtui instead.
// How each attempt went comes up as a toast. Below, the VPNs
// NetworkManager has (services/Network.qml): a lamp and a lever, and the
// profiles to pick from where there are several.
Panel {
    id: root

    title: "Network"
    tag: "GRID TIE"
    accent: Network.connected ? Colours.coolant : Colours.accent

    // the popout should stay, and take the keyboard, while a key is typed
    signal pin
    // the network window is opening: the popout can go
    signal done

    // the networks to list (a property, so that the rig can hand it some)
    property var nets: Network.wifiEnabled ? Network.wifiNetworks : []
    // The names listed. The rows go by name and not by network object: one
    // that drops out of a scan and is back in the next is another object,
    // and a row (with the key typed in it) must not go with the old one.
    // While a key is typed they stay as they were when its field opened:
    // no row comes, goes or trades places under the user.
    readonly property var rows: asking !== "" ? held : nets.slice().sort((a, b) => (b.connected - a.connected) || (b.signalStrength - a.signalStrength)).slice(0, 8).map(n => n.name)
    property var held: []

    // the name of the network the key field is open for ("": none)
    property string asking: ""
    // the network being connected from here, to report on, and its name
    // (which outlives it: the object goes with the network's last signal)
    property var pending: null
    property string pendingName: ""
    // a new network given a key here: forgotten again if the key fails
    property bool pendingNew: false
    property string failure: ""

    Component.onCompleted: Network.setScanning(true)
    Component.onDestruction: Network.setScanning(false)

    // the kinds a key field can connect to; the rest go to nmtui
    function takesKey(net: var): bool {
        const t = net.security;
        return t === QsNet.WifiSecurityType.WpaPsk || t === QsNet.WifiSecurityType.Wpa2Psk || t === QsNet.WifiSecurityType.Sae;
    }

    function ask(net: var): void {
        failure = "";
        held = rows;
        asking = net.name;
        pin();
    }

    function begin(net: var, isNew: bool): void {
        pendingName = net.name;
        pendingNew = isNew;
        pending = net;
    }
    function settled(): void {
        pendingName = "";
        pending = null;
    }
    // gone while it was being connected: nothing more will come of it
    onPendingChanged: if (!pending && pendingName !== "") {
        pendingName = "";
        failure = "Signal lost";
    }

    function connectWith(net: var, key: string): void {
        if (key.length === 0)
            return;
        // (the key stays typed, for when it is back)
        if (!net) {
            failure = "Out of range";
            return;
        }
        failure = "";
        begin(net, !net.known);
        net.connectWithPsk(key);
    }

    // Wi-Fi switched off takes the list away, and the key field with it
    Connections {
        target: Network

        function onWifiEnabledChanged(): void {
            if (!Network.wifiEnabled)
                root.asking = "";
        }
    }

    function reason(r: int): string {
        switch (r) {
        case QsNet.ConnectionFailReason.NoSecrets:
        case QsNet.ConnectionFailReason.WifiClientFailed:
            return "Key refused";
        case QsNet.ConnectionFailReason.WifiAuthTimeout:
            return "No answer from the access point";
        case QsNet.ConnectionFailReason.WifiNetworkLost:
            return "Signal lost";
        case QsNet.ConnectionFailReason.WifiClientDisconnected:
            return "Disconnected";
        }
        return "Couldn't connect";
    }

    Connections {
        target: root.pending
        ignoreUnknownSignals: true

        function onConnectedChanged(): void {
            if (!root.pending?.connected)
                return;
            Toasts.show("Wi-Fi connected", root.pending.name, "wifi", "ok", -1, "panel:network");
            if (root.asking === root.pendingName)
                root.asking = "";
            root.settled();
        }
        function onConnectionFailed(r: int): void {
            const net = root.pending;
            root.failure = root.reason(r);
            Toasts.show("Wi-Fi: " + net.name, root.failure, "wifi_off", "warn", -1, "panel:network");
            // a key that didn't take isn't worth keeping
            if (root.pendingNew && net.known)
                net.forget();
            root.settled();
        }
    }

    ColumnLayout {
        width: Tokens.s(340)
        spacing: Tokens.s(10)

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.s(10)

            Icon {
                text: Network.icon
                fill: 1
                size: 22
                color: Network.connected ? Colours.coolant : Colours.accent
            }
            Column {
                Layout.fillWidth: true

                Txt {
                    text: Network.connected ? "SYNCHRONISED" : "ISLANDED"
                    color: Network.connected ? Colours.coolant : Colours.accent
                    font.pixelSize: Tokens.font.small
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.tracking
                }
                Txt {
                    width: parent.width
                    text: Network.connected ? Network.name : "no connection"
                    elide: Text.ElideRight
                    label: true
                    font.pixelSize: Tokens.font.tiny
                }
            }
            KeySwitch {
                visible: !!Network.wifiDevice
                checked: Network.wifiEnabled
                onText: "WIFI"
                offText: "WIFI"
                onToggled: c => Network.setWifiEnabled(c)
            }
        }

        ListRow {
            Layout.fillWidth: true
            visible: !!Network.wiredDevice
            icon: "lan"
            text: Network.wiredDevice?.name ?? "Ethernet"
            detail: Network.ethernet ? "LINKED" : "NO CARRIER"
            active: Network.ethernet
        }

        // the VPN: a lamp and its state over the profile's name, and its
        // lever at the end of the row. Kept while Proton VPN runs even with no
        // profile (its app deletes its profile on disconnect). With more than
        // one profile, the profiles follow
        Divider {
            Layout.fillWidth: true
        }
        RowLayout {
            id: vpnRow

            readonly property bool failed: Network.vpnError !== ""

            Layout.fillWidth: true
            spacing: Tokens.s(10)

            // icon only and square: the Lamp's own width is the bar's
            Lamp {
                Layout.preferredWidth: Tokens.s(28)
                Layout.preferredHeight: Tokens.s(28)
                Layout.alignment: Qt.AlignVCenter
                icon: Network.vpnUp ? "vpn_lock" : "vpn_key_off"
                lit: Network.vpnUp || Network.vpnDropped || vpnRow.failed
                alarm: Network.vpnDropped
                lampColour: Network.vpnDropped || vpnRow.failed ? Colours.accent : Colours.coolant
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 0

                Txt {
                    Layout.fillWidth: true
                    text: "VPN  ·  " + (vpnRow.failed ? "NO CONTAINMENT" : Network.vpnDropped ? "CONTAINMENT LOST" : Network.vpnBusy ? "SWITCHING…" : Network.vpnUp ? "CONTAINED" : "OPEN")
                    color: vpnRow.failed || Network.vpnDropped ? Colours.accent : Network.vpnUp ? Colours.coolant : Colours.engraving
                    wrapMode: Text.Wrap
                    font.pixelSize: Tokens.font.small
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.tracking
                }
                Txt {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: vpnRow.failed ? Network.vpnError : Network.vpnDropped ? Network.vpnDroppedName + " dropped" : Network.vpnUp || Network.vpns.length > 0 ? Network.vpnName + (Network.vpnActive?.device ? " · " + Network.vpnActive.device : "") : Network.protonTray ? "Proton VPN · quick connect" : "No VPN profile"
                    elide: vpnRow.failed ? Text.ElideNone : Text.ElideRight
                    wrapMode: vpnRow.failed ? Text.Wrap : Text.NoWrap
                    color: vpnRow.failed ? Colours.accent : Colours.label
                    label: !vpnRow.failed
                    font.pixelSize: Tokens.font.tiny
                }
                // the detector reads only ciphertext: it isn't on the tunnel
                Txt {
                    Layout.fillWidth: true
                    visible: Perimeter.ciphertextOnly
                    text: "DETECTOR SEES CIPHERTEXT ONLY"
                    color: Colours.hazard
                    wrapMode: Text.Wrap
                    font.pixelSize: Tokens.font.tiny
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.tracking
                }
            }
            LeverSwitch {
                Layout.alignment: Qt.AlignVCenter
                bare: true
                // stays thrown on while it says why it couldn't
                checked: Network.vpnUp || vpnRow.failed
                busy: Network.vpnBusy
                onToggled: c => Network.setVpn(c, "")
            }
        }
        Repeater {
            model: Network.vpns.length > 1 ? Network.vpns : []

            ListRow {
                required property var modelData

                Layout.fillWidth: true
                icon: modelData.type === "wireguard" ? "vpn_lock" : "vpn_key"
                text: modelData.name
                detail: modelData.state === "activated" ? "UP" : modelData.state ? modelData.state.toUpperCase() : Network.vpnTarget?.uuid === modelData.uuid ? "PICKED" : modelData.type.toUpperCase()
                trailing: modelData.device
                active: modelData.state === "activated" || Network.vpnTarget?.uuid === modelData.uuid
                busy: modelData.state === "activating" || modelData.state === "deactivating"
                // a click picks it; on one that's up, takes it down; while
                // another is up, switches to it
                onClicked: {
                    if (modelData.state === "activated")
                        Network.setVpn(false, "");
                    else if (Network.vpnUp)
                        Network.setVpn(true, modelData.uuid);
                    else
                        Network.vpnPick(modelData.uuid);
                }
            }
        }

        Divider {
            Layout.fillWidth: true
            visible: networks.count > 0
        }

        Txt {
            visible: networks.count > 0
            text: "IN RANGE"
            label: true
            font.pixelSize: Tokens.font.tiny
        }

        Repeater {
            id: networks

            // (keeps a row whose name is still there: a plain list as the
            // model makes every row anew at each scan)
            model: ScriptModel {
                values: root.rows
            }

            ColumnLayout {
                id: entry

                required property string modelData
                // null while it is out of range
                readonly property var net: root.nets.find(n => n.name === modelData) ?? null
                readonly property bool secured: !!net && net.security !== QsNet.WifiSecurityType.Open && net.security !== QsNet.WifiSecurityType.Owe
                readonly property bool asked: root.asking === modelData

                Layout.fillWidth: true
                spacing: Tokens.s(4)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.s(6)

                    ListRow {
                        Layout.fillWidth: true
                        icon: entry.net ? Network.strengthIcon(entry.net.signalStrength) : "signal_wifi_off"
                        text: entry.modelData
                        detail: !entry.net ? "OUT OF RANGE" : entry.net.connected ? "CONNECTED" : entry.net.known ? (entry.net.signalStrength > 0 ? "KNOWN" : "KNOWN · OUT OF RANGE") : entry.secured ? "SECURED" : "OPEN"
                        trailing: entry.net ? Math.round(entry.net.signalStrength * 100) + "%" : "—"
                        active: !!entry.net?.connected || entry.asked
                        busy: !!entry.net?.stateChanging
                        onClicked: {
                            const net = entry.net;
                            if (!net) {
                                if (entry.asked)
                                    root.asking = "";
                            } else if (net.connected)
                                net.disconnect();
                            else if (net.known || !entry.secured) {
                                root.begin(net, false);
                                net.connect();
                            } else if (entry.asked)
                                root.asking = "";
                            else if (root.takesKey(net))
                                root.ask(net);
                            else
                                // (the name as an argument, never in the script: a network
                                // is named by whoever set it up; one named like an
                                // option ("--help") gets nmtui's own list instead)
                                Quickshell.execDetached(["sh", "-c", 'case $1 in -*) exec ${TERMINAL:-foot} -e nmtui-connect ;; *) exec ${TERMINAL:-foot} -e nmtui-connect "$1" ;; esac', "sh", net.name]);
                        }
                    }
                    Key {
                        readonly property string profile: entry.net?.nmSettings[0]?.uuid ?? ""

                        objectName: "networkEdit"
                        visible: profile !== ""
                        Layout.preferredWidth: Tokens.s(34)
                        Layout.preferredHeight: Tokens.s(34)
                        icon: "tune"
                        tip: "This network's settings"
                        iconSize: 16
                        onClicked: {
                            Network.showProfile(profile);
                            root.done();
                        }
                    }
                }

                // the key field
                Item {
                    Layout.fillWidth: true
                    Layout.leftMargin: Tokens.s(10)
                    implicitHeight: keyColumn.implicitHeight
                    visible: entry.asked

                    Column {
                        id: keyColumn

                        width: parent.width
                        spacing: Tokens.s(4)

                        Row {
                            spacing: Tokens.s(6)

                            Display {
                                id: field

                                width: keyColumn.width - Tokens.s(6) - Tokens.s(34) - Tokens.s(6) - Tokens.s(34)
                                height: Tokens.s(34)
                                padY: 0
                                field: keyInput

                                Item {
                                    width: field.width - field.padX * 2
                                    height: Tokens.s(34)

                                    Icon {
                                        id: keyIcon

                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "key"
                                        size: 16
                                        color: root.failure ? Colours.lit(Colours.accent) : Colours.displayLabel
                                    }
                                    TextInput {
                                        id: keyInput

                                        Keys.forwardTo: [keyMenu]

                                        TextScroll {}
                                        FieldMenu {
                                            id: keyMenu
                                        }

                                        anchors.left: keyIcon.right
                                        anchors.leftMargin: Tokens.s(8)
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        echoMode: reveal.lit ? TextInput.Normal : TextInput.Password
                                        passwordCharacter: "•"
                                        color: Colours.displayText
                                        selectionColor: Colours.alpha(Colours.coolant, 0.4)
                                        font.family: Tokens.font.mono
                                        font.pixelSize: Tokens.font.body
                                        clip: true
                                        readOnly: root.pendingName !== ""
                                        onAccepted: root.connectWith(entry.net, text)
                                        onTextEdited: root.failure = ""

                                        Txt {
                                            visible: keyInput.text.length === 0
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "NETWORK KEY"
                                            color: Colours.displayLabel
                                            font.pixelSize: Tokens.font.tiny
                                            font.letterSpacing: Tokens.font.tracking
                                        }
                                    }
                                }
                            }
                            Key {
                                id: reveal

                                width: Tokens.s(34)
                                height: Tokens.s(34)
                                latch: true
                                icon: lit ? "visibility_off" : "visibility"
                                tip: lit ? "Hide the password" : "Show the password"
                                iconSize: 16
                                onClicked: lit = !lit
                            }
                            Key {
                                width: Tokens.s(34)
                                height: Tokens.s(34)
                                icon: "arrow_forward"
                                tip: "Connect"
                                iconSize: 16
                                lit: keyInput.text.length >= 8
                                lamp: Colours.coolant
                                enabled: root.pendingName === ""
                                onClicked: root.connectWith(entry.net, keyInput.text)
                            }
                        }
                        Txt {
                            text: root.pendingName === entry.modelData ? "CONNECTING…" : root.failure ? root.failure.toUpperCase() + " · TRY AGAIN" : "ENTER TO CONNECT"
                            color: root.failure ? Colours.accent : root.pendingName === entry.modelData ? Colours.coolant : Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                            font.letterSpacing: Tokens.font.tracking
                        }
                    }

                    onVisibleChanged: {
                        keyInput.text = "";
                        reveal.lit = false;
                        if (visible)
                            keyInput.forceActiveFocus();
                    }
                }
            }
        }

        Divider {
            Layout.fillWidth: true
        }
        ListRow {
            Layout.fillWidth: true
            icon: "tune"
            text: "Network settings…"
            detail: "SAVED NETWORKS · ADDRESSES"
            onClicked: {
                ShellApps.find("network").open();
                root.done();
            }
        }
    }
}
