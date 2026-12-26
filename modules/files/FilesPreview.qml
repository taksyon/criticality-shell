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
// made once by ffmpeg and kept under the cache dir, a PDF's page drawn by
// poppler's pdftocairo the same way (Alt+PgDown and Alt+PgUp turn it), its
// page count in the head. Its head folds it away (files.preview); folded,
// unseen or on any other file it reads nothing.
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
    readonly property bool isPdf: suffix === "pdf"
    readonly property bool wanted: isImage || isVideo || isPdf
    readonly property bool open: Config.files.preview
    // read only while it can be seen: folded, the window away or the plate
    // without room, nothing decodes and no ffmpeg runs
    readonly property bool live: visible && open && wanted && !!Window.window && Window.window.visible
    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/criticality/files-preview"
    // the poster made for `posterOf`
    property string poster: ""
    property string posterOf: ""
    property bool posterFailed: false
    // a PDF: the page asked for (from 1), the count pdfinfo read (0 until
    // then), and the picture or the fault drawn for `pageOf` (file and page)
    property int pdfPage: 1
    property int pdfPages: 0
    property string pagePicture: ""
    property string pageFault: ""
    property string pageOf: ""
    readonly property string pageKey: file + "\n" + pdfPage
    // the long side a page is drawn at, px: in steps, so a window a little
    // wider reuses the picture, and capped (a page is at most 1024 x 1024,
    // whatever its MediaBox says)
    readonly property int pageSide: Math.min(1024, Math.max(256, Math.ceil(width * 2 / 128) * 128))
    readonly property string shown: !live ? "" : isImage ? Instruments.fileUrl(file) : isPdf ? (pageOf === pageKey && pagePicture !== "" ? Instruments.fileUrl(pagePicture) : "") : posterOf === file && poster !== "" ? Instruments.fileUrl(poster) : ""
    readonly property string stage: !wanted ? "" : !live ? "" : isVideo && posterOf !== file ? "making" : isVideo && posterFailed ? "fault" : isPdf && pageOf !== pageKey ? "making" : isPdf && pageFault !== "" ? "fault" : picture.status === Image.Error ? "fault" : picture.status === Image.Loading ? "reading" : picture.status === Image.Ready ? "ready" : ""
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

    // (makePage a moment later: in a handler of `file` the bindings on
    // it, pageKey, isPdf and live, may still hold the file before)
    onLiveChanged: {
        makePoster();
        Qt.callLater(makePage);
    }
    onFileChanged: {
        // another file starts at its first page, its count not yet read
        pdfPages = 0;
        pdfPage = 1;
        makePoster();
        Qt.callLater(makePage);
    }
    onPdfPageChanged: Qt.callLater(makePage)
    // Alt+PgDown and Alt+PgUp (FileActions.qml): false when there is no
    // other page to turn to here
    function turn(by: int): bool {
        if (!live || !isPdf || pdfPages < 2)
            return false;
        pdfPage = Math.max(1, Math.min(pdfPages, pdfPage + by));
        return true;
    }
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

    function makePage(): void {
        // as makePoster: a page no longer wanted is stopped, not waited
        // for. One stopping is left to end: its exit asks again for what is
        // wanted by then (the preview hidden and shown in one go, as a new
        // file is listed, left the page stopped and never asked for again)
        if (pageMaker.running) {
            if (pageMaker.dropped || (live && isPdf && pageMaker.target === pageKey))
                return;
            pageMaker.dropped = true;
            pageMaker.running = false;
            if (pageMaker.running)
                return;
        }
        if (!live || !isPdf || pageOf === pageKey)
            return;
        pageMaker.target = pageKey;
        pageMaker.command = ["sh", "-c", pageScript, "sh", cacheDir, file, String(pageSide), String(pdfPage)];
        pageMaker.running = true;
    }
    // A PDF is untrusted, as the PDF reader's (services/PdfReader.qml):
    // its name always comes after "--", pdfinfo and pdftocairo each run
    // under a time limit, and the page is drawn no larger than pageSide on
    // its long side, however large or thin it says it is. pdfinfo reads
    // the page count, and says whether a password is needed (then nothing
    // is drawn); a page is drawn once for the path, size and time of the
    // file, the page and the size, into a folder made afresh (mktemp:
    // nothing can be planted in it) and renamed over its name (-T: never
    // into a folder or through a link). The newest 200 pages are kept, and
    // none not looked at in a month. Stopped, it stops its pdftocairo; c
    // and t are emptied before the trap is set, since c held pdfinfo's
    // status (kill 0 would stop the whole process group) and t a tool's
    // name (rm would take a file of that name).
    // The exit says what went wrong (onExited below).
    readonly property string pageScript: `
d="$1" src="$2" n="$3" p="$4"
for t in pdfinfo pdftocairo; do command -v "$t" >/dev/null || exit 127; done
st=$(stat -L -c "%s %Y" -- "$src" 2>/dev/null) || exit 2
said=$(timeout -k 2 10 pdfinfo -- "$src" 2>&1 </dev/null); c=$?
if [ "$c" -ne 0 ]; then
  case "$c" in 124|137) exit 124 ;; esac
  case "$said" in *"Incorrect password"*) exit 5 ;; esac
  exit 4
fi
pages=$(printf "%s\\n" "$said" | sed -n "s/^Pages: *\\([0-9][0-9]*\\).*/\\1/p" | head -n 1)
[ -n "$pages" ] && [ "$pages" -gt 0 ] 2>/dev/null || exit 6
[ "$p" -gt "$pages" ] && p=$pages
mkdir -p -m 700 "$d" && chmod 700 "$d" || exit 3
k=$(printf "%s\\n%s\\n%s %s" "$src" "$st" "$p" "$n" | md5sum | cut -c1-32)
out="$d/$k.png"
if [ ! -s "$out" ] || [ -L "$out" ]; then
  find "$d" -maxdepth 1 -name "*.png" -mtime +30 -delete 2>/dev/null
  find "$d" -maxdepth 1 -name "*.png" -printf "%T@ %p\\n" | sort -rn | tail -n +201 | cut -d" " -f2- | xargs -r -d "\\n" rm -f --
  find "$d" -maxdepth 1 -name ".page.*" -mmin +60 -exec rm -rf -- {} + 2>/dev/null
  c= t=
  trap '[ -n "$c" ] && kill "$c" 2>/dev/null; [ -n "$t" ] && rm -rf -- "$t"; exit 143' TERM INT HUP
  t=$(mktemp -d "$d/.page.XXXXXX") || exit 3
  timeout -k 2 20 pdftocairo -png -singlefile -f "$p" -l "$p" -scale-to "$n" -- "$src" "$t/page" </dev/null >/dev/null 2>&1 &
  c=$!
  wait "$c"
  [ -s "$t/page.png" ] && mv -fT -- "$t/page.png" "$out"
  rm -rf -- "$t"
  [ -s "$out" ] || exit 7
else
  touch -c -- "$out"
fi
printf "%s %s\\n%s\\n" "$pages" "$p" "$out"
`

    Process {
        id: pageMaker

        property string target: ""
        // stopped by makePage: its exit says nothing about the PDF
        property bool dropped: false

        stdout: StdioCollector {
            id: pageOut
        }
        onExited: code => {
            if (pageMaker.dropped) {
                pageMaker.dropped = false;
                Qt.callLater(root.makePage);
                return;
            }
            if (pageMaker.target !== root.pageKey) {
                Qt.callLater(root.makePage);
                return;
            }
            const lines = pageOut.text.trim().split("\n");
            const nums = (lines[0] || "").split(" ");
            const ok = code === 0 && lines.length === 2 && Number(nums[0]) > 0;
            root.pageFault = ok ? "" : code === 127 ? "Poppler's tools are not installed" : code === 2 ? "No such file" : code === 5 ? "Locked: it needs a password" : code === 124 ? "Too slow to read: it may be broken" : code === 6 ? "The document has no pages" : code === 7 ? "The page could not be drawn" : code === 3 ? "The cache could not be written" : "Not a readable PDF";
            root.pagePicture = ok ? lines[1] : "";
            if (ok)
                root.pdfPages = Number(nums[0]);
            root.pageOf = pageMaker.target;
            // (a page past the end, as the count first read: the last one)
            if (ok && Number(nums[1]) !== root.pdfPage) {
                root.pageOf = root.file + "\n" + Number(nums[1]);
                root.pdfPage = Number(nums[1]);
            }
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
        onClicked: {
            Sounds.play("tick");
            root.fold();
        }

        Txt {
            objectName: "filesPreviewTitle"
            x: Tokens.t(10)
            // (cut short before it runs into the kind at the right)
            width: Math.max(0, kindLabel.x - x - Tokens.t(6))
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
            label: true
            font.pixelSize: Tokens.font.tiny
            color: head.containsMouse ? Colours.coolant : Colours.displayLabel
            // (a PDF's head is its page count alone: there is no room for
            // more beside it, and its glass says what is wrong)
            text: root.isPdf ? (root.pdfPages > 0 ? "PAGE " + root.pdfPage + "/" + root.pdfPages : "PREVIEW") : (root.isVideo ? "POSTER" : "PREVIEW") + (root.stage === "making" ? " · MAKING" : root.stage === "reading" ? " · READING" : root.stage === "fault" ? " · NO PICTURE" : "")
        }
        Txt {
            id: kindLabel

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
            id: stageIcon

            anchors.centerIn: parent
            visible: root.stage !== "ready"
            size: 28
            text: root.isPdf && root.pageFault.startsWith("Locked") ? "lock" : root.stage === "fault" ? "broken_image" : root.isVideo ? "movie" : root.isPdf ? "picture_as_pdf" : "image"
            color: root.stage === "fault" ? Colours.hazard : Colours.displayLabel
            opacity: 0.6
        }
        // what is wrong with a PDF, said in a line under the icon
        Txt {
            objectName: "filesPreviewFault"
            anchors.top: stageIcon.bottom
            anchors.topMargin: Tokens.t(6)
            x: Tokens.t(10)
            width: parent.width - Tokens.t(20)
            visible: root.isPdf && root.stage === "fault"
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            label: true
            font.pixelSize: Tokens.font.tiny
            color: Colours.hazard
            text: root.pageFault
        }
    }
}
