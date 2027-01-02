// modules/dashboard/MediaPage.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Mpris
import Criticality
import qs.config
import qs.services
import qs.components

// MEDIA: the tape deck. Cover art on the monitor; the track runs from the
// supply reel to the take-up reel past the head as it plays, so how much
// tape is on each reel is how far through it you are. Under the cover, the
// track's lyrics when its source gives any (LyricGlass). VU meters and a
// spectrum on the head read what's actually coming out of the speakers
// (AudioMeter, only while this page is up). The output's volume and
// hardware transport keys underneath; SOURCE brings up the source selector over the reels: every
// player, and the music apps that aren't running (picked, one starts and
// takes the deck once it is up). The chevrons beside it step through the
// players.
Item {
    id: root

    property bool live: false
    readonly property var player: Players.active
    // the source selector is up over the reels
    property bool selecting: false

    // the playlists of the source on the deck are up over the reels
    property bool listing: false

    onListingChanged: if (listing) {
        selecting = false;
        Players.loadPlaylists();
    }
    onSelectingChanged: if (selecting)
        listing = false
    // the page going away puts the selector away too
    onLiveChanged: {
        Players.watched = live;
        if (!live) {
            selecting = false;
            listing = false;
        }
    }
    Component.onCompleted: Players.watched = live
    Component.onDestruction: Players.watched = false

    implicitHeight: panel.implicitHeight

    Panel {
        id: panel

        width: root.width
        title: "Tape Deck"
        tag: root.player ? "SOURCE  " + (Players.index + 1) + " / " + Players.list.length + "  ·  " + String(root.player.identity).toUpperCase() : "NO SOURCE"
        accent: Colours.coolant

        Row {
            width: parent.width
            spacing: Tokens.s(22)

            Column {
                id: left

                width: Tokens.s(236)
                spacing: Tokens.s(10)

                ArtWindow {
                    width: Tokens.s(236)
                    height: Tokens.s(236)
                    source: Players.artSource(root.player?.trackArtUrl)
                }
                // the lyrics, in the room the deck's own height leaves
                // under the cover: the plate is no taller for them, and
                // the same height with lyrics and without
                LyricGlass {
                    objectName: "deckLyrics"
                    visible: Lyrics.wanted
                    width: parent.width
                    height: Math.max(Tokens.s(72), right.height - Tokens.s(236) - left.spacing)
                    live: root.live
                }
            }

            Column {
                id: right

                width: parent.width - Tokens.s(236) - Tokens.s(22)
                spacing: Tokens.s(10)

                // ---- transport ---------------------------------------
                // Two reels, the tape path round the guides, over the head
                // and between the capstan and its pinch roller, which is
                // what pulls the tape: the roller swings in against the
                // capstan to play and drops away on pause. Over it all, a
                // meter bridge: a VU meter per channel, and between them
                // the strongest tone. The head shows the spectrum.
                Item {
                    id: transport

                    readonly property real tapeY: Tokens.s(118)
                    // the deck's tape speed, px a second, shared by
                    // everything that turns with the tape
                    readonly property real tapeSpeed: Tokens.sf(36)
                    readonly property bool turning: Players.playing && root.live
                    // meter bridge: between the guides
                    readonly property real bridgeX: supply.x + supply.width + Tokens.s(20)
                    readonly property real bridgeW: takeup.x - Tokens.s(20) - bridgeX
                    // the tape guides, either side of the bridge
                    readonly property real guideL: supply.x + supply.width + Tokens.s(16)
                    readonly property real guideR: takeup.x - Tokens.s(16)

                    width: parent.width
                    height: Tokens.s(140)

                    TapeReel {
                        id: supply

                        x: Tokens.s(20)
                        y: Tokens.s(8)
                        width: Tokens.s(112)
                        height: Tokens.s(112)
                        fill: 1 - Players.progress
                        tapeSpeed: transport.tapeSpeed
                        running: transport.turning
                    }
                    TapeReel {
                        id: takeup

                        x: parent.width - width - Tokens.s(20)
                        y: Tokens.s(8)
                        width: Tokens.s(112)
                        height: Tokens.s(112)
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
                                path: [Qt.point(supply.x + supply.width / 2, supply.y + supply.height / 2 + supply.packR), Qt.point(transport.guideL, transport.tapeY), Qt.point(transport.guideR, transport.tapeY), Qt.point(takeup.x + takeup.width / 2, takeup.y + takeup.height / 2 + takeup.packR)]
                            }
                        }
                    }

                    // tape guides
                    Repeater {
                        model: [transport.guideL, transport.guideR]

                        Rectangle {
                            required property real modelData

                            x: modelData - Tokens.s(4)
                            y: transport.tapeY - Tokens.s(4)
                            width: Tokens.s(4) * 2
                            height: Tokens.s(4) * 2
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
                        width: Tokens.s(112)
                        height: Tokens.s(34)

                        CutBox {
                            anchors.fill: parent
                            tl: Tokens.s(8)
                            tr: Tokens.s(8)
                            color: Colours.plateRaised
                            borderColor: Colours.edgeStrong
                        }
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Tokens.s(6)
                            spacing: 1

                            Repeater {
                                model: meter.bandCount

                                Rectangle {
                                    required property int index
                                    readonly property real level: meter.bands[index] ?? 0

                                    anchors.bottom: parent.bottom
                                    width: Tokens.s(3)
                                    height: Math.max(1, Math.round(level * Tokens.sf(20)))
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
                            width: Tokens.s(10)
                            height: Tokens.s(3)
                            color: Players.playing ? Colours.accent : Colours.surface1
                        }
                    }

                    // capstan (the steel shaft) and the rubber pinch roller
                    Item {
                        id: capstan

                        readonly property real cx: head.x + head.width + Tokens.s(26)

                        Rectangle {
                            x: capstan.cx - Tokens.s(4)
                            y: transport.tapeY - 1 - Tokens.s(4) * 2
                            width: Tokens.s(4) * 2
                            height: Tokens.s(4) * 2
                            radius: Tokens.s(4)
                            color: Colours.overlay2
                            border.color: Colours.bright
                            border.width: 1
                        }
                        Item {
                            id: roller

                            readonly property real r: Tokens.s(9)
                            property real angle: 0

                            x: capstan.cx - r
                            // pressed to the tape while playing; dropped
                            // clear of it otherwise
                            y: transport.tapeY + 1 + (Players.playing ? 0 : Tokens.s(6))
                            width: r * 2
                            height: r * 2

                            Behavior on y {
                                Anim {
                                    duration: Tokens.anim.normal
                                }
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
                                    width: Tokens.s(6)
                                    height: Tokens.s(6)
                                    radius: Tokens.s(3)
                                    color: Colours.surface2
                                }
                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 2
                                    width: 2
                                    height: Tokens.s(3)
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
                        width: Math.floor((transport.bridgeW - Tokens.s(64)) / 2)
                        height: Tokens.s(70)
                        channel: "L"
                        value: meter.left
                        peak: meter.peakLeft
                    }
                    VuMeter {
                        x: transport.bridgeX + transport.bridgeW - width
                        width: Math.floor((transport.bridgeW - Tokens.s(64)) / 2)
                        height: Tokens.s(70)
                        channel: "R"
                        value: meter.right
                        peak: meter.peakRight
                    }
                    // between them: transport state and the strongest tone
                    Column {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: Tokens.s(6)
                        spacing: Tokens.s(5)

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Tokens.s(8)
                            height: Tokens.s(8)
                            rotation: 45
                            color: Players.playing ? Colours.accent : Colours.surface1

                            Behavior on color {
                                CAnim {
                                    duration: Tokens.anim.fast
                                }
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
                            topPadding: Tokens.s(4)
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

                    // ---- source selector, over the reels ----
                    // every player, then the music apps not running; the
                    // one on the deck lit. A click puts it on the deck (an
                    // app is started first) and the selector goes.
                    Rectangle {
                        id: selector

                        anchors.fill: parent
                        z: 10
                        visible: opacity > 0
                        opacity: root.selecting ? 1 : 0
                        color: Colours.display
                        border.color: Colours.displayEdge
                        border.width: 1

                        Behavior on opacity {
                            NumberAnimation {
                                duration: Tokens.anim.fast
                            }
                        }

                        // the glass swallows clicks meant for the reels
                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                Sounds.play("tick");
                                root.selecting = false;
                            }
                        }

                        Txt {
                            id: selTitle

                            x: Tokens.s(10)
                            y: Tokens.s(6)
                            text: "SOURCE SELECT"
                            label: true
                            color: Colours.displayLabel
                            font.pixelSize: Tokens.font.tiny
                        }
                        Txt {
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.s(10)
                            y: Tokens.s(6)
                            text: Players.starting ? "STARTING " + Players.starting.toUpperCase() + "…" : Players.list.length + " ON LINE  ·  " + (Players.sources.length - Players.list.length) + " OFF"
                            label: true
                            color: Players.starting ? Colours.displayHazard : Colours.displayLabel
                            font.pixelSize: Tokens.font.tiny
                        }

                        ListView {
                            id: sourceList

                            x: Tokens.s(4)
                            y: selTitle.y + selTitle.height + Tokens.s(4)
                            width: parent.width - Tokens.s(8)
                            height: parent.height - y - Tokens.s(4)
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: root.selecting ? Players.sources : []

                            delegate: Item {
                                id: src

                                required property var modelData
                                required property int index
                                readonly property bool on: !!modelData.player && modelData.player === Players.active
                                readonly property string iconPath: Quickshell.iconPath(modelData.icon ?? "", true)
                                readonly property string state_: !modelData.running ? (Players.starting === modelData.name ? "STARTING" : "OFFLINE") : modelData.player.isPlaying ? "PLAYING" : modelData.player.playbackState === MprisPlaybackState.Paused ? "PAUSED" : "STANDBY"

                                width: ListView.view.width
                                height: Tokens.s(26)

                                Rectangle {
                                    anchors.fill: parent
                                    color: src.on ? Colours.alpha(Colours.displayCoolant, 0.16) : srcMouse.containsMouse ? Colours.alpha(Colours.displayText, 0.07) : "transparent"
                                    border.color: src.on ? Colours.alpha(Colours.displayCoolant, 0.5) : "transparent"
                                    border.width: 1
                                }
                                // the source's lamp
                                Rectangle {
                                    x: Tokens.s(8)
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Tokens.s(6)
                                    height: width
                                    radius: width / 2
                                    color: !src.modelData.running ? Colours.displayGrid : src.modelData.player.isPlaying ? Colours.displayCoolant : Colours.displayHazard
                                }
                                Item {
                                    id: srcIcon

                                    x: Tokens.s(22)
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Tokens.s(18)
                                    height: width
                                    opacity: src.modelData.running ? 1 : 0.55

                                    IconImage {
                                        anchors.fill: parent
                                        visible: src.iconPath.length > 0
                                        source: src.iconPath
                                        // not asynchronous: icon-theme lookups off the
                                        // GUI thread crash (see the launcher)
                                        asynchronous: false
                                    }
                                    Icon {
                                        anchors.centerIn: parent
                                        visible: src.iconPath.length === 0
                                        text: "music_note"
                                        size: 16
                                        color: Colours.displayLabel
                                    }
                                }
                                Txt {
                                    anchors.left: srcIcon.right
                                    anchors.leftMargin: Tokens.s(8)
                                    anchors.right: srcState.left
                                    anchors.rightMargin: Tokens.s(8)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: src.modelData.name + (src.modelData.running && src.modelData.player.trackTitle ? "  ·  " + src.modelData.player.trackTitle : "")
                                    elide: Text.ElideRight
                                    color: src.on ? Colours.displayText : src.modelData.running ? Colours.alpha(Colours.displayText, 0.85) : Colours.displayLabel
                                    font.pixelSize: Tokens.font.small
                                }
                                Txt {
                                    id: srcState

                                    anchors.right: parent.right
                                    anchors.rightMargin: Tokens.s(8)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: src.on ? "ON DECK" : src.state_
                                    label: true
                                    color: src.on ? Colours.displayCoolant : src.state_ === "PLAYING" ? Colours.displayCoolant : src.state_ === "STARTING" ? Colours.displayHazard : Colours.displayLabel
                                    font.pixelSize: Tokens.font.tiny
                                }
                                MouseArea {
                                    id: srcMouse

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Sounds.play("tape-seek");
                                        Players.choose(src.modelData);
                                        root.selecting = false;
                                    }
                                }
                            }

                            Coast {
                                target: sourceList
                            }
                        }
                        Txt {
                            anchors.centerIn: sourceList
                            visible: Players.sources.length === 0
                            text: "NO PLAYERS, AND NO MUSIC APPS FOUND"
                            label: true
                            color: Colours.displayLabel
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    // ---- playlists, over the reels ----
                    // what the source offers; a click plays one
                    Rectangle {
                        anchors.fill: parent
                        z: 10
                        visible: opacity > 0
                        opacity: root.listing ? 1 : 0
                        color: Colours.display
                        border.color: Colours.displayEdge
                        border.width: 1

                        Behavior on opacity {
                            NumberAnimation {
                                duration: Tokens.anim.fast
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                Sounds.play("tick");
                                root.listing = false;
                            }
                        }

                        Txt {
                            id: plTitle

                            x: Tokens.s(10)
                            y: Tokens.s(6)
                            text: "PLAYLISTS"
                            label: true
                            color: Colours.displayLabel
                            font.pixelSize: Tokens.font.tiny
                        }
                        Txt {
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.s(10)
                            anchors.left: plTitle.right
                            anchors.leftMargin: Tokens.s(10)
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideRight
                            y: Tokens.s(6)
                            text: Players.playlistsBusy ? "READING…" : Players.playlists.length + "  ·  " + String(root.player?.identity ?? "").toUpperCase()
                            label: true
                            color: Players.playlistsBusy ? Colours.displayHazard : Colours.displayLabel
                            font.pixelSize: Tokens.font.tiny
                        }

                        ListView {
                            id: playlistList

                            x: Tokens.s(4)
                            y: plTitle.y + plTitle.height + Tokens.s(4)
                            width: parent.width - Tokens.s(8)
                            height: parent.height - y - Tokens.s(4)
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: root.listing ? Players.playlists : []

                            delegate: Item {
                                id: pl

                                required property var modelData

                                width: ListView.view.width
                                height: Tokens.s(26)

                                Rectangle {
                                    anchors.fill: parent
                                    color: plMouse.containsMouse ? Colours.alpha(Colours.displayText, 0.07) : "transparent"
                                }
                                Icon {
                                    id: plIcon

                                    x: Tokens.s(8)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "queue_music"
                                    size: 16
                                    color: Colours.displayLabel
                                }
                                Txt {
                                    anchors.left: plIcon.right
                                    anchors.leftMargin: Tokens.s(8)
                                    anchors.right: parent.right
                                    anchors.rightMargin: Tokens.s(8)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: pl.modelData.name
                                    elide: Text.ElideRight
                                    color: Colours.alpha(Colours.displayText, 0.9)
                                    font.pixelSize: Tokens.font.small
                                }
                                MouseArea {
                                    id: plMouse

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Sounds.play("tape-seek");
                                        Players.playPlaylist(pl.modelData.id);
                                        root.listing = false;
                                    }
                                }
                            }

                            Coast {
                                target: playlistList
                            }
                        }
                        Txt {
                            anchors.centerIn: playlistList
                            width: playlistList.width - Tokens.s(16)
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            visible: !Players.playlistsBusy && Players.playlists.length === 0
                            text: Players.playlistsNote || "NO PLAYLISTS"
                            label: true
                            color: Colours.displayLabel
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
                    spacing: Tokens.s(12)

                    Display {
                        anchors.verticalCenter: parent.verticalCenter
                        padX: Tokens.s(6)
                        padY: Tokens.s(4)
                        cut: Tokens.s(3)

                        SevenSegment {
                            height: Tokens.s(24)
                            width: implicitWidth
                            text: Players.positionText
                            color: Colours.displayHazard
                            glow: Tokens.s(6)
                        }
                    }
                    RodBar {
                        anchors.verticalCenter: parent.verticalCenter
                        width: right.width - Tokens.s(200)
                        height: Tokens.s(10)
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

                // how loud: the output's own level, as the volume keys and
                // the control panel move it, with mute on its icon
                LevelRow {
                    objectName: "deckVolume"
                    room: right.width
                    enabled: Audio.ready
                    opacity: enabled ? 1 : 0.4
                    icon: Audio.volumeIcon(Audio.volume, Audio.muted)
                    iconColour: Audio.muted ? Colours.accent : Colours.label
                    keyed: true
                    tip: Audio.muted ? "Muted: press to hear it" : "Mute"
                    reading: Audio.ready ? Math.round(Audio.volume * 100) + "%" : "—"
                    widest: "100%"
                    // it runs to 150%, the last third in amber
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

                Row {
                    spacing: Tokens.s(8)

                    Key {
                        width: Tokens.s(52)
                        icon: "skip_previous"
                        tip: "Previous track"
                        enabled: !!root.player?.canGoPrevious
                        onClicked: {
                            Sounds.play("tape-seek");
                            root.player.previous();
                        }
                    }
                    Key {
                        width: Tokens.s(76)
                        icon: Players.playing ? "pause" : "play_arrow"
                        tip: Players.playing ? "Pause" : "Play"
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
                        width: Tokens.s(52)
                        icon: "stop"
                        tip: "Stop"
                        enabled: !!root.player?.canControl
                        onClicked: root.player.stop()
                    }
                    Key {
                        width: Tokens.s(52)
                        icon: "skip_next"
                        tip: "Next track"
                        enabled: !!root.player?.canGoNext
                        onClicked: {
                            Sounds.play("tape-seek");
                            root.player.next();
                        }
                    }

                    Item {
                        width: Tokens.s(18)
                        height: 1
                    }

                    Key {
                        width: Tokens.s(40)
                        icon: "chevron_left"
                        tip: "The player before"
                        enabled: Players.list.length > 1
                        onClicked: Players.select(-1)
                    }
                    Key {
                        width: Tokens.s(40)
                        icon: "chevron_right"
                        tip: "The next player"
                        enabled: Players.list.length > 1
                        onClicked: Players.select(1)
                    }
                    // the source's playlists, over the reels
                    Key {
                        width: Tokens.s(40)
                        icon: "queue_music"
                        tip: root.listing ? "Put the list away" : "What is up next"
                        latch: true
                        lit: root.listing
                        enabled: !!root.player
                        onClicked: root.listing = !root.listing
                    }
                    // the source selector, over the reels
                    Key {
                        width: Tokens.s(88)
                        text: "SOURCE"
                        latch: true
                        lit: root.selecting
                        led: true
                        lamp: Colours.coolant
                        enabled: Players.sources.length > 0
                        onClicked: root.selecting = !root.selecting
                    }
                }

                // ---- the order of play, and the track itself -----------
                // what the source can do: shuffle and repeat by MPRIS; with
                // Cider or applesauce on the deck, autoplay, the track into
                // favourites and the library (its own API); and the app
                // into view
                Row {
                    spacing: Tokens.s(8)
                    visible: !!root.player

                    Key {
                        width: Tokens.s(52)
                        icon: "shuffle"
                        tip: root.player?.shuffle ? "Shuffle is on" : "Shuffle"
                        visible: !!root.player?.shuffleSupported
                        lit: !!root.player?.shuffle
                        latch: true
                        onClicked: root.player.shuffle = !root.player.shuffle
                    }
                    // off, the whole list, the one track
                    Key {
                        width: Tokens.s(52)
                        icon: root.player?.loopState === MprisLoopState.Track ? "repeat_one" : "repeat"
                        tip: root.player?.loopState === MprisLoopState.Track ? "Repeats the track" : root.player?.loopState === MprisLoopState.Playlist ? "Repeats the list" : "Repeat"
                        visible: !!root.player?.loopSupported
                        lit: !!root.player && root.player.loopState !== MprisLoopState.None
                        latch: true
                        onClicked: root.player.loopState = root.player.loopState === MprisLoopState.None ? MprisLoopState.Playlist : root.player.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None
                    }
                    // carry on with something like it when the list ends
                    Key {
                        width: Tokens.s(52)
                        icon: "all_inclusive"
                        tip: Players.extras?.autoplay ? "Autoplay is on" : "Autoplay: go on with more like it"
                        visible: !!Players.extras
                        lit: !!Players.extras?.autoplay
                        latch: true
                        onClicked: Players.extraDo("autoplay")
                    }

                    Item {
                        width: Tokens.s(18)
                        height: 1
                        visible: !!Players.extras
                    }

                    Key {
                        width: Tokens.s(52)
                        icon: "favorite"
                        tip: Players.extras?.favorite ? "Take it off the favourites" : "Add to the favourites"
                        visible: !!Players.extras
                        lit: !!Players.extras?.favorite
                        lamp: Colours.accent
                        latch: true
                        onClicked: Players.extraDo(Players.extras.favorite ? "unfavorite" : "favorite")
                    }
                    // into the library (lit once it is there)
                    Key {
                        width: Tokens.s(52)
                        icon: Players.extras?.library ? "library_add_check" : "library_add"
                        tip: Players.extras?.library ? "In your library" : "Add to your library"
                        visible: !!Players.extras
                        lit: !!Players.extras?.library
                        lamp: Colours.uranium
                        enabled: !Players.extras?.library
                        onClicked: Players.extraDo("library")
                    }

                    Item {
                        width: Tokens.s(18)
                        height: 1
                    }

                    // the app itself, wherever its window is
                    Key {
                        width: Tokens.s(88)
                        text: "SHOW"
                        onClicked: Players.reveal()
                    }
                }
            }
        }
    }
}
