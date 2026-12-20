// modules/tools/TrimWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components

// THE TRIMMER: a video with its two ends cut off. With no file it lists the
// videos on disk (the recordings, then the XDG videos directory, newest
// first) and takes a path typed or pasted in; with one it is the deck
// (TrimDeck.qml), which plays the video over a strip of its frames with a
// handle at each end. The deck is loaded by name, so a system without Qt
// Multimedia still has the rest of the shell, and a line here saying what
// is missing. A finished recording opens here by itself
// (recording.trimAfter); the archive's TRIM key and the tool rack do too.
//   crit-shell ipc call instruments trim
//   crit-shell ipc call instruments trimfile <path>
FloatingWindow {
    id: win

    readonly property string file: Instruments.trimFile
    readonly property string fileName: file.slice(file.lastIndexOf("/") + 1)
    // [{ path, name, dir, size, time }]
    property var videos: []
    property int picked: 0

    title: "Trim video"
    color: Colours.base
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    implicitWidth: Math.max(minimumSize.width, Math.round((screen?.width ?? Tokens.t(2160)) * share))
    implicitHeight: Math.max(minimumSize.height, Math.round((screen?.height ?? Tokens.t(1480)) * share))
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(560))

    // the panel's body: the window less its margins, header and padding
    readonly property real bodyHeight: height - Tokens.s(10) * 2 - Tokens.s(34) - Tokens.s(14) * 2

    onClosed: Instruments.closeTrim()
    onFileChanged: if (!file)
        lister.running = true
    Component.onCompleted: if (!file)
        lister.running = true

    function humanSize(b: real): string {
        const u = ["B", "KB", "MB", "GB"];
        let i = 0;
        while (b >= 1024 && i < u.length - 1) {
            b /= 1024;
            i++;
        }
        return (i ? b.toFixed(1) : b) + " " + u[i];
    }

    Process {
        id: lister

        command: ["sh", "-c", `
recs=$1
vids=$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Videos")
[ -n "$recs" ] || recs="$vids/Recordings"
case $recs in "~"*) recs="$HOME\${recs#\\~}" ;; esac
for d in "$recs" "$vids"; do
    [ -d "$d" ] && find "$d" -maxdepth 4 -type f \\( -iname '*.mp4' -o -iname '*.mkv' -o -iname '*.webm' -o -iname '*.mov' -o -iname '*.m4v' -o -iname '*.avi' \\) -printf '%T@\\t%s\\t%p\\n'
done | sort -u | sort -rn -t "$(printf '\\t')" -k1,1 | head -n 400`, "trim-list", Config.recording.directory]
        stdout: StdioCollector {
            onStreamFinished: {
                win.videos = text.split("\n").filter(l => l).map(l => {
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
                win.picked = 0;
            }
        }
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) {
                win.visible = false;
                event.accepted = true;
            } else if (deck.item) {
                deck.item.key(event);
            }
        }

        Panel {
            anchors.fill: parent
            anchors.margins: Tokens.s(10)
            title: "TRIM"
            tag: win.file ? win.fileName : win.videos.length + " VIDEOS"
            accent: Colours.uranium

            // (one item of a set size: the panel measures its children)
            Item {
                width: parent.width
                height: win.bodyHeight

                // ---- the deck ------------------------------------------------
                Loader {
                    id: deck

                    width: parent.width
                    height: win.bodyHeight
                    active: win.file.length > 0
                    visible: active
                    source: "TrimDeck.qml"
                    onLoaded: {
                        item.file = Qt.binding(() => win.file);
                        item.picking.connect(() => Instruments.openTrim(""));
                    }
                }
                Txt {
                    visible: deck.active && deck.status === Loader.Error
                    width: parent.width
                    wrapMode: Text.WordWrap
                    color: Colours.hazard
                    text: "The trimmer plays the video with Qt Multimedia, which isn't installed (qt6-multimedia, with its FFmpeg backend)."
                }

                // ---- the list of videos --------------------------------------
                Column {
                    id: picker

                    visible: !win.file
                    width: parent.width
                    spacing: Tokens.s(10)

                    Row {
                        id: pathRow

                        width: parent.width
                        spacing: Tokens.s(8)

                        Rectangle {
                            width: parent.width - openKey.width - reloadKey.width - Tokens.s(8) * 2
                            height: openKey.height
                            color: Colours.crust
                            border.color: pathField.activeFocus ? Colours.alpha(Colours.uranium, 0.6) : Colours.edgeStrong

                            Txt {
                                visible: !pathField.text
                                x: Tokens.s(10)
                                anchors.verticalCenter: parent.verticalCenter
                                label: true
                                text: "OR A PATH: ~/Videos/clip.mp4"
                            }
                            TextInput {
                                id: pathField

                                TextScroll {}

                                anchors.fill: parent
                                anchors.leftMargin: Tokens.s(10)
                                anchors.rightMargin: Tokens.s(10)
                                verticalAlignment: TextInput.AlignVCenter
                                color: Colours.bright
                                selectionColor: Colours.alpha(Colours.uranium, 0.4)
                                selectedTextColor: Colours.bright
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.body
                                clip: true
                                focus: picker.visible

                                Keys.onPressed: event => {
                                    const k = event.key;
                                    if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                                        if (text.trim())
                                            Instruments.openTrim(text);
                                        else if (win.videos[win.picked])
                                            Instruments.openTrim(win.videos[win.picked].path);
                                    } else if (k === Qt.Key_Down)
                                        win.picked = Math.min(win.videos.length - 1, win.picked + 1);
                                    else if (k === Qt.Key_Up)
                                        win.picked = Math.max(0, win.picked - 1);
                                    else if (k === Qt.Key_Escape && text)
                                        text = "";
                                    else
                                        return;
                                    event.accepted = true;
                                    list.positionViewAtIndex(win.picked, ListView.Contain);
                                }
                            }
                        }
                        Key {
                            id: openKey

                            enabled: pathField.text.trim().length > 0 || !!win.videos[win.picked]
                            text: "OPEN"
                            onClicked: Instruments.openTrim(pathField.text.trim() || win.videos[win.picked].path)
                        }
                        Key {
                            id: reloadKey

                            text: "RELOAD"
                            onClicked: lister.running = true
                        }
                    }

                    ListView {
                        id: list

                        Coast {
                            target: list
                        }

                        width: parent.width
                        height: win.bodyHeight - pathRow.height - picker.spacing
                        clip: true
                        model: win.videos
                        boundsBehavior: Flickable.StopAtBounds
                        spacing: 2

                        delegate: ListRow {
                            required property var modelData
                            required property int index

                            width: list.width
                            icon: "movie"
                            accent: Colours.uranium
                            active: win.picked === index
                            text: modelData.name
                            detail: modelData.dir
                            trailing: Qt.formatDateTime(modelData.time, "yyyy-MM-dd hh:mm") + " · " + win.humanSize(modelData.size)
                            onClicked: {
                                if (win.picked === index)
                                    Instruments.openTrim(modelData.path);
                                else
                                    win.picked = index;
                            }
                        }

                        Txt {
                            anchors.centerIn: parent
                            visible: !win.videos.length && !lister.running
                            label: true
                            text: "NO VIDEOS FOUND · TYPE A PATH ABOVE"
                        }
                    }
                }
            }
        }
    }
}
