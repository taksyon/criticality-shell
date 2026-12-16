pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Criticality
import qs.config
import qs.services
import qs.components

// MEDIA: the tape deck. Cover art on the monitor; the track runs from the
// supply reel to the take-up reel past the head as it plays, so how much
// tape is on each reel is how far through it you are. VU meters and a
// spectrum on the head read what's actually coming out of the speakers
// (AudioMeter, only while this page is up). Hardware transport keys
// underneath; SOURCE steps through the players.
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

                // ---- transport ---------------------------------------
                // Two reels, the tape path round the guides, over the head
                // and between the capstan and its pinch roller, which is
                // what pulls the tape: the roller swings in against the
                // capstan to play and drops away on pause. Over it all, a
                // meter bridge: a VU meter per channel, and between them
                // the strongest tone. The head shows the spectrum.
                Item {
                    id: transport

                    readonly property real tapeY: 118
                    // the deck's tape speed, px a second, shared by
                    // everything that turns with the tape
                    readonly property real tapeSpeed: 36
                    readonly property bool turning: Players.playing && root.live
                    // meter bridge: between the guides
                    readonly property real bridgeX: supply.x + supply.width + 20
                    readonly property real bridgeW: takeup.x - 20 - bridgeX

                    width: parent.width
                    height: 140

                    TapeReel {
                        id: supply

                        x: 20
                        y: 8
                        width: 112
                        height: 112
                        fill: 1 - Players.progress
                        tapeSpeed: transport.tapeSpeed
                        running: transport.turning
                    }
                    TapeReel {
                        id: takeup

                        x: parent.width - width - 20
                        y: 8
                        width: 112
                        height: 112
                        fill: Players.progress
                        tapeSpeed: transport.tapeSpeed
                        running: transport.turning
                    }

                    // tape: off the bottom of the supply pack, round the
                    // guide, across the head, through the capstan, round
                    // the other guide and up onto the take-up pack
                    Shape {
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer

                        ShapePath {
                            fillColor: "transparent"
                            strokeColor: "#6b4f2a"
                            strokeWidth: 2
                            joinStyle: ShapePath.MiterJoin

                            PathPolyline {
                                path: [Qt.point(supply.x + 56, supply.y + 56 + supply.packR), Qt.point(supply.x + 128, transport.tapeY), Qt.point(takeup.x - 16, transport.tapeY), Qt.point(takeup.x + 56, takeup.y + 56 + takeup.packR)]
                            }
                        }
                    }

                    // tape guides
                    Repeater {
                        model: [supply.x + 128, takeup.x - 16]

                        Rectangle {
                            required property real modelData

                            x: modelData - 4
                            y: transport.tapeY - 4
                            width: 8
                            height: 8
                            rotation: 45
                            color: Colours.surface1
                            border.color: Colours.overlay0
                            border.width: 1
                        }
                    }

                    // the head, its face a spectrum display: the signal it's
                    // reading off the tape, band by band
                    Item {
                        id: head

                        x: parent.width / 2 - width / 2
                        y: transport.tapeY - height - 2
                        width: 112
                        height: 34

                        CutBox {
                            anchors.fill: parent
                            tl: 8
                            tr: 8
                            color: Colours.plateRaised
                            borderColor: Colours.edgeStrong
                        }
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 6
                            spacing: 1

                            Repeater {
                                model: meter.bandCount

                                Rectangle {
                                    required property int index
                                    readonly property real level: meter.bands[index] ?? 0

                                    anchors.bottom: parent.bottom
                                    width: 3
                                    height: Math.max(1, Math.round(level * 20))
                                    color: level > 0.86 ? Colours.accent : level > 0.6 ? Colours.hazard : Colours.coolant
                                    opacity: 0.35 + 0.65 * level
                                }
                            }
                        }
                        // the gap, where the tape touches
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: -1
                            width: 10
                            height: 3
                            color: Players.playing ? Colours.accent : Colours.surface1
                        }
                    }

                    // capstan (the steel shaft) and the rubber pinch roller
                    Item {
                        id: capstan

                        readonly property real cx: head.x + head.width + 26

                        Rectangle {
                            x: capstan.cx - 4
                            y: transport.tapeY - 9
                            width: 8
                            height: 8
                            radius: 4
                            color: Colours.overlay2
                            border.color: Colours.bright
                            border.width: 1
                        }
                        Item {
                            id: roller

                            readonly property real r: 9
                            property real angle: 0

                            x: capstan.cx - r
                            // pressed to the tape while playing; dropped
                            // clear of it otherwise
                            y: transport.tapeY + 1 + (Players.playing ? 0 : 6)
                            width: r * 2
                            height: r * 2

                            Behavior on y {
                                Anim { duration: Tokens.anim.normal }
                            }
                            FrameAnimation {
                                running: transport.turning
                                // tape speed v = w * r, and it turns the
                                // other way from the reels: tape over the top
                                onTriggered: roller.angle = (roller.angle + frameTime * transport.tapeSpeed / roller.r * 180 / Math.PI) % 360
                            }

                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: Colours.crust
                                border.color: Colours.overlay0
                                border.width: 1
                            }
                            Item {
                                anchors.fill: parent
                                rotation: roller.angle

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 6
                                    height: 6
                                    radius: 3
                                    color: Colours.surface2
                                }
                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 2
                                    width: 2
                                    height: 3
                                    color: Colours.hazard
                                }
                            }
                        }
                    }

                    // ---- meter bridge ----
                    AudioMeter {
                        id: meter

                        bandCount: 26
                        active: root.live
                    }

                    VuMeter {
                        x: transport.bridgeX
                        width: (transport.bridgeW - 64) / 2
                        height: 70
                        channel: "L"
                        value: meter.left
                        peak: meter.peakLeft
                    }
                    VuMeter {
                        x: transport.bridgeX + transport.bridgeW - width
                        width: (transport.bridgeW - 64) / 2
                        height: 70
                        channel: "R"
                        value: meter.right
                        peak: meter.peakRight
                    }
                    // between them: transport state and the strongest tone
                    Column {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 6
                        spacing: 5

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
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
                            text: Players.playing ? "PLAY" : root.player ? "HOLD" : "IDLE"
                            label: true
                            color: Players.playing ? Colours.accent : Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                        Txt {
                            anchors.horizontalCenter: parent.horizontalCenter
                            topPadding: 4
                            text: meter.tone <= 0 ? "---" : meter.tone < 1000 ? Math.round(meter.tone) : (meter.tone / 1000).toFixed(meter.tone < 10000 ? 2 : 1) + "k"
                            color: meter.tone > 0 ? Colours.hazard : Colours.engraving
                            font.pixelSize: Tokens.font.body
                            font.weight: Font.Bold
                        }
                        Txt {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "HZ"
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                }

                // ---- what's playing ----------------------------------
                Txt {
                    width: parent.width
                    elide: Text.ElideRight
                    text: root.player ? (root.player.trackTitle || "UNTITLED") : "NO FEED ON ANY CHANNEL"
                    color: root.player ? Colours.bright : Colours.engraving
                    font.pixelSize: Tokens.font.px(20)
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

                    Display {
                        anchors.verticalCenter: parent.verticalCenter
                        padX: 6
                        padY: 4
                        cut: 3

                        SevenSegment {
                            height: 24
                            width: implicitWidth
                            text: Players.positionText
                            color: Colours.displayHazard
                            glow: 6
                        }
                    }
                    RodBar {
                        anchors.verticalCenter: parent.verticalCenter
                        width: right.width - 200
                        height: 10
                        cells: 56
                        value: Players.progress
                        colour: Colours.hazard
                        interactive: Players.seekable
                        onMoved: v => Players.seekTo(v)
                    }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Players.lengthText
                        label: true
                    }
                }

                Row {
                    spacing: 8

                    Key {
                        width: 52
                        icon: "skip_previous"
                        enabled: !!root.player?.canGoPrevious
                        onClicked: {
                            Sounds.play("tape-seek");
                            root.player.previous();
                        }
                    }
                    Key {
                        width: 76
                        icon: Players.playing ? "pause" : "play_arrow"
                        iconSize: 24
                        lit: Players.playing
                        lamp: Colours.coolant
                        enabled: !!root.player?.canTogglePlaying
                        onClicked: {
                            Sounds.play(root.player.isPlaying ? "tape-stop" : "tape-play");
                            root.player.togglePlaying();
                        }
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
                        onClicked: {
                            Sounds.play("tape-seek");
                            root.player.next();
                        }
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
