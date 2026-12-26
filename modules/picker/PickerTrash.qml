// modules/picker/PickerTrash.qml
import QtQuick
import qs.services
import qs.modules.files

// The trash, from the file picker: what is picked goes there as in the file
// manager, can be fetched back while that was the last job, and is never
// what the asker gets. hand() looks at each path just before it is given,
// so a file that has gone since, whoever took it, is not given either.
// It lies over the directory for the question an undo may ask (a name taken
// since).
Item {
    id: root

    // the directory shown
    required property var pane
    // the jobs made here, and the undo under way
    property var jobs: []
    property int undoing: 0
    // the last job was a trash of this window's: it can be taken back
    readonly property bool mayUndo: Files.ops.undoWords !== "" && jobs.includes(Files.ops.log[0]?.id)
    readonly property bool asking: prompt.active

    // what there is to say about it, for the foot
    signal said(string words)

    function trash(paths: var): void {
        const id = Files.trash(paths);
        jobs = jobs.concat([id]).slice(-20);
        // (the file manager's window does not offer to delete these for good)
        FilePicker.trashJobs = FilePicker.trashJobs.concat([id]).slice(-20);
    }
    function undo(): void {
        if (mayUndo)
            undoing = Files.undo();
    }

    // ---- handing over --------------------------------------------------------
    // the paths being looked at, the tickets out and what was not there
    property var wanted: []
    property var tickets: []
    property var gone: []
    signal there(var paths)

    // on its way to the trash: said, and true
    function going(path: string): bool {
        if (!Files.isLeaving(path))
            return false;
        said(Files.base(path) + " is on its way out: not taken");
        return true;
    }
    function hand(paths: var): void {
        if (paths.some(p => going(p)))
            return;
        gone = [];
        wanted = paths;
        tickets = paths.map(p => Files.ops.describe(p));
    }
    Connections {
        target: Files.ops

        function onDescribed(ticket: int, facts: var): void {
            const at = root.tickets.indexOf(ticket);
            if (at < 0)
                return;
            if (facts.error || facts.broken)
                root.gone.push(root.wanted[at]);
            const left = root.tickets.slice();
            left[at] = 0;
            root.tickets = left;
            if (left.some(t => t !== 0))
                return;
            root.tickets = [];
            if (root.gone.length > 0) {
                root.said(Files.base(root.gone[0]) + (root.gone.length > 1 ? " and " + (root.gone.length - 1) + " more are" : " is") + " no longer there");
                root.pane.model.refresh();
            } else if (!root.wanted.some(p => root.going(p)))
                root.there(root.wanted);
        }
    }
    Connections {
        target: Files

        function onTrashRefused(paths: var, id: int): void {
            if (root.jobs.includes(id))
                root.said("There is no trash on that volume: nothing was deleted");
        }
    }

    // ---- a name taken since, as it is fetched back --------------------------
    Loader {
        id: prompt

        anchors.fill: parent
        active: root.undoing !== 0 && Files.ops.question.id === root.undoing
        sourceComponent: ClashPrompt {
            fmt: root.pane
            onAnswered: root.pane.focusView()
        }
    }
    // (nobody is left to answer it: what was trashed stays in the trash)
    Component.onDestruction: if (prompt.active)
        Files.ops.cancel(undoing)
}
