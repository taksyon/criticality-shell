// modules/tools/SoundTrimPlayer.qml
import QtQuick
import QtMultimedia

// The sound trimmer's player (SoundTrimDeck.qml). The deck loads it by
// name, so without Qt Multimedia the deck still shows a file, moves its
// handles and cuts it, and only PLAY is missing.
Item {
    id: root

    property url source
    property real volume: 1
    readonly property bool playing: player.playbackState === MediaPlayer.PlayingState
    // milliseconds
    readonly property real position: player.position
    // milliseconds, 0 until the file is read (fuel handling's deck shows it)
    readonly property real duration: player.duration
    // why it can't play ("" while it can)
    property string fault: ""

    // it played to the end of the file (the trimmer's LOOP goes round from
    // there, since the end handle may lie past the last position it gives)
    signal ended

    // (a fault was the last file's)
    onSourceChanged: fault = ""

    function play(ms: real): void {
        fault = "";
        player.position = Math.round(ms);
        player.play();
        // (from the end of the file the player may start over from 0)
        if (Math.abs(player.position - ms) > 100)
            player.position = Math.round(ms);
    }

    function stop(): void {
        player.pause();
    }

    // the file has changed under its name: let go of it and open it again
    function reload(): void {
        fault = "";
        player.stop();
        player.source = "";
        player.source = Qt.binding(() => root.source);
    }

    MediaPlayer {
        id: player

        source: root.source
        audioOutput: AudioOutput {
            volume: root.volume
        }
        onErrorOccurred: (error, text) => {
            root.fault = text || "It can't be played";
        }
        onMediaStatusChanged: if (mediaStatus === MediaPlayer.EndOfMedia)
            root.ended()
    }
}
