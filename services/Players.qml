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

    // seconds; Quickshell only re-reads the position when asked to
    readonly property real position: active?.position ?? 0
    readonly property real length: active?.lengthSupported ? active.length : 0
    // Some sources have no timecode: Firefox, for a site that doesn't tell
    // it, reports position 0 and no length, and Quickshell then counts up
    // from when playback started. Show no time for those, and don't seek.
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
            active.position = Math.max(0, Math.min(1, fraction)) * length;
    }

    // the position and length as the counters show them
    readonly property string positionText: timecode ? clock(position) : "--:--"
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
        onTriggered: root.active?.positionChanged()
    }
}
