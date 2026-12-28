// modules/files/PathCompleter.qml
import Criticality
import qs.services

// Tab in a field a path is typed into (PathBar, the head of the editor's
// file tree): the folders that begin with what is typed, put in the field
// one after another. They are read off the GUI thread, so the first comes a
// moment later. The field calls next() for the Tab and reset() for every
// edit by hand.
DirModel {
    id: completer

    // the field typed into (its `text`)
    required property var field
    // what fits, which of them is in the field (-1: none), and the folder
    // they are in
    property var found: []
    property int at: -1
    property string dir: ""
    property string prefix: ""
    property bool waiting: false

    function reset(): void {
        at = -1;
        waiting = false;
    }
    function put(): void {
        field.text = (dir === "/" ? "" : dir) + "/" + found[at];
    }
    function next(): void {
        const t = field.text.replace(/^~(?=\/|$)/, Files.home);
        if (at >= 0 && found.length > 0 && t === (dir === "/" ? "" : dir) + "/" + found[at]) {
            at = (at + 1) % found.length;
            put();
            return;
        }
        const cut = t.lastIndexOf("/");
        if (cut < 0)
            return;
        dir = t.slice(0, cut) || "/";
        at = -1;
        waiting = true;
        prefix = t.slice(cut + 1);
        if (path !== dir)
            path = dir;
        else if (status === "ready" && !working)
            offer();
    }
    function offer(): void {
        if (!waiting)
            return;
        waiting = false;
        found = completions(prefix, true);
        if (found.length === 0)
            return;
        at = 0;
        put();
    }

    showHidden: true
    onRevisionChanged: if (status === "ready")
        offer()
}
