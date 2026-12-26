// apps/grapher/shell.qml
//@ pragma UseQApplication
//@ pragma ShellId criticality-grapher
//@ pragma Env CRITICALITY_ROLE=app
//@ pragma Env CRITICALITY_APP=grapher
//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded
// (the core's reason, shell.qml: Qt 6.12's sliced garbage collector)
//@ pragma DefaultEnv QV4_GC_TIMELIMIT=0

import QtQuick
import Quickshell
import qs.components
import qs.services
import qs.modules.grapher
//@ if env("CRITICALITY_RIG") === "1"
import qs.modules.rig

//@ endif

// THE GRAPHER AS A PROCESS OF ITS OWN: what the ground for app processes
// is tried on (check_app_process.py). It is not shipped (CMakeLists.txt)
// and the shell's own grapher stays in the core. How an app process is
// made and what it can lean on: docs/dev/app-processes.md.
ShellRoot {
    id: root

    Component.onCompleted: CoreLink.begin()

    //@ if env("CRITICALITY_RIG") === "1"
    // the rig's probe, on shell.qml's terms (never in a real session)
    LazyLoader {
        active: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") === "fake" && String(Quickshell.env("XDG_RUNTIME_DIR")).includes("/crit-rig-")

        RigProbe {}
    }
    //@ endif

    AppFonts {}

    Grapher {
        visible: CoreLink.shown
    }
}
