// modules/tools/MediaPicker.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components

// The trimmers' list of files (TrimWindow, SoundTrimWindow): the files of
// some kinds found in some places, newest first, under a line to search
// them in: only the names with what is typed in them stay, as in a folder
// of fuel handling's (the match is FileOps.named, which its searches go by
// too). The line takes a path typed or pasted in as well, anything with a /
// in it (no name has one) or a ~ first, and a key beside it asks the file
// picker for a file from anywhere else. Enter or a second click opens one
// (opened);
// the arrows pick in the list while the line has the keys, and Escape
// empties the line.
//
// A place is "<depth>:<directory>": how deep to look, and where. The
// directory may start with ~, or be @NAME for an XDG user directory
// (@MUSIC, @VIDEOS/Recordings); one that is "" is left out. A place may
// look for kinds of its own in place of `kinds`: "2/mp4|mkv:<directory>".
Column {
    id: root

    // the ends of the names looked for ("mp4", "wav")
    property var kinds: []
    property var places: []
    property string icon
    property color accent: Colours.uranium
    // the line's hint, and the list's when nothing is found
    property string hint
    property string none
    // what the key beside the line says it does with the file
    property string openText: "OPEN"
    // every one found: [{ path, name, dir, size, time }]
    property var all: []
    // and those the line has left
    property var files: []
    property int picked: 0
    readonly property string typed: pathField.text
    readonly property bool isPath: typed.includes("/") || typed.trim().startsWith("~")
    readonly property string query: isPath ? "" : typed
    readonly property bool busy: lister.running
    // what the list takes of the height
    property real listHeight: Tokens.s(200)

    signal opened(string path)

    // (a look under way gives its list, as good as new)
    function reload(): void {
        lister.running = true;
    }

    // Only the matches stay, at each key. The one picked stays picked while
    // it is among them; else the first is.
    function narrow(): void {
        const was = files[picked]?.path;
        files = query === "" ? all : Files.ops.named(all.map(f => f.name), query).map(i => all[i]);
        picked = Math.max(0, files.findIndex(f => f.path === was));
        list.positionViewAtIndex(picked, ListView.Contain);
    }
    onQueryChanged: narrow()

    // how many there are, for the window's header: "12 VIDEOS", or "3 OF
    // 12 VIDEOS" of them found
    function count(what: string): string {
        return (query === "" ? "" : files.length + " OF ") + all.length + " " + what;
    }

    function open(): void {
        if (isPath)
            opened(typed);
        else if (files[picked])
            opened(files[picked].path);
    }

    // empty the line: where the list stays up after a file was taken, a
    // path left in it would be what the key and Enter take next
    function clearPath(): void {
        pathField.text = "";
    }

    spacing: Tokens.s(10)

    Process {
        id: lister

        command: ["sh", "-c", `
exts=$1
shift
for spec; do
    lead=\${spec%%:*} d=\${spec#*:}
    depth=\${lead%%/*} own=$exts
    case $lead in */*) own=\${lead#*/} ;; esac
    case $d in
    "") continue ;;
    @*)
        name=\${d#@} rest=
        case $name in */*) rest=/\${name#*/} name=\${name%%/*} ;; esac
        base=$(xdg-user-dir "$name" 2>/dev/null)
        if [ -z "$base" ] || [ "$base" = "$HOME" ]; then
            case $name in
            MUSIC) base=$HOME/Music ;;
            VIDEOS) base=$HOME/Videos ;;
            DOWNLOAD) base=$HOME/Downloads ;;
            *) continue ;;
            esac
        fi
        d=$base$rest
        ;;
    "~") d=$HOME ;;
    "~/"*) d=$HOME/\${d#"~/"} ;;
    esac
    [ -d "$d" ] && find "$d" -mindepth 1 -maxdepth "$depth" -name '.*' -prune -o -type f -regextype posix-extended -iregex ".*\\.($own)" -printf '%T@\\t%s\\t%p\\n' 2>/dev/null
done | sort -u | sort -rn -t "$(printf '\\t')" -k1,1 | head -n 5000`, "media-list", root.kinds.join("|")].concat(root.places)
        stdout: StdioCollector {
            onStreamFinished: {
                root.all = text.split("\n").filter(l => l).map(l => {
                    const [t, s, ...p] = l.split("\t");
                    const path = p.join("\t");
                    const cut = path.lastIndexOf("/");
                    return {
                        path: path,
                        name: path.slice(cut + 1),
                        dir: path.slice(0, cut),
                        size: Number(s),
                        time: new Date(Number(t) * 1000)
                    };
                });
                root.picked = 0;
                root.narrow();
                root.picked = 0;
            }
        }
    }

    Row {
        id: pathRow

        width: parent.width
        spacing: Tokens.s(8)

        Rectangle {
            width: parent.width - openKey.width - browseKey.width - reloadKey.width - Tokens.s(8) * 3
            height: openKey.height
            color: Colours.crust
            border.color: pathField.activeFocus ? Colours.alpha(root.accent, 0.6) : Colours.edgeStrong

            TextReach {
                field: pathField
            }
            Icon {
                id: glass

                x: Tokens.s(8)
                anchors.verticalCenter: parent.verticalCenter
                text: root.isPath ? "folder_open" : "search"
                size: 16
                color: root.typed ? root.accent : Colours.engraving
            }
            Txt {
                visible: !pathField.text
                x: pathField.x
                width: pathField.width
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
                label: true
                text: root.hint
            }
            TextInput {
                id: pathField

                TextScroll {}

                Keys.forwardTo: [pathVim]

                VimField {
                    id: pathVim
                }

                anchors.fill: parent
                anchors.leftMargin: glass.x + glass.width + Tokens.s(6)
                anchors.rightMargin: Tokens.s(10)
                verticalAlignment: TextInput.AlignVCenter
                color: Colours.bright
                selectionColor: Colours.alpha(root.accent, 0.4)
                selectedTextColor: Colours.bright
                font.family: Tokens.font.mono
                font.pixelSize: Tokens.font.body
                clip: true
                focus: root.visible

                Keys.onPressed: event => {
                    const k = event.key;
                    if (k === Qt.Key_Return || k === Qt.Key_Enter)
                        root.open();
                    else if (k === Qt.Key_Down)
                        root.picked = Math.min(root.files.length - 1, root.picked + 1);
                    else if (k === Qt.Key_Up)
                        root.picked = Math.max(0, root.picked - 1);
                    else if (k === Qt.Key_Escape && text)
                        text = "";
                    else
                        return;
                    event.accepted = true;
                    list.positionViewAtIndex(root.picked, ListView.Contain);
                }
            }
        }
        Key {
            id: openKey

            enabled: root.isPath || !!root.files[root.picked]
            text: root.openText
            onClicked: root.open()
        }
        Key {
            id: browseKey

            objectName: "mediaBrowse"
            text: "BROWSE"
            onClicked: FilePicker.ask({
                caller: "media:" + root.kinds.join(" "),
                owner: root,
                title: "Pick a recording",
                kinds: root.kinds
            }, answer => {
                if (answer.ok)
                    root.opened(answer.path);
            })
        }
        Key {
            id: reloadKey

            text: "RELOAD"
            onClicked: root.reload()
        }
    }

    ListView {
        id: list

        Coast {
            target: list
        }

        width: parent.width
        height: root.listHeight - pathRow.height - root.spacing
        clip: true
        model: root.files
        boundsBehavior: Flickable.StopAtBounds
        spacing: 2

        delegate: ListRow {
            required property var modelData
            required property int index

            width: list.width
            icon: root.icon
            accent: root.accent
            active: root.picked === index
            text: modelData.name
            detail: modelData.dir
            trailing: Qt.formatDateTime(modelData.time, "yyyy-MM-dd hh:mm") + " · " + Instruments.humanSize(modelData.size)
            onClicked: {
                if (root.picked === index)
                    root.opened(modelData.path);
                else
                    root.picked = index;
            }
        }

        Txt {
            anchors.centerIn: parent
            visible: !root.files.length && !lister.running
            label: true
            text: root.all.length ? "NONE HAS THAT IN ITS NAME" : root.none
        }
    }
}
