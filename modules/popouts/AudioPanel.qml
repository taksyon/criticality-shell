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
// live peak meters, mute switches, a switch for the shell's own sounds, and
// a mixer with a rod for each app playing sound. The devices to pick from
// are on two plates that slide out from under the drawer's edge, the
// outputs' and the inputs', each by the chevron under its own level meter;
// one at a time, and each only as tall as its own list. They leave by the
// side with the more room (`trayLeft`, from Popouts), and the chevrons
// stand on that side of the panel.
Item {
    id: root

    // whose devices are out: "output", "input", or "" for neither
    property string devices: ""
    // (every device of a plate that is out can go, unplugged: so does it)
    readonly property string showing: devices === "output" && Audio.sinks.length > 0 || devices === "input" && Audio.sources.length > 0 ? devices : ""

    // from Popouts: the plates leave by the left edge instead (off a bar
    // down the right of the screen, or a horizontal bar's right half, where
    // the right edge is by the screen's), and the drawer's plate past the
    // panel (its gap), which they come out from under
    property bool trayLeft: false
    property real rim: Math.max(Tokens.s(12), Tokens.border.thickness + Tokens.s(4))

    // A plate's width, which is how far one out stands past the drawer's
    // edge. The drawer keeps its size: a plate is a tray of its own past
    // it (`overhang`, for Popouts, as the annunciator's report: the box of
    // whatever is out or on its way, in the panel's coordinates). From one
    // plate to the other the one goes in as the other comes out.
    readonly property real plateWidth: Tokens.s(300)
    readonly property real shown: Math.max(outputs.shown, inputs.shown)
    readonly property rect overhang: {
        const top = Math.min(outputs.shown > 0 ? outputs.y : Infinity, inputs.shown > 0 ? inputs.y : Infinity);
        const foot = Math.max(outputs.shown > 0 ? outputs.y + outputs.height : 0, inputs.shown > 0 ? inputs.y + inputs.height : 0);
        if (shown <= 0 || foot <= top)
            return Qt.rect(0, 0, 0, 0);
        return Qt.rect(trayLeft ? -rim - shown : main.width + rim, top, shown, foot - top);
    }

    readonly property color accent: Colours.coolant

    // The chevron's press: its plate out, in the other's place if that is
    // out, or back in. (One sound for a change of plates: the one coming.)
    function toggleDevices(of: string): void {
        devices = showing === of ? "" : of;
        Sounds.move(devices !== "" ? "tray-out" : "tray-in");
    }

    implicitWidth: main.implicitWidth
    // (a plate with more on it than the panel is tall keeps the drawer that
    // tall until it is in: it would hang out of the drawer's foot)
    implicitHeight: Math.max(main.implicitHeight, outputs.foot, inputs.foot)

    // Past the drawer's edge, on the side they leave by: a plate shows
    // nowhere but where it has come out from under the drawer
    Item {
        x: root.trayLeft ? -root.rim - width : main.width + root.rim
        width: root.plateWidth
        height: root.implicitHeight
        clip: true
        visible: outputs.shown > 0 || inputs.shown > 0

        DevicePlate {
            id: outputs

            objectName: "outputPlate"
            of: "output"
            heading: "OUTPUT DEVICE"
            icon: "speaker"
            nodes: Audio.sinks
            level: outputChannel.y + outputChannel.keyLevel
        }
        DevicePlate {
            id: inputs

            objectName: "inputPlate"
            of: "input"
            heading: "INPUT DEVICE"
            icon: "mic"
            nodes: Audio.sources
            level: inputChannel.y + inputChannel.keyLevel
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
                id: outputChannel

                Layout.fillWidth: true
                of: "output"
                heading: "OUTPUT"
                choices: Audio.sinks.length
                node: Audio.sink
                volume: Audio.volume
                muted: Audio.muted
                icon: Audio.volumeIcon(Audio.volume, Audio.muted)
                onSetVolume: v => Audio.setVolume(v)
                onToggleMute: Audio.toggleMute()
            }

            // (with inputs to pick from and none in use, only its chevron)
            Channel {
                id: inputChannel

                Layout.fillWidth: true
                visible: metered || choices > 0
                of: "input"
                metered: !!Audio.source
                heading: "INPUT"
                choices: Audio.sources.length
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
        }
    }

    // The devices of one way, on a plate of its own a level further into the
    // screen: smaller and darker than the panel and only as tall as its list,
    // it slides out whole from under the drawer's edge, its far corners cut.
    // Its heading is level with the chevron that brings it out, or higher
    // where the list needs the room to end within the panel (a drawer grown
    // taller for it would move under the pointer); a lit tab on its near
    // edge is level with the chevron either way.
    component DevicePlate: Item {
        id: plate

        property string of
        property string heading
        property string icon
        property list<PwNode> nodes
        // the middle of its chevron, down the panel's column, and down here
        property real level
        readonly property real middle: main.headerHeight + main.padding + level

        readonly property bool out: root.showing === of
        // how far out of the drawer's edge it is
        property real shown: out ? root.plateWidth : 0
        // how far down it reaches while any of it is out (or about to be)
        readonly property real foot: out || shown > 0 ? y + height : 0

        x: root.trayLeft ? width - shown : shown - width
        y: Math.max(Tokens.s(14), Math.min(main.height - Tokens.s(14) - height, Math.round(middle - list.y - title.height / 2)))
        // (the one that goes in is over the one that comes out)
        z: out ? 0 : 1
        width: root.plateWidth
        height: list.implicitHeight + Tokens.s(28)
        visible: shown > 0

        Behavior on shown {
            Anim {
                duration: Tokens.anim.normal
            }
        }

        CutBox {
            anchors.fill: parent
            tl: root.trayLeft ? Tokens.s(10) : 0
            bl: root.trayLeft ? Tokens.s(6) : 0
            tr: root.trayLeft ? 0 : Tokens.s(10)
            br: root.trayLeft ? 0 : Tokens.s(6)
            color: Colours.mantle
            borderColor: Colours.edge
        }

        // the drawer's shadow across its near edge
        Rectangle {
            x: root.trayLeft ? parent.width - width : 0
            width: Tokens.s(14)
            height: parent.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {
                    position: root.trayLeft ? 1 : 0
                    color: Colours.alpha(Colours.shadow, 0.6)
                }
                GradientStop {
                    position: root.trayLeft ? 0 : 1
                    color: "transparent"
                }
            }
        }

        // which chevron it belongs to
        Rectangle {
            x: root.trayLeft ? parent.width - width : 0
            y: Math.round(plate.middle - plate.y - height / 2)
            width: Tokens.s(3)
            height: Tokens.s(24)
            color: Colours.coolant
        }

        ColumnLayout {
            id: list

            x: Tokens.s(14)
            y: Tokens.s(14)
            width: plate.width - Tokens.s(28)
            spacing: Tokens.s(10)

            Txt {
                id: title

                text: plate.heading
                label: true
                font.pixelSize: Tokens.font.tiny
            }

            Repeater {
                model: plate.nodes

                Device {
                    icon: plate.icon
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

        // "output" or "input": whose devices its chevron brings out, and
        // how many there are to pick from
        property string of
        property int choices
        // a device in use, to read and set
        property bool metered: true
        // the middle of the chevron, down the channel
        readonly property real keyLevel: chevronRow.y + chevronRow.height / 2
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
            visible: ch.metered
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
            visible: ch.metered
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
            visible: ch.metered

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

        // the chevron: the devices to pick from out past the panel's edge,
        // and back; on the side they leave by, pointing that way
        Item {
            id: chevronRow

            readonly property bool out: root.showing === ch.of

            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(chevron.height, chevronWord.implicitHeight)
            visible: ch.choices > 0

            Txt {
                id: chevronWord

                x: root.trayLeft ? chevron.width + Tokens.s(8) : parent.width - chevron.width - Tokens.s(8) - width
                anchors.verticalCenter: parent.verticalCenter
                text: ch.heading + " DEVICE" + (ch.choices === 1 ? "" : "S")
                label: true
                color: chevron.hovered || chevronRow.out ? Colours.coolant : Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }

            Item {
                id: chevron

                readonly property bool hovered: chevronMouse.containsMouse

                x: root.trayLeft ? 0 : parent.width - width
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.s(24)
                height: Tokens.s(24)

                CutBox {
                    anchors.fill: parent
                    tl: Tokens.s(5)
                    br: Tokens.s(5)
                    color: chevron.hovered ? Colours.plateRaised : "transparent"
                    borderColor: chevronRow.out || chevron.hovered ? Colours.coolant : Colours.edgeStrong
                }
                Icon {
                    anchors.centerIn: parent
                    text: "chevron_right"
                    size: 18
                    color: chevronRow.out || chevron.hovered ? Colours.coolant : Colours.label
                    rotation: chevronRow.out !== root.trayLeft ? 180 : 0

                    Behavior on rotation {
                        Anim {}
                    }
                }
                MouseArea {
                    id: chevronMouse

                    objectName: ch.of === "output" ? "audioOutputs" : "audioInputs"
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleDevices(ch.of)

                    // (not while its plate is out: it would lie over that)
                    SetTip {
                        want: chevron.hovered && !chevronRow.out
                        text: ch.of === "output" ? "The outputs to pick from" : "The microphones to pick from"
                    }
                }
            }
        }
    }
}
