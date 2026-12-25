// modules/files/FilesPreview.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components
import qs.modules.tools

// The preview, at the foot of the places over the sample deck, of the file
// under the cursor of the pane the keys are in: an image scaled down as it
// is read (off the GUI thread, never decoded whole), a video's poster frame
// made once by ffmpeg and kept under the cache dir. Its head folds it away
// (files.preview); folded, unseen or on any other file it reads nothing.
// No PDF: the package has no program that draws a page.
Rectangle {
    id: root

    // the pane the keys are in
    property var pane: null
    readonly property string file: pane && !pane.inTrash ? pane.currentPath : ""
    readonly property string suffix: {
        const name = file.slice(file.lastIndexOf("/") + 1);
        const dot = name.lastIndexOf(".");
        return dot > 0 ? name.slice(dot + 1).toLowerCase() : "";
    }
    // what Qt's image readers in the package take (no HEIC or AVIF there)
    readonly property bool isImage: suffix !== "" && ["png", "jpg", "jpeg", "gif", "webp", "svg", "bmp", "tif", "tiff", "ico", "xpm", "pbm", "pgm", "ppm"].includes(suffix)
    readonly property bool isVideo: suffix !== "" && Instruments.videoKinds.includes(suffix)
    readonly property bool wanted: isImage || isVideo
    readonly property bool open: Config.files.preview
    // read only while it can be seen: folded, the window away or the plate
    // without room, nothing decodes and no ffmpeg runs
    readonly property bool live: visible && open && wanted && !!Window.window && Window.window.visible
    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/criticality/files-preview"
    // the poster made for `posterOf`
    property string poster: ""
    property string posterOf: ""
    property bool posterFailed: false
    readonly property string shown: !live ? "" : isImage ? Instruments.fileUrl(file) : posterOf === file && poster !== "" ? Instruments.fileUrl(poster) : ""
    readonly property string stage: !wanted ? "" : !live ? "" : isVideo && posterOf !== file ? "making" : isVideo && posterFailed ? "fault" : picture.status === Image.Error ? "fault" : picture.status === Image.Loading ? "reading" : picture.status === Image.Ready ? "ready" : ""
    readonly property real headHeight: Tokens.t(26)

    function fold(): void {
        const now = !Config.files.preview;
        Config.files.preview = now;
        const why = ShellJson.put("files.preview", now);
        if (why)
            Toasts.show("Preview not saved", why, "error", "error", -1);
        if (pane)
            pane.focusView();
    }

    objectName: "filesPreview"
    implicitHeight: !wanted ? 0 : open ? headHeight + Math.round(width * 0.75) : headHeight
    color: Colours.display
    clip: true

    onLiveChanged: makePoster()
    onFileChanged: makePoster()
    function makePoster(): void {
        // a file left or the preview put away: its ffmpeg is stopped, not
        // waited for, and its exit is not taken for a fault (else a fold
        // mid-poster left NO PICTURE on that video for good)
        if (posterMaker.running) {
            posterMaker.dropped = true;
            posterMaker.running = false;
        }
        if (!live || !isVideo || posterOf === file)
            return;
        posterFailed = false;
        posterMaker.target = file;
        posterMaker.command = ["sh", "-c", posterScript, "sh", cacheDir, file, String(Math.round(Math.min(960, width * 2)))];
        posterMaker.running = true;
    }
    // the cache file is named for the path, size and time of the video, so
    // a changed video gets a new poster; a frame three seconds in, or the
    // first one of a shorter video; posters not looked at in a month go.
    // The video is what anyone may have put in the folder, so ffmpeg reads
    // it as a file of its own and nothing else: only the file protocol
    // (no network, no data: URLs), only the demuxers of the video kinds
    // (an .mp4 that is really a concat script, an SDP or a playlist is
    // refused, not followed to the files or the addresses it names), the
    // name after "file:" (a name such as "http:x.mp4" is never a URL), no
    // sound, subtitles or data, one frame, and 20 seconds at most. The
    // frame is written to a part file made afresh (removed, then made
    // with noclobber: a link planted there is never written through) and
    // renamed over the poster's name (-T: never into a folder or a link's
    // target). A maker stopped (the file left, the preview folded) is
    // killed, with no chance to tidy: its part file is the one the next
    // try at that video makes again, and any left an hour goes.
    readonly property string posterScript: `
d="$1" src="$2" w="$3"
command -v ffmpeg >/dev/null || exit 127
mkdir -p -m 700 "$d" && chmod 700 "$d" || exit 3
k=$(printf "%s\\n%s" "$src" "$(stat -c "%s %Y" -- "$src")" | md5sum | cut -c1-32)
out="$d/$k.jpg"
part="$d/.$k.part"
grab() {
  timeout -k 2 20 ffmpeg -v error -nostdin -y -protocol_whitelist file -format_whitelist mov,mp4,m4a,3gp,3g2,mj2,matroska,webm,avi "$@" -an -sn -dn -frames:v 1 -vf "scale=$w:-2" -f image2 -update 1 "file:$part" </dev/null
}
if [ ! -s "$out" ] || [ -L "$out" ]; then
  find "$d" -maxdepth 1 -name "*.jpg" -atime +30 -delete 2>/dev/null
  find "$d" -maxdepth 1 -name ".*.part" -mmin +60 -delete 2>/dev/null
  rm -f -- "$part"
  (set -C; : >"$part") || exit 3
  grab -ss 3 -i "file:$src"
  [ -s "$part" ] || grab -i "file:$src"
  [ -s "$part" ] || { rm -f -- "$part"; exit 4; }
  mv -fT -- "$part" "$out"
fi
printf "%s\\n" "$out"
`

    Process {
        id: posterMaker

        property string target: ""
        // stopped by makePoster: its exit says nothing about the video
        property bool dropped: false

        stdout: StdioCollector {
            id: posterOut
        }
        onExited: code => {
            if (posterMaker.dropped) {
                posterMaker.dropped = false;
                return;
            }
            if (posterMaker.target !== root.file)
                return;
            root.posterFailed = code !== 0;
            root.poster = code === 0 ? posterOut.text.trim() : "";
            root.posterOf = posterMaker.target;
        }
    }

    // a top edge, as the deck's
    Rectangle {
        width: parent.width
        height: Tokens.t(2)
        color: Colours.coolant
        opacity: root.stage === "ready" ? 1 : 0.5
    }
    // the head: what it is, and the fold
    MouseArea {
        id: head

        objectName: "filesPreviewFold"
        width: parent.width
        height: root.headHeight
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.fold()

        Txt {
            x: Tokens.t(10)
            anchors.verticalCenter: parent.verticalCenter
            label: true
            font.pixelSize: Tokens.font.tiny
            color: head.containsMouse ? Colours.coolant : Colours.displayLabel
            text: (root.isVideo ? "POSTER" : "PREVIEW") + (root.stage === "making" ? " · MAKING" : root.stage === "reading" ? " · READING" : root.stage === "fault" ? " · NO PICTURE" : "")
        }
        Txt {
            anchors.right: foldIcon.left
            anchors.rightMargin: Tokens.t(4)
            anchors.verticalCenter: parent.verticalCenter
            label: true
            font.pixelSize: Tokens.font.tiny
            color: Colours.displayLabel
            text: root.suffix.toUpperCase()
        }
        Icon {
            id: foldIcon

            anchors.right: parent.right
            anchors.rightMargin: Tokens.t(6)
            anchors.verticalCenter: parent.verticalCenter
            size: 16
            text: root.open ? "expand_more" : "expand_less"
            color: head.containsMouse ? Colours.coolant : Colours.displayLabel
        }
    }

    // the screen: dark glass with corner marks, the picture fitted inside
    Rectangle {
        id: glass

        visible: root.open
        x: Tokens.t(8)
        y: root.headHeight
        width: parent.width - Tokens.t(16)
        height: parent.height - y - Tokens.t(8)
        color: Colours.base
        border.color: Colours.displayEdge
        border.width: 1

        Image {
            id: picture

            objectName: "filesPreviewImage"
            anchors.fill: parent
            anchors.margins: Tokens.t(4)
            asynchronous: true
            cache: false
            autoTransform: true
            fillMode: Image.PreserveAspectFit
            // read at the size it is shown: a 50 MP photo is scaled as it is
            // decoded, never held whole
            sourceSize: Qt.size(Math.max(1, Math.round(width * Screen.devicePixelRatio)), Math.max(1, Math.round(height * Screen.devicePixelRatio)))
            source: root.shown
        }
        Repeater {
            model: 4

            Item {
                id: corner

                required property int index
                readonly property bool onRight: index % 2 === 1
                readonly property bool onBottom: index > 1

                x: onRight ? glass.width - width : 0
                y: onBottom ? glass.height - height : 0
                width: Tokens.t(10)
                height: Tokens.t(10)

                Rectangle {
                    y: corner.onBottom ? parent.height - height : 0
                    width: parent.width
                    height: Tokens.t(2)
                    color: Colours.coolant
                }
                Rectangle {
                    x: corner.onRight ? parent.width - width : 0
                    width: Tokens.t(2)
                    height: parent.height
                    color: Colours.coolant
                }
            }
        }
        Icon {
            anchors.centerIn: parent
            visible: root.stage !== "ready"
            size: 28
            text: root.stage === "fault" ? "broken_image" : root.isVideo ? "movie" : "image"
            color: root.stage === "fault" ? Colours.hazard : Colours.displayLabel
            opacity: 0.6
        }
    }
}
