pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire
import qs.config
import qs.services
import qs.components

// AUDIO: output and input levels as rod tracks (drag, click or scroll),
// live peak meters, mute switches, the output devices, and the input
// devices on a fold-out to the right (the chevron, bottom right).
Panel {
    id: root

    title: "Audio"
    tag: "PIPEWIRE"
    accent: Colours.coolant

    // the input devices fold out to the right, from the chevron
    property bool inputsOpen: false

    RowLayout {
        spacing: 0

        ColumnLayout {
            Layout.preferredWidth: 340
            Layout.alignment: Qt.AlignTop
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

                Device {
                    icon: "speaker"
                }
            }

            // the chevron: input devices out to the right, and back
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 24

                Txt {
                    anchors.right: fold.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: "INPUT DEVICE" + (Audio.sources.length === 1 ? "" : "S")
                    label: true
                    color: fold.hovered || root.inputsOpen ? Colours.coolant : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }

                Item {
                    id: fold

                    readonly property bool hovered: foldMouse.containsMouse

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 24
                    height: 24

                    CutBox {
                        anchors.fill: parent
                        tl: 5
                        br: 5
                        color: fold.hovered ? Colours.plateRaised : "transparent"
                        borderColor: root.inputsOpen || fold.hovered ? Colours.coolant : Colours.edgeStrong
                    }
                    Icon {
                        anchors.centerIn: parent
                        text: "chevron_right"
                        size: 18
                        color: root.inputsOpen || fold.hovered ? Colours.coolant : Colours.label
                        rotation: root.inputsOpen ? 180 : 0

                        Behavior on rotation {
                            Anim {}
                        }
                    }
                    MouseArea {
                        id: foldMouse

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.inputsOpen = !root.inputsOpen
                    }
                }
            }
        }

        // the fold-out
        Item {
            Layout.fillHeight: true
            Layout.preferredWidth: root.inputsOpen ? 300 : 0
            clip: true

            Behavior on Layout.preferredWidth {
                Anim {}
            }

            Rectangle {
                x: 14
                width: 1
                height: parent.height
                color: Colours.edge
            }

            ColumnLayout {
                x: 28
                width: 272
                spacing: 12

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
