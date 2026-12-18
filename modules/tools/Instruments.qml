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
// The QR code and the archive show in windows of their own (QrWindow,
// ArchiveWindow); the ruler and the magnifier are Lens. Nothing here runs
// until one is asked for.
//   crit-shell ipc call instruments <qrread|qrmake|ruler|magnifier|archive|close>
Singleton {
    id: root

    // "", "ruler" or "magnifier": the overlay that is up
    property string lens: ""
    property bool archiveOpen: false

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
        function close(): void {
            root.lens = "";
            root.archiveOpen = false;
            root.qrMode = "";
        }
    }
}
