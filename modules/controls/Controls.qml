// modules/controls/Controls.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import qs.config
import qs.services
import qs.components

// The control panel: a plate driven out of a corner of the frame, with
// the quick switches (Wi-Fi, Bluetooth, microphone, airplane mode) as
// console levers, a record key for the screen, keep-awake with how long,
// the night light (its mode and warmth), and volume and brightness rods.
// It lives in a hot corner with no mark (`fromTop`, `atRight`: the window
// picks the corner from bar.side, the top one across from the bar or, along
// a top bar, the bottom right): the pointer in the corner brings it out, a
// finger's stroke in from that stretch of frame or a tap there too. Opened
// by the shortcut, IPC or touch it stays out until a click elsewhere or
// Escape. While a recording runs a red lamp blinks in its corner.
Item {
    id: root

    required property real thickness
    // its corner: driven down out of the top frame rather than up out of
    // the bottom, in the right corner or the left
    property bool fromTop: false
    property bool atRight: true

    property bool isOpen: false
    property bool pinned: false
    // Held out while the pointer is on what lies over its side frame
    // beside the plate (the service bay's edge, and its rail once out:
    // ContentWindow), as it is on its own corner: the bay's rail comes out
    // over the plate and the plate stays. Leaving that, it goes as from
    // its corner.
    property bool edgeHeld: false
    onEdgeHeldChanged: if (!edgeHeld && isOpen && !pinned)
        closeTimer.restart()
    readonly property alias hitbox: clipper
    // a stroke on the plate back toward the frame puts it away, unless its
    // rows would scroll that way instead (ContentWindow)
    readonly property bool canStow: fromTop ? plate.atYEnd : plate.atYBeginning
    // the hot corner's legs, in the top or bottom frame and the side frame
    readonly property alias trigger: corner.along
    readonly property alias triggerSide: corner.side
    readonly property bool triggerHovered: corner.hovered
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    // two lever tiles and the gap between
    readonly property real rowWidth: Tokens.s(170) * 2 + Tokens.s(8)
    readonly property real frameEdge: height - thickness
    // in the corner: no gusset at the side frame, one bracing it into the
    // side frame instead, so much more plate across the edge it comes out of
    readonly property real brace: gusset

    // 0 in the frame .. 1 up; driven by `Drive`, never bound
    property real reveal: 0
    readonly property real bodyWidth: content.implicitWidth + gap * 2
    // no taller than the screen leaves above the frame
    readonly property real bodyHeight: Math.min(content.implicitHeight + gap * 2, height - thickness * 2 - brace - Tokens.s(24))

    // the clock for the record timer and keep-awake countdown
    property real now: Date.now()

    function open(pin: bool): void {
        if (!Config.controls.enabled)
            return;
        closeTimer.stop();
        isOpen = true;
        Stacking.raise("controls");
        if (pin) {
            pinned = true;
            keys.forceActiveFocus();
        }
        radios.refresh();
    }

    function close(): void {
        closeTimer.stop();
        pinned = false;
        isOpen = false;
        awake.expanded = false;
        night.expanded = false;
    }

    function toggle(): void {
        if (isOpen)
            close();
        else
            open(true);
    }

    Drive {
        target: root
        sound: "controls"
        open: root.isOpen
        stroke: Tokens.anim.osdStroke
        // a panel's own pair of sounds, not the drawers'
        soundOut: "panel-out"
        soundIn: "panel-in"
        kick: kick
        axis: "y"
        outward: root.fromTop ? 1 : -1
    }

    Timer {
        id: closeTimer

        interval: 300
        onTriggered: if (!root.pinned && !root.edgeHeld && !corner.hovered && !plateHover.hovered) {
            root.isOpen = false;
            awake.expanded = false;
        }
    }

    Timer {
        running: root.reveal > 0 && (Recorder.recording || KeepAwake.minutes > 0)
        interval: 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = Date.now()
    }

    // ---- airplane mode: every radio soft-blocked (rfkill) ----
    QtObject {
        id: radios

        property bool silent: false

        function refresh(): void {
            if (!rfkillRead.running)
                rfkillRead.running = true;
        }
        function set(on: bool): void {
            silent = on;
            Quickshell.execDetached(["rfkill", on ? "block" : "unblock", "all"]);
            settle.restart();
        }
    }
    Process {
        id: rfkillRead

        command: ["rfkill", "-n", "-o", "SOFT"]
        stdout: StdioCollector {
            onStreamFinished: {
                const states = text.split("\n").map(s => s.trim()).filter(s => s.length > 0);
                radios.silent = states.length > 0 && states.every(s => s === "blocked");
            }
        }
    }
    Timer {
        id: settle

        interval: 400
        onTriggered: radios.refresh()
    }
    Timer {
        running: root.reveal > 0
        interval: 3000
        repeat: true
        onTriggered: radios.refresh()
    }

    // ---- where it lives: a corner, unmarked; a red lamp there while a
    // recording runs ----
    Rectangle {
        id: mark

        property bool blink: true

        x: root.atRight ? root.width - root.thickness - Tokens.s(14) - width : root.thickness + Tokens.s(14)
        y: (root.fromTop ? root.thickness / 2 : root.height - root.thickness / 2) - height / 2
        width: Tokens.s(26)
        height: 2
        visible: Config.controls.enabled && root.thickness > 2 && Recorder.recording
        color: blink ? Colours.accent : Colours.accentDim

        Timer {
            running: mark.visible
            interval: 600
            repeat: true
            onTriggered: mark.blink = !mark.blink
            onRunningChanged: mark.blink = true
        }
    }

    // the corner that brings it out
    CornerTrigger {
        id: corner

        thickness: root.thickness
        fromTop: root.fromTop
        atRight: root.atRight
        // out, the frame the plate stands on is its own as far as it goes
        alongReach: root.isOpen ? root.thickness + root.bodyWidth + root.gusset : 0
        sideReach: root.isOpen ? root.thickness + root.bodyHeight + root.brace : 0
        on: Config.controls.enabled && Config.controls.showOnHover && root.thickness > 0

        onHoveredChanged: {
            if (hovered) {
                root.open(false);
            } else if (!root.pinned) {
                closeTimer.restart();
            }
        }
    }

    Item {
        id: clipper

        // from a pixel inside the side frame: its hairline stops across it
        x: root.atRight ? root.width - root.thickness + 1 - width : root.thickness - 1
        width: root.bodyWidth + root.gusset + 2
        height: (root.bodyHeight + root.brace + 2) * root.reveal
        y: root.fromTop ? root.thickness - 1 : root.frameEdge + 1 - height
        clip: true
        visible: root.reveal > 0

        HoverHandler {
            id: plateHover

            onHoveredChanged: {
                if (hovered)
                    closeTimer.stop();
                else if (!root.pinned)
                    closeTimer.restart();
            }
        }

        Item {
            id: drawer

            x: 1
            // its frame side stays on the frame edge; the rest slides out
            y: root.fromTop ? 1 - (root.bodyHeight + root.brace) * (1 - Math.min(1, root.reveal)) : root.frameEdge - (root.bodyHeight + root.brace) * root.reveal - clipper.y
            width: root.bodyWidth + root.gusset
            height: root.bodyHeight + root.brace

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the plate joins it (an
            // opaque frame; a see-through one leaves a gap in the line
            // instead, where this strip would only darken the frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                y: root.fromTop ? -1 : drawer.height - 0.25
                width: parent.width
                height: 1.5
                color: Colours.frame
            }
            // and keeps the frame's own row the frame's colour while the
            // plate moves: its knock at the end stop would otherwise push
            // the plate's edge into the frame for an instant (a grey strip)
            // (only over an opaque frame: on a see-through one it would
            // darken that row for good)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                y: root.fromTop ? -drawer.y - kick.y : root.frameEdge - clipper.y - drawer.y - kick.y
                width: parent.width
                height: 1
                color: Colours.frame
            }

            // and the side frame's hairline, where the plate joins it
            Rectangle {
                visible: Colours.panelOpacity >= 1
                x: root.atRight ? drawer.width - 0.5 : -1
                width: 1.5
                height: parent.height
                color: Colours.frame
            }

            MachinedPlate {
                edge: root.fromTop ? "top" : "bottom"
                corner: true
                reversed: root.atRight
                along: root.bodyWidth
                out: root.bodyHeight
                gusset: root.gusset
                cutStart: Tokens.s(12)
                cutEnd: Tokens.s(22)
                notchAt: 0.7
                accent: Colours.coolant
            }

            // taller than the screen (a large font scale on a short
            // screen): the plate stops at the top and its rows scroll
            Flickable {
                id: plate

                Coast {
                    target: plate
                }

                // clear of the far end's gusset, and of the brace under a
                // plate from the bottom
                x: (root.atRight ? root.gusset : 0) + root.gap
                y: root.gap + (root.fromTop ? 0 : root.brace)
                width: content.implicitWidth
                height: root.bodyHeight - root.gap * 2
                contentWidth: content.implicitWidth
                contentHeight: content.implicitHeight
                clip: contentHeight > height
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: content

                    spacing: Tokens.s(8)

                    Item {
                        width: root.rowWidth
                        height: gear.height

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.s(8)

                            Txt {
                                text: "CONTROL"
                                label: true
                                color: Colours.text
                                font.letterSpacing: Tokens.font.trackingWide
                            }
                            Txt {
                                text: "AUX BUS"
                                label: true
                                color: Colours.engraving
                            }
                        }
                        // the settings window (modules/settings)
                        Key {
                            id: gear

                            anchors.right: parent.right
                            width: Tokens.s(34)
                            height: Tokens.s(28)
                            cut: Tokens.s(4)
                            icon: "settings"
                            iconSize: 16
                            onClicked: {
                                root.close();
                                ShellState.summonSettings(false);
                            }
                        }
                    }

                    Grid {
                        columns: 2
                        spacing: Tokens.s(8)

                        LeverSwitch {
                            icon: Network.wifiEnabled ? "wifi" : "wifi_off"
                            label: "WI-FI"
                            checked: Network.wifiEnabled
                            onText: (Network.activeWifi?.name ?? "NO LINK").toUpperCase().slice(0, 14)
                            onToggled: c => Network.setWifiEnabled(c)
                        }
                        LeverSwitch {
                            icon: checked ? "vpn_lock" : "vpn_key_off"
                            label: "VPN"
                            checked: Network.vpnUp || Network.vpnError !== ""
                            busy: Network.vpnBusy
                            colour: Network.vpnDropped || Network.vpnError !== "" ? Colours.accent : Colours.coolant
                            onText: Network.vpnError !== "" ? "NO VPN" : Network.vpnName.toUpperCase().slice(0, 14)
                            offText: Network.vpnDropped ? "DROPPED" : "OFF"
                            onToggled: c => Network.setVpn(c, "")
                        }
                        LeverSwitch {
                            readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter
                            readonly property int linked: Bluetooth.devices.values.filter(d => d.connected).length

                            enabled: !!adapter
                            icon: checked ? "bluetooth" : "bluetooth_disabled"
                            label: "BLUETOOTH"
                            checked: !!adapter?.enabled
                            onText: linked > 0 ? linked + " LINKED" : "ON"
                            onToggled: c => Radios.setBluetooth(c)
                        }
                        LeverSwitch {
                            icon: checked ? "mic" : "mic_off"
                            label: "MICROPHONE"
                            checked: !Audio.sourceMuted
                            onText: "LIVE"
                            offText: "MUTED"
                            onToggled: Audio.toggleSourceMute()
                        }
                        LeverSwitch {
                            icon: "flight"
                            label: "AIRPLANE"
                            checked: radios.silent
                            colour: Colours.hazard
                            onText: "RADIO SILENT"
                            onToggled: c => radios.set(c)
                        }
                    }

                    // notification popups on or held back (the log keeps them)
                    LeverSwitch {
                        visible: Notifs.serving
                        width: root.rowWidth
                        inline: true
                        icon: checked ? "notifications_active" : "notifications_off"
                        label: "ALERTS"
                        checked: !Notifs.silenced
                        onText: Notifs.unread > 0 ? Notifs.unread + " UNREAD" : "SOUNDING"
                        offText: "SILENCED · CRITICAL ONLY"
                        onToggled: c => Notifs.setSilenced(!c)
                    }

                    // a convertible's screen turning with it (services/Tablet)
                    LeverSwitch {
                        visible: Tablet.enabled && Tablet.hasAccel
                        width: root.rowWidth
                        inline: true
                        icon: checked ? "screen_lock_rotation" : "screen_rotation"
                        label: "ROTATION LOCK"
                        checked: Tablet.locked
                        colour: Colours.hazard
                        onText: "HELD · " + (Tablet.orientation || "normal").toUpperCase()
                        offText: Config.tablet.autoRotate === "always" || Tablet.tabletMode ? "TURNS WITH THE MACHINE" : "TURNS IN TABLET MODE"
                        onToggled: c => Tablet.setLocked(c)
                    }

                    // no accelerometer to turn it: the screen is turned by hand
                    // while folded into tablet mode
                    Item {
                        visible: Tablet.enabled && !Tablet.hasAccel && Tablet.tabletMode && Tablet.output !== ""
                        width: root.rowWidth
                        height: Tokens.s(48)

                        CutBox {
                            anchors.fill: parent
                            tl: Tokens.s(8)
                            br: Tokens.s(8)
                            color: Colours.plate
                            borderColor: Colours.edgeStrong
                        }
                        Icon {
                            id: turnIcon

                            x: Tokens.s(14)
                            anchors.verticalCenter: parent.verticalCenter
                            text: "screen_rotation"
                            size: 22
                            color: Colours.label
                        }
                        Txt {
                            x: turnIcon.x + turnIcon.width + Tokens.s(12)
                            anchors.verticalCenter: parent.verticalCenter
                            text: "ROTATE"
                            label: true
                            color: Colours.text
                            font.pixelSize: Tokens.font.tiny
                        }
                        Row {
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.s(10)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.s(6)

                            Key {
                                width: Tokens.s(40)
                                height: Tokens.s(30)
                                icon: "rotate_left"
                                onClicked: Tablet.turnBy(1)
                            }
                            Key {
                                width: Tokens.s(40)
                                height: Tokens.s(30)
                                icon: "screenshot_monitor"
                                lit: Tablet.turned === 0
                                onClicked: Tablet.turnTo(0)
                            }
                            Key {
                                width: Tokens.s(40)
                                height: Tokens.s(30)
                                icon: "rotate_right"
                                onClicked: Tablet.turnBy(3)
                            }
                        }
                    }

                    // ---- record ----
                    Item {
                        width: root.rowWidth
                        height: Tokens.s(60)

                        CutBox {
                            anchors.fill: parent
                            tl: Tokens.s(8)
                            br: Tokens.s(8)
                            color: Recorder.running ? Colours.lampFill(Colours.accent) : Colours.plate
                            borderColor: Recorder.running ? Colours.alpha(Colours.accent, 0.6) : Colours.edgeStrong
                        }

                        // the record key: a red cap in a bezel
                        Item {
                            id: recKey

                            x: Tokens.s(12)
                            anchors.verticalCenter: parent.verticalCenter
                            width: Tokens.s(40)
                            height: Tokens.s(40)

                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: Colours.crust
                                border.color: recMouse.containsMouse ? Colours.overlay1 : Colours.edgeStrong
                                border.width: 1
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                // a square stop while recording, a round cap to start
                                width: Recorder.running ? Tokens.s(14) : Tokens.s(22)
                                height: width
                                radius: Recorder.running ? 2 : width / 2
                                color: Colours.accent
                                opacity: recMouse.pressed ? 0.7 : 1
                            }
                            MouseArea {
                                id: recMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play(Recorder.running ? "lever-off" : "lever-on");
                                    // (out of the way of the region or window picker)
                                    if (!Recorder.running && (Recorder.region || Recorder.window))
                                        root.close();
                                    Recorder.toggle();
                                }
                            }
                        }
                        Column {
                            x: recKey.x + recKey.width + Tokens.s(12)
                            anchors.verticalCenter: parent.verticalCenter
                            // up to the option keys: the text at 1.1 needs it
                            width: recOptions.x - x - 2
                            spacing: Tokens.s(4)

                            Txt {
                                width: parent.width
                                elide: Text.ElideRight
                                text: Recorder.recording ? "RECORDING" : Recorder.running ? (Recorder.window ? "PICK A WINDOW" : "PICK A REGION") : "RECORD SCREEN"
                                label: true
                                color: Recorder.running ? Colours.accent : Colours.text
                                font.pixelSize: Tokens.font.tiny
                            }
                            Txt {
                                readonly property int secs: Recorder.recording ? Math.max(0, Math.floor((root.now - Recorder.startedAt) / 1000)) : 0

                                width: parent.width
                                elide: Text.ElideRight
                                text: Recorder.recording ? Math.floor(secs / 60) + ":" + String(secs % 60).padStart(2, "0") : Recorder.window ? "WINDOW" : Recorder.region ? "REGION" : "FOCUSED SCREEN"
                                color: Recorder.recording ? Colours.bright : Colours.engraving
                                font.pixelSize: Tokens.font.small
                                font.weight: Font.Bold
                            }
                        }
                        Row {
                            id: recOptions

                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.s(10)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.s(6)

                            // what is recorded, in turn: the focused screen,
                            // a region, a window picked in the switcher
                            Key {
                                width: Tokens.s(44)
                                height: Tokens.s(38)
                                icon: Recorder.window ? "web_asset" : "crop"
                                iconSize: 18
                                latch: true
                                lit: Recorder.region || Recorder.window
                                enabled: !Recorder.running
                                onClicked: {
                                    const next = Recorder.window ? "screen" : Recorder.region ? "window" : "region";
                                    Recorder.region = next === "region";
                                    Recorder.window = next === "window";
                                }
                            }
                            Key {
                                width: Tokens.s(44)
                                height: Tokens.s(38)
                                icon: Recorder.sound ? "volume_up" : "volume_off"
                                iconSize: 18
                                latch: true
                                lit: Recorder.sound
                                enabled: !Recorder.running
                                onClicked: Recorder.sound = !Recorder.sound
                            }
                            Key {
                                width: Tokens.s(44)
                                height: Tokens.s(38)
                                icon: Recorder.mic ? "mic" : "mic_off"
                                iconSize: 18
                                latch: true
                                lit: Recorder.mic
                                enabled: !Recorder.running
                                onClicked: Recorder.mic = !Recorder.mic
                            }
                        }
                    }

                    // ---- keep awake: a drop-down of how long ----
                    Item {
                        id: awake

                        property bool expanded: false
                        // the bar that is always there; the choices hang under it
                        readonly property real head: Tokens.s(48)

                        width: root.rowWidth
                        height: head + (expanded ? choices.height + Tokens.s(8) : 0)
                        clip: true

                        Behavior on height {
                            Anim {
                                duration: Tokens.anim.fast
                            }
                        }

                        CutBox {
                            width: parent.width
                            height: awake.head
                            tl: Tokens.s(8)
                            br: awake.expanded ? 0 : Tokens.s(8)
                            color: KeepAwake.active ? Colours.lampFill(Colours.hazard) : awakeMouse.containsMouse ? Colours.plateRaised : Colours.plate
                            borderColor: KeepAwake.active ? Colours.alpha(Colours.hazard, 0.6) : Colours.edgeStrong
                        }
                        Icon {
                            id: awakeIcon

                            x: Tokens.s(14)
                            y: (awake.head - height) / 2
                            text: "coffee"
                            size: 22
                            fill: KeepAwake.active ? 1 : 0
                            color: KeepAwake.active ? Colours.hazard : Colours.label
                        }
                        Txt {
                            x: awakeIcon.x + awakeIcon.width + Tokens.s(12)
                            y: (awake.head - height) / 2
                            text: "KEEP AWAKE"
                            label: true
                            color: KeepAwake.active ? Colours.bright : Colours.text
                            font.pixelSize: Tokens.font.tiny
                        }
                        Row {
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.s(12)
                            y: (awake.head - height) / 2
                            spacing: Tokens.s(6)

                            Txt {
                                anchors.verticalCenter: parent.verticalCenter
                                text: KeepAwake.remaining(root.now)
                                label: true
                                color: KeepAwake.active ? Colours.hazard : Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                            }
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "expand_more"
                                size: 18
                                color: Colours.label
                                rotation: awake.expanded ? 180 : 0

                                Behavior on rotation {
                                    Anim {
                                        duration: Tokens.anim.fast
                                    }
                                }
                            }
                        }
                        MouseArea {
                            id: awakeMouse

                            width: parent.width
                            height: awake.head
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Sounds.play("tab");
                                awake.expanded = !awake.expanded;
                            }
                        }

                        Row {
                            id: choices

                            y: awake.head + Tokens.s(8)
                            spacing: Tokens.s(6)

                            Repeater {
                                model: KeepAwake.choices

                                Key {
                                    required property int modelData

                                    width: (root.rowWidth - Tokens.s(6) * 5) / 6
                                    height: Tokens.s(32)
                                    text: KeepAwake.label(modelData)
                                    latch: true
                                    lit: KeepAwake.minutes === modelData
                                    lamp: Colours.hazard
                                    onClicked: {
                                        KeepAwake.set(modelData);
                                        root.now = Date.now();
                                        awake.expanded = false;
                                    }
                                }
                            }
                        }
                    }

                    // ---- night light: a drop-down of the mode and the warmth ----
                    Item {
                        id: night

                        property bool expanded: false
                        readonly property bool warm: NightLight.warm
                        readonly property color tint: Colours.peach
                        readonly property real head: Tokens.s(48)

                        function clock(t: real): string {
                            return Qt.formatTime(new Date(t), Time.twentyFour ? "HH:mm" : "h:mm AP");
                        }

                        visible: NightLight.enabled
                        width: root.rowWidth
                        height: head + (expanded ? nightBody.height + Tokens.s(8) : 0)
                        clip: true

                        Behavior on height {
                            Anim {
                                duration: Tokens.anim.fast
                            }
                        }

                        CutBox {
                            width: parent.width
                            height: night.head
                            tl: Tokens.s(8)
                            br: night.expanded ? 0 : Tokens.s(8)
                            color: night.warm ? Colours.lampFill(night.tint) : nightMouse.containsMouse ? Colours.plateRaised : Colours.plate
                            borderColor: night.warm ? Colours.alpha(night.tint, 0.6) : Colours.edgeStrong
                        }
                        Icon {
                            id: nightIcon

                            x: Tokens.s(14)
                            y: (night.head - height) / 2
                            text: "nightlight"
                            size: 22
                            fill: night.warm ? 1 : 0
                            color: night.warm ? night.tint : Colours.label
                        }
                        Txt {
                            x: nightIcon.x + nightIcon.width + Tokens.s(12)
                            y: (night.head - height) / 2
                            text: "NIGHT LIGHT"
                            label: true
                            color: night.warm ? Colours.bright : Colours.text
                            font.pixelSize: Tokens.font.tiny
                        }
                        Row {
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.s(12)
                            y: (night.head - height) / 2
                            spacing: Tokens.s(6)

                            Txt {
                                anchors.verticalCenter: parent.verticalCenter
                                // AUTO and what it is at, or a hold and when it ends
                                text: NightLight.mode === "auto" ? (night.warm ? "AUTO · " + NightLight.temperature + "K" : "AUTO") : (NightLight.mode === "on" ? "ON" : "OFF") + " TILL " + night.clock(NightLight.holdUntil)
                                label: true
                                color: night.warm ? night.tint : Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                            }
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "expand_more"
                                size: 18
                                color: Colours.label
                                rotation: night.expanded ? 180 : 0

                                Behavior on rotation {
                                    Anim {
                                        duration: Tokens.anim.fast
                                    }
                                }
                            }
                        }
                        MouseArea {
                            id: nightMouse

                            width: parent.width
                            height: night.head
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Sounds.play("tab");
                                night.expanded = !night.expanded;
                            }
                        }

                        Column {
                            id: nightBody

                            y: night.head + Tokens.s(8)
                            width: parent.width
                            spacing: Tokens.s(8)

                            // AUTO follows the sun; ON and OFF hold till it next turns
                            Row {
                                spacing: Tokens.s(6)

                                Repeater {
                                    model: [["auto", "AUTO"], ["on", "ON"], ["off", "OFF"]]

                                    Key {
                                        required property var modelData

                                        width: (root.rowWidth - Tokens.s(6) * 2) / 3
                                        height: Tokens.s(32)
                                        text: modelData[1]
                                        latch: true
                                        lit: NightLight.mode === modelData[0]
                                        lamp: night.tint
                                        onClicked: NightLight.setMode(modelData[0])
                                    }
                                }
                            }
                            // the night's warmth: further right is warmer
                            Row {
                                spacing: Tokens.s(10)

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "thermostat"
                                    size: 20
                                    color: Colours.label
                                }
                                RodBar {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: root.rowWidth - Tokens.s(28) - Tokens.s(18) - kelvin.width
                                    height: Tokens.s(14)
                                    cells: 30
                                    interactive: true
                                    detents: true
                                    marker: true
                                    step: 0.02
                                    value: (NightLight.day - NightLight.night) / Math.max(1, NightLight.day - 1500)
                                    colour: night.tint
                                    onMoved: v => NightLight.setNight(NightLight.day - v * (NightLight.day - 1500))
                                }
                                Txt {
                                    id: kelvin

                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(Tokens.s(46), implicitWidth)
                                    horizontalAlignment: Text.AlignRight
                                    text: NightLight.night + "K"
                                    label: true
                                    color: Colours.text
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                            // when
                            Txt {
                                width: parent.width
                                text: NightLight.fixed ? "WARM " + Config.nightLight.schedule.replace("-", " – ") : (NightLight.located ? "" : "NO PLACE YET · ") + "SUNRISE " + night.clock(NightLight.sun.rise) + " · SUNSET " + night.clock(NightLight.sun.set)
                                label: true
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                                elide: Text.ElideRight
                            }
                        }
                    }

                    // ---- levels ----
                    Repeater {
                        model: Brightness.available ? 2 : 1

                        Row {
                            id: level

                            required property int index
                            readonly property bool volume: index === 0

                            spacing: Tokens.s(10)

                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: level.volume ? Audio.volumeIcon(Audio.volume, Audio.muted) : "brightness_medium"
                                size: 20
                                color: level.volume && Audio.muted ? Colours.accent : Colours.label

                                MouseArea {
                                    anchors.fill: parent
                                    enabled: level.volume
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Sounds.play(!Audio.muted ? "lever-off" : "lever-on");
                                        Audio.toggleMute();
                                    }
                                }
                            }
                            RodBar {
                                anchors.verticalCenter: parent.verticalCenter
                                width: root.rowWidth - Tokens.s(28) - Tokens.s(18) - pct.width
                                height: Tokens.s(14)
                                cells: 30
                                interactive: true
                                marker: true
                                // volume runs to 150%, the last third in amber
                                value: level.volume ? Audio.volume / 1.5 : Brightness.value
                                overFrom: level.volume ? 1 / 1.5 : 1.01
                                colour: level.volume ? (Audio.muted ? Colours.overlay0 : Colours.coolant) : Colours.hazard
                                onMoved: v => level.volume ? Audio.setVolume(v * 1.5) : Brightness.set(v)
                            }
                            Txt {
                                id: pct

                                anchors.verticalCenter: parent.verticalCenter
                                // wide enough for three digits when the text outgrows the UI scale:
                                // measured on a fixed string, less its trailing tracking, so the rod
                                // keeps its width as the value moves
                                width: Math.max(Tokens.s(34), Math.ceil(widest.implicitWidth - font.letterSpacing))
                                horizontalAlignment: Text.AlignRight
                                text: Math.round((level.volume ? Audio.volume : Brightness.value) * 100) + "%"
                                label: true
                                color: Colours.text
                                font.pixelSize: Tokens.font.tiny

                                Txt {
                                    id: widest

                                    visible: false
                                    text: "100%"
                                    label: true
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Item {
        id: keys

        focus: root.pinned
        Keys.onEscapePressed: root.close()
    }
}
