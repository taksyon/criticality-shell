// apps/editor/shell.qml
//@ pragma UseQApplication
//@ pragma ShellId criticality-editor
//@ pragma Env CRITICALITY_ROLE=app
//@ pragma Env CRITICALITY_APP=editor
//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded
// (the core's reason, shell.qml: Qt 6.12's sliced garbage collector)
//@ pragma DefaultEnv QV4_GC_TIMELIMIT=0

import QtQuick
import Quickshell
import Criticality
import qs.components
import qs.services
import qs.modules.editor
//@ if env("CRITICALITY_RIG") === "1"
import qs.modules.rig

//@ endif

// PROCEDURES AS A PROCESS OF ITS OWN (editor.ownProcess): the text editor's
// window and the one editor in it, which holds the open files, their
// recovery copies, the session, the trusted folders and the language
// servers; the core holds none of them then (services/Procedures.qml is in
// both, and says what goes between them). Hidden, the editor is parked, as
// in the core. docs/dev/app-processes.md
ShellRoot {
    id: root

    Component.onCompleted: {
        // By hand it would be a second editor beside the shell's, writing
        // the same session, recovery copies and trusted folders
        if (!CoreLink.supervised) {
            Logger.error("editor", "the editor's process is the shell's to start: set editor.ownProcess, restart the shell and open the editor");
            // (not from here: the root is still being made)
            Qt.callLater(Qt.exit, 1);
            return;
        }
        CoreLink.busy = () => FilePicker.open || Files.busy !== "" || (Procedures.pane?.busy() ?? false);
        CoreLink.begin();
        CoreLink.tell("ready", {});
    }

    //@ if env("CRITICALITY_RIG") === "1"
    // the rig's probe, on shell.qml's terms (never in a real session)
    LazyLoader {
        active: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") === "fake" && String(Quickshell.env("XDG_RUNTIME_DIR")).includes("/crit-rig-")

        RigProbe {}
    }
    //@ endif

    AppFonts {}

    LazyLoader {
        active: CoreLink.supervised

        EditorWindow {
            visible: CoreLink.shown
            parked: !CoreLink.shown
        }
    }
    LazyLoader {
        active: CoreLink.supervised

        EditorDepot {
            resumes: CoreLink.given.again === true || cameBack
            cameBack: CoreLink.given.back === true
        }
    }

    // ending with unsaved edits would lose what the recovery copies have
    // not got yet
    Binding {
        target: CoreLink
        property: "unsaved"
        value: Procedures.unsaved > 0
    }
    // the core in the header turns by the machine's load: read only while
    // it is on show
    Binding {
        target: Plant.monitor
        property: "running"
        value: CoreLink.shown
    }

    // ---- what the core asks (Procedures.tell) ----
    // the clipboard of files as last told or heard, so that neither end
    // says back what it was just told
    property string clipKnown: JSON.stringify(Files.clip)

    Connections {
        target: CoreLink

        function onAsked(what: string, data: var): void {
            if (what === "open")
                Procedures.open(data.path, data.line, data.column);
            else if (what === "moved")
                Procedures.pane?.follow(data.from, data.to);
            else if (what === "clip") {
                root.clipKnown = JSON.stringify(data);
                Files.clip = data;
            } else if (what === "vacate")
                Procedures.vacate(data.folders, () => data.folders.forEach(f => CoreLink.tell("vacated", {
                            folder: f
                        })));
            else if (what === "park")
                Procedures.park(data.folders);
            else if (what === "save")
                Procedures.saveIn(data.folders);
            else if (what === "readmit")
                Procedures.readmit(data.folders);
            else
                Logger.warn("editor", `the core says "${what}", which the editor does not know`);
        }
        function onEnding(): void {
            Procedures.settle();
        }
    }

    // ---- and is told (Procedures.hear) ----
    Connections {
        target: Files

        function onClipChanged(): void {
            const text = JSON.stringify(Files.clip);
            if (text === root.clipKnown)
                return;
            root.clipKnown = text;
            CoreLink.tell("clip", Procedures.fits(Files.clip) ? Files.clip : {
                paths: [],
                cut: false
            });
        }
    }
    property string filesKnown: ""
    function tellFiles(): void {
        const now = {
            files: Procedures.openFiles.map(f => ({
                        path: f.path,
                        modified: f.modified === true
                    })),
            unsaved: Procedures.unsaved
        };
        const text = JSON.stringify(now);
        if (text === filesKnown)
            return;
        filesKnown = text;
        // (more names than go in one message: the unsaved ones at least)
        if (!Procedures.fits(now))
            now.files = now.files.filter(f => f.modified);
        CoreLink.tell("files", Procedures.fits(now) ? now : {
            files: [],
            unsaved: now.unsaved
        });
    }
    Connections {
        target: Procedures

        function onOpenFilesChanged(): void {
            Qt.callLater(root.tellFiles);
        }
        function onUnsavedChanged(): void {
            Qt.callLater(root.tellFiles);
        }
    }
}
