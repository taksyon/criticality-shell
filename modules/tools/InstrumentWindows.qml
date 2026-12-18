import QtQuick
import Quickshell

// The windows of the tool rack's later instruments (Instruments.qml): each
// made only while it is out, so none costs anything put away.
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
}
