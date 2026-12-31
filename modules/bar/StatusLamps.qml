// modules/bar/StatusLamps.qml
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
//   network      lit steady red when disconnected. With bar.status.vpn, a VPN
//                shows here too: a padlocked link while one is up (amber
//                while it switches), flashing red when one dropped (see
//                services/Network.qml)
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
//   battery      a vertical rod (lying down on a wide bar); flashes red
//                when low and discharging
//   notifications  lit amber while some wait unread, flashing red for a
//                critical one; a struck-out bell while silenced. Hover
//                for the latest few, click for the event log (the hover
//                panel goes), right-click to silence
// Along the top or bottom of the screen (`horizontal`) the lamps run in one
// row of squares as tall as the bar leaves room for, the battery lying at
// the end of it with its percentage beside it; hover opens the panels as
// on the usual bar.
Item {
    id: root

    required property Item popouts
    readonly property string popoutName: ""
    // Which lamps are fitted. `shown` must come from these and not from the
    // lamps' `visible`: an item inside a hidden one reads as not visible, so
    // once the whole block was hidden (every lamp off while services were
    // still starting) it could never show again.
    readonly property bool alarmsOn: Config.bar.status.alarms && Config.alarms.enabled
    // for the rig: whether the lock lamps are being read
    readonly property bool lockKeysPolling: locks.running
    readonly property bool capsOn: Config.bar.status.lockKeys && locks.capsLock
    readonly property bool numOn: Config.bar.status.lockKeys && locks.numLock
    readonly property bool layerOn: Config.bar.status.submap && Hypr.submap.length > 0
    readonly property bool kbOn: Config.bar.status.kbLayout && Hypr.kbLayout.length > 0
    readonly property bool audioOn: Config.bar.status.audio && Audio.ready
    readonly property bool micOn: Config.bar.status.microphone && !!Audio.source?.ready
    readonly property bool micMuted: micOn && Audio.sourceMuted
    readonly property bool netOn: Config.bar.status.network && Network.devices.length > 0
    // the VPN rides on the network lamp now (bar.status.vpn); its slot stays
    // in `fitted`, never filled
    readonly property bool vpnOn: false
    readonly property bool btOn: Config.bar.status.bluetooth && !!Bluetooth.defaultAdapter
    readonly property bool batteryOn: Config.bar.status.battery && UPower.displayDevice.isLaptopBattery
    readonly property bool notifsOn: Config.bar.status.notifications && Notifs.serving
    readonly property bool updatesOn: Config.bar.status.updates && Updates.available
    readonly property bool drivesOn: Config.bar.status.drives && Drives.enabled && Drives.drives.length > 0
    readonly property bool lampsOn: Config.bar.status.lamps && Lamps.lamps.length > 0
    readonly property bool shown: alarmsOn || capsOn || numOn || layerOn || kbOn || audioOn || micOn || netOn || vpnOn || btOn || batteryOn || notifsOn || updatesOn || drivesOn || lampsOn

    function anchorFor(name: string): Item {
        return ({
                alarms: alarmLamp,
                notifs: notifLamp,
                audio: audioLamp,
                network: netLamp,
                vpn: netLamp,
                bluetooth: btLamp,
                battery: battery,
                kblayout: kbLamp,
                updates: updLamp,
                drives: drivesLamp,
                lamps: scriptLamps.itemAt(0)
            })[name] ?? null;
    }

    // A wide bar (bar.width, `wide` from the bar) holds the lamps two
    // abreast in a grid that grows with it, an odd last lamp centred under
    // the pair above; the battery lies on its side under them. There a
    // lamp's panel opens on a click, not on hover (see Bar.qml), and the
    // click's own action moves to the middle or right button.
    property bool wide: false
    // panels open on a click (a wide bar, or bar.clickToOpen), and the
    // click's own action moves to the middle or right button
    property bool clicks: wide
    property bool horizontal: false
    // the bar's size across its edge: its own bar's, since a screen can
    // have a bar of a size of its own (the bar hands it over)
    property int across: Tokens.bar.widthOf(horizontal)
    readonly property int inner: across - Tokens.s(6) * 2
    readonly property int columns: wide ? 2 : 1
    readonly property int cellGap: Tokens.s(3)
    // lying along the bar: a square as tall as the plate leaves room for
    readonly property real rowSide: root.inner - Tokens.s(4) * 2
    readonly property real lampWidth: horizontal ? rowSide : columns === 2 ? Math.floor((root.inner - cellGap * 3) / 2) : root.inner - cellGap * 2
    // on a wide bar each lamp is a square, centred in its column: as wide
    // as the column, capped so a very wide bar leaves room for the SCRAM
    // below
    readonly property real lampHeight: horizontal ? rowSide : wide ? Math.min(lampWidth, Tokens.s(38)) : Tokens.s(28)
    readonly property real lampSide: wide || horizontal ? lampHeight : lampWidth
    readonly property int lampIcon: Math.round(17 * lampHeight / Tokens.s(28))
    // which fixed lamps are fitted, in order; each takes the next slot
    readonly property list<bool> fitted: [alarmsOn, capsOn, numOn, layerOn, kbOn, audioOn || micOn, netOn, vpnOn, btOn, notifsOn, updatesOn, drivesOn]
    readonly property int fixedCount: fitted.filter(f => f).length
    readonly property int lampCount: fixedCount + scriptLamps.count
    function slotOf(k: int): int {
        let n = 0;
        for (let i = 0; i < k; i++)
            if (fitted[i])
                n++;
        return n;
    }
    function cellX(slot: int): real {
        if (horizontal)
            return slot * (lampWidth + cellGap);
        if (columns === 1)
            return 0;
        // the odd one out at the end sits centred
        if (slot === lampCount - 1 && lampCount % 2 === 1)
            return (lampWidth + cellGap) / 2;
        return (slot % 2) * (lampWidth + cellGap);
    }
    function cellY(slot: int): real {
        if (horizontal)
            return 0;
        return Math.floor(slot / columns) * (lampHeight + cellGap);
    }
    // a panel: on hover on the usual bar, by a click on a wide one
    function hover(name: string, item: Item): void {
        if (!clicks)
            root.popouts.hoverOpen(name, item);
    }
    // any lamp at all over the rod (the grid of none is left out, gap and all)
    readonly property bool anyLamp: lampCount > 0

    implicitWidth: horizontal ? column.implicitWidth + Tokens.s(4) * 2 : root.inner
    implicitHeight: horizontal ? root.inner : column.implicitHeight + Tokens.s(5) * 2

    Behavior on implicitHeight {
        enabled: !root.horizontal
        Anim {
            duration: Tokens.anim.fast
        }
    }
    Behavior on implicitWidth {
        enabled: root.horizontal
        Anim {
            duration: Tokens.anim.fast
        }
    }

    LockKeys {
        id: locks

        // no polling for lamps turned off, on dark screens or behind the lock. Not
        // gated on this item's visibility: `shown`, which the bar shows it
        // by, is made from the lamps themselves
        running: Config.bar.status.lockKeys && Idle.watched
    }

    Plate {
        anchors.fill: parent
    }

    // the lamps over the battery, or (lying along the bar) beside it
    Grid {
        id: column

        // held by its foot: when a lamp is fitted the block grows upward
        // (the bar's slack is above it), so the lamps under the new one
        // stay where they are and the ones over it ride up
        x: root.horizontal ? Tokens.s(4) : (parent.width - width) / 2
        y: root.horizontal ? (parent.height - height) / 2 : parent.height - height - Tokens.s(5)
        columns: root.horizontal ? 2 : 1
        spacing: Tokens.s(3)
        horizontalItemAlignment: Grid.AlignHCenter
        verticalItemAlignment: Grid.AlignVCenter

        // laid out by hand (slotOf/cellX/cellY): a Grid can't centre an
        // odd last lamp
        Item {
            visible: root.anyLamp
            width: root.horizontal ? root.lampCount * (root.lampWidth + root.cellGap) - root.cellGap : root.columns === 2 ? root.lampWidth * 2 + root.cellGap : root.lampWidth
            height: root.horizontal ? root.lampHeight : Math.ceil(root.lampCount / root.columns) * (root.lampHeight + root.cellGap) - root.cellGap

            GridLamp {
                id: alarmLamp
                k: 0

                visible: root.alarmsOn
                icon: "warning"
                iconFill: Alarms.unacked > 0 || Alarms.standing > 0 ? 1 : 0
                colour: Colours.label
                lit: Alarms.unacked > 0 || Alarms.standing > 0
                alarm: Alarms.unacked > 0
                onHorn: true
                lampColour: Alarms.unacked > 0 && Alarms.severe ? Colours.accent : Colours.hazard
                onClicked: m => {
                    if (m.button === Qt.LeftButton)
                        root.popouts.openPinned("alarms", alarmLamp);
                    else
                        Alarms.ack();
                }
                onHoveredChanged: if (hovered)
                    root.hover("alarms", alarmLamp)
            }
            GridLamp {
                k: 1
                visible: root.capsOn
                text: "CAPS"
                pointing: false
                lit: true
                lampColour: Colours.hazard
                onHoveredChanged: if (hovered)
                    root.hover("", null)
            }
            GridLamp {
                k: 2
                visible: root.numOn
                text: "NUM"
                pointing: false
                lit: true
                lampColour: Colours.coolant
                onHoveredChanged: if (hovered)
                    root.hover("", null)
            }
            GridLamp {
                k: 3
                visible: root.layerOn
                // as much of the name as the window holds
                text: Hypr.submap.toUpperCase().slice(0, 4)
                lit: true
                lampColour: Colours.coolant
                onClicked: {
                    Sounds.play("lever-off");
                    Hypr.leaveSubmap();
                }
                onHoveredChanged: if (hovered)
                    root.hover("", null)
            }
            GridLamp {
                id: kbLamp
                k: 4

                visible: root.kbOn
                text: Hypr.kbLayout
                colour: Colours.label
                onClicked: if (root.clicks)
                    root.popouts.openPinned("kblayout", kbLamp)
                onHoveredChanged: if (hovered)
                    root.hover("kblayout", kbLamp)
            }
            GridLamp {
                id: audioLamp
                k: 5

                // with the output lamp switched off, it stands in for the mic
                readonly property bool output: root.audioOn

                visible: root.audioOn || root.micOn
                icon: output ? Audio.volumeIcon(Audio.volume, Audio.muted) : Audio.sourceMuted ? "mic_off" : "mic"
                lit: (output && Audio.muted) || root.micMuted
                lampColour: output && Audio.muted ? Colours.accent : Colours.hazard
                onClicked: m => {
                    // wide: left opens the panel, middle mutes the output
                    if (root.clicks && m.button === Qt.LeftButton)
                        root.popouts.openPinned("audio", audioLamp);
                    else if (output && m.button === (root.clicks ? Qt.MiddleButton : Qt.LeftButton)) {
                        Sounds.play(Audio.muted ? "lever-on" : "lever-off");
                        Audio.toggleMute();
                    } else {
                        Sounds.play(Audio.sourceMuted ? "lever-on" : "lever-off");
                        Audio.toggleSourceMute();
                    }
                }
                onWheel: w => {
                    if (!Config.bar.scroll.volume || !output)
                        return;
                    const n = Scroll.notches(audioLamp, w, false);
                    for (let i = 0; i < Math.abs(n); i++)
                        n > 0 ? Audio.increment() : Audio.decrement();
                }
                onHoveredChanged: if (hovered)
                    root.hover("audio", audioLamp)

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
            GridLamp {
                id: netLamp
                k: 6

                // the VPN shows on this lamp, not one of its own: a padlock
                // on the link while one is up or coming up (amber while it
                // switches), flashing red when one dropped
                readonly property bool vpnShown: Config.bar.status.vpn && Network.vpnAvailable
                readonly property bool vpnLocked: vpnShown && (Network.vpnUp || Network.vpnBusy)

                visible: root.netOn
                icon: !Network.connected ? Network.icon : vpnLocked ? (Network.ethernet ? "vpn_lock" : "wifi_lock") : Network.icon
                colour: vpnLocked && Network.vpnBusy ? Colours.hazard : Colours.coolant
                lit: !Network.connected || (vpnShown && Network.vpnDropped)
                // steady red when the link is down; it flashes only for a
                // dropped VPN
                alarm: vpnShown && Network.vpnDropped
                lampColour: Colours.accent
                onClicked: if (root.clicks)
                    root.popouts.openPinned("network", netLamp)
                onHoveredChanged: if (hovered)
                    root.hover("network", netLamp)
            }
            GridLamp {
                id: btLamp
                k: 8

                readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter
                readonly property bool anyConnected: Bluetooth.devices.values.some(d => d.connected)

                visible: root.btOn
                icon: !adapter?.enabled ? "bluetooth_disabled" : anyConnected ? "bluetooth_connected" : "bluetooth"
                colour: !adapter?.enabled ? Colours.engraving : anyConnected ? Colours.coolant : Colours.label
                // wide: left opens the panel, right switches the radio
                onClicked: m => {
                    if (root.clicks && m.button === Qt.LeftButton)
                        root.popouts.openPinned("bluetooth", btLamp);
                    else if (adapter && (!root.clicks || m.button === Qt.RightButton)) {
                        Sounds.play(adapter.enabled ? "lever-off" : "lever-on");
                        Radios.setBluetooth(!adapter.enabled);
                    }
                }
                onHoveredChanged: if (hovered)
                    root.hover("bluetooth", btLamp)
            }
            GridLamp {
                id: notifLamp
                k: 9

                visible: root.notifsOn
                icon: Notifs.silenced ? "notifications_off" : Notifs.unread > 0 ? "notifications_active" : "notifications"
                iconFill: Notifs.unread > 0 ? 1 : 0
                colour: Notifs.silenced ? Colours.engraving : Colours.label
                lit: Notifs.unread > 0
                alarm: Notifs.alarm
                lampColour: Notifs.alarm ? Colours.accent : Colours.hazard
                onClicked: m => {
                    // wide: left opens the panel, middle the event log
                    if (root.clicks && m.button === Qt.LeftButton) {
                        if (!Notifs.logOpen)
                            root.popouts.openPinned("notifs", notifLamp);
                    } else if (m.button === (root.clicks ? Qt.MiddleButton : Qt.LeftButton)) {
                        root.popouts.close();
                        ShellState.logRequested(true);
                    } else {
                        // (over: the toast that says which stays quiet)
                        Sounds.over(Notifs.silenced ? "lever-on" : "lever-off");
                        Notifs.setSilenced(!Notifs.silenced);
                    }
                }
                onHoveredChanged: if (hovered && !Notifs.logOpen)
                    root.hover("notifs", notifLamp)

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
            GridLamp {
                id: updLamp
                k: 10

                visible: root.updatesOn
                icon: Updates.reboot ? "restart_alt" : "system_update_alt"
                iconFill: Updates.pending || Updates.reboot ? 1 : 0
                colour: Colours.label
                lit: Updates.pending || Updates.reboot
                lampColour: Colours.hazard
                onClicked: m => {
                    if (m.button === Qt.LeftButton)
                        root.popouts.openPinned("updates", updLamp);
                    else {
                        Sounds.play("tick");
                        Updates.check();
                    }
                }
                onHoveredChanged: if (hovered)
                    root.hover("updates", updLamp)
            }
            GridLamp {
                id: drivesLamp
                k: 11

                visible: root.drivesOn
                icon: Drives.drives.some(d => d.bus === "usb") ? "usb" : "sd_card"
                iconFill: Drives.mounted > 0 ? 1 : 0
                colour: Colours.label
                lit: Drives.mounted > 0
                lampColour: Colours.coolant
                onClicked: m => {
                    if (m.button === Qt.LeftButton)
                        root.popouts.openPinned("drives", drivesLamp);
                    else {
                        Sounds.play("tick");
                        Drives.refresh();
                    }
                }
                onHoveredChanged: if (hovered)
                    root.hover("drives", drivesLamp)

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

                GridLamp {
                    id: scriptLamp

                    required property var modelData
                    required property int index

                    k: -1
                    slot: root.fixedCount + index

                    icon: modelData.icon
                    iconFill: 1
                    colour: Colours.label
                    lit: true
                    alarm: modelData.level === "error"
                    lampColour: modelData.level === "error" ? Colours.accent : modelData.level === "warn" ? Colours.hazard : modelData.level === "ok" ? Colours.uranium : Colours.coolant
                    onClicked: m => {
                        if (m.button === Qt.LeftButton)
                            root.popouts.openPinned("lamps", scriptLamp);
                        else {
                            // (lead: the lamps are made again as one goes, and the panel
                            // out for this one takes to the next without a word)
                            Sounds.lead("dismiss");
                            Lamps.clear(modelData.key);
                        }
                    }
                    onHoveredChanged: if (hovered)
                        root.hover("lamps", scriptLamp)
                }
            }
        }
        BatteryRod {
            id: battery

            horizontal: root.wide
            inline: root.horizontal
            across: root.rowSide
            barInner: root.inner
            visible: root.batteryOn
            onClicked: if (root.clicks)
                root.popouts.openPinned("battery", battery)
            onHoveredChanged: if (hovered)
                root.hover("battery", battery)
        }
    }

    // a lamp in the grid: `k` is its place in `fitted`
    component GridLamp: Lamp {
        property int k
        property int slot: root.slotOf(k)

        x: root.cellX(slot) + (root.lampWidth - root.lampSide) / 2
        y: root.cellY(slot)
        width: root.lampSide
        height: root.lampHeight
        iconSize: root.lampIcon
        lift: true
    }
}
