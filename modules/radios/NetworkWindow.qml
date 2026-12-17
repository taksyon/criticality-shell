pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// NETWORK SETTINGS: what the network popout leaves out, in a window of its
// own. The devices with their addresses down the left; the saved
// connection profiles on the right, and under them the one picked, to
// edit: its addressing (DHCP or fixed), DNS, priority, metering and the
// like. Changes go through nmcli and are applied with APPLY (an active
// profile is brought up again to take them). A hidden network can be
// joined from the header, and NetworkManager's own editor opened for
// anything this doesn't cover (VPNs, 802.1X).
//
//   criticality-shell ipc call network-window toggle | open | close
FloatingWindow {
    id: win

    title: "Network settings"
    color: Colours.base
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    implicitWidth: Math.max(minimumSize.width, Math.round((screen?.width ?? Tokens.t(2160)) * share))
    implicitHeight: Math.max(minimumSize.height, Math.round((screen?.height ?? Tokens.t(1480)) * share))
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(480))

    onClosed: ShellState.networkWindowOpen = false

    Nm {
        id: nm

        running: win.visible
    }

    // the profile picked, and what has been changed on it and not applied
    property string picked: ""
    readonly property var profile: nm.profiles.find(p => p.uuid === picked) ?? null
    property var edits: ({})
    property bool forgetArmed: false
    property bool hiddenOpen: false
    property bool editorAvailable: false

    onPickedChanged: {
        edits = {};
        forgetArmed = false;
        nm.detail = null;
        if (picked)
            nm.load(picked);
    }

    // a key of the profile: as edited, else as NetworkManager has it
    function val(key: string): string {
        return edits[key] ?? nm.detail?.[key] ?? "";
    }
    function edit(key: string, v: var): void {
        const e = Object.assign({}, edits);
        if (String(v) === (nm.detail?.[key] ?? ""))
            delete e[key];
        else
            e[key] = String(v);
        edits = e;
    }
    readonly property bool dirty: Object.keys(edits).length > 0

    function apply(): void {
        if (!profile || !dirty)
            return;
        const args = ["connection", "modify", "uuid", profile.uuid];
        // the method goes after the addresses it needs
        const keys = Object.keys(edits).sort((a, b) => a.endsWith(".method") - b.endsWith(".method"));
        for (const k of keys)
            args.push(k, edits[k]);
        nm.run(args, "Couldn't change " + profile.name);
        if (profile.active)
            nm.run(["connection", "up", "uuid", profile.uuid], "Couldn't bring " + profile.name + " up again");
        edits = {};
    }

    function typeName(t: string): string {
        return ({
                "802-11-wireless": "WI-FI",
                "802-3-ethernet": "WIRED",
                "wifi": "WI-FI",
                "ethernet": "WIRED",
                "tun": "TUNNEL",
                "bridge": "BRIDGE",
                "vpn": "VPN",
                "wireguard": "WIREGUARD",
                "loopback": "LOOPBACK",
                "gsm": "MOBILE",
                "bluetooth": "BLUETOOTH"
            })[t] ?? t.toUpperCase();
    }
    function typeIcon(t: string): string {
        if (t.includes("wireless") || t === "wifi")
            return "wifi";
        if (t.includes("ethernet"))
            return "lan";
        if (t === "vpn" || t === "wireguard" || t === "tun")
            return "vpn_lock";
        if (t === "bridge")
            return "hub";
        if (t === "bluetooth")
            return "bluetooth";
        return "settings_ethernet";
    }

    Process {
        running: true
        command: ["sh", "-c", "command -v nm-connection-editor >/dev/null"]
        onExited: code => win.editorAvailable = code === 0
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
                color: Network.connected ? Colours.coolant : Colours.accent
            }
            Column {
                x: Tokens.t(14)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(3)

                Txt {
                    text: "NETWORK SETTINGS"
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    text: "GRID TIE  ·  " + (nm.connectivity ? "CONNECTIVITY " + nm.connectivity.toUpperCase() : "READING…")
                    label: true
                    color: nm.connectivity === "full" ? Colours.coolant : nm.connectivity === "none" ? Colours.accent : Colours.hazard
                    font.pixelSize: Tokens.font.tiny
                }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(14)

                SetSwitch {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "NETWORKING"
                    checked: nm.networking
                    tone: Colours.coolant
                    onToggled: nm.run(["networking", checked ? "on" : "off"], "Networking")
                }
                SetSwitch {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "WI-FI"
                    checked: Network.wifiEnabled
                    tone: Colours.coolant
                    onToggled: Network.setWifiEnabled(checked)
                }
                SetButton {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "HIDDEN NETWORK"
                    glyph: "wifi_find"
                    tip: "Join a network that doesn't broadcast its name"
                    onClicked: win.hiddenOpen = !win.hiddenOpen
                }
                SetButton {
                    visible: win.editorAvailable
                    anchors.verticalCenter: parent.verticalCenter
                    text: "EDITOR"
                    glyph: "open_in_new"
                    tip: "NetworkManager's own editor: VPNs, 802.1X and the rest"
                    onClicked: Quickshell.execDetached(["nm-connection-editor"])
                }
            }
        }

        // ---- a hidden network: its name and key --------------------------
        Row {
            id: hidden

            x: header.x + Tokens.t(14)
            y: header.y + header.height + Tokens.t(10)
            height: win.hiddenOpen ? Tokens.t(30) : 0
            visible: win.hiddenOpen
            spacing: Tokens.t(8)

            SetField {
                id: ssid

                scratch: true
                width: Tokens.t(220)
                hint: "Network name (SSID)"
            }
            SetField {
                id: psk

                scratch: true
                width: Tokens.t(220)
                hint: "Key (blank if open)"
                echoMode: TextInput.Password
                onAccepted: join.clicked()
            }
            SetButton {
                id: join

                text: "JOIN"
                glyph: "login"
                enabled: ssid.text.length > 0
                onClicked: {
                    const args = ["device", "wifi", "connect", ssid.text];
                    if (psk.text)
                        args.push("password", psk.text);
                    args.push("hidden", "yes");
                    nm.run(args, "Couldn't join " + ssid.text);
                    ssid.text = "";
                    psk.text = "";
                    win.hiddenOpen = false;
                }
            }
        }

        // ---- devices -----------------------------------------------------
        Item {
            id: left

            x: Tokens.t(20)
            y: hidden.y + hidden.height + Tokens.t(16)
            width: Math.round((parent.width - Tokens.t(60)) * 0.4)
            height: parent.height - y - Tokens.t(20)

            Txt {
                id: devTitle

                text: "DEVICES  ·  " + nm.devices.length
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
                    spacing: Tokens.t(8)

                    Repeater {
                        model: nm.devices

                        Item {
                            id: dev

                            required property var modelData
                            readonly property var lines: [["MAC", modelData.mac], ["MTU", modelData.mtu], ["IPv4", modelData.ip4.join("  ")], ["GATEWAY", modelData.gw4], ["DNS", modelData.dns.join("  ")], ["IPv6", modelData.ip6.join("\n")]].filter(l => !!l[1])

                            width: devCol.width
                            height: devBody.height + Tokens.t(20)

                            CutBox {
                                anchors.fill: parent
                                tr: Tokens.t(8)
                                color: Colours.plate
                                borderColor: dev.modelData.up ? Colours.edgeStrong : Colours.edge
                            }
                            Rectangle {
                                width: Tokens.t(3)
                                height: parent.height
                                color: dev.modelData.up ? Colours.coolant : Colours.surface2
                            }
                            Column {
                                id: devBody

                                x: Tokens.t(14)
                                y: Tokens.t(10)
                                width: parent.width - Tokens.t(28)
                                spacing: Tokens.t(4)

                                Item {
                                    width: parent.width
                                    height: Tokens.t(20)

                                    Icon {
                                        id: devIcon

                                        anchors.verticalCenter: parent.verticalCenter
                                        text: win.typeIcon(dev.modelData.type ?? "")
                                        size: Tokens.ti(16)
                                        color: dev.modelData.up ? Colours.coolant : Colours.engraving
                                    }
                                    Txt {
                                        x: devIcon.width + Tokens.t(8)
                                        width: parent.width - x
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: dev.modelData.name + (dev.modelData.connection && dev.modelData.connection !== dev.modelData.name ? "  ·  " + dev.modelData.connection : "")
                                        elide: Text.ElideRight
                                        color: Colours.text
                                        font.pixelSize: Tokens.font.small
                                        font.weight: Font.Bold
                                    }
                                }
                                Txt {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: win.typeName(dev.modelData.type ?? "") + "  ·  " + (dev.modelData.state ?? "").toUpperCase()
                                    label: true
                                    color: dev.modelData.up ? Colours.coolant : Colours.engraving
                                    font.pixelSize: Tokens.font.tiny - 1
                                }
                                Repeater {
                                    model: dev.lines

                                    Row {
                                        id: line

                                        required property var modelData

                                        spacing: Tokens.t(8)

                                        Txt {
                                            width: Tokens.t(64)
                                            text: line.modelData[0]
                                            label: true
                                            font.capitalization: Font.MixedCase
                                            color: Colours.engraving
                                            font.pixelSize: Tokens.font.tiny
                                        }
                                        TextEdit {
                                            // (selectable, to copy an address)
                                            width: devBody.width - Tokens.t(72)
                                            text: line.modelData[1]
                                            readOnly: true
                                            selectByMouse: true
                                            wrapMode: TextEdit.WrapAnywhere
                                            color: Colours.text
                                            selectionColor: Colours.coolant
                                            selectedTextColor: Colours.crust
                                            font.family: Tokens.font.mono
                                            font.pixelSize: Tokens.font.tiny
                                        }
                                    }
                                }
                                Item {
                                    visible: dev.modelData.up && dev.modelData.type !== "loopback"
                                    width: parent.width
                                    height: Tokens.t(28)

                                    SetButton {
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        text: "DISCONNECT"
                                        glyph: "link_off"
                                        tone: Colours.accent
                                        onClicked: nm.run(["device", "disconnect", dev.modelData.name], "Couldn't disconnect " + dev.modelData.name)
                                    }
                                }
                            }
                        }
                    }
                }

                Coast {
                    target: devList
                }
            }
        }

        // ---- connection profiles -----------------------------------------
        Item {
            id: right

            x: left.x + left.width + Tokens.t(20)
            y: left.y
            width: parent.width - x - Tokens.t(20)
            height: left.height

            Txt {
                id: profTitle

                text: "CONNECTIONS  ·  " + nm.profiles.length + "  ·  BY PRIORITY"
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }

            Flickable {
                id: profList

                y: profTitle.height + Tokens.t(8)
                width: parent.width
                height: Math.min(profCol.height, Math.max(Tokens.t(120), (parent.height - y) * (win.profile ? 0.36 : 1)))
                contentHeight: profCol.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                T.ScrollBar.vertical: SetScrollBar {}

                Column {
                    id: profCol

                    width: profList.width - Tokens.t(12)
                    spacing: 2

                    Repeater {
                        model: nm.profiles.slice().filter(p => p.type !== "loopback").sort((a, b) => (b.active - a.active) || (b.priority - a.priority) || a.name.localeCompare(b.name))

                        Item {
                            id: prof

                            required property var modelData
                            readonly property bool chosen: win.picked === modelData.uuid

                            width: profCol.width
                            height: Tokens.t(30)

                            Rectangle {
                                anchors.fill: parent
                                color: prof.chosen ? Colours.surface0 : profMouse.containsMouse ? Colours.plateRaised : Colours.alpha(Colours.crust, 0.6)
                                border.width: 1
                                border.color: prof.chosen ? Colours.coolant : Colours.edge
                            }
                            Rectangle {
                                width: Tokens.t(3)
                                height: parent.height
                                color: prof.modelData.active ? Colours.coolant : Colours.surface2
                            }
                            Row {
                                x: Tokens.t(12)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Tokens.t(8)

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: win.typeIcon(prof.modelData.type)
                                    size: Tokens.ti(15)
                                    color: prof.modelData.active ? Colours.coolant : Colours.label
                                }
                                Txt {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, prof.width - Tokens.t(300))
                                    elide: Text.ElideRight
                                    text: prof.modelData.name
                                    color: Colours.text
                                    font.pixelSize: Tokens.font.small
                                    font.weight: prof.modelData.active ? Font.Bold : Font.Normal
                                }
                            }
                            Txt {
                                anchors.right: parent.right
                                anchors.rightMargin: Tokens.t(10)
                                anchors.verticalCenter: parent.verticalCenter
                                text: win.typeName(prof.modelData.type) + (prof.modelData.device ? "  ·  " + prof.modelData.device : "") + "  ·  " + (prof.modelData.autoconnect ? "AUTO " + prof.modelData.priority : "MANUAL")
                                label: true
                                color: prof.modelData.active ? Colours.coolant : Colours.engraving
                                font.pixelSize: Tokens.font.tiny - 1
                            }
                            MouseArea {
                                id: profMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.picked = prof.chosen ? "" : prof.modelData.uuid
                                onDoubleClicked: nm.run(["connection", prof.modelData.active ? "down" : "up", "uuid", prof.modelData.uuid], "Couldn't switch " + prof.modelData.name)
                            }
                        }
                    }
                }

                Coast {
                    target: profList
                }
            }

            // ---- the profile picked --------------------------------------
            Flickable {
                id: editor

                visible: !!win.profile
                y: profList.y + profList.height + Tokens.t(14)
                width: parent.width
                height: parent.height - y
                contentHeight: edCol.height + Tokens.t(8)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                T.ScrollBar.vertical: SetScrollBar {}

                Column {
                    id: edCol

                    readonly property bool wifi: (win.profile?.type ?? "").includes("wireless")
                    readonly property bool ready: !!nm.detail && nm.detail.uuid === win.picked
                    readonly property real labelWidth: Tokens.t(190)
                    readonly property real fieldWidth: Math.max(Tokens.t(160), width - labelWidth - Tokens.t(40))

                    width: editor.width - Tokens.t(12)
                    spacing: Tokens.t(12)
                    opacity: ready ? 1 : 0.4
                    enabled: ready

                    // actions on it
                    Row {
                        spacing: Tokens.t(8)

                        SetButton {
                            text: win.profile?.active ? "DISCONNECT" : "CONNECT"
                            glyph: win.profile?.active ? "link_off" : "link"
                            tone: win.profile?.active ? Colours.accent : Colours.coolant
                            onClicked: nm.run(["connection", win.profile.active ? "down" : "up", "uuid", win.profile.uuid], "Couldn't switch " + win.profile.name)
                        }
                        SetButton {
                            text: "APPLY"
                            glyph: "check"
                            enabled: win.dirty
                            tip: win.profile?.active ? "Saved, and the connection brought up again to take it" : "Saved to the profile"
                            onClicked: win.apply()
                        }
                        SetButton {
                            text: "REVERT"
                            glyph: "undo"
                            enabled: win.dirty
                            onClicked: win.edits = {}
                        }
                        SetButton {
                            text: win.forgetArmed ? "AGAIN TO FORGET" : "FORGET"
                            glyph: "delete"
                            tone: Colours.accent
                            tip: "Delete the profile, its key with it"
                            onClicked: {
                                if (!win.forgetArmed) {
                                    win.forgetArmed = true;
                                    disarm.restart();
                                    return;
                                }
                                nm.run(["connection", "delete", "uuid", win.profile.uuid], "Couldn't forget " + win.profile.name);
                                win.picked = "";
                            }

                            Timer {
                                id: disarm

                                interval: 3000
                                onTriggered: win.forgetArmed = false
                            }
                        }
                    }

                    SetGroup {
                        width: parent.width
                        title: "PROFILE"

                        Column {
                            spacing: Tokens.t(8)

                            Line {
                                text: "Name"
                                SetField {
                                    width: edCol.fieldWidth
                                    value: win.val("connection.id")
                                    onPicked: t => win.edit("connection.id", t)
                                }
                            }
                            Line {
                                text: "Connect automatically"
                                SetSwitch {
                                    checked: win.val("connection.autoconnect") === "yes"
                                    onToggled: win.edit("connection.autoconnect", checked ? "yes" : "no")
                                }
                            }
                            Line {
                                text: "Priority"
                                SetSpin {
                                    min: -999
                                    max: 999
                                    number: Number(win.val("connection.autoconnect-priority")) || 0
                                    onPicked: n => win.edit("connection.autoconnect-priority", Math.round(n))
                                }
                            }
                            Line {
                                text: "Metered"
                                SetCombo {
                                    width: Tokens.t(200)
                                    options: [{ v: "unknown", l: "Guess" }, { v: "yes", l: "Yes" }, { v: "no", l: "No" }]
                                    value: win.val("connection.metered")
                                    onPicked: v => win.edit("connection.metered", v)
                                }
                            }
                            Line {
                                visible: edCol.wifi
                                text: "Hidden network"
                                SetSwitch {
                                    checked: win.val("802-11-wireless.hidden") === "yes"
                                    onToggled: win.edit("802-11-wireless.hidden", checked ? "yes" : "no")
                                }
                            }
                            Line {
                                visible: edCol.wifi
                                text: "MAC address"
                                SetCombo {
                                    width: Tokens.t(200)
                                    options: [{ v: "", l: "Default" }, { v: "permanent", l: "The card's own" }, { v: "stable", l: "Stable, per network" }, { v: "random", l: "Random, each time" }]
                                    value: win.val("802-11-wireless.cloned-mac-address")
                                    onPicked: v => win.edit("802-11-wireless.cloned-mac-address", v)
                                }
                            }
                        }
                    }

                    Repeater {
                        model: ["ipv4", "ipv6"]

                        SetGroup {
                            id: ip

                            required property string modelData
                            readonly property string p: modelData
                            readonly property bool manual: win.val(p + ".method") === "manual"

                            width: edCol.width
                            title: p === "ipv4" ? "IPv4" : "IPv6"

                            Column {
                                spacing: Tokens.t(8)

                                Line {
                                    text: "Addressing"
                                    SetCombo {
                                        width: Tokens.t(200)
                                        options: ip.p === "ipv4" ? [{ v: "auto", l: "Automatic (DHCP)" }, { v: "manual", l: "Fixed" }, { v: "link-local", l: "Link-local only" }, { v: "shared", l: "Shared to others" }, { v: "disabled", l: "Off" }] : [{ v: "auto", l: "Automatic" }, { v: "dhcp", l: "DHCP only" }, { v: "manual", l: "Fixed" }, { v: "link-local", l: "Link-local only" }, { v: "ignore", l: "Ignore" }, { v: "disabled", l: "Off" }]
                                        value: win.val(ip.p + ".method")
                                        onPicked: v => win.edit(ip.p + ".method", v)
                                    }
                                }
                                Line {
                                    visible: ip.manual
                                    text: "Addresses"
                                    SetField {
                                        width: edCol.fieldWidth
                                        hint: ip.p === "ipv4" ? "192.168.1.20/24, …" : "fd00::20/64, …"
                                        value: win.val(ip.p + ".addresses")
                                        onPicked: t => win.edit(ip.p + ".addresses", t)
                                    }
                                }
                                Line {
                                    visible: ip.manual
                                    text: "Gateway"
                                    SetField {
                                        width: edCol.fieldWidth
                                        value: win.val(ip.p + ".gateway")
                                        onPicked: t => win.edit(ip.p + ".gateway", t)
                                    }
                                }
                                Line {
                                    text: "DNS servers"
                                    SetField {
                                        width: edCol.fieldWidth
                                        hint: ip.p === "ipv4" ? "1.1.1.1, 9.9.9.9" : "2606:4700:4700::1111"
                                        value: win.val(ip.p + ".dns")
                                        onPicked: t => win.edit(ip.p + ".dns", t)
                                    }
                                }
                                Line {
                                    text: "Only these servers"
                                    SetSwitch {
                                        checked: win.val(ip.p + ".ignore-auto-dns") === "yes"
                                        onToggled: win.edit(ip.p + ".ignore-auto-dns", checked ? "yes" : "no")
                                    }
                                }
                                Line {
                                    text: "Search domains"
                                    SetField {
                                        width: edCol.fieldWidth
                                        value: win.val(ip.p + ".dns-search")
                                        onPicked: t => win.edit(ip.p + ".dns-search", t)
                                    }
                                }
                            }
                        }
                    }

                    Txt {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: "Double-click a connection to bring it up or down. Changes wait for APPLY; a field takes its text on Enter."
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                Coast {
                    target: editor
                }
            }

            Txt {
                visible: !win.profile
                anchors.horizontalCenter: parent.horizontalCenter
                y: profList.y + profList.height + Tokens.t(30)
                text: "PICK A CONNECTION TO EDIT IT"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
        }
    }

    // a setting's row: its name, then its control
    component Line: Row {
        property alias text: name.text
        default property alias control: holder.data

        spacing: Tokens.t(12)

        Txt {
            id: name

            width: Tokens.t(190)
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
