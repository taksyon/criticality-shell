// modules/popouts/AudioPanel.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire
import qs.config
import qs.services
import qs.components

// AUDIO: output and input levels as rod tracks (drag, click or scroll),
// live peak meters, mute switches, a switch for the shell's own sounds, a
// mixer with a rod for each app playing sound, the output devices, and the
// input devices on a plate that folds out from behind it (the chevron,
// bottom right).
Item {
    id: root

    // the input devices fold out to the right, from the chevron
    property bool inputsOpen: false
    // how far the fold-out stands clear of the panel. The drawer is given
    // the new width at once and grows to it on its own animation; the
    // fold-out (`shown`) follows on the same one, so the two keep step
    readonly property real reach: inputsOpen ? fold.width - fold.tuck : 0
    property real shown: reach

    Behavior on shown {
        Anim {
            duration: Tokens.anim.normal
        }
    }

    readonly property color accent: Colours.coolant

    implicitWidth: main.implicitWidth + reach
    implicitHeight: Math.max(main.implicitHeight, fold.y + fold.height)

    // The fold-out: a plate of its own, a level further into the screen.
    // It sits behind the panel, smaller and darker, and slides out from
    // under its right edge, which keeps its own border.
    Item {
        id: fold

        // how far it stays tucked under the panel
        readonly property real tuck: Tokens.s(10)

        x: main.width - width + root.shown
        y: Tokens.s(14)
        width: Tokens.s(300)
        height: Math.max(main.height - Tokens.s(28), foldList.implicitHeight + Tokens.s(32))
        visible: root.shown > 0

        CutBox {
            anchors.fill: parent
            tr: Tokens.s(10)
            bl: Tokens.s(6)
            color: Colours.mantle
            borderColor: Colours.edge
        }

        // the panel's shadow across its tucked edge
        Rectangle {
            x: fold.tuck
            width: Tokens.s(14)
            height: parent.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {
                    position: 0
                    color: Colours.alpha(Colours.shadow, 0.6)
                }
                GradientStop {
                    position: 1
                    color: "transparent"
                }
            }
        }

        ColumnLayout {
            id: foldList

            x: fold.tuck + Tokens.s(14)
            y: Tokens.s(14)
            width: fold.width - x - Tokens.s(14)
            spacing: Tokens.s(10)

            Txt {
                text: "INPUT DEVICE"
                label: true
                font.pixelSize: Tokens.font.tiny
            }

            Repeater {
                model: Audio.sources

                Device {
                    icon: "mic"
                }
            }
        }
    }

    // the popout drawer's lock: the key is on the panel inside
    property alias lockable: main.lockable
    property alias locked: main.locked
    signal lockRequested(bool on)

    // The shell's own sounds, off or on: sounds.enabled, written to
    // shell.json, so the settings window's switch says the same and it is
    // kept. Off is written a moment late (`offHold`), so that the
    // switch's own lever is heard out before the shell falls silent (the
    // settings window holds its write likewise); the switch shows off
    // meanwhile. On, the click itself was still silent, so the lever
    // sounds once the setting has come back in (`hearOn`).
    property bool hearOn: false
    readonly property bool soundsOn: Config.sounds.enabled && !offHold.running

    function setShellSounds(on: bool): void {
        if (!on) {
            hearOn = false;
            offHold.restart();
        } else if (offHold.running) {
            // back on before off was written: there is nothing to write
            offHold.stop();
        } else {
            writeShellSounds(true);
        }
    }

    // (a write that fails is said by ShellJson, in a toast of its own)
    function writeShellSounds(on: bool): void {
        hearOn = on;
        if (ShellJson.put("sounds.enabled", on) !== "")
            hearOn = false;
    }

    Timer {
        id: offHold

        interval: 250
        onTriggered: root.writeShellSounds(false)
    }

    // (the panel put away within that moment: off is still written)
    Component.onDestruction: {
        if (offHold.running)
            writeShellSounds(false);
    }

    Connections {
        target: Config.sounds

        function onEnabledChanged(): void {
            if (!root.hearOn || !Config.sounds.enabled)
                return;
            root.hearOn = false;
            Sounds.play("lever-on", 0.6);
        }
    }

    // (a file that could not be written: no lever for a later change)
    Connections {
        target: ShellJson

        function onFailed(): void {
            root.hearOn = false;
        }
    }

    Panel {
        id: main

        onLockRequested: on => root.lockRequested(on)

        title: "Audio"
        tag: "PIPEWIRE"
        accent: root.accent

        ColumnLayout {
            width: Tokens.s(340)
            spacing: Tokens.s(12)

            Channel {
                Layout.fillWidth: true
                heading: "OUTPUT"
                node: Audio.sink
                volume: Audio.volume
                muted: Audio.muted
                icon: Audio.volumeIcon(Audio.volume, Audio.muted)
                onSetVolume: v => Audio.setVolume(v)
                onToggleMute: Audio.toggleMute()
            }

            Channel {
                Layout.fillWidth: true
                visible: !!Audio.source
                heading: "INPUT"
                node: Audio.source
                volume: Audio.sourceVolume
                muted: Audio.sourceMuted
                icon: Audio.sourceMuted ? "mic_off" : "mic"
                muteColour: Colours.hazard
                onSetVolume: v => Audio.setSourceVolume(v)
                onToggleMute: Audio.toggleSourceMute()
            }

            // the shell's own sounds: what the panels, keys and toasts
            // play, apart from the output's mute
            RowLayout {
                objectName: "shellSounds"
                Layout.fillWidth: true
                spacing: Tokens.s(8)

                Icon {
                    text: root.soundsOn ? "music_note" : "music_off"
                    fill: 1
                    color: root.soundsOn ? Colours.coolant : Colours.accent
                }
                Column {
                    Layout.fillWidth: true

                    Txt {
                        text: "SHELL SOUNDS"
                        label: true
                        font.pixelSize: Tokens.font.tiny
                    }
                    Txt {
                        width: parent.width
                        text: Config.sounds.source === "system" ? "System sounds in use" : "Keys, drawers, toasts"
                        elide: Text.ElideRight
                        font.pixelSize: Tokens.font.small
                    }
                }
                Txt {
                    text: root.soundsOn ? Math.round(Config.sounds.volume * 100) + "%" : "OFF"
                    color: root.soundsOn ? Colours.bright : Colours.accent
                    font.pixelSize: Tokens.font.body
                    font.weight: Font.Bold
                }
                KeySwitch {
                    objectName: "shellSoundsSwitch"
                    checked: root.soundsOn
                    colour: Colours.coolant
                    onToggled: on => root.setShellSounds(on)
                }
            }

            // the mixer: an app's own level, under the output's
            Divider {
                Layout.fillWidth: true
                visible: Audio.streamGroups.length > 0
            }

            Txt {
                visible: Audio.streamGroups.length > 0
                text: "MIXER"
                label: true
                font.pixelSize: Tokens.font.tiny
            }

            Repeater {
                model: Audio.streamGroups

                AppStream {}
            }

            Divider {
                Layout.fillWidth: true
                visible: Audio.sinks.length > 1
            }

            Txt {
                visible: Audio.sinks.length > 1
                text: "OUTPUT DEVICE"
                label: true
                font.pixelSize: Tokens.font.tiny
            }

            Repeater {
                model: Audio.sinks.length > 1 ? Audio.sinks : []

                Device {
                    icon: "speaker"
                }
            }

            // the chevron: input devices out to the right, and back
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.s(24)

                Txt {
                    anchors.right: chevron.left
                    anchors.rightMargin: Tokens.s(8)
                    anchors.verticalCenter: parent.verticalCenter
                    text: "INPUT DEVICE" + (Audio.sources.length === 1 ? "" : "S")
                    label: true
                    color: chevron.hovered || root.inputsOpen ? Colours.coolant : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }

                Item {
                    id: chevron

                    readonly property bool hovered: chevronMouse.containsMouse

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.s(24)
                    height: Tokens.s(24)

                    CutBox {
                        anchors.fill: parent
                        tl: Tokens.s(5)
                        br: Tokens.s(5)
                        color: chevron.hovered ? Colours.plateRaised : "transparent"
                        borderColor: root.inputsOpen || chevron.hovered ? Colours.coolant : Colours.edgeStrong
                    }
                    Icon {
                        anchors.centerIn: parent
                        text: "chevron_right"
                        size: 18
                        color: root.inputsOpen || chevron.hovered ? Colours.coolant : Colours.label
                        rotation: root.inputsOpen ? 180 : 0

                        Behavior on rotation {
                            Anim {}
                        }
                    }
                    MouseArea {
                        id: chevronMouse

                        objectName: "audioInputs"
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.inputsOpen = !root.inputsOpen;
                            Sounds.move(root.inputsOpen ? "tray-out" : "tray-in");
                        }

                        SetTip {
                            want: chevron.hovered
                            text: root.inputsOpen ? "Put the microphones away" : "The microphones to pick from"
                        }
                    }
                }
            }
        }
    }

    // a device to pick: the live one lit, one being tried busy, one
    // WirePlumber wouldn't take (nothing plugged in) marked so
    component Device: ListRow {
        required property PwNode modelData

        Layout.fillWidth: true
        text: Audio.nameOf(modelData)
        active: modelData === Audio.sink || modelData === Audio.source
        busy: modelData === Audio.pending
        trailing: modelData === Audio.refused ? "NOT CONNECTED" : ""
        trailingColour: modelData === Audio.refused ? Colours.hazard : active ? Colours.coolant : Colours.engraving
        onClicked: Audio.choose(modelData)
    }

    // one app's stream (or a few, set together): its icon (click to
    // mute), name and what it's playing, its level, and a rod to set it
    component AppStream: ColumnLayout {
        id: app

        required property var modelData
        readonly property PwNode node: modelData.nodes[0]
        readonly property bool muted: !!node?.audio?.muted
        readonly property real volume: node?.audio?.volume ?? 0
        readonly property string iconPath: Audio.appIcon(node)

        function setVolume(v: real): void {
            for (const n of modelData.nodes)
                Audio.setStreamVolume(n, v);
        }
        function toggleMute(): void {
            const m = !muted;
            for (const n of modelData.nodes)
                if (n.audio)
                    n.audio.muted = m;
        }

        Layout.fillWidth: true
        spacing: Tokens.s(4)

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.s(8)

            Item {
                implicitWidth: Tokens.s(22)
                implicitHeight: Tokens.s(22)

                Image {
                    id: appImage

                    anchors.fill: parent
                    visible: app.iconPath !== "" && status === Image.Ready
                    source: app.iconPath
                    sourceSize: Qt.size(44, 44)
                    opacity: app.muted ? 0.35 : 1
                }
                Icon {
                    anchors.centerIn: parent
                    visible: !appImage.visible
                    text: "graphic_eq"
                    size: 18
                    color: app.muted ? Colours.accent : Colours.coolant
                }
                // struck through while muted
                Rectangle {
                    visible: app.muted
                    anchors.centerIn: parent
                    width: Tokens.s(26)
                    height: 2
                    rotation: -45
                    color: Colours.accent
                }
                MouseArea {
                    id: appMute

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Sounds.play(!app.muted ? "lever-off" : "lever-on");
                        app.toggleMute();
                    }

                    SetTip {
                        want: appMute.containsMouse
                        text: app.muted ? "Muted: press to hear it" : "Mute it"
                    }
                }
            }
            Column {
                Layout.fillWidth: true

                Txt {
                    width: parent.width
                    text: Audio.appOf(app.node)
                    elide: Text.ElideRight
                    color: app.muted ? Colours.engraving : Colours.text
                    font.pixelSize: Tokens.font.small
                }
                Txt {
                    visible: text.length > 0
                    width: parent.width
                    text: Audio.mediaOf(app.node)
                    elide: Text.ElideRight
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }
            Txt {
                text: app.muted ? "MUTED" : Math.round(app.volume * 100) + "%"
                color: app.muted ? Colours.accent : Colours.bright
                font.pixelSize: Tokens.font.small
                font.weight: Font.Bold
            }
        }

        RodBar {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.s(8)
            cells: 30
            interactive: true
            detents: true
            value: app.volume / 1.5
            overFrom: 1 / 1.5
            colour: app.muted ? Colours.surface2 : Colours.coolant
            onMoved: v => app.setVolume(v * 1.5)
        }
    }

    component Channel: ColumnLayout {
        id: ch

        property string heading
        property PwNode node
        property real volume
        property bool muted
        property string icon
        property color muteColour: Colours.accent

        signal setVolume(real v)
        signal toggleMute

        spacing: Tokens.s(6)

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.s(8)

            Icon {
                text: ch.icon
                fill: 1
                color: ch.muted ? ch.muteColour : Colours.coolant
            }
            Column {
                Layout.fillWidth: true

                Txt {
                    text: ch.heading
                    label: true
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    width: parent.width
                    text: Audio.nameOf(ch.node)
                    elide: Text.ElideRight
                    font.pixelSize: Tokens.font.small
                }
            }
            Txt {
                text: ch.muted ? "MUTED" : Math.round(ch.volume * 100) + "%"
                color: ch.muted ? ch.muteColour : Colours.bright
                font.pixelSize: Tokens.font.body
                font.weight: Font.Bold
            }
            KeySwitch {
                checked: !ch.muted
                onText: "LIVE"
                offText: "MUTE"
                colour: Colours.coolant
                onToggled: ch.toggleMute()
            }
        }

        RodBar {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.s(12)
            cells: 30
            interactive: true
            // 0..150% across the track, the tail past 100% in amber
            value: ch.volume / 1.5
            overFrom: 1 / 1.5
            colour: ch.muted ? Colours.surface2 : Colours.coolant
            onMoved: v => ch.setVolume(v * 1.5)
        }

        // live signal: the node's peak level
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.s(3)

            PwNodePeakMonitor {
                id: peaks

                node: ch.node
                enabled: root.visible && !!ch.node
            }
            Rectangle {
                anchors.fill: parent
                color: Colours.surface0
            }
            Rectangle {
                height: parent.height
                width: parent.width * Math.min(1, peaks.peak)
                color: peaks.peak > 0.9 ? Colours.accent : Colours.uranium
                opacity: ch.muted ? 0.3 : 0.9

                Behavior on width {
                    NumberAnimation {
                        duration: 60
                    }
                }
            }
        }
    }
}
