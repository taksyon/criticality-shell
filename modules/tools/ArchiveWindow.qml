// modules/tools/ArchiveWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components

// THE ARCHIVE: the screenshots and recordings, newest first, from where the
// shutter (screenshot.directory) and the recorder (recording.directory)
// save them. A picture shows as a thumbnail (decoded small, off the UI
// thread); a recording as a film plate with its size. Click picks one:
// OPEN hands it to its app, TRIM takes a recording to the trimmer, COPY
// PATH puts the path on the clipboard,
// DELETE asks once more before it goes to the trash (gio trash; rm where
// there's no trash). Double-click opens. The list is read when the window
// opens and after a delete, and never otherwise.
//   crit-shell ipc call instruments archive
FloatingWindow {
    id: win

    // [{ path, name, size, time, video }]
    property var items: []
    property string filter: "all"
    readonly property var shown: items.filter(f => filter === "all" || (filter === "video") === f.video)
    property int picked: -1
    readonly property var pick: shown[picked] ?? null
    property bool confirming: false

    title: "Capture archive"
    color: Colours.base
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    implicitWidth: Math.max(minimumSize.width, Math.round((screen?.width ?? Tokens.t(2160)) * share))
    implicitHeight: Math.max(minimumSize.height, Math.round((screen?.height ?? Tokens.t(1480)) * share))
    minimumSize: Qt.size(Tokens.t(720), Tokens.t(480))

    onClosed: Instruments.archiveOpen = false
    Component.onCompleted: lister.running = true
    onPickedChanged: confirming = false
    onFilterChanged: picked = -1

    function humanSize(b: real): string {
        const u = ["B", "KB", "MB", "GB"];
        let i = 0;
        while (b >= 1024 && i < u.length - 1) {
            b /= 1024;
            i++;
        }
        return (i ? b.toFixed(1) : b) + " " + u[i];
    }

    function remove(): void {
        if (!pick)
            return;
        Quickshell.execDetached(["sh", "-c", "gio trash -- \"$1\" 2>/dev/null || rm -f -- \"$1\"", "archive-delete", pick.path]);
        Sounds.play("drop");
        items = items.filter(f => f.path !== pick.path);
        picked = Math.min(picked, shown.length - 1);
        confirming = false;
    }

    Process {
        id: lister

        command: ["sh", "-c", `
shots=$1 recs=$2
[ -n "$shots" ] || shots="$(xdg-user-dir PICTURES 2>/dev/null || echo "$HOME/Pictures")/Screenshots"
[ -n "$recs" ] || recs="$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Videos")/Recordings"
case $shots in "~"*) shots="$HOME\${shots#\\~}" ;; esac
case $recs in "~"*) recs="$HOME\${recs#\\~}" ;; esac
for d in "$shots" "$recs"; do
    [ -d "$d" ] && find "$d" -maxdepth 1 -type f \\( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' -o -iname '*.mp4' -o -iname '*.mkv' -o -iname '*.webm' \\) -printf '%T@\\t%s\\t%p\\n'
done | sort -rn -t "$(printf '\\t')" -k1,1 | head -n 600`, "archive", Config.screenshot.directory, Config.recording.directory]
        stdout: StdioCollector {
            onStreamFinished: {
                win.items = text.split("\n").filter(l => l).map(l => {
                    const [t, s, ...p] = l.split("\t");
                    const path = p.join("\t");
                    return {
                        path: path,
                        name: path.slice(path.lastIndexOf("/") + 1),
                        size: Number(s),
                        time: new Date(Number(t) * 1000),
                        video: /\.(mp4|mkv|webm)$/i.test(path)
                    };
                });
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
                    win.visible = false;
            } else if (k === Qt.Key_Right)
                win.picked = Math.min(win.shown.length - 1, win.picked + 1);
            else if (k === Qt.Key_Left)
                win.picked = Math.max(0, win.picked - 1);
            else if (k === Qt.Key_Down)
                win.picked = Math.min(win.shown.length - 1, win.picked + cols);
            else if (k === Qt.Key_Up)
                win.picked = Math.max(0, win.picked - cols);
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
            grid.positionViewAtIndex(Math.max(0, win.picked), GridView.Contain);
        }

        Panel {
            anchors.fill: parent
            anchors.margins: Tokens.s(10)
            title: "CAPTURE ARCHIVE"
            tag: win.shown.length + " FILES"
            accent: Colours.accent

            Column {
                width: parent.width
                spacing: Tokens.s(10)

                Row {
                    spacing: Tokens.s(8)

                    Repeater {
                        model: [["all", "ALL"], ["image", "STILLS"], ["video", "RECORDINGS"]]

                        Key {
                            required property var modelData
                            width: Tokens.s(120)
                            latch: true
                            led: true
                            lit: win.filter === modelData[0]
                            text: modelData[1]
                            onClicked: win.filter = modelData[0]
                        }
                    }
                    Key {
                        width: Tokens.s(100)
                        text: "RELOAD"
                        onClicked: lister.running = true
                    }
                }

                GridView {
                    id: grid

                    Coast {
                        target: grid
                    }

                    readonly property int columns: Math.max(1, Math.floor(width / cellWidth))
                    width: parent.width
                    height: win.height - Tokens.s(10) * 2 - Tokens.s(34) - Tokens.s(14) * 2 - Tokens.s(40) * 2 - Tokens.s(10) * 2 - Tokens.s(16)
                    clip: true
                    cellWidth: Tokens.s(200)
                    cellHeight: Tokens.s(160)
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

                                visible: !cell.modelData.video
                                x: Tokens.s(6)
                                y: Tokens.s(6)
                                width: parent.width - Tokens.s(12)
                                height: parent.height - Tokens.s(40)
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                cache: false
                                sourceSize.width: width
                                sourceSize.height: height
                                source: cell.modelData.video ? "" : "file://" + cell.modelData.path
                            }
                            Icon {
                                visible: cell.modelData.video
                                anchors.centerIn: thumb
                                text: "movie"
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
                                    label: true
                                    text: Qt.formatDateTime(cell.modelData.time, "yyyy-MM-dd hh:mm") + " · " + win.humanSize(cell.modelData.size)
                                }
                            }
                        }

                        MouseArea {
                            id: cellMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: win.picked = cell.index
                            onDoubleClicked: Instruments.open(cell.modelData.path)
                        }
                    }

                    Txt {
                        anchors.centerIn: parent
                        visible: !win.shown.length && !lister.running
                        label: true
                        text: "NOTHING IN THE ARCHIVE"
                    }
                }

                Row {
                    spacing: Tokens.s(8)

                    Txt {
                        width: win.width - Tokens.s(10) * 2 - Tokens.s(14) * 2 - Tokens.s(8) * 4 - Tokens.s(110) * 4
                        height: Tokens.s(40)
                        elide: Text.ElideMiddle
                        text: win.confirming ? "DELETE " + (win.pick?.name ?? "") + "? PRESS DELETE AGAIN" : (win.pick?.path ?? "Pick a capture")
                        color: win.confirming ? Colours.hazard : Colours.text
                    }
                    Key {
                        width: Tokens.s(110)
                        enabled: !!win.pick
                        text: "OPEN"
                        onClicked: Instruments.open(win.pick.path)
                    }
                    Key {
                        width: Tokens.s(110)
                        enabled: !!win.pick?.video
                        text: "TRIM"
                        onClicked: Instruments.openTrim(win.pick.path)
                    }
                    Key {
                        width: Tokens.s(110)
                        enabled: !!win.pick
                        text: "COPY PATH"
                        onClicked: Instruments.copy(win.pick.path)
                    }
                    Key {
                        width: Tokens.s(110)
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
