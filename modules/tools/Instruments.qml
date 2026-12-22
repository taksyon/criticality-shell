// modules/tools/Instruments.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services

// The tool rack's later instruments, and what they share:
//   QR READ     a region picked with slurp, shot with grim, read by zbarimg
//   QR MAKE     the clipboard's text drawn as a QR code by qrencode
//   RULER       an overlay on the focused screen: the distance between two
//               points, in logical and in physical pixels
//   MAGNIFIER   a lens over a still copy of the focused screen
//   ARCHIVE     the screenshots and recordings, newest first
//   CHECKSUM    the MD5 and SHA sums of a text or a file, and one to
//               compare them with
//   TRIM        a video with its two ends cut off (ffmpeg)
// The QR code, the archive, the sums and the trimmer show in windows of
// their own (QrWindow, ArchiveWindow, HashWindow, TrimWindow); the ruler
// and the magnifier are Lens. Nothing here runs until one is asked for.
//   crit-shell ipc call instruments <qrread|qrmake|ruler|magnifier|archive|hash|trim|close>
//   crit-shell ipc call instruments hashfile <path>   (hashtext <text>, sums)
//   crit-shell ipc call instruments trimfile <path>
Singleton {
    id: root

    // "", "ruler" or "magnifier": the overlay that is up
    property string lens: ""
    property bool archiveOpen: false

    // the checksum window (HashWindow): the sums of a text or of a file,
    // by md5sum, sha1sum, sha256sum and sha512sum
    property bool hashOpen: false
    // "text" or "file": which of the two the sums are of
    property string hashMode: "text"
    property string hashText: ""
    property string hashPath: ""
    // {md5, sha1, sha256, sha512}, empty until they are worked out
    property var hashSums: ({})
    // why there are none ("" while there is nothing to say)
    property string hashNote: ""
    readonly property bool hashBusy: hasher.running
    readonly property var hashKinds: [["md5", "MD5"], ["sha1", "SHA-1"], ["sha256", "SHA-256"], ["sha512", "SHA-512"]]

    // the trimmer: open on trimFile, or on its list of videos while that
    // is empty
    property bool trimOpen: false
    property string trimFile: ""
    readonly property bool trimBusy: cutter.running
    // a cut has ended: the file written ("" when it failed), and whether
    // it replaced the one it was cut from
    signal trimDone(string path, bool over)

    function openTrim(path: string): void {
        let f = (path || "").trim().replace(/^file:\/\//, "");
        if (f.startsWith("~"))
            f = (Quickshell.env("HOME") || "") + f.slice(1);
        trimFile = f;
        trimOpen = true;
    }

    function closeTrim(): void {
        trimOpen = false;
        trimFile = "";
    }

    // Cut `file` down to `length` seconds from `start`. As it stands the
    // streams are copied, which is at once and loses nothing, but can only
    // begin on a keyframe: the cut begins at the last one before `start`.
    // `exact` encodes it again and begins on the frame asked for. `over`
    // puts the result in the file's place (the original goes to the trash);
    // otherwise it is saved beside it as <name>_trim.
    function cut(file: string, start: real, length: real, exact: bool, over: bool): void {
        if (cutter.running || !file || length <= 0)
            return;
        cutter.over = over;
        cutter.command = ["sh", "-c", cutScript, "trim", file, start.toFixed(3), length.toFixed(3), exact ? "1" : "0", over ? "1" : "0"];
        cutter.running = true;
    }

    readonly property string cutScript: `
command -v ffmpeg >/dev/null || exit 127
src=$1 start=$2 len=$3 exact=$4 over=$5
[ -f "$src" ] || exit 2
dir=$(dirname -- "$src") name=$(basename -- "$src")
ext=\${name##*.} stem=\${name%.*}
tmp="$dir/.$stem.trim.$$.$ext"
trap 'rm -f -- "$tmp"' EXIT
if [ "$exact" = 1 ]; then
    case $ext in
    webm | WEBM) codec="-c:v libvpx-vp9 -crf 30 -b:v 0 -c:a libopus" ;;
    *) codec="-c:v libx264 -crf 18 -preset veryfast -pix_fmt yuv420p -c:a aac -b:a 192k" ;;
    esac
    ffmpeg -v error -nostdin -y -ss "$start" -i "$src" -t "$len" -map 0:v -map '0:a?' $codec "$tmp" || exit 4
else
    ffmpeg -v error -nostdin -y -ss "$start" -i "$src" -t "$len" -map 0:v -map '0:a?' -c copy -avoid_negative_ts make_zero "$tmp" || exit 4
fi
[ -s "$tmp" ] || exit 4
if [ "$over" = 1 ]; then
    out=$src
    gio trash -- "$src" 2>/dev/null
    mv -f -- "$tmp" "$out" || exit 5
else
    out="$dir/\${stem}_trim.$ext" n=1
    while [ -e "$out" ]; do
        n=$((n + 1))
        out="$dir/\${stem}_trim$n.$ext"
    done
    mv -- "$tmp" "$out" || exit 5
fi
printf '%s' "$out"`

    Process {
        id: cutter

        property bool over: false

        stdout: StdioCollector {
            id: cutOut
        }
        stderr: StdioCollector {
            id: cutErr
        }
        onExited: code => {
            if (code === 0) {
                Sounds.play("copy");
                Toasts.show(cutter.over ? "Video trimmed" : "Trimmed copy saved", cutOut.text, "content_cut", "ok", -1);
                root.trimDone(cutOut.text, cutter.over);
                return;
            }
            Sounds.play("toast-error");
            const why = code === 127 ? "ffmpeg isn't installed" : code === 2 ? "The file is gone" : code === 5 ? "Couldn't write beside the video" : (cutErr.text.trim().split("\n").pop() || "ffmpeg couldn't cut it");
            Toasts.show("Video not trimmed", why, "content_cut", "error", -1);
            root.trimDone("", cutter.over);
        }
    }

    // the QR window: "read" (text found in a region) or "make" (a code
    // made from text); open while either is set
    property string qrMode: ""
    property string qrText: ""
    // the code made, a PNG in the runtime directory
    property string qrImage: ""
    // a new code each time, so the Image doesn't keep the old one
    property int qrStamp: 0
    readonly property string runtimeDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/criticality"

    // where the shutter and the recorder save, as the shell would write
    // them: "" leaves it to the script below (the XDG directories)
    readonly property string shotDir: Config.screenshot.directory
    readonly property string recordingDir: Config.recording.directory

    function readQr(): void {
        if (!reader.running)
            reader.running = true;
    }

    function makeQr(): void {
        if (!maker.running)
            maker.running = true;
    }

    function closeQr(): void {
        qrMode = "";
    }

    // ---- checksums ---------------------------------------------------------
    function sumText(text: string): void {
        hashMode = "text";
        hashText = text;
        sum();
    }

    // a path, a path under ~, or a file:// URL (a dropped file)
    function sumFile(path: string): void {
        let p = path.trim();
        const m = /^file:\/\/(?:localhost)?(\/.*)$/.exec(p);
        if (m)
            p = decodeURIComponent(m[1]);
        if (p === "~" || p.startsWith("~/"))
            p = Quickshell.env("HOME") + p.slice(1);
        hashMode = "file";
        hashPath = p;
        sum();
    }

    // work the sums out again, of what the mode names; a run under way is
    // dropped for the new one
    function sum(): void {
        hashSums = ({});
        hashNote = "";
        if (hasher.running) {
            hasher.again = true;
            hasher.running = false;
            return;
        }
        hasher.again = false;
        if (hashMode === "file" && hashPath === "")
            return;
        if (hashMode === "text" && hashText === "") {
            hashNote = "NOTHING TO SUM";
            return;
        }
        hasher.quiet = false;
        hasher.mode = hashMode;
        hasher.path = hashPath;
        hasher.text = hashText;
        hasher.stdinEnabled = hashMode === "text";
        hasher.running = true;
    }

    // which sum `given` is ("" for none): spaces, case and a file name
    // after it don't count
    function sumMatch(given: string): string {
        const want = (given.trim().split(/\s+/)[0] ?? "").toLowerCase();
        if (want === "")
            return "";
        for (const [key, name] of hashKinds)
            if (hashSums[key] === want)
                return name;
        return "";
    }

    function closeHash(): void {
        hashOpen = false;
        hasher.again = false;
        hasher.quiet = hasher.running;
        hasher.running = false;
        hashSums = ({});
        hashText = hashPath = hashNote = "";
        hashMode = "text";
    }

    Process {
        id: hasher

        property bool again: false
        // stopped because the window went: its end says nothing
        property bool quiet: false
        property string mode: "text"
        property string path: ""
        property string text: ""

        // a text comes in on stdin and is kept in a file of our own in the
        // runtime directory for as long as it is being summed
        command: ["sh", "-c", `
src=$2
if [ "$1" = text ]; then
    umask 077
    mkdir -p "$3" || exit 2
    src="$3/hash-in.$$"
    trap 'rm -f "$src"' EXIT
    cat > "$src" || exit 2
fi
[ -d "$src" ] && exit 5
[ -f "$src" ] && [ -r "$src" ] || exit 3
for a in md5 sha1 sha256 sha512; do
    command -v "\${a}sum" >/dev/null || exit 127
    s=$("\${a}sum" < "$src") || exit 4
    printf '%s %s\n' "$a" "\${s%% *}"
done`, "hash", mode, path, root.runtimeDir]
        stdout: StdioCollector {
            id: hashOut
        }
        onStarted: {
            if (mode === "text") {
                write(text);
                stdinEnabled = false;
            }
        }
        onExited: code => {
            if (quiet) {
                quiet = false;
                return;
            }
            if (again) {
                again = false;
                root.sum();
                return;
            }
            if (code !== 0) {
                root.hashNote = code === 3 ? "NO SUCH FILE, OR IT CAN'T BE READ" : code === 5 ? "THAT IS A FOLDER" : code === 127 ? "THE SUM TOOLS AREN'T INSTALLED" : "COULD NOT BE SUMMED";
                return;
            }
            const sums = {};
            for (const line of hashOut.text.split("\n")) {
                const [key, value] = line.split(" ");
                if (key && value)
                    sums[key] = value;
            }
            root.hashSums = sums;
        }
    }

    function copy(text: string): void {
        Quickshell.execDetached(["wl-copy", "--", text]);
        Sounds.over("copy");
    }

    // a URL is opened; anything else is only copied
    function isUrl(text: string): bool {
        return /^(https?|ftp|mailto|tel|geo|wifi|otpauth|sms):/i.test(text.trim());
    }

    function open(target: string): void {
        Quickshell.execDetached(["xdg-open", target]);
    }

    // the code made, kept beside the screenshots
    function saveQr(): void {
        if (qrImage && !saver.running)
            saver.running = true;
    }

    function copyQrImage(): void {
        if (!qrImage)
            return;
        Quickshell.execDetached(["sh", "-c", "wl-copy -t image/png < \"$1\"", "copy-qr", qrImage]);
        Sounds.over("copy");
    }

    // ---- QR read ---------------------------------------------------------
    Process {
        id: reader

        command: ["sh", "-c", `
for t in slurp grim zbarimg; do command -v $t >/dev/null || { echo "$t" >&2; exit 127; }; done
mkdir -p "$1" || exit 2
g=$(slurp) || exit 3
f="$1/qr-read.png"
grim -g "$g" "$f" || exit 2
zbarimg --quiet --raw -- "$f"; c=$?
rm -f -- "$f"
exit $c`, "qr-read", root.runtimeDir]
        stdout: StdioCollector {
            id: readOut
        }
        stderr: StdioCollector {
            id: readErr
        }
        onExited: code => {
            if (code === 3)
                return; // the pick was called off
            if (code === 127) {
                Toasts.show("QR read", readErr.text.trim() + " isn't installed", "qr_code_scanner", "error", -1);
                return;
            }
            const text = readOut.text.replace(/\n$/, "");
            if (code !== 0 || !text) {
                Sounds.play("toast-error");
                Toasts.show("No QR code", "Nothing readable in that region", "qr_code_scanner", "warn", -1);
                return;
            }
            root.qrText = text;
            root.qrImage = "";
            root.qrMode = "read";
            Sounds.over("copy");
        }
    }

    // ---- QR make ---------------------------------------------------------
    Process {
        id: maker

        command: ["sh", "-c", `
command -v qrencode >/dev/null || exit 127
mkdir -p "$1" || exit 2
t=$(wl-paste --no-newline --type text 2>/dev/null) || exit 3
[ -n "$t" ] || exit 3
printf '%s' "$t" | qrencode --size 12 --margin 2 --level M --output "$1/qr-make.png" || exit 4
printf '%s' "$t"`, "qr-make", root.runtimeDir]
        stdout: StdioCollector {
            id: makeOut
        }
        onExited: code => {
            if (code === 127)
                Toasts.show("QR make", "qrencode isn't installed", "qr_code_2", "error", -1);
            else if (code === 3)
                Toasts.show("No text on the clipboard", "Copy some text to make a QR code of it", "qr_code_2", "warn", -1);
            else if (code === 4)
                Toasts.show("QR make", "Too much text for one QR code", "qr_code_2", "error", -1);
            if (code !== 0) {
                Sounds.play("toast-error");
                return;
            }
            root.qrText = makeOut.text;
            root.qrImage = root.runtimeDir + "/qr-make.png";
            root.qrStamp++;
            root.qrMode = "make";
        }
    }

    Process {
        id: saver

        command: ["sh", "-c", `
dir=$1
[ -n "$dir" ] || dir="$(xdg-user-dir PICTURES 2>/dev/null || echo "$HOME/Pictures")/Screenshots"
case $dir in "~"*) dir="$HOME\${dir#\\~}" ;; esac
mkdir -p "$dir" || exit 2
out="$dir/QR_$(date +%Y-%m-%d_%H-%M-%S).png"
cp -- "$2" "$out" && printf '%s' "$out"`, "qr-save", root.shotDir, root.qrImage]
        stdout: StdioCollector {
            id: savedTo
        }
        onExited: code => {
            if (code === 0) {
                Sounds.play("copy");
                Toasts.show("QR code saved", savedTo.text, "qr_code_2", "ok", -1);
            } else {
                Sounds.play("toast-error");
                Toasts.show("QR code not saved", "Couldn't write to the screenshots directory", "qr_code_2", "error", -1);
            }
        }
    }

    IpcHandler {
        target: "instruments"

        function qrread(): void {
            root.readQr();
        }
        function qrmake(): void {
            root.makeQr();
        }
        function ruler(): void {
            root.lens = root.lens === "ruler" ? "" : "ruler";
        }
        function magnifier(): void {
            root.lens = root.lens === "magnifier" ? "" : "magnifier";
        }
        function archive(): void {
            root.archiveOpen = !root.archiveOpen;
        }
        function hash(): void {
            if (root.hashOpen)
                root.closeHash();
            else
                root.hashOpen = true;
        }
        function hashfile(path: string): void {
            root.hashOpen = true;
            root.sumFile(path);
        }
        function hashtext(text: string): void {
            root.hashOpen = true;
            root.sumText(text);
        }
        // the sums worked out, a line each ("sha256 <sum>"), or why not
        function sums(): string {
            if (root.hashBusy)
                return "busy";
            const lines = root.hashKinds.filter(k => root.hashSums[k[0]]).map(k => k[0] + " " + root.hashSums[k[0]]);
            return lines.length > 0 ? lines.join("\n") : root.hashNote || "none";
        }
        function trim(): void {
            if (root.trimOpen)
                root.closeTrim();
            else
                root.openTrim("");
        }
        function trimfile(path: string): void {
            root.openTrim(path);
        }
        function close(): void {
            root.lens = "";
            root.archiveOpen = false;
            root.closeHash();
            root.closeTrim();
            root.qrMode = "";
        }
    }
}
