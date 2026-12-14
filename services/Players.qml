pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Mpris

// Media players (MPRIS). `active` is the one the deck shows: the one you
// picked with select(), while it's still around, else whichever is playing,
// else the first.
Singleton {
    id: root

    readonly property var list: Mpris.players.values
    property MprisPlayer picked: null
    readonly property MprisPlayer active: (picked && list.includes(picked)) ? picked : (list.find(p => p.isPlaying) ?? list[0] ?? null)
    readonly property int index: active ? list.indexOf(active) : -1
    readonly property bool playing: !!active?.isPlaying

    // The source's own clock, in seconds. Quickshell only re-reads the
    // position when asked to (the timer below).
    readonly property real rawPosition: active?.position ?? 0
    readonly property real rawLength: active?.lengthSupported ? active.length : 0

    // Where the current track starts on that clock. Normally 0, but some
    // web players run every track through one media element, so the
    // position and length Firefox passes on count from the start of the
    // session (Apple Music's site: a 4 minute song at 33:02 of 35:00). When
    // the track changes we see where the clock was and count from there.
    property real trackStart: 0
    property real trackChangedAt: 0

    readonly property real position: Math.max(0, rawPosition - trackStart)
    readonly property real length: Math.max(0, rawLength - trackStart)
    // Some sources have no timecode: Firefox, for a site that doesn't tell
    // it, reports position 0 and no length. For those the counter runs on
    // our own count (elapsed), the length shows --:--, and there's no seek.
    readonly property bool timecode: length > 0 && !!active?.positionSupported
    readonly property bool seekable: timecode && !!active?.canSeek
    readonly property real progress: timecode ? Math.max(0, Math.min(1, position / length)) : 0

    function select(step: int): void {
        if (list.length === 0)
            return;
        picked = list[(Math.max(0, index) + step + list.length) % list.length];
    }

    function seekTo(fraction: real): void {
        if (seekable)
            active.position = trackStart + Math.max(0, Math.min(1, fraction)) * length;
    }

    onActiveChanged: {
        trackStart = 0;
        startedBlind = false;
        elapsed = 0;
        elapsedTick = Date.now();
    }
    onPlayingChanged: elapsedTick = Date.now()

    // A source can start giving a timecode part-way through a track (Apple
    // Music's site does after a seek), on its session clock. If we saw the
    // track start without one, our own count says how far in it is, which
    // gives where the track starts on that clock.
    property bool startedBlind: false
    onRawLengthChanged: {
        if (!startedBlind || rawLength <= 0 || trackStart > 0)
            return;
        startedBlind = false;
        const start = rawPosition - elapsed;
        if (start > 3 && rawLength - start >= 20)
            trackStart = start;
    }

    Connections {
        target: root.active

        function onPostTrackChanged(): void {
            root.trackStart = 0;
            root.elapsed = 0;
            root.elapsedTick = Date.now();
            root.trackChangedAt = Date.now();
            root.startedBlind = false;
            settle.restart();
        }
    }

    // a moment after a track change, once the position has caught up: if
    // the clock didn't go back to zero, the track starts where it was
    Timer {
        id: settle

        interval: 1200
        onTriggered: {
            const p = root.active;
            if (!p)
                return;
            if (root.rawLength <= 0) {
                root.startedBlind = true;
                return;
            }
            const played = p.isPlaying ? (Date.now() - root.trackChangedAt) / 1000 * (p.rate || 1) : 0;
            const start = p.position - played;
            // only a clear offset that leaves a plausible track after it
            root.trackStart = start > 3 && root.rawLength - start >= 20 ? start : 0;
        }
    }

    // With no timecode, count it ourselves: how long this track has been
    // playing, from its start (or from when we first saw it), paused time
    // left out. It can't see a seek made in the player itself.
    property real elapsed: 0
    property real elapsedTick: 0

    // the position and length as the counters show them
    readonly property string positionText: clock(timecode ? position : elapsed)
    readonly property string lengthText: timecode ? clock(length) : "--:--"

    // "4:07", "1:02:33"
    function clock(seconds: real): string {
        const s = Math.max(0, Math.floor(seconds));
        const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), ss = s % 60;
        const pad = n => (n < 10 ? "0" : "") + n;
        return h > 0 ? `${h}:${pad(m)}:${pad(ss)}` : `${m}:${pad(ss)}`;
    }

    Timer {
        interval: 500
        repeat: true
        running: root.playing
        onTriggered: {
            const now = Date.now();
            root.elapsed += (now - root.elapsedTick) / 1000 * (root.active?.rate || 1);
            root.elapsedTick = now;
            root.active?.positionChanged();
            // the clock went back below the track start (a stale position
            // was read, or the source reset): it has no offset after all
            if (root.trackStart > 0 && root.rawPosition < root.trackStart - 1)
                root.trackStart = 0;
        }
    }
}
