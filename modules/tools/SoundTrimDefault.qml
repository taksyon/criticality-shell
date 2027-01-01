// modules/tools/SoundTrimDefault.qml
import QtQuick
import qs.config
import qs.services

// Sound files opening in TRIM SOUND, desktop-wide, while
// tools.soundTrimDefault is on (InstrumentWindows.qml holds the one of
// these): the trimmer's desktop entry
// (packaging/criticality-soundtrim.desktop) put first for each kind of
// sound in the desktop's own list of defaults (services/MimeFirst.qml).
MimeFirst {
    wanted: Config.tools.enabled && Config.tools.soundTrimDefault
    entry: "criticality-soundtrim.desktop"
    what: "sound files"
    glyph: "graphic_eq"
    // every name in use for the kinds of Instruments.soundKinds
    kinds: ["audio/wav", "audio/x-wav", "audio/vnd.wave", "audio/mpeg", "audio/flac", "audio/x-flac", "audio/ogg", "audio/x-vorbis+ogg", "audio/x-flac+ogg", "audio/x-opus+ogg", "audio/opus", "audio/mp4", "audio/x-m4a", "audio/aac", "audio/aiff", "audio/x-aiff", "audio/x-wavpack", "audio/x-matroska"]
}
