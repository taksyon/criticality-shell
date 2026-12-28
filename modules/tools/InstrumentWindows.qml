// modules/tools/InstrumentWindows.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// The windows of the tool rack's later instruments (Instruments.qml): each
// made only while it is out, so none costs anything put away. And what
// makes the sound trimmer the application for sound files.
Scope {
    LazyLoader {
        active: Instruments.qrMode !== ""

        QrWindow {}
    }

    // one loader each, so going from one to the other makes a new
    // overlay (and the magnifier's copy is of the screen, not the ruler)
    LazyLoader {
        active: Instruments.lens === "ruler"

        Lens {
            mode: "ruler"
        }
    }

    LazyLoader {
        active: Instruments.lens === "magnifier"

        Lens {
            mode: "magnifier"
        }
    }

    LazyLoader {
        active: Instruments.archiveOpen

        ArchiveWindow {}
    }

    LazyLoader {
        active: Instruments.hashOpen

        HashWindow {}
    }

    LazyLoader {
        active: Instruments.scratchOpen

        ScratchWindow {}
    }

    LazyLoader {
        active: Instruments.regexOpen

        RegexWindow {}
    }

    LazyLoader {
        active: Instruments.converterOpen

        ConverterWindow {}
    }

    LazyLoader {
        active: Instruments.trimOpen

        TrimWindow {}
    }

    LazyLoader {
        active: Instruments.soundTrimOpen

        SoundTrimWindow {}
    }

    // what sound files open in, by tools.soundTrimDefault
    SoundTrimDefault {}

    // a recording just made goes straight to the trimmer
    Connections {
        target: Recorder

        function onSaved(file: string): void {
            if (Config.recording.trimAfter)
                Instruments.openTrim(file);
        }
    }
}
