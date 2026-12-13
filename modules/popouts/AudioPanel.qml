pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire
import qs.config
import qs.services
import qs.components

// AUDIO: output and input levels as rod tracks (drag, click or scroll),
// live peak meters, mute switches, and the device lists.
Panel {
    id: root

    title: "Audio"
    tag: "PIPEWIRE"
    accent: Colours.coolant

    ColumnLayout {
        width: 340
        spacing: 12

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

            ListRow {
                required property PwNode modelData

                Layout.fillWidth: true
                icon: "speaker"
                text: Audio.nameOf(modelData)
                active: modelData === Audio.sink
                onClicked: Pipewire.preferredDefaultAudioSink = modelData
            }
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

        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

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
            Layout.preferredHeight: 12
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
            Layout.preferredHeight: 3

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
                    NumberAnimation { duration: 60 }
                }
            }
        }
    }
}
