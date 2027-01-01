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
// It is the first panel done in both looks (services/Look): in the plain
// one it is a rounded sheet that stands clear of the corner.
Item {
    id: root

    // done in both looks, and all that is in it
    readonly property bool dressed: true
    readonly property LookSet look: Look.of(root)

    required property real thickness
    // its corner: driven down out of the top frame rather than up out of
    // the bottom, in the right corner or the left
    property bool fromTop: false
    property bool atRight: true

    property bool isOpen: false
    onIsOpenChanged: if (!isOpen)
        plate.letGo()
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
    readonly property real gusset: look.skirt
    readonly property real gap: look.pad
    // two lever tiles and the gap between
    readonly property real rowWidth: look.tile * 2 + Tokens.s(8)
    readonly property real frameEdge: height - thickness
    // in the corner: no gusset at the side frame, one bracing it into the
    // side frame instead, so much more plate across the edge it comes out of
    readonly property real brace: gusset

    // 0 in the frame .. 1 up; driven by `Drive`, never bound
    property real reveal: 0
    // how much of the plate is out of the frame: all of one that is not
    // joined to it, which fades in where it stands
    readonly property real drawn: look.joined ? reveal : 1
    // How big its rows are drawn (controls.scale): laid out at their full
    // size and drawn smaller, all of them alike, so the plate is about as
    // tall as the apparatus rack and not most of the screen. Their text is
    // drawn from outlines then (Zoom.framedLens), which stay sharp. Only the
    // plate joined to the frame: the plain look's sheet is sized by its
    // text and keeps its targets large enough for a finger.
    readonly property real shrink: look.joined ? Math.max(0.5, Math.min(1, Config.controls.scale)) : 1
    readonly property bool shrunk: shrink !== 1 && reveal > 0
    onShrunkChanged: countShrunk(shrunk ? 1 : -1)
    Component.onDestruction: if (shrunk)
        countShrunk(-1)
    function countShrunk(by: int): void {
        Zoom.framed += by;
        Zoom.lenses += by;
    }
    // (it includes what a sheet keeps clear of the frame)
    readonly property real bodyWidth: content.implicitWidth * shrink + gap * 2 + look.clear
    // no taller than the screen leaves above the frame
    readonly property real bodyHeight: Math.min(content.implicitHeight * shrink + gap * 2 + look.clear, height - thickness * 2 - brace - Tokens.s(24))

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
        // (short of it, where the plate is not joined to the frame)
        readonly property real lap: root.look.joined ? 1 : -1

        x: root.atRight ? root.width - root.thickness + lap - width : root.thickness - lap
        width: root.bodyWidth + root.gusset + 2 * lap
        height: (root.bodyHeight + root.brace + 2 * lap) * root.drawn
        y: root.fromTop ? root.thickness - lap : root.frameEdge + lap - height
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

            x: clipper.lap
            // its frame side stays on the frame edge; the rest slides out
            y: root.fromTop ? clipper.lap - (root.bodyHeight + root.brace) * (1 - Math.min(1, root.drawn)) : root.frameEdge - (root.bodyHeight + root.brace) * root.drawn - clipper.y
            width: root.bodyWidth + root.gusset
            height: root.bodyHeight + root.brace
            opacity: root.look.joined ? 1 : Math.min(1, root.reveal)

            transform: [
                Translate {
                    id: kick
                },
                // a sheet comes the last of its way as it fades in
                Translate {
                    y: root.look.joined ? 0 : (root.fromTop ? -1 : 1) * Tokens.s(14) * (1 - Math.min(1, root.reveal))
                }
            ]

            // hides the frame's hairline where the plate joins it (an
            // opaque frame; a see-through one leaves a gap in the line
            // instead, where this strip would only darken the frame)
            Rectangle {
                visible: root.look.joined && Colours.panelOpacity >= 1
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
                visible: root.look.joined && Colours.panelOpacity >= 1
                z: 10
                y: root.fromTop ? -drawer.y - kick.y : root.frameEdge - clipper.y - drawer.y - kick.y
                width: parent.width
                height: 1
                color: Colours.frame
            }

            // and the side frame's hairline, where the plate joins it
            Rectangle {
                visible: root.look.joined && Colours.panelOpacity >= 1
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

                // how far past its rows it reaches: a sheet's scroll to
                // its very edge
                readonly property real halo: root.look.halo
                readonly property real bleed: root.look.bleed

                // The control the keyboard is on, or was last: brought
                // into sight, and let go of as the panel shuts, or a key
                // meant for the next one would press it unseen.
                property Item held: null
                readonly property Item focused: Window.activeFocusItem
                onFocusedChanged: {
                    let i = focused;
                    while (i && i !== content)
                        i = i.parent;
                    if (!i)
                        return;
                    held = focused;
                    if (!interactive)
                        return;
                    const room = halo + root.look.gap;
                    const top = held.mapToItem(contentItem, 0, 0).y - room;
                    const bottom = Math.min(top + height, top + held.height * root.shrink + room * 2);
                    contentY = Math.max(0, Math.min(contentHeight - height, top, Math.max(contentY, bottom - height)));
                }
                function letGo(): void {
                    if (held)
                        held.focus = false;
                    held = null;
                }

                // clear of the far end's gusset, and of the brace under a
                // plate from the bottom
                x: (root.atRight ? root.gusset : root.look.clear) + root.gap - halo
                y: root.gap + (root.fromTop ? root.look.clear : root.brace) - bleed
                width: content.implicitWidth * root.shrink + halo * 2
                height: root.bodyHeight - root.gap * 2 - root.look.clear + bleed * 2
                contentWidth: width
                contentHeight: content.implicitHeight * root.shrink + bleed * 2
                clip: contentHeight > height
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: content

                    // what is on it is drawn from outlines while it is
                    // drawn smaller (Zoom.framedLens)
                    readonly property QtObject framedLens: QtObject {
                        readonly property bool on: root.shrunk
                    }

                    x: plate.halo
                    y: plate.bleed
                    spacing: Tokens.s(8)
                    scale: root.shrink
                    transformOrigin: Item.TopLeft

                    Item {
                        width: root.rowWidth
                        height: gear.height

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.s(8)

                            Txt {
                                text: root.look.say("Control", "Controls")
                                panelTitle: true
                            }
                            Txt {
                                text: root.look.say("Aux bus", "")
                                label: true
                                color: Colours.engraving
                            }
                        }
                        // the settings window (modules/settings)
                        Key {
                            id: gear

                            anchors.right: parent.right
                            width: Math.max(Tokens.s(34), root.look.touch)
                            height: Math.max(Tokens.s(28), root.look.touch)
                            cut: Tokens.s(4)
                            icon: "settings"
                            tip: "Settings"
                            iconSize: 16
                            onClicked: {
                                root.close();
                                ShellState.summonSettings(false);
                            }
                        }
                    }

                    // (a Flow, so that a switch may be half a row or a whole one)
                    Flow {
                        width: root.rowWidth
                        spacing: Tokens.s(8)

                        LeverSwitch {
                            icon: Network.wifiEnabled ? "wifi" : "wifi_off"
                            label: "Wi-Fi"
                            checked: Network.wifiEnabled
                            onText: Network.activeWifi?.name ? root.look.name(Network.activeWifi.name) : root.look.say("No link", "Not connected")
                            onToggled: c => Network.setWifiEnabled(c)
                        }
                        LeverSwitch {
                            icon: checked ? "vpn_lock" : "vpn_key_off"
                            label: "VPN"
                            checked: Network.vpnUp || Network.vpnError !== ""
                            busy: Network.vpnBusy
                            colour: Network.vpnDropped || Network.vpnError !== "" ? Colours.accent : Colours.coolant
                            onText: Network.vpnError !== "" ? root.look.say("No VPN", "Failed") : root.look.name(Network.vpnName)
                            offText: Network.vpnDropped ? "Dropped" : "Off"
                            onToggled: c => Network.setVpn(c, "")
                        }
                        LeverSwitch {
                            readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter
                            readonly property int linked: Bluetooth.devices.values.filter(d => d.connected).length

                            enabled: !!adapter
                            icon: checked ? "bluetooth" : "bluetooth_disabled"
                            label: "Bluetooth"
                            checked: !!adapter?.enabled
                            onText: linked > 0 ? linked + root.look.say(" linked", " connected") : "On"
                            offText: adapter ? "Off" : root.look.say("Off", "No adapter")
                            onToggled: c => Radios.setBluetooth(c)
                        }
                        LeverSwitch {
                            icon: checked ? "mic" : "mic_off"
                            label: "Microphone"
                            checked: !Audio.sourceMuted
                            onText: root.look.say("Live", "On")
                            offText: "Muted"
                            onToggled: Audio.toggleSourceMute()
                        }
                        LeverSwitch {
                            icon: "flight"
                            label: root.look.say("Airplane", "Airplane mode")
                            checked: radios.silent
                            colour: Colours.hazard
                            onText: root.look.say("Radio silent", "On")
                            onToggled: c => radios.set(c)
                        }

                        // notification popups on or held back (the log keeps them)
                        LeverSwitch {
                            visible: Notifs.serving
                            // the sixth tile, where the look has room for its words
                            inline: root.look.joined
                            width: inline ? root.rowWidth : implicitWidth
                            icon: checked ? "notifications_active" : "notifications_off"
                            label: root.look.say("Alerts", "Notifications")
                            checked: !Notifs.silenced
                            onText: Notifs.unread > 0 ? Notifs.unread + " unread" : root.look.say("Sounding", "On")
                            offText: root.look.say("Silenced · critical only", "Critical only")
                            onToggled: c => Notifs.setSilenced(!c)
                        }
                    }

                    // a convertible's screen turning with it (services/Tablet)
                    LeverSwitch {
                        visible: Tablet.enabled && Tablet.hasAccel
                        width: root.rowWidth
                        inline: true
                        icon: checked ? "screen_lock_rotation" : "screen_rotation"
                        label: "Rotation lock"
                        checked: Tablet.locked
                        colour: Colours.hazard
                        onText: root.look.say("Held · " + (Tablet.orientation || "normal"), "Locked")
                        offText: Config.tablet.autoRotate === "always" || Tablet.tabletMode ? "Turns with the machine" : "Turns in tablet mode"
                        onToggled: c => Tablet.setLocked(c)
                    }

                    // no accelerometer to turn it: the screen is turned by hand
                    // while folded into tablet mode
                    Item {
                        visible: Tablet.enabled && !Tablet.hasAccel && Tablet.tabletMode && Tablet.output !== ""
                        width: root.rowWidth
                        height: root.look.head

                        Tile {
                            anchors.fill: parent
                        }
                        TileMark {
                            id: turnMark

                            anchors.verticalCenter: parent.verticalCenter
                            icon: "screen_rotation"
                        }
                        Txt {
                            x: turnMark.x + turnMark.width + root.look.gap
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Rotate"
                            label: true
                            color: root.look.text
                            font.pixelSize: root.look.legend
                        }
                        Row {
                            anchors.right: parent.right
                            anchors.rightMargin: root.look.edge
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.s(6)

                            Key {
                                width: Tokens.s(40)
                                height: Math.max(Tokens.s(30), root.look.touch)
                                icon: "rotate_left"
                                tip: "A quarter turn to the left"
                                onClicked: Tablet.turnBy(1)
                            }
                            Key {
                                width: Tokens.s(40)
                                height: Math.max(Tokens.s(30), root.look.touch)
                                icon: "screenshot_monitor"
                                tip: "The screen the right way up"
                                lit: Tablet.turned === 0
                                onClicked: Tablet.turnTo(0)
                            }
                            Key {
                                width: Tokens.s(40)
                                height: Math.max(Tokens.s(30), root.look.touch)
                                icon: "rotate_right"
                                tip: "A quarter turn to the right"
                                onClicked: Tablet.turnBy(3)
                            }
                        }
                    }

                    // ---- record ----
                    Item {
                        width: root.rowWidth
                        height: Tokens.s(60)

                        Tile {
                            anchors.fill: parent
                            // (plain, its words say it: a red key on the
                            // colour of what is on would shout)
                            on: Recorder.running && root.look.joined
                            colour: Colours.accent
                        }

                        // the record key: a red cap in a bezel
                        Item {
                            id: recKey

                            objectName: "recordKey"
                            x: Tokens.s(12)
                            anchors.verticalCenter: parent.verticalCenter
                            width: root.look.mark
                            height: root.look.mark
                            activeFocusOnTab: root.look.tabbed
                            Keys.enabled: root.look.tabbed
                            Keys.onPressed: event => {
                                if (Look.struck(event))
                                    strike();
                            }

                            function strike(): void {
                                Sounds.play(Recorder.running ? "lever-off" : "lever-on");
                                // (out of the way of the region or window picker)
                                if (!Recorder.running && (Recorder.region || Recorder.window))
                                    root.close();
                                Recorder.toggle();
                            }

                            PlainRing {
                                on: recKey.activeFocus
                                round: recKey.width / 2
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: recMouse.containsMouse ? root.look.wellHover : root.look.well
                                border.color: recMouse.containsMouse ? root.look.wellEdgeHover : root.look.wellEdge
                                border.width: 1
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                // a square stop while recording, a round cap to start
                                width: Recorder.running ? root.look.stop : root.look.dot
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
                                onClicked: recKey.strike()
                            }
                        }
                        Column {
                            x: recKey.x + recKey.width + root.look.gap
                            anchors.verticalCenter: parent.verticalCenter
                            // up to the option keys: the text at 1.1 needs it
                            width: recOptions.x - x - 2
                            spacing: root.look.lines

                            Txt {
                                width: parent.width
                                elide: Text.ElideRight
                                text: Recorder.recording ? "Recording" : Recorder.running ? (Recorder.window ? "Pick a window" : "Pick a region") : "Record screen"
                                label: true
                                color: Recorder.running ? root.look.alarm : root.look.text
                                font.pixelSize: root.look.legend
                            }
                            Txt {
                                readonly property int secs: Recorder.recording ? Math.max(0, Math.floor((root.now - Recorder.startedAt) / 1000)) : 0

                                width: parent.width
                                elide: Text.ElideRight
                                text: Recorder.recording ? Math.floor(secs / 60) + ":" + String(secs % 60).padStart(2, "0") : Recorder.window ? root.look.say("WINDOW", "A window") : Recorder.region ? root.look.say("REGION", "A region") : root.look.say("FOCUSED SCREEN", "This screen")
                                color: Recorder.recording ? Colours.bright : root.look.dim
                                font.pixelSize: root.look.value
                                font.weight: root.look.valueWeight
                            }
                        }
                        Row {
                            id: recOptions

                            anchors.right: parent.right
                            anchors.rightMargin: root.look.edge
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.s(6)

                            // what is recorded, in turn: the focused screen,
                            // a region, a window picked in the switcher
                            Key {
                                width: Tokens.s(44)
                                height: Tokens.s(38)
                                icon: Recorder.window ? "web_asset" : "crop"
                                tip: Recorder.window ? "Records one window: press for the whole screen" : Recorder.region ? "Records a part of the screen: press for one window" : "Records the whole screen: press for a part of it"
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
                                tip: Recorder.sound ? "The computer's sound is recorded" : "The computer's sound is left out"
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
                                tip: Recorder.mic ? "The microphone is recorded" : "The microphone is left out"
                                iconSize: 18
                                latch: true
                                lit: Recorder.mic
                                enabled: !Recorder.running
                                onClicked: Recorder.mic = !Recorder.mic
                            }
                        }
                    }

                    // ---- keep awake: a drop-down of how long ----
                    FoldTile {
                        id: awake

                        width: root.rowWidth
                        icon: "coffee"
                        label: "Keep awake"
                        status: KeepAwake.remaining(root.now)
                        on: KeepAwake.active
                        colour: Colours.hazard

                        Row {
                            spacing: Tokens.s(6)

                            Repeater {
                                model: KeepAwake.choices

                                Key {
                                    required property int modelData

                                    width: (awake.room - Tokens.s(6) * 5) / 6
                                    height: Math.max(Tokens.s(32), root.look.touch)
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
                    FoldTile {
                        id: night

                        readonly property bool warm: NightLight.warm
                        readonly property color tint: Colours.peach

                        function clock(t: real): string {
                            return Qt.formatTime(new Date(t), Time.twentyFour ? "HH:mm" : "h:mm AP");
                        }

                        visible: NightLight.enabled
                        width: root.rowWidth
                        icon: "nightlight"
                        label: "Night light"
                        // Auto and what it is at, or a hold and when it ends
                        status: NightLight.mode === "auto" ? (night.warm ? "Auto · " + NightLight.temperature + "K" : "Auto") : (NightLight.mode === "on" ? "On" : "Off") + root.look.say(" till ", " until ") + night.clock(NightLight.holdUntil)
                        on: night.warm
                        colour: night.tint

                        Column {
                            width: night.room
                            spacing: Tokens.s(8)

                            // Auto follows the sun; On and Off hold till it next turns
                            Row {
                                spacing: Tokens.s(6)

                                Repeater {
                                    model: [["auto", "Auto"], ["on", "On"], ["off", "Off"]]

                                    Key {
                                        required property var modelData

                                        width: (night.room - Tokens.s(6) * 2) / 3
                                        height: Math.max(Tokens.s(32), root.look.touch)
                                        text: modelData[1]
                                        latch: true
                                        lit: NightLight.mode === modelData[0]
                                        lamp: night.tint
                                        onClicked: NightLight.setMode(modelData[0])
                                    }
                                }
                            }
                            // the night's warmth: further right is warmer
                            LevelRow {
                                room: night.room
                                icon: "thermostat"
                                reading: NightLight.night + "K"
                                readingWidth: Math.max(Tokens.s(46), widestWidth)
                                detents: true
                                step: 0.02
                                value: (NightLight.day - NightLight.night) / Math.max(1, NightLight.day - 1500)
                                colour: night.tint
                                onMoved: v => NightLight.setNight(NightLight.day - v * (NightLight.day - 1500))
                            }
                            // when
                            Txt {
                                width: parent.width
                                text: NightLight.fixed ? "Warm " + Config.nightLight.schedule.replace("-", " – ") : (NightLight.located ? "" : root.look.say("No place yet · ", "No place set · ")) + "Sunrise " + night.clock(NightLight.sun.rise) + " · Sunset " + night.clock(NightLight.sun.set)
                                label: true
                                color: root.look.dim
                                font.pixelSize: root.look.note
                                elide: Text.ElideRight
                                wrapMode: root.look.engraved ? Text.NoWrap : Text.WordWrap
                            }
                        }
                    }

                    // ---- levels ----
                    Item {
                        width: root.rowWidth
                        height: levels.height + root.look.group

                        Tile {
                            visible: root.look.group > 0
                            anchors.fill: parent
                        }
                        Column {
                            id: levels

                            x: root.look.group
                            y: root.look.group / 2
                            spacing: root.look.group > 0 ? 0 : content.spacing

                            LevelRow {
                                room: root.rowWidth - root.look.group * 2
                                icon: Audio.volumeIcon(Audio.volume, Audio.muted)
                                iconColour: Audio.muted ? root.look.alarm : Colours.label
                                keyed: true
                                tip: Audio.muted ? "Muted: press to hear it" : "Mute"
                                reading: Math.round(Audio.volume * 100) + "%"
                                widest: "100%"
                                // volume runs to 150%, the last third in amber
                                value: Audio.volume / 1.5
                                overFrom: 1 / 1.5
                                dormant: Audio.muted
                                colour: Audio.muted ? Colours.overlay0 : Colours.coolant
                                onMoved: v => Audio.setVolume(v * 1.5)
                                onStruck: {
                                    Sounds.play(!Audio.muted ? "lever-off" : "lever-on");
                                    Audio.toggleMute();
                                }
                            }
                            LevelRow {
                                visible: Brightness.available
                                room: root.rowWidth - root.look.group * 2
                                icon: "brightness_medium"
                                reading: Math.round(Brightness.value * 100) + "%"
                                widest: "100%"
                                value: Brightness.value
                                overFrom: 1.01
                                colour: Colours.hazard
                                onMoved: v => Brightness.set(v)
                            }
                        }
                    }
                }
            }
        }
    }

    // Escape, from whichever control the keyboard was taken to
    Keys.onEscapePressed: root.close()

    Item {
        id: keys

        focus: root.pinned
        // (into the panel, and not on to the frame's next field)
        Keys.onTabPressed: event => {
            const first = root.look.plain ? content.nextItemInFocusChain(true) : null;
            if (first)
                first.forceActiveFocus(Qt.TabFocusReason);
            else
                event.accepted = false;
        }
    }
}
