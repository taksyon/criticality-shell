// modules/tools/ArchiveWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// THE ARCHIVE: every picture under the pictures directory (xdg PICTURES,
// or ~/Pictures; subfolders too, hidden ones left out), the screenshots
// (screenshot.directory) and the recordings (recording.directory). Views:
// ALL, PICTURES, SCREENSHOTS, RECORDINGS, and a folder to narrow any of
// them to; sorted by DATE, NAME or SIZE (the lit key again turns the
// order round). A picture shows as a thumbnail (decoded small, off the UI
// thread, only while its cell is in view); a recording as a film plate.
// Click picks one, double-click (or Space) holds a picture up large on the
// light table: PREV and NEXT (Left, Right), FIT and 1:1 (Z), BACK
// (Escape, which leaves the window open). OPEN hands it to its app (Enter),
// DARKROOM to the screenshot preview to mark up, TRIM takes a recording to
// the trimmer, COPY PATH puts the path on the clipboard, DELETE asks once
// more before it goes to the trash (gio trash; rm where there's no trash).
// The list is read by find in a Process when the window opens, on RELOAD
// and never otherwise.
//   crit-shell ipc call instruments archive
AppWindow {
    id: win

    // [{ path, name, key, dir, size, time, video, shot }]
    property var items: []
    // where the lister found the pictures, screenshots and recordings
    property string picturesDir: ""
    property string shotsDir: ""
    property string recsDir: ""
    // "all", "pictures", "shots" or "video"
    property string filter: "all"
    // a folder's `dir`, or "" for every folder
    property string folder: ""
    // "date", "name" or "size"; down: newest, Z to A, largest first
    property string sortBy: "date"
    property bool sortDown: true
    readonly property var folders: {
        const seen = {};
        for (const f of items)
            seen[f.dir] = (seen[f.dir] ?? 0) + 1;
        return Object.keys(seen).sort().map(d => ({
                    v: d,
                    l: (d || "PICTURES") + " (" + seen[d] + ")"
                }));
    }
    readonly property var shown: {
        const keep = items.filter(f => (filter === "all" || (filter === "video" ? f.video : filter === "shots" ? f.shot : !f.video)) && (!folder || f.dir === folder));
        const by = sortBy, sign = sortDown ? -1 : 1;
        // (names and sizes tie often: the date settles it, newest first)
        return keep.sort((a, b) => {
            const d = by === "name" ? (a.key < b.key ? -1 : a.key > b.key ? 1 : 0) : by === "size" ? a.size - b.size : 0;
            return d ? d * sign : (b.time - a.time) * (by === "date" ? -sign : 1);
        });
    }
    property int picked: -1
    readonly property var pick: shown[picked] ?? null
    property bool confirming: false
    // the light table: the picked picture held up large
    property bool viewing: false
    // the light table at the picture's own pixels, not fitted
    property bool actual: false
    readonly property real dpr: screen?.devicePixelRatio ?? 1

    title: "Capture archive"
    shapePlate: panel.plate
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(380))

    onClosed: {
        Instruments.archiveOpen = false;
        Instruments.archiveView = null;
    }
    Component.onCompleted: {
        Instruments.archiveView = win;
        lister.running = true;
    }
    onPickedChanged: {
        confirming = false;
        actual = false;
        if (picked < 0)
            viewing = false;
    }
    onFilterChanged: picked = -1
    onFolderChanged: picked = -1
    onSortByChanged: picked = -1
    onSortDownChanged: picked = -1

    function sortOn(by: string): void {
        Sounds.play("tick");
        if (sortBy === by) {
            sortDown = !sortDown;
        } else {
            sortBy = by;
            sortDown = by !== "name";
        }
    }

    function step(by: int): void {
        if (shown.length)
            picked = (Math.max(0, picked) + by + shown.length) % shown.length;
    }

    function view(i: int): void {
        picked = i;
        viewing = !!pick && !pick.video;
    }

    // a path the lister may give: absolute, with no empty, "." or ".."
    // step, a picture anywhere under the pictures, a capture right in its
    // own folder. Anything else is not listed, however it came.
    function within(path: string, pics: string, shots: string, recs: string): bool {
        const steps = path.split("/");
        if (steps[0] !== "" || steps.slice(1).some(s => s === "" || s === "." || s === ".."))
            return false;
        const parent = path.slice(0, path.lastIndexOf("/"));
        return (!!pics && path.startsWith(pics + "/")) || (!!shots && parent === shots) || (!!recs && parent === recs);
    }

    // DELETE asks first where the picked file really is: one reached
    // through a link (find follows the links under the pictures) would
    // send the linked file to the trash, wherever it lives, so it is
    // shown but never deleted from here. The folder the file is under may
    // be a link itself (~/Pictures on another disk): the file's real path
    // must be that folder's real path with the same steps under it.
    onConfirmingChanged: {
        pickReal = "";
        if (confirming && pick) {
            resolver.command = ["realpath", "-ez", "--", rootOf(pick.path), pick.path];
            resolver.running = true;
        }
    }
    // the picked file's real path when it is where it is listed, "?" when
    // it is not, "" until looked up
    property string pickReal: ""
    readonly property bool pickSafe: !!pick && pickReal === pick.path

    // the listed folder a path is under: the pictures, or the screenshots'
    // or recordings' own folder (the file's parent)
    function rootOf(path: string): string {
        return picturesDir && path.startsWith(picturesDir + "/") ? picturesDir : path.slice(0, path.lastIndexOf("/"));
    }

    Process {
        id: resolver

        stdout: StdioCollector {
            onStreamFinished: {
                if (!win.confirming)
                    return;
                const [top, real] = text.split("\0");
                const want = win.pick?.path ?? "";
                const under = want.slice(win.rootOf(want).length);
                win.pickReal = real && top && real === top + under ? want : "?";
            }
        }
    }

    function remove(): void {
        if (!pickSafe)
            return;
        const gone = pick.path;
        // (the script asks again, as the file may have changed since; the
        // trash when there is one, and rm only where there is no gio: a
        // trash that says no is not a reason to delete for good)
        Quickshell.execDetached(["sh", "-c", 'r=$(realpath -e -- "$1"; echo x); t=$(realpath -e -- "$2"; echo x); [ "${r%?x}" = "${t%?x}$3" ] || exit 1\nif command -v gio >/dev/null 2>&1; then gio trash -- "$1"; else rm -f -- "$1"; fi', "archive-delete", gone, rootOf(gone), gone.slice(rootOf(gone).length)]);
        Sounds.play("drop");
        const at = picked;
        items = items.filter(f => f.path !== gone);
        picked = Math.min(at, shown.length - 1);
        confirming = false;
        if (pick?.video)
            viewing = false;
    }

    Process {
        id: lister

        command: ["sh", "-c", `
shots=$1 recs=$2
pics=$(xdg-user-dir PICTURES 2>/dev/null)
# (xdg-user-dir says $HOME when nothing is set: Qt, and the shutter, say ~/Pictures)
{ [ -n "$pics" ] && [ "$pics" != "$HOME" ]; } || pics="$HOME/Pictures"
vids=$(xdg-user-dir VIDEOS 2>/dev/null)
{ [ -n "$vids" ] && [ "$vids" != "$HOME" ]; } || vids="$HOME/Videos"
[ -n "$shots" ] || shots="$pics/Screenshots"
[ -n "$recs" ] || recs="$vids/Recordings"
case $shots in "~"*) shots="$HOME\${shots#\\~}" ;; esac
case $recs in "~"*) recs="$HOME\${recs#\\~}" ;; esac
# a folder spelt "~/Shots/" or "~//Shots" is the same folder: tidied the
# way find will print its files, as the paths are held to these strings
pics=$(realpath -ms -- "$pics") shots=$(realpath -ms -- "$shots") recs=$(realpath -ms -- "$recs")
printf '#\\t%s\\t%s\\t%s\\0' "$pics" "$shots" "$recs"
{
    [ -d "$pics" ] && find -L "$pics" -mindepth 1 -name '.*' -prune -o -type f \\( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' -o -iname '*.gif' -o -iname '*.bmp' -o -iname '*.svg' -o -iname '*.tif' -o -iname '*.tiff' -o -iname '*.avif' -o -iname '*.jxl' \\) -printf '%T@\\t%s\\t%p\\0'
    for d in "$shots" "$recs"; do
        [ -d "$d" ] && find "$d" -maxdepth 1 -type f \\( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' -o -iname '*.mp4' -o -iname '*.mkv' -o -iname '*.webm' \\) -printf '%T@\\t%s\\t%p\\0'
    done
} | sort -z -rn -t "$(printf '\\t')" -k1,1 | head -z -n 6000`, "archive", Config.screenshot.directory, Config.recording.directory]
        stdout: StdioCollector {
            onStreamFinished: {
                // (one entry to a NUL: a name may hold a newline or a tab,
                // never a NUL, so no name can make a line of its own)
                const lines = text.split("\0").filter(l => l);
                const [, pics, shots, recs] = (lines[0] ?? "").split("\t");
                const home = Quickshell.env("HOME") ?? "";
                const seen = new Set();
                const out = [];
                for (const l of lines.slice(1)) {
                    const [t, s, ...p] = l.split("\t");
                    const path = p.join("\t");
                    if (!win.within(path, pics, shots, recs) || seen.has(path))
                        continue;
                    seen.add(path);
                    const name = path.slice(path.lastIndexOf("/") + 1);
                    const parent = path.slice(0, path.lastIndexOf("/"));
                    // a folder by its place under the pictures, or by its
                    // own path from ~ when it is elsewhere
                    const dir = parent === pics ? "" : parent.startsWith(pics + "/") ? parent.slice(pics.length + 1) : home && parent.startsWith(home + "/") ? "~" + parent.slice(home.length) : parent;
                    out.push({
                        path: path,
                        name: name,
                        key: name.toLowerCase(),
                        dir: dir,
                        size: Number(s),
                        time: new Date(Number(t) * 1000),
                        video: /\.(mp4|mkv|webm)$/i.test(path),
                        shot: parent === shots
                    });
                }
                win.picturesDir = pics ?? "";
                win.shotsDir = shots ?? "";
                win.recsDir = recs ?? "";
                win.items = out;
                if (!win.folders.some(f => f.v === win.folder))
                    win.folder = "";
                win.picked = -1;
            }
        }
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            const k = event.key, cols = grid.columns;
            if (k === Qt.Key_Escape) {
                if (win.confirming)
                    win.confirming = false;
                else
                    win.viewing = false;
            } else if (k === Qt.Key_Right)
                win.viewing ? win.step(1) : win.picked = Math.min(win.shown.length - 1, win.picked + 1);
            else if (k === Qt.Key_Left)
                win.viewing ? win.step(-1) : win.picked = Math.max(0, win.picked - 1);
            else if (k === Qt.Key_Down && !win.viewing)
                win.picked = Math.min(win.shown.length - 1, win.picked + cols);
            else if (k === Qt.Key_Up && !win.viewing)
                win.picked = Math.max(0, win.picked - cols);
            else if (k === Qt.Key_Space && win.pick)
                win.viewing ? win.viewing = false : win.view(win.picked);
            else if (k === Qt.Key_Z && win.viewing)
                win.actual = !win.actual;
            else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && win.pick)
                Instruments.open(win.pick.path);
            else if (k === Qt.Key_Delete && win.pick) {
                if (win.confirming)
                    win.remove();
                else
                    win.confirming = true;
            } else
                return;
            event.accepted = true;
            if (!win.viewing)
                grid.positionViewAtIndex(Math.max(0, win.picked), GridView.Contain);
        }

        Panel {
            id: panel

            anchors.fill: parent
            anchors.margins: Tokens.s(10)
            title: "THE ARCHIVE"
            tag: win.shown.length + " FILES"
            accent: Colours.accent

            Column {
                width: parent.width
                spacing: Tokens.s(10)

                Row {
                    spacing: Tokens.s(8)

                    Repeater {
                        model: [["all", "ALL"], ["pictures", "PICTURES"], ["shots", "SCREENSHOTS"], ["video", "RECORDINGS"]]

                        Key {
                            required property var modelData
                            width: Tokens.s(132)
                            height: Tokens.s(40)
                            latch: true
                            led: true
                            lit: win.filter === modelData[0]
                            text: modelData[1]
                            onClicked: win.filter = modelData[0]
                        }
                    }
                    Key {
                        width: Tokens.s(100)
                        height: Tokens.s(40)
                        text: "RELOAD"
                        onClicked: lister.running = true
                    }
                }

                Row {
                    spacing: Tokens.s(8)

                    Txt {
                        height: Tokens.s(34)
                        verticalAlignment: Text.AlignVCenter
                        label: true
                        text: "SORT"
                    }
                    Repeater {
                        model: [["date", "DATE"], ["name", "NAME"], ["size", "SIZE"]]

                        Key {
                            required property var modelData
                            readonly property bool on: win.sortBy === modelData[0]
                            width: Tokens.s(110)
                            height: Tokens.s(34)
                            latch: true
                            led: true
                            lit: on
                            icon: on ? (win.sortDown ? "arrow_downward" : "arrow_upward") : ""
                            text: modelData[1]
                            onClicked: win.sortOn(modelData[0])
                        }
                    }
                    Txt {
                        height: Tokens.s(34)
                        leftPadding: Tokens.s(12)
                        verticalAlignment: Text.AlignVCenter
                        label: true
                        text: "FOLDER"
                    }
                    SetCombo {
                        objectName: "archiveFolder"
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(Tokens.s(200), win.stageWidth - Tokens.s(10) * 2 - Tokens.s(14) * 2 - Tokens.s(8) * 5 - Tokens.s(110) * 3 - Tokens.s(150))
                        options: [
                            {
                                v: "",
                                l: "EVERY FOLDER"
                            }
                        ].concat(win.folders)
                        value: win.folder
                        onPicked: v => win.folder = v
                    }
                }

                Item {
                    width: parent.width
                    height: win.stageHeight - Tokens.s(10) * 2 - Tokens.s(34) - Tokens.s(14) * 2 - Tokens.s(40) * 2 - Tokens.s(34) - Tokens.s(10) * 3 - Tokens.s(16)

                    GridView {
                        id: grid

                        Coast {
                            target: grid
                        }

                        readonly property int columns: Math.max(1, Math.floor(width / cellWidth))
                        anchors.fill: parent
                        visible: !win.viewing
                        clip: true
                        // (a row ahead, not pages: every cell made is a decode)
                        cacheBuffer: cellHeight
                        cellWidth: Tokens.s(240)
                        cellHeight: Tokens.s(180)
                        model: win.shown
                        boundsBehavior: Flickable.StopAtBounds

                        delegate: Item {
                            id: cell

                            required property var modelData
                            required property int index
                            readonly property bool isPick: win.picked === index

                            width: grid.cellWidth
                            height: grid.cellHeight

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: Tokens.s(4)
                                color: cell.isPick ? Colours.lampFill(Colours.accent) : Colours.crust
                                border.color: cell.isPick ? Colours.accent : cellMouse.containsMouse ? Colours.edgeStrong : Colours.edge

                                Image {
                                    id: thumb

                                    visible: !cell.modelData.video && status !== Image.Error
                                    x: Tokens.s(6)
                                    y: Tokens.s(6)
                                    width: parent.width - Tokens.s(12)
                                    height: parent.height - Tokens.s(40)
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                    cache: false
                                    sourceSize.width: Math.ceil(width * win.dpr)
                                    sourceSize.height: Math.ceil(height * win.dpr)
                                    source: cell.modelData.video ? "" : "file://" + cell.modelData.path
                                }
                                Icon {
                                    visible: cell.modelData.video || thumb.status === Image.Error
                                    anchors.centerIn: thumb
                                    text: cell.modelData.video ? "movie" : "broken_image"
                                    size: 40
                                    color: Colours.label
                                }

                                Column {
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: Tokens.s(4)
                                    x: Tokens.s(6)
                                    width: parent.width - Tokens.s(12)

                                    Txt {
                                        width: parent.width
                                        elide: Text.ElideMiddle
                                        text: cell.modelData.name
                                        font.pixelSize: Tokens.font.small
                                    }
                                    Txt {
                                        width: parent.width
                                        elide: Text.ElideRight
                                        label: true
                                        text: Qt.formatDateTime(cell.modelData.time, "MM-dd hh:mm") + " · " + Instruments.humanSize(cell.modelData.size)
                                    }
                                }
                            }

                            MouseArea {
                                id: cellMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    Sounds.play("tick");
                                    win.picked = cell.index;
                                }
                                onDoubleClicked: cell.modelData.video ? Instruments.open(cell.modelData.path) : win.view(cell.index)
                            }
                        }

                        Txt {
                            anchors.centerIn: parent
                            visible: !win.shown.length && !lister.running
                            label: true
                            text: win.items.length ? "NOTHING IN THIS VIEW" : "NOTHING IN THE ARCHIVE"
                        }
                    }

                    // the light table: one picture large, fitted or at its
                    // own pixels (decoded at the size shown, the full
                    // picture only for 1:1)
                    Rectangle {
                        id: table

                        anchors.fill: parent
                        visible: win.viewing
                        color: Colours.crust
                        border.color: Colours.edge

                        Flickable {
                            id: plate

                            Coast {
                                target: plate
                            }

                            anchors.fill: parent
                            anchors.margins: Tokens.s(6)
                            anchors.bottomMargin: Tokens.s(52)
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            contentWidth: Math.max(width, win.actual ? full.width : 0)
                            contentHeight: Math.max(height, win.actual ? full.height : 0)

                            Image {
                                id: fitted

                                objectName: "archiveFitted"
                                visible: !win.actual || full.status !== Image.Ready
                                width: plate.width
                                height: plate.height
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                cache: false
                                sourceSize.width: Math.ceil(plate.width * win.dpr)
                                sourceSize.height: Math.ceil(plate.height * win.dpr)
                                source: win.viewing && win.pick ? "file://" + win.pick.path : ""
                            }
                            Image {
                                id: full

                                objectName: "archiveFull"
                                visible: win.actual && status === Image.Ready
                                x: Math.max(0, (plate.width - width) / 2)
                                y: Math.max(0, (plate.height - height) / 2)
                                width: implicitWidth / win.dpr
                                height: implicitHeight / win.dpr
                                asynchronous: true
                                cache: false
                                source: win.viewing && win.actual && win.pick ? "file://" + win.pick.path : ""
                            }
                        }

                        Row {
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Tokens.s(6)
                            x: Tokens.s(6)
                            spacing: Tokens.s(8)

                            Key {
                                width: Tokens.s(100)
                                height: Tokens.s(40)
                                icon: "arrow_back"
                                text: "BACK"
                                onClicked: win.viewing = false
                            }
                            Key {
                                width: Tokens.s(100)
                                height: Tokens.s(40)
                                icon: "chevron_left"
                                text: "PREV"
                                onClicked: win.step(-1)
                            }
                            Key {
                                width: Tokens.s(100)
                                height: Tokens.s(40)
                                text: "NEXT"
                                icon: "chevron_right"
                                onClicked: win.step(1)
                            }
                            Key {
                                width: Tokens.s(80)
                                height: Tokens.s(40)
                                latch: true
                                led: true
                                lit: !win.actual
                                text: "FIT"
                                onClicked: win.actual = false
                            }
                            Key {
                                width: Tokens.s(80)
                                height: Tokens.s(40)
                                latch: true
                                led: true
                                lit: win.actual
                                text: "1:1"
                                onClicked: win.actual = true
                            }
                            Txt {
                                height: Tokens.s(40)
                                leftPadding: Tokens.s(8)
                                verticalAlignment: Text.AlignVCenter
                                label: true
                                text: (win.picked + 1) + " / " + win.shown.length + (full.status === Image.Ready ? " · " + full.implicitWidth + " × " + full.implicitHeight : "")
                            }
                        }
                    }
                }

                Row {
                    spacing: Tokens.s(8)

                    Txt {
                        objectName: "archiveConfirm"
                        width: win.stageWidth - Tokens.s(10) * 2 - Tokens.s(14) * 2 - Tokens.s(8) * 5 - Tokens.s(110) * 5
                        height: Tokens.s(40)
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideMiddle
                        text: !win.confirming ? (win.pick?.path ?? "Pick a capture") : win.pickReal === "?" ? "NOT DELETED HERE: " + (win.pick?.path ?? "") + " IS REACHED THROUGH A LINK" : win.pickReal === "" ? "LOOKING AT " + (win.pick?.path ?? "") : "DELETE " + (win.pick?.path ?? "") + "? PRESS DELETE AGAIN"
                        color: win.confirming ? Colours.hazard : Colours.text
                    }
                    Key {
                        width: Tokens.s(110)
                        height: Tokens.s(40)
                        enabled: !!win.pick
                        text: "OPEN"
                        onClicked: Instruments.open(win.pick.path)
                    }
                    Key {
                        width: Tokens.s(110)
                        height: Tokens.s(40)
                        enabled: !!win.pick && !win.pick.video
                        text: "DARKROOM"
                        onClicked: ShellState.darkroomRequested(win.pick.path)
                    }
                    Key {
                        width: Tokens.s(110)
                        height: Tokens.s(40)
                        enabled: !!win.pick?.video
                        text: "TRIM"
                        onClicked: Instruments.openTrim(win.pick.path)
                    }
                    Key {
                        width: Tokens.s(110)
                        height: Tokens.s(40)
                        enabled: !!win.pick
                        text: "COPY PATH"
                        onClicked: Instruments.copy(win.pick.path)
                    }
                    Key {
                        width: Tokens.s(110)
                        height: Tokens.s(40)
                        enabled: !!win.pick
                        lit: win.confirming
                        lamp: Colours.hazard
                        text: win.confirming ? "CONFIRM" : "DELETE"
                        onClicked: win.confirming ? win.remove() : win.confirming = true
                    }
                }
            }
        }
    }
}
