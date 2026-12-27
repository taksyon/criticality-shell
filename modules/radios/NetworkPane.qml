// modules/radios/NetworkPane.qml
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
// like under COMMON, and beside that a tab to each section of the profile
// with every setting nmcli has in it. Changes go through nmcli and are
// applied with APPLY (an active profile is brought up again to take them). A hidden network can be
// joined from the header, and NetworkManager's own editor opened for
// anything this doesn't cover (VPNs, 802.1X).
//
//   criticality-shell ipc call network-window toggle | open | close
Item {
    id: win

    // Escape with nothing of the pane's own left to back out of. No
    // window acts on it: Escape does not shut a window.
    signal dismissed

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
    property bool importOpen: false
    property bool editorAvailable: false
    // the editor's tab: "common" (the settings most often wanted, laid out
    // by hand), one of the profile's own sections ("ipv4",
    // "802-11-wireless": every setting nmcli has for it), or "live" (what
    // the connection has now, to read)
    property string tab: "common"
    // the sections the profile has, in nmcli's order
    readonly property var sections: {
        const out = [];
        for (const k of Object.keys(nm.detail ?? {})) {
            const s = k.slice(0, k.indexOf("."));
            if (/^[a-z0-9]/.test(k) && k.includes(".") && !out.includes(s))
                out.push(s);
        }
        return out;
    }
    readonly property var liveKeys: Object.keys(nm.detail ?? {}).filter(k => /^[A-Z]/.test(k))
    // settings NetworkManager keeps itself
    readonly property var fixed: ["connection.uuid", "connection.type", "connection.timestamp", "802-11-wireless.seen-bssids"]

    function sectionName(s: string): string {
        return ({
                "connection": "CONNECTION",
                "802-11-wireless": "WI-FI",
                "802-11-wireless-security": "SECURITY",
                "802-3-ethernet": "WIRED",
                "802-1x": "802.1X",
                "ipv4": "IPV4",
                "ipv6": "IPV6",
                "proxy": "PROXY"
            })[s] ?? s.toUpperCase();
    }
    function editsIn(s: string): int {
        return Object.keys(edits).filter(k => k.startsWith(s + ".")).length;
    }

    // pick a profile from outside (the network panel's key on a network),
    // and bring its line into view once the list has it
    property string sought: ""
    function show(uuid: string): void {
        picked = uuid;
        sought = uuid;
        Qt.callLater(profList.reach);
    }

    onPickedChanged: {
        tab = "common";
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
    function unedit(key: string): void {
        const e = Object.assign({}, edits);
        delete e[key];
        edits = e;
    }
    readonly property bool dirty: Object.keys(edits).length > 0

    // what comes back with the window after a restart (AppWindow.shows):
    // the profile and its tab. Never what was typed: a password can be
    // among a profile's changes, and is what joining asks for.
    function leaves(): var {
        return {
            picked: picked,
            tab: tab
        };
    }
    function takes(c: var): void {
        picked = String(c.picked ?? "");
        tab = String(c.tab ?? "") || "common";
    }

    function apply(): void {
        if (!profile || !dirty)
            return;
        // a new password goes to nmcli apart, out of sight of the process
        // list, and after the rest (the kind of security it is for)
        const secrets = {}, plain = {};
        for (const k in edits)
            (nm.isSecret(k) && edits[k] !== "" ? secrets : plain)[k] = edits[k];
        // One another program's secret agent was to keep: the shell has
        // none, so it is kept with the profile, or it would be lost.
        const psk = "802-11-wireless-security.psk", flags = psk + "-flags";
        if (secrets[psk] && plain[flags] === undefined && !(nm.detail?.[flags] ?? "0").startsWith("0"))
            plain[flags] = "0";
        // the method goes after the addresses it needs
        const keys = Object.keys(plain).sort((a, b) => a.endsWith(".method") - b.endsWith(".method"));
        if (keys.length > 0) {
            const args = ["connection", "modify", "uuid", profile.uuid];
            for (const k of keys)
                args.push(k, plain[k]);
            nm.run(args, "Couldn't change " + profile.name);
        }
        if (Object.keys(secrets).length > 0)
            nm.runSecrets(profile.uuid, secrets, "Couldn't change the password of " + profile.name);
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
        Keys.onEscapePressed: win.dismissed()

        // ---- header ------------------------------------------------------
        Item {
            id: header

            x: Tokens.t(20)
            y: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            // Too narrow for the keys beside the title (the window at its
            // least width, at text scale 1.2), they go under it and wrap.
            readonly property bool stacked: titles.x + titles.implicitWidth + Tokens.t(20) + headerKeys.natural > width

            height: stacked ? titles.height + Tokens.t(10) + headerKeys.height : Tokens.t(44)

            Rectangle {
                width: Tokens.t(4)
                height: header.stacked ? titles.height : parent.height
                color: Network.connected ? Colours.coolant : Colours.accent
            }
            Column {
                id: titles

                objectName: "networkTitles"
                x: Tokens.t(14)
                y: header.stacked ? 0 : Math.round((parent.height - height) / 2)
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
            Flow {
                id: headerKeys

                objectName: "networkKeys"
                // its width in one line
                readonly property real natural: {
                    let w = 0, n = 0;
                    for (const c of children)
                        if (c.visible) {
                            w += c.width;
                            n++;
                        }
                    return w + Math.max(0, n - 1) * spacing;
                }

                anchors.right: parent.right
                y: header.stacked ? titles.height + Tokens.t(10) : Math.round((parent.height - height) / 2)
                width: header.stacked ? parent.width : natural
                spacing: Tokens.t(14)

                SetSwitch {
                    height: importKey.implicitHeight
                    text: "NETWORKING"
                    checked: nm.networking
                    tone: Colours.coolant
                    onToggled: nm.run(["networking", checked ? "on" : "off"], "Networking")
                }
                SetSwitch {
                    height: importKey.implicitHeight
                    text: "WI-FI"
                    checked: Network.wifiEnabled
                    tone: Colours.coolant
                    onToggled: Network.setWifiEnabled(checked)
                }
                // the VPN: which profile (with more than one), and its lever
                SetCombo {
                    visible: Network.vpns.length > 1
                    height: importKey.implicitHeight
                    width: Tokens.t(200)
                    options: Network.vpns.map(v => ({
                                v: v.uuid,
                                l: v.name
                            }))
                    value: Network.vpnTarget?.uuid ?? ""
                    onPicked: v => Network.vpnUp ? Network.setVpn(true, v) : Network.vpnPick(v)
                }
                SetSwitch {
                    height: importKey.implicitHeight
                    text: Network.vpnError !== "" ? "NO VPN" : Network.vpnDropped ? "VPN DROPPED" : "VPN"
                    checked: Network.vpnUp || Network.vpnError !== ""
                    enabled: !Network.vpnBusy
                    tone: Network.vpnDropped || Network.vpnError !== "" ? Colours.accent : Colours.coolant
                    onToggled: Network.setVpn(checked, "")
                }
                SetButton {
                    id: importKey

                    text: "IMPORT VPN"
                    glyph: "upload_file"
                    tip: "Add a VPN from a WireGuard .conf or OpenVPN .ovpn file"
                    onClicked: {
                        win.importOpen = !win.importOpen;
                        if (win.importOpen)
                            win.hiddenOpen = false;
                    }
                }
                SetButton {
                    height: importKey.implicitHeight
                    text: "HIDDEN NETWORK"
                    glyph: "wifi_find"
                    tip: "Join a network that doesn't broadcast its name"
                    onClicked: {
                        win.hiddenOpen = !win.hiddenOpen;
                        if (win.hiddenOpen)
                            win.importOpen = false;
                    }
                }
                SetButton {
                    visible: win.editorAvailable
                    height: importKey.implicitHeight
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
            height: win.hiddenOpen || win.importOpen ? Tokens.t(30) : 0
            visible: win.hiddenOpen || win.importOpen
            spacing: Tokens.t(8)

            // a VPN from a file: NetworkManager's importer, by the extension
            // (.conf WireGuard, .ovpn OpenVPN); the file is copied into the
            // profile, so it can go afterwards
            SetField {
                id: vpnFile

                visible: win.importOpen
                scratch: true
                width: Tokens.t(360)
                hint: "Path to a .conf (WireGuard) or .ovpn (OpenVPN) file"
                onAccepted: importVpn.clicked()
            }
            BrowseKey {
                objectName: "vpnBrowse"
                visible: win.importOpen
                want: ({
                        caller: "vpn",
                        title: "Import a VPN",
                        kinds: ["conf", "ovpn"],
                        kindsName: "VPN files"
                    })
                onGot: answer => vpnFile.text = answer.path
            }
            SetButton {
                id: importVpn

                visible: win.importOpen
                text: "IMPORT"
                glyph: "upload_file"
                enabled: /\.(conf|ovpn)$/i.test(vpnFile.text.trim())
                onClicked: {
                    let path = vpnFile.text.trim();
                    if (path.startsWith("~/"))
                        path = Quickshell.env("HOME") + path.slice(1);
                    const type = /\.ovpn$/i.test(path) ? "openvpn" : "wireguard";
                    nm.run(["connection", "import", "type", type, "file", path], "Couldn't import " + path);
                    vpnFile.text = "";
                    win.importOpen = false;
                    Network.vpnRefresh();
                }
            }

            SetField {
                id: ssid

                visible: win.hiddenOpen

                scratch: true
                width: Tokens.t(220)
                hint: "Network name (SSID)"
            }
            SetField {
                id: psk

                visible: win.hiddenOpen

                scratch: true
                width: Tokens.t(220)
                hint: "Key (blank if open)"
                echoMode: TextInput.Password
                onAccepted: join.clicked()
            }
            SetButton {
                id: join

                visible: win.hiddenOpen

                text: "JOIN"
                glyph: "login"
                enabled: ssid.text.length > 0 && !nm.seeking
                onClicked: {
                    // (Enter in the key's field comes here whatever `enabled`)
                    if (!enabled)
                        return;
                    if (psk.text)
                        nm.join(ssid.text, psk.text);
                    else
                        nm.run(["device", "wifi", "connect", ssid.text, "hidden", "yes"], "Couldn't join " + ssid.text);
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

                text: "SAVED CONNECTIONS  ·  " + nm.profiles.length + "  ·  BY PRIORITY"
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }

            Flickable {
                id: profList

                y: profTitle.height + Tokens.t(8)
                width: parent.width
                height: Math.min(profCol.height, Math.max(Tokens.t(120), (parent.height - y) * (win.profile ? 0.36 : 1)))

                // the line sought to the middle, as near as the list goes,
                // once its lines are laid out and the editor has its room
                onContentHeightChanged: Qt.callLater(reach)
                function reach(): void {
                    const line = Tokens.t(30) + profCol.spacing;
                    if (win.sought === "" || !win.profile || contentHeight < profRows.count * line - profCol.spacing)
                        return;
                    const i = profRows.model.findIndex(p => p.uuid === win.sought);
                    if (i < 0) {
                        win.sought = "";
                        return;
                    }
                    contentY = Math.max(0, Math.min(contentHeight - height, (i + 0.5) * line - height / 2));
                    win.sought = "";
                }
                contentHeight: profCol.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                T.ScrollBar.vertical: SetScrollBar {}

                Column {
                    id: profCol

                    width: profList.width - Tokens.t(12)
                    spacing: 2

                    Repeater {
                        id: profRows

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
                                onClicked: {
                                    Sounds.play("tick");
                                    win.picked = prof.chosen ? "" : prof.modelData.uuid;
                                }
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
                    readonly property string pskKey: "802-11-wireless-security.psk"
                    // (a network with a password of its own: WPA personal)
                    readonly property bool keyed: wifi && /^(wpa-psk|sae)/.test(win.val("802-11-wireless-security.key-mgmt"))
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

                    // COMMON, then a tab to each of the profile's sections
                    SetTabBar {
                        id: tabs

                        readonly property var names: ["common"].concat(win.sections).concat(win.liveKeys.length > 0 ? ["live"] : [])

                        // (set from win.tab, which a click sets: picking
                        // another profile goes back to COMMON)
                        readonly property int want: Math.max(0, names.indexOf(win.tab))

                        width: parent.width
                        onWantChanged: currentIndex = want
                        onCurrentIndexChanged: if (currentIndex !== want)
                            currentIndex = want

                        Repeater {
                            model: tabs.names

                            SetTabButton {
                                required property string modelData
                                required property int index
                                readonly property int off: modelData === "common" || modelData === "live" ? 0 : win.editsIn(modelData)

                                width: implicitWidth
                                text: modelData === "common" ? "COMMON" : modelData === "live" ? "LIVE" : win.sectionName(modelData)
                                note: off > 0 ? String(off) : ""
                                onClicked: win.tab = modelData
                            }
                        }
                    }

                    SetGroup {
                        visible: win.tab === "common"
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
                                visible: edCol.keyed
                                text: "Password"
                                SetField {
                                    objectName: "networkPassword"
                                    width: edCol.fieldWidth
                                    echoMode: TextInput.Password
                                    hint: "kept hidden: type to replace it"
                                    value: win.edits[edCol.pskKey] ?? ""
                                    // (emptied again: the one it has stays)
                                    onTextEdited: text !== "" ? win.edit(edCol.pskKey, text) : win.unedit(edCol.pskKey)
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
                                    options: [
                                        {
                                            v: "unknown",
                                            l: "Guess"
                                        },
                                        {
                                            v: "yes",
                                            l: "Yes"
                                        },
                                        {
                                            v: "no",
                                            l: "No"
                                        }
                                    ]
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
                                    options: [
                                        {
                                            v: "",
                                            l: "Default"
                                        },
                                        {
                                            v: "permanent",
                                            l: "The card's own"
                                        },
                                        {
                                            v: "stable",
                                            l: "Stable, per network"
                                        },
                                        {
                                            v: "random",
                                            l: "Random, each time"
                                        }
                                    ]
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

                            visible: win.tab === "common"
                            width: edCol.width
                            title: p === "ipv4" ? "IPv4" : "IPv6"

                            Column {
                                spacing: Tokens.t(8)

                                Line {
                                    text: "Addressing"
                                    SetCombo {
                                        width: Tokens.t(200)
                                        options: ip.p === "ipv4" ? [
                                            {
                                                v: "auto",
                                                l: "Automatic (DHCP)"
                                            },
                                            {
                                                v: "manual",
                                                l: "Fixed"
                                            },
                                            {
                                                v: "link-local",
                                                l: "Link-local only"
                                            },
                                            {
                                                v: "shared",
                                                l: "Shared to others"
                                            },
                                            {
                                                v: "disabled",
                                                l: "Off"
                                            }
                                        ] : [
                                            {
                                                v: "auto",
                                                l: "Automatic"
                                            },
                                            {
                                                v: "dhcp",
                                                l: "DHCP only"
                                            },
                                            {
                                                v: "manual",
                                                l: "Fixed"
                                            },
                                            {
                                                v: "link-local",
                                                l: "Link-local only"
                                            },
                                            {
                                                v: "ignore",
                                                l: "Ignore"
                                            },
                                            {
                                                v: "disabled",
                                                l: "Off"
                                            }
                                        ]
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

                    // a section whole: every setting nmcli has in it, by the
                    // name nmcli gives it. One it lists choices for is a
                    // box of them (anything else can still be typed), yes
                    // or no a switch, the rest a field.
                    Column {
                        id: whole

                        readonly property var keys: Object.keys(nm.detail ?? {}).filter(k => k.startsWith(win.tab + "."))

                        visible: win.tab !== "common" && win.tab !== "live"
                        width: parent.width
                        spacing: Tokens.t(6)

                        Repeater {
                            model: whole.visible ? whole.keys : []

                            Line {
                                id: setting

                                required property string modelData
                                readonly property string key: modelData
                                readonly property string raw: nm.detail?.[key] ?? ""
                                readonly property var choices: nm.choices[key] ?? null
                                readonly property bool yesNo: !!choices && choices.length === 2 && choices.includes("yes") && choices.includes("no")
                                readonly property bool secret: raw === "<hidden>" || nm.isSecret(key)
                                readonly property bool changed: win.edits[key] !== undefined

                                labelWidth: Math.min(Tokens.t(250), Math.round(edCol.width * 0.42))
                                text: key.slice(win.tab.length + 1)
                                tone: changed ? Colours.hazard : Colours.text

                                Loader {
                                    sourceComponent: win.fixed.includes(setting.key) ? fixedBox : setting.yesNo ? switchBox : setting.choices ? choiceBox : fieldBox
                                }
                                Component {
                                    id: fixedBox

                                    Txt {
                                        height: Tokens.t(26)
                                        text: setting.raw || "—"
                                        color: Colours.label
                                        font.pixelSize: Tokens.font.small
                                    }
                                }
                                Component {
                                    id: switchBox

                                    SetSwitch {
                                        checked: win.val(setting.key) === "yes"
                                        onToggled: win.edit(setting.key, checked ? "yes" : "no")
                                    }
                                }
                                Component {
                                    id: choiceBox

                                    SetCombo {
                                        width: Math.max(Tokens.t(100), Math.min(Tokens.t(280), edCol.width - setting.labelWidth - Tokens.t(40)))
                                        free: true
                                        // (what it is now, too: nmcli shows
                                        // some as a number its list doesn't)
                                        options: setting.choices.includes(win.val(setting.key)) ? setting.choices : [win.val(setting.key)].concat(setting.choices)
                                        value: win.val(setting.key)
                                        onPicked: v => win.edit(setting.key, v)
                                    }
                                }
                                Component {
                                    id: fieldBox

                                    SetField {
                                        width: Math.max(Tokens.t(100), edCol.width - setting.labelWidth - Tokens.t(40))
                                        echoMode: setting.secret ? TextInput.Password : TextInput.Normal
                                        hint: setting.secret && setting.raw ? "kept hidden: type to replace it" : ""
                                        value: setting.secret && !setting.changed ? "" : win.val(setting.key)
                                        onPicked: t => win.edit(setting.key, t)
                                    }
                                }
                            }
                        }
                    }

                    // what the connection has now
                    Column {
                        visible: win.tab === "live"
                        width: parent.width
                        spacing: Tokens.t(4)

                        Repeater {
                            model: win.tab === "live" ? win.liveKeys : []

                            Row {
                                id: fact

                                required property string modelData

                                spacing: Tokens.t(12)

                                Txt {
                                    width: Math.min(Tokens.t(250), Math.round(edCol.width * 0.42))
                                    text: fact.modelData
                                    color: Colours.label
                                    font.pixelSize: Tokens.font.small
                                    elide: Text.ElideRight
                                }
                                TextEdit {
                                    width: edCol.width - Math.min(Tokens.t(250), Math.round(edCol.width * 0.42)) - Tokens.t(20)
                                    readOnly: true
                                    selectByMouse: true
                                    wrapMode: TextEdit.WrapAnywhere
                                    text: nm.detail?.[fact.modelData] ?? ""
                                    color: Colours.text
                                    selectionColor: Colours.coolant
                                    selectedTextColor: Colours.crust
                                    font.family: Tokens.font.mono
                                    font.pixelSize: Tokens.font.small
                                }
                            }
                        }
                    }

                    Txt {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: win.tab === "common" || win.tab === "live" ? "Double-click a connection to bring it up or down. Changes wait for APPLY; a field takes its text on Enter." : "Every setting nmcli has for this part of the profile, by nmcli's name for it (man nm-settings-nmcli says what each does). An empty field clears a setting. Changes wait for APPLY."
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
        property alias tone: name.color
        property real labelWidth: Tokens.t(190)
        default property alias control: holder.data

        spacing: Tokens.t(12)

        Txt {
            id: name

            width: parent.labelWidth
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
