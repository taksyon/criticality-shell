// modules/widgets/Synchroscope.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// SYNCHROSCOPE, a desk widget: the music player, as a triangle with a
// dial. The turbine hall's synchroscope, reading the tape deck
// (services/Players.qml, as modules/dashboard/MediaPage.qml reads it).
//
// Three pieces: the triangle's body in glass, and its two base corners
// sawn off by upright slots as feet of plate, each foot a key: the track
// before, and the next one. In the body a round dial (SynchroDial.qml)
// whose pointer goes once round a track, the turn behind it lit along the
// rim; its hub cap is the breaker, play and pause. A lamp at the apex
// burns while the source plays. Under the dial the place in the track
// and its length, the title and the artist; over it the name of the
// source, which gives way to what the hand would do where the pointer is.
//
// With no source on the deck the glass is dark, it says NO FEED, and the
// hub brings the dashboard down on its media page.
//
// The hand: the hub, the feet, a click on the scale ring (the pointer is
// sent there), the wheel over the dial (5 s a notch) and over the title
// (the next source). All of it arrives through the frame's `tapped`, so
// a drag from anywhere on it still moves the window.
WidgetWindow {
    id: widget

    key: "synchroscope"
    designWidth: 384
    designHeight: 336
    // (amber, the tape deck's colour)
    tone: Colours.displayHazard
    pieces: [
        {
            material: "glass",
            points: glassOutline
        },
        {
            material: "plate",
            points: [[0, 284], [50, 197.41], [62, 197.41], [62, 336], [14, 336], [0, 322]]
        },
        {
            material: "plate",
            points: [[322, 197.41], [334, 197.41], [384, 284], [384, 322], [370, 336], [322, 336]]
        }
    ]

    // the body's outline, in design px: the wash is laid in it too
    readonly property var glassOutline: [[164, 0], [220, 0], [310, 155.85], [310, 336], [214, 336], [209, 331], [175, 331], [170, 336], [74, 336], [74, 155.85]]
    // where the dial's middle is, and the title block, in design px
    readonly property point hubAt: Qt.point(192, 194)
    readonly property rect titleBox: Qt.rect(84, 286, 216, 38)

    // ---- the readings ----
    // What the deck says, as its own page reads it. None is readonly: the
    // rig has no player, and gives each a figure of its own.
    // a source is on the deck, and it plays
    property bool fed: Players.active !== null
    property bool playing: Players.playing
    property string trackTitle: Players.active?.trackTitle ?? ""
    property string trackArtist: Players.active?.trackArtist ?? ""
    // How far into the track it is and how long the track is, in seconds.
    // A source with no timecode has no length (0), and the place is the
    // deck's own count of how long it has played.
    property real position: Players.timecode ? Players.position : Players.elapsed
    property real length: Players.timecode ? Players.length : 0
    // what the source lets the deck do
    property bool canToggle: !!Players.active?.canTogglePlaying
    property bool canPrevious: !!Players.active?.canGoPrevious
    property bool canNext: !!Players.active?.canGoNext
    property bool canSeek: Players.seekable
    // the sources on offer, by name, and which of them is on the deck
    property var sources: Players.list.map(p => String(p.identity ?? ""))
    property int source: Players.index
    // (it changes as a new track comes on)
    property real track: Players.trackChangedAt

    // ---- what is shown ----
    // The readings as take() last found them: everything drawn reads this
    // and not the readings themselves, so that nothing moves on a widget
    // nobody can see.
    property var shown: ({
            fed: false,
            playing: false,
            title: "NO FEED",
            artist: "",
            at: "--:--",
            of: "--:--",
            timed: false,
            angle: 180,
            toggles: false,
            before: false,
            after: false,
            seeks: false,
            source: "",
            sources: 0,
            index: -1
        })
    // The pointer as it is drawn, in degrees clockwise from twelve: where
    // `shown.angle` says, but for the one sweep back to twelve as a new
    // track comes on.
    property real needle: 180
    readonly property alias homing: home.running
    readonly property alias glitching: hit.active
    // the track `shown` was taken on, and `shown` as text (a reading that
    // changes nothing on the glass is not shown again)
    property real seen: 0
    property string last: ""
    // every reading in one: any of them changed is one take(), once the
    // rest of the same moment have changed too
    readonly property var readings: [fed, playing, trackTitle, trackArtist, position, length, canToggle, canPrevious, canNext, canSeek, sources, source, track]

    // A source's own words on one line: a line break, a tab or a control
    // character in a title would stack lines over the dial or show as a box.
    function oneLine(text: string): string {
        return String(text ?? "").replace(/[\s\u0000-\u001f\u007f\u200b-\u200f\u2028\u2029]+/g, " ").trim();
    }
    function take(): void {
        // (a stream reports a length of centuries, a broken source NaN: a
        // length past a day is no timecode, a place that is no number none)
        const timed = fed && isFinite(length) && length > 0 && length < 86400;
        const placed = fed && isFinite(position);
        const names = Array.isArray(sources) ? sources : [];
        const title = oneLine(trackTitle);
        const next = {
            fed: fed,
            playing: fed && playing,
            title: fed ? (title || "UNTITLED") : "NO FEED",
            artist: fed ? oneLine(trackArtist) : "",
            at: placed ? Players.clock(Math.max(0, position)) : "--:--",
            of: timed ? Players.clock(length) : "--:--",
            timed: timed,
            // (whole degrees: on a track of four minutes one step in 0.7 s.
            // With no timecode the pointer is parked at six.)
            angle: timed && placed ? Math.round(360 * Math.max(0, Math.min(1, position / length))) : 180,
            toggles: fed && canToggle,
            before: fed && canPrevious,
            after: fed && canNext,
            seeks: timed && canSeek,
            source: fed ? oneLine(names[source] ?? "") : "",
            sources: names.length,
            index: source
        };
        const text = JSON.stringify(next);
        if (text !== last) {
            last = text;
            shown = next;
        }
        // (NaN is never equal to itself: such a track would be new on
        // every reading)
        const turned = track !== seen && !(isNaN(track) && isNaN(seen));
        seen = track;
        if (turned)
            fresh();
        if (!home.running)
            needle = next.angle;
    }
    // A new track on the deck: the title block takes one hit, and the
    // pointer goes back to twelve in one sweep, the short way round (on
    // to the index mark from past six, as a track that ran out ends).
    function fresh(): void {
        aim = -1;
        hit.hit();
        const to = needle > 180 ? 360 : 0;
        if (!shown.timed || needle === to || !(Tokens.anim.normal > 0))
            return;
        home.from = needle;
        home.to = to;
        home.restart();
    }
    function retake(): void {
        if (live)
            take();
    }
    // (later: a new track changes its title, its length and its place in
    // one moment, and the pointer is to sweep from where it stood)
    onReadingsChanged: if (live)
        Qt.callLater(widget.retake)
    onLiveChanged: {
        if (live) {
            // (a track that came on unseen is no event now)
            seen = track;
            take();
        } else {
            home.stop();
        }
    }
    Component.onCompleted: {
        seen = track;
        take();
    }
    Anim {
        id: home

        target: widget
        property: "needle"
        onFinished: widget.needle = widget.shown.angle
    }

    // ---- the hand ----
    // What it asks of the deck, said as it is asked: `what` is "toggle",
    // "previous", "next", "seek" (`figure`: the share of the track), "source"
    // (`figure`: the step) or "deck". The rig, which has no player to see
    // moved, hears this.
    signal asked(string what, real figure)
    // the dashboard can come down (dashboard.enabled)
    readonly property bool deckable: Config.dashboard.enabled
    // the place the wheel last sent the pointer to, in seconds, until the
    // source says where it is (-1: none): notches add up, though the
    // source answers after the next one
    property real aim: -1
    onPositionChanged: aim = -1

    // the breaker: play and pause, or with no source the deck itself
    function breaker(): void {
        if (!shown.fed) {
            deck();
            return;
        }
        if (!shown.toggles)
            return;
        asked("toggle", 0);
        Sounds.play(shown.playing ? "tape-stop" : "tape-play");
        Players.active?.togglePlaying();
    }
    function previous(): void {
        if (!shown.before)
            return;
        asked("previous", 0);
        Sounds.play("tape-seek");
        Players.active?.previous();
    }
    function next(): void {
        if (!shown.after)
            return;
        asked("next", 0);
        Sounds.play("tape-seek");
        Players.active?.next();
    }
    // the pointer sent to a share of the track, 0 to 1
    function seek(share: real): void {
        if (!shown.seeks)
            return;
        const to = Math.max(0, Math.min(1, share));
        asked("seek", to);
        Players.seekTo(to);
    }
    // the wheel: 5 s a notch, on from where it last sent the pointer
    function nudge(notches: int): void {
        if (!shown.seeks)
            return;
        aim = Math.max(0, Math.min(length, (aim >= 0 ? aim : isFinite(position) ? position : 0) + notches * 5));
        // (kept over the seek: the source may answer inside the call)
        const to = aim;
        seek(to / length);
        aim = to;
    }
    // another source on the deck, `step` on in the list
    function step(by: int): void {
        if (shown.sources < 2)
            return;
        asked("source", by);
        Players.select(by);
    }
    // the tape deck itself: the dashboard's media page
    function deck(): void {
        if (!deckable)
            return;
        asked("deck", 0);
        ShellState.dashboardRequested(ShellState.tabIndex("media"), false);
    }

    // what a point of the design is on: "hub", "ring" (the scale), "dial",
    // "title", "previous", "next", or "" for bare body
    function zoneAt(piece: int, x: real, y: real): string {
        if (piece === 1)
            return "previous";
        if (piece === 2)
            return "next";
        if (piece !== 0)
            return "";
        const r = Math.hypot(x - hubAt.x, y - hubAt.y);
        if (r <= dial.cap)
            return "hub";
        if (r <= dial.bezel)
            return r >= dial.ring ? "ring" : "dial";
        return x >= titleBox.x && x <= titleBox.x + titleBox.width && y >= titleBox.y && y <= titleBox.y + titleBox.height ? "title" : "";
    }
    // the share of the track a point stands for on the scale: its angle
    // clockwise from twelve, of a whole turn
    function shareAt(x: real, y: real): real {
        const turn = Math.atan2(x - hubAt.x, hubAt.y - y) / (2 * Math.PI);
        return turn < 0 ? turn + 1 : turn;
    }
    readonly property string zone: pointed ? zoneAt(pointedPiece, pointer.x, pointer.y) : ""
    // What the line over the dial says: the source's name, or what the
    // hand would do where the pointer is.
    readonly property string hint: {
        const s = shown;
        switch (zone) {
        case "hub":
            return !s.fed ? (deckable ? "OPEN DECK" : "NO DECK") : !s.toggles ? "NO CONTROL" : s.playing ? "PAUSE" : "PLAY";
        case "ring":
            return !s.fed ? "" : s.seeks ? "SEEK " + Players.clock(shareAt(pointer.x, pointer.y) * length) : "NO SEEK";
        case "title":
            return s.sources > 1 ? "SOURCE " + (s.index + 1) + "/" + s.sources : "";
        case "previous":
            return !s.fed ? "" : s.before ? "PREVIOUS" : "NO PREVIOUS";
        case "next":
            return !s.fed ? "" : s.after ? "NEXT" : "NO NEXT";
        }
        return "";
    }

    onTapped: (at, piece) => {
        switch (zoneAt(piece, at.x, at.y)) {
        case "hub":
            breaker();
            break;
        case "ring":
            seek(shareAt(at.x, at.y));
            break;
        case "previous":
            previous();
            break;
        case "next":
            next();
            break;
        }
    }
    WheelHandler {
        id: wheel

        // (what Scroll.notches has left over between two events)
        property real owed: 0

        enabled: widget.live
        // any device: a touchpad's scroll too, and the rig's wheel
        acceptedDevices: PointerDevice.AllDevices
        onWheel: event => {
            const n = Scroll.notches(wheel, event, true);
            if (n === 0)
                return;
            const zone = widget.zoneAt(widget.pieceAt(event.x, event.y), event.x / widget.unit, event.y / widget.unitY);
            // (up is on through the track; down is the next source, as
            // it is the next tab of the dashboard)
            if (zone === "title")
                widget.step(-n);
            else if (zone === "hub" || zone === "ring" || zone === "dial")
                widget.nudge(n);
        }
    }

    // ---- the body's glass ----
    // A wash over the dark of the glass, violet at the apex to teal at
    // the base and all but gone between them, behind the dial: display
    // colours only, and low, so that the amber of what is lit stays the
    // one bright thing. Without a source it all but goes.
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        opacity: widget.shown.fed ? 1 : 0.35

        ShapePath {
            strokeWidth: -1
            fillGradient: LinearGradient {
                x1: 0
                y1: 0
                x2: 0
                y2: widget.designHeight * widget.unitY

                GradientStop {
                    position: 0
                    color: Colours.alpha(Colours.displayIon, 0.4)
                }
                GradientStop {
                    position: 0.55
                    color: Colours.alpha(Colours.mix(Colours.displayIon, Colours.displayCoolant, 0.5), 0.12)
                }
                GradientStop {
                    position: 1
                    color: Colours.alpha(Colours.displayCoolant, 0.32)
                }
            }

            PathSvg {
                path: Geom.closed(Geom.inset(widget.glassOutline.map(p => Qt.point(p[0] * widget.unit, p[1] * widget.unitY)), Tokens.sf(1)))
            }
        }
    }

    // ---- over the dial: the lamp, the source, the name ----
    // The lamp: amber while the source plays, dark otherwise (and lit by
    // the annunciator's lamp test, as every lamp is).
    Item {
        id: lamp

        readonly property bool lit: widget.shown.playing || (widget.live && Alarms.lampTest)

        objectName: "lamp"
        x: Math.round(192 * widget.unit - width / 2)
        y: Math.round(26 * widget.unitY - height / 2)
        width: Tokens.s(18)
        height: Tokens.s(18)

        // its housing, and the lamp in it
        CutBox {
            anchors.fill: parent
            cut: Tokens.s(5)
            color: Colours.display
            borderColor: lamp.lit ? Colours.alpha(widget.tone, 0.55) : Colours.displayEdge
        }
        CutBox {
            anchors.centerIn: parent
            width: Tokens.s(8)
            height: Tokens.s(8)
            cut: Tokens.s(2)
            color: lamp.lit ? widget.tone : Colours.displayGrid
            borderColor: lamp.lit ? Colours.mix(widget.tone, Colours.displayText, 0.5) : Colours.displayEdge
        }
    }
    Txt {
        objectName: "readout"
        x: Math.round(192 * widget.unit - width / 2)
        y: Math.round(56 * widget.unitY - height / 2)
        width: widget.px(96)
        horizontalAlignment: Text.AlignHCenter
        // (a hint is made to fit; a source's name too long for the line
        // is cut short at its full size)
        fontSizeMode: widget.hint !== "" ? Text.HorizontalFit : Text.FixedSize
        minimumPixelSize: Tokens.font.px(8)
        elide: Text.ElideRight
        text: widget.hint !== "" ? widget.hint : widget.shown.source
        label: true
        color: widget.hint !== "" ? Colours.displayText : Colours.displayLabel
        font.pixelSize: Tokens.font.tiny
    }
    WidgetLegend {
        // (the name itself on the axis, under the source's: its tab
        // hangs to the left of that)
        x: Math.round(192 * widget.unit - width / 2 - Tokens.sf(4.5))
        y: Math.round(84 * widget.unitY - height / 2)
        text: widget.legend
        glass: true
        tone: widget.tone
    }

    // ---- the dial ----
    SynchroDial {
        id: dial

        objectName: "dial"
        x: widget.hubAt.x * widget.unit - width / 2
        y: widget.hubAt.y * widget.unitY - height / 2
        unit: widget.unit
        angle: widget.needle
        timed: widget.shown.timed
        strength: !widget.shown.fed ? 0 : widget.shown.playing ? 2 : 1
        tone: widget.tone
        glyph: !widget.shown.fed ? "queue_music" : widget.shown.playing ? "pause" : "play_arrow"
        armed: widget.shown.fed ? widget.shown.toggles : widget.deckable
        hot: widget.zone === "hub"
        mark: widget.zone === "ring" && widget.shown.seeks ? 360 * widget.shareAt(widget.pointer.x, widget.pointer.y) : -1
    }

    // ---- under the dial: the place and the length, either side of its
    // foot, then the title and the artist ----
    Txt {
        objectName: "position"
        x: widget.px(84)
        y: Math.round(273 * widget.unitY - height / 2)
        width: widget.px(50)
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: Tokens.font.px(8)
        text: widget.shown.at
        color: !widget.shown.fed ? Colours.displayEdge : widget.shown.playing ? widget.tone : Colours.mix(Colours.display, widget.tone, 0.5)
        font.family: Tokens.font.fixed
        font.pixelSize: Tokens.font.small
    }
    Txt {
        objectName: "length"
        x: widget.px(300) - width
        y: Math.round(273 * widget.unitY - height / 2)
        width: widget.px(50)
        horizontalAlignment: Text.AlignRight
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: Tokens.font.px(8)
        text: widget.shown.of
        // (the dashes of a source with no timecode are there to be read;
        // those of no source at all are part of the dark glass)
        color: widget.shown.fed ? Colours.displayLabel : Colours.displayEdge
        font.family: Tokens.font.fixed
        font.pixelSize: Tokens.font.small
    }
    // (a block of its own: the hit of a new track is aimed at it, and
    // never at the body, whose sloping sides it would leave)
    Item {
        id: block

        objectName: "titleBlock"
        x: widget.titleBox.x * widget.unit
        y: widget.titleBox.y * widget.unitY
        width: widget.titleBox.width * widget.unit
        height: widget.titleBox.height * widget.unitY

        // (the title and the artist are a source's own words: Txt is
        // plain text whatever they hold)
        Txt {
            objectName: "title"
            // (alone, with no artist under it, it stands in the middle)
            y: Math.round((widget.shown.artist === "" ? 19 : 11) * widget.unitY - height / 2)
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: widget.shown.title
            label: !widget.shown.fed
            color: widget.shown.fed ? Colours.displayText : Colours.displayLabel
            font.pixelSize: Tokens.font.body
            font.weight: widget.shown.fed ? Font.Bold : Font.Medium
        }
        Txt {
            objectName: "artist"
            y: Math.round(29 * widget.unitY - height / 2)
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: widget.shown.artist
            label: true
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.tiny
        }
        GlitchHit {
            id: hit

            fade: block
            tone: widget.tone
            crossTone: Colours.displayCoolant
            intensity: 0.4
        }
    }

    // ---- the feet: the track before, and the next ----
    // A foot's face, in its lower square: a glyph over its word, dim
    // while the source has no such track to go to. (The whole foot is the
    // key: these take no pointer.)
    component Face: Item {
        id: face

        property string name: ""
        property string glyph: ""
        property string word: ""
        property bool able: false
        property bool hot: false

        Icon {
            objectName: face.name
            x: Math.round(-width / 2)
            y: Math.round(-10 * widget.unitY - height / 2)
            text: face.glyph
            size: 24
            fill: 1
            color: !face.able ? Colours.engraving : face.hot ? Colours.bright : Colours.text
        }
        Txt {
            x: Math.round(-width / 2)
            y: Math.round(10 * widget.unitY - height / 2)
            text: face.word
            label: true
            color: face.able && face.hot ? Colours.label : Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
    }
    Face {
        x: Math.round(31 * widget.unit)
        y: Math.round(306 * widget.unitY)
        name: "previous"
        glyph: "skip_previous"
        word: "PREV"
        able: widget.shown.before
        hot: widget.zone === "previous"
    }
    Face {
        x: Math.round(353 * widget.unit)
        y: Math.round(306 * widget.unitY)
        name: "next"
        glyph: "skip_next"
        word: "NEXT"
        able: widget.shown.after
        hot: widget.zone === "next"
    }
}
