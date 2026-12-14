//@ pragma UseQApplication
//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded

// Criticality shell: a Quickshell status bar in the Criticality palette,
// after Caelestia's bar and the Criticality boot sequence.

import QtQuick
import Quickshell
import qs.services
import qs.config
import qs.modules.drawers
import qs.modules.lock
import qs.modules.shutter

ShellRoot {
    id: root

    Component.onCompleted: {
        // start sampling now, so the chart has history when first opened
        Plant.power;
        ShellState.barHidden;
    }

    FontLoader {
        source: "file://" + Quickshell.shellDir + "/assets/fonts/JetBrainsMono-Medium.ttf"
    }
    FontLoader {
        source: "file://" + Quickshell.shellDir + "/assets/fonts/JetBrainsMono-Bold.ttf"
    }
    FontLoader {
        source: "file://" + Quickshell.shellDir + "/assets/fonts/JetBrainsMono-ExtraBold.ttf"
    }
    FontLoader {
        source: "file://" + Quickshell.shellDir + "/assets/fonts/JetBrainsMono-MediumItalic.ttf"
    }
    // Nor is the sans (DejaVu Sans, on nearly every system already). The
    // Nix package points this at its file; otherwise fontconfig finds it.
    FontLoader {
        readonly property string path: Quickshell.env("CRITICALITY_SANS_FONT") ?? ""

        source: path ? "file://" + path : ""
        onStatusChanged: if (status === FontLoader.Error)
            console.warn("Couldn't load sans font from CRITICALITY_SANS_FONT:", path)
    }
    // The icon font isn't bundled (it's ~10 MB). Packagers can point this at
    // MaterialSymbolsRounded*.ttf; otherwise it's found through fontconfig.
    FontLoader {
        readonly property string path: Quickshell.env("CRITICALITY_ICON_FONT") ?? ""

        source: path ? "file://" + path : ""
        onStatusChanged: if (status === FontLoader.Error)
            console.warn("Couldn't load icon font from CRITICALITY_ICON_FONT:", path)
    }

    Drawers {}

    Shutter {}

    LazyLoader {
        active: Config.lock.enabled

        Lock {}
    }
}
