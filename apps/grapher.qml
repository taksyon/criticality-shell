// apps/grapher.qml
//@ pragma UseQApplication
//@ pragma ShellId criticality-grapher
//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded
// (the core's reason, shell.qml: Qt 6.12's sliced garbage collector)
//@ pragma DefaultEnv QV4_GC_TIMELIMIT=0

import QtQuick
import Quickshell
import qs.modules.grapher
import qs.modules.rig

// THE GRAPHER AS A PROCESS OF ITS OWN: an experiment, run only by the rig
// (check_app_process.py). The package neither ships nor starts it, and
// the shell's own grapher (shell.qml, services/ShellApps.qml) is
// unchanged. The findings are in docs/dev/app-processes.md.
//
// Quickshell takes this file's directory as the root of `qs`, so the rig
// lays links to the tree's config, services, components, modules, assets
// and tools beside it before it starts this.
ShellRoot {
    id: root

    // the rig's probe, on shell.qml's terms (never in a real session)
    LazyLoader {
        active: Quickshell.env("CRITICALITY_RIG") === "1" && Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") === "fake" && String(Quickshell.env("XDG_RUNTIME_DIR")).includes("/crit-rig-")

        RigProbe {}
    }

    // the fonts shell.qml loads that the grapher draws in
    Repeater {
        model: {
            const dir = Quickshell.env("CRITICALITY_FONT_DIR") ?? "";
            return dir ? ["Regular", "Bold", "Italic", "BoldItalic"].map(w => dir + "/HackNerdFontPropo-" + w + ".ttf") : [];
        }

        FontLoader {
            required property string modelData

            source: "file://" + modelData
        }
    }
    FontLoader {
        readonly property string path: Quickshell.env("CRITICALITY_SYMBOL_FONT") ?? ""

        source: path ? "file://" + path : ""
    }
    FontLoader {
        readonly property string path: Quickshell.env("CRITICALITY_MATH_FONT") ?? ""

        source: path ? "file://" + path : ""
    }
    FontLoader {
        readonly property string path: Quickshell.env("CRITICALITY_ICON_FONT") ?? ""

        source: path ? "file://" + path : ""
    }

    // the window is the process: shut, it ends
    Grapher {
        onClosed: Qt.quit()
    }
}
