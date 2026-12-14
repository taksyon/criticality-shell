pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Criticality
import qs.config
import qs.services
import qs.components

// MEDIA: the tape deck. Cover art on the monitor; the track runs from the
// supply reel to the take-up reel past the head as it plays, so how much
// tape is on each reel is how far through it you are. Hardware transport
// keys underneath; SOURCE steps through the players.
Item {
    id: root

    property bool live: false
    readonly property var player: Players.active

    implicitHeight: panel.implicitHeight

    Panel {
        id: panel

        width: root.width
        title: "Tape Deck"
        tag: root.player ? "SOURCE  " + (Players.index + 1) + " / " + Players.list.length + "  ·  " + String(root.player.identity).toUpperCase() : "NO SOURCE"
        accent: Colours.coolant

        Row {
            width: root.width - 28
            spacing: 22

            ArtWindow {
                width: 236
                height: 236
                source: root.player?.trackArtUrl ?? ""
            }

            Column {
                id: right

                width: root.width - 28 - 236 - 22
                spacing: 10

                // ---- transport: two reels, the tape path and the head ----
                Item {
                    width: parent.width
                    height: 112

                    TapeReel {
                        id: supply

                        x: 20
                        width: 112
                        height: 112
                        fill: 1 - Players.progress
                        running: Players.playing && root.live
                    }
                    TapeReel {
                        id: takeup

                        x: parent.width - width - 20
                        width: 112
                        height: 112
                        fill: Players.progress
                        running: Players.playing && root.live
                    }

                    // tape: off the bottom of each pack, round the guides,
                    // across the head
                    Shape {
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer

                        ShapePath {
                            fillColor: "transparent"
                            strokeColor: "#6b4f2a"
                            strokeWidth: 2
                            joinStyle: ShapePath.MiterJoin

                            PathPolyline {
                                readonly property real yPackL: 56 + supply.packR
                                readonly property real yPackR: 56 + takeup.packR
                                path: [Qt.point(supply.x + 56, yPackL), Qt.point(supply.x + 128, 104), Qt.point(right.width / 2 - 40, 104), Qt.point(right.width / 2 + 40, 104), Qt.point(takeup.x - 16, 104), Qt.point(takeup.x + 56, yPackR)]
                            }
                        }
                    }

                    // the head
                    Item {
                        x: parent.width / 2 - 40
                        y: 64
                        width: 80
                        height: 40

                        CutBox {
                            anchors.fill: parent
                            tl: 8
                            tr: 8
                            color: Colours.plateRaised
                            borderColor: Colours.edgeStrong
                        }
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 8
                            width: 8
                            height: 8
                            rotation: 45
                            color: Players.playing ? Colours.accent : Colours.surface1

                            Behavior on color {
                                CAnim { duration: Tokens.anim.fast }
                            }
                        }
                        Txt {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 22
                            text: Players.playing ? "PLAY" : root.player ? "HOLD" : "IDLE"
                            label: true
                            color: Players.playing ? Colours.accent : Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    // tape guides
                    Repeater {
                        model: [supply.x + 128, takeup.x - 16]

                        Rectangle {
                            required property real modelData

                            x: modelData - 4
                            y: 100
                            width: 8
                            height: 8
                            rotation: 45
                            color: Colours.surface1
                            border.color: Colours.overlay0
                            border.width: 1
                        }
                    }
                }

                // ---- what's playing ----------------------------------
                Txt {
                    width: parent.width
                    elide: Text.ElideRight
                    text: root.player ? (root.player.trackTitle || "UNTITLED") : "NO FEED ON ANY CHANNEL"
                    color: root.player ? Colours.bright : Colours.engraving
                    font.pixelSize: 20
                    font.weight: Font.Bold
                }
                Txt {
                    width: parent.width
                    elide: Text.ElideRight
                    text: [root.player?.trackArtist, root.player?.trackAlbum].filter(s => !!s).join("   ·   ")
                    color: Colours.coolant
                    font.pixelSize: Tokens.font.body
                }

                Row {
                    spacing: 12

                    SevenSegment {
                        anchors.verticalCenter: parent.verticalCenter
                        height: 24
                        width: implicitWidth
                        text: Players.clock(Players.position)
                        color: Colours.hazard
                        glow: 6
                    }
                    RodBar {
                        anchors.verticalCenter: parent.verticalCenter
                        width: right.width - 200
                        height: 10
                        cells: 56
                        value: Players.progress
                        colour: Colours.hazard
                        interactive: !!root.player?.canSeek
                        onMoved: v => Players.seekTo(v)
                    }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Players.length > 0 ? Players.clock(Players.length) : "--:--"
                        label: true
                    }
                }

                Row {
                    spacing: 8

                    Key {
                        width: 52
                        icon: "skip_previous"
                        enabled: !!root.player?.canGoPrevious
                        onClicked: root.player.previous()
                    }
                    Key {
                        width: 76
                        icon: Players.playing ? "pause" : "play_arrow"
                        iconSize: 24
                        lit: Players.playing
                        lamp: Colours.coolant
                        enabled: !!root.player?.canTogglePlaying
                        onClicked: root.player.togglePlaying()
                    }
                    Key {
                        width: 52
                        icon: "stop"
                        enabled: !!root.player?.canControl
                        onClicked: root.player.stop()
                    }
                    Key {
                        width: 52
                        icon: "skip_next"
                        enabled: !!root.player?.canGoNext
                        onClicked: root.player.next()
                    }

                    Item {
                        width: 18
                        height: 1
                    }

                    Key {
                        width: 52
                        icon: "shuffle"
                        visible: !!root.player?.shuffleSupported
                        lit: !!root.player?.shuffle
                        latch: true
                        onClicked: root.player.shuffle = !root.player.shuffle
                    }
                    Key {
                        width: 52
                        icon: "chevron_left"
                        enabled: Players.list.length > 1
                        onClicked: Players.select(-1)
                    }
                    Key {
                        width: 52
                        icon: "chevron_right"
                        enabled: Players.list.length > 1
                        onClicked: Players.select(1)
                    }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "SOURCE"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }
        }
    }
}
