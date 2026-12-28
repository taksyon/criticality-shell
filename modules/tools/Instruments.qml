// modules/tools/Instruments.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import "Measures.js" as Measures

// The tool rack's later instruments, and what they share:
//   QR READ     a region picked with slurp, shot with grim, read by zbarimg
//   QR MAKE     the clipboard's text drawn as a QR code by qrencode
//   RULER       an overlay on the focused screen: the distance between two
//               points, in logical and in physical pixels
//   MAGNIFIER   a lens over a still copy of the focused screen
//   ARCHIVE     every picture under ~/Pictures, the screenshots and recordings
//   CHECKSUM    the MD5 and SHA sums of a text or a file, and one to
//               compare them with
//   SCRATCH PAD a text to and from base64 and URL encoding, JSON laid
//               out or packed
//   REGEX       a regular expression tried on a text: its matches lit,
//               their groups listed
//   CONVERTER   a value in every unit of its family (Measures.js), and a
//               time in one zone shown in others (ZoneClock, C++)
//   TRIM VIDEO  a video with its two ends cut off (ffmpeg)
//   TRIM SOUND  a sound file with its two ends cut off (ffmpeg)
// The QR code, the archive, the sums and the trimmers show in windows of
// their own (QrWindow, ArchiveWindow, HashWindow, TrimWindow,
// SoundTrimWindow); the ruler and the magnifier are Lens. Nothing here
// runs until one is asked for.
//   crit-shell ipc call instruments <qrread|qrmake|ruler|magnifier|archive|hash|trim|soundtrim|close>
//   crit-shell ipc call instruments hashfile <path>   (hashtext <text>, sums)
//   crit-shell ipc call instruments scratch | regex | convert <op> <text>
//   crit-shell ipc call instruments converter | unitconvert <value> <from> <to>
//   crit-shell ipc call instruments trimfile <path> | soundtrimfile <path>
Singleton {
    id: root

    // "", "ruler" or "magnifier": the overlay that is up
    property string lens: ""
    property bool archiveOpen: false
    // the archive window while it is open (for the rig's probe)
    property var archiveView: null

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

    // a path as typed, pasted or dropped: a path under ~, or a file://
    // URL (a dropped file), made a plain path. The shell can't know where
    // a caller was, so a relative path is taken from the home folder.
    function localPath(path: string): string {
        let p = (path || "").trim();
        const m = /^file:\/\/(?:localhost)?(\/.*)$/.exec(p);
        if (m)
            p = decodeURIComponent(m[1]);
        const home = Quickshell.env("HOME") || "";
        if (p === "~" || p.startsWith("~/"))
            p = home + p.slice(1);
        else if (p && !p.startsWith("/"))
            p = home + "/" + p;
        return p;
    }

    // a plain path as a file:// URL, for a player or an image
    function fileUrl(path: string): string {
        return "file://" + path.split("/").map(encodeURIComponent).join("/");
    }

    // a time in milliseconds as the trimmers show it: 01:05.3
    function clock(ms: real): string {
        const t = Math.round(Math.max(0, ms) / 100) / 10;
        const m = Math.floor(t / 60), s = t - m * 60;
        return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s.toFixed(1);
    }

    // a file's size as the lists show it: 3.2 MB
    function humanSize(b: real): string {
        const u = ["B", "KB", "MB", "GB"];
        let i = 0;
        while (b >= 1024 && i < u.length - 1) {
            b /= 1024;
            i++;
        }
        return (i ? b.toFixed(1) : b) + " " + u[i];
    }

    // ---- they follow you ---------------------------------------------------
    // Open an instrument's window (`flag` says it is out), or follow you
    // with it, as the shell's apps do (WindowKeep.summon): one that is out
    // already comes to the workspace in front of you, with what it holds,
    // and to the front.
    function show(flag: string, title: string): void {
        const t = root[flag] ? Hypr.shellToplevel(title) : null;
        root[flag] = true;
        if (!t)
            return;
        coming.window = t;
        coming.going = Hypr.targetWorkspace();
        coming.restart();
    }
    // (a moment later: the panel it was asked from may still hold the
    // keyboard, and hands it back as it closes)
    Timer {
        id: coming

        property var window: null
        property var going: null

        interval: 60
        onTriggered: {
            const t = window;
            window = null;
            if (!t)
                return;
            if (Hypr.summonPlan(true, false, t.workspace, going) === "bring")
                Hypr.bringWindow(t, going, false);
            else
                Hypr.frontWindow(t, false);
        }
    }

    function openTrim(path: string): void {
        trimFile = localPath(path);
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

    // ---- the sound trimmer ------------------------------------------------
    // open on soundTrimFile, or on its list of sound files while that is
    // empty
    property bool soundTrimOpen: false
    property string soundTrimFile: ""
    readonly property bool soundTrimBusy: soundCutter.running
    // the window's keys and what they hold, its list (`fileList`) and its
    // deck (`fileDeck`, null while there is no file), while it is out
    // (for the rig to read)
    property var soundPane: null
    // what the sound trimmer lists and opens: the ends of the names, and
    // where it looks for them (as MediaPicker takes them). The shell's
    // screen recordings are videos with sound, so that place lists
    // videos: the trimmer cuts their sound.
    readonly property var soundKinds: ["wav", "mp3", "flac", "ogg", "oga", "opus", "m4a", "aac", "aif", "aiff", "wv", "mka"]
    readonly property var soundPlaces: ["4:@MUSIC", "2/mp4|mkv|webm:" + (recordingDir || "@VIDEOS/Recordings"), "2:" + Config.sounds.directory, "2:@DOWNLOAD"]
    // the ends of the names the video trimmer lists (fuel handling offers TRIM on these too)
    readonly property var videoKinds: ["mp4", "mkv", "webm", "mov", "m4v", "avi"]
    // the file being cut, while a cut is under way
    property string soundCutSource: ""
    // a cut of `source` has ended: the file written ("" when it failed)
    signal soundTrimDone(string source, string path)
    // the cut of `source` was not made: its file is there already
    // (`path`), and cutSound() again with "over" or "next" says what to do
    signal soundTrimClash(string source, string path)

    function openSoundTrim(path: string): void {
        soundTrimFile = localPath(path);
        soundTrimOpen = true;
    }

    // the same for a file another program opens: a trimmer that is out on
    // some other workspace, or behind, comes to you with it
    function summonSoundTrim(path: string): void {
        const t = soundTrimOpen ? Hypr.shellToplevel("Trim sound") : null;
        openSoundTrim(path);
        if (t && !t.activated)
            Hypr.bringWindow(t, Hypr.hereWorkspace(), false);
    }

    function closeSoundTrim(): void {
        soundTrimOpen = false;
        soundTrimFile = "";
    }

    // Cut `file` down to `length` seconds from `start`, into
    // <name>-trim.<ext> beside it (a name with no end, or one that is not
    // a sound file's, such as a video's, gets the end of the sound's own
    // kind: take.mp4 with AAC in it gives take-trim.m4a). The sound is encoded again in the codec
    // it was in (lossless stays lossless and exact to the sample; a lossy
    // one at its own bit rate, to its frame), so the cut is where it was
    // asked for, with no keyframe to fall back to. `fade`
    // fades the two ends in and out (half a second, or a quarter of what
    // is kept). `mode`: "ask" stops at a file that is there already
    // (soundTrimClash), "over" replaces it, "next" takes the next free
    // name (<name>-trim2). "self" writes the cut over `file` itself (over
    // what a link points at, so the link stays one). Nothing but what is
    // cut off may be lost that way, so it takes only a file that holds
    // the one sound and no more than cover pictures beside it (which it
    // keeps): a video would lose its picture, a second track would go.
    // The deck asks first. `pieces`, when there are cuts inside what is
    // kept, are the [from, to] seconds (from `start`) that stay: they are
    // joined end to end with no crossfade, so the copy is exactly as long
    // as they are, and each side of a join fades over 5 ms so that it
    // does not click ([] keeps all of `length`). `gain` turns the sound
    // down, 0 (silence) to 1 (its own level, which no filter touches);
    // it is worked out finer than any file is, and written back at the
    // depth the file has.
    function cutSound(file: string, start: real, length: real, fade: bool, mode: string, pieces: var, gain: real): void {
        if (soundCutter.running || !file || length <= 0)
            return;
        soundCutSource = file;
        const kept = (pieces ?? []).filter(p => p[1] > p[0]).map(p => p[0].toFixed(3) + ":" + p[1].toFixed(3)).join(" ");
        soundCutter.command = ["sh", "-c", soundCutScript, "sound-trim", file, start.toFixed(3), length.toFixed(3), fade ? "1" : "0", mode || "ask", kept, gain >= 0 && gain < 1 ? gain.toFixed(6) : ""];
        soundCutter.running = true;
    }

    readonly property string soundCutScript: `
command -v ffmpeg >/dev/null || exit 127
src=$1 start=$2 len=$3 fade=$4 mode=$5 pieces=$6 gain=$7
[ -f "$src" ] || exit 2
shown=$src
[ "$mode" = self ] && src=$(readlink -f -- "$src")
dir=$(dirname -- "$src") name=$(basename -- "$src")
[ -w "$dir" ] || exit 5
set -- $(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name,bit_rate -of default=nw=1:nk=1 -i "$src" 2>/dev/null)
codec=$1 rate=$2
case $codec in
"") exit 6 ;;
pcm_s16le | pcm_s24le | pcm_s32le | pcm_f32le | pcm_f64le | pcm_u8 | pcm_alaw | pcm_mulaw) own=.wav ;;
flac) own=.flac ;;
mp3) own=.mp3 ;;
vorbis) own=.ogg ;;
opus) own=.opus ;;
aac | alac) own=.m4a ;;
wavpack) own=.wv ;;
*) own=.mka ;;
esac
case $name in
*.*) ext=.\${name##*.} stem=\${name%.*} ;;
*) ext= stem=$name ;;
esac
case $(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]') in
.wav | .mp3 | .flac | .ogg | .oga | .opus | .m4a | .aac | .aif | .aiff | .wv | .mka) ;;
*)
    [ "$mode" = self ] && exit 7
    ext=$own
    ;;
esac
out="$dir/$stem-trim$ext"
pics=
if [ "$mode" = self ]; then
    [ -w "$src" ] || exit 9
    sounds=0
    for kind in $(ffprobe -v error -show_entries stream=codec_type:stream_disposition=attached_pic -of csv=p=0 -i "$src" 2>/dev/null); do
        case $kind in
        audio,*) sounds=$((sounds + 1)) ;;
        video,1) pics="-map 0:v -c:v copy -disposition:v attached_pic" ;;
        video,*) exit 7 ;;
        *) exit 8 ;;
        esac
    done
    [ "$sounds" = 1 ] || exit 8
    out=$src
    # (the half-made file is nobody else's to read, whatever the file is)
    umask 077
elif [ "$mode" = next ]; then
    n=2
    while [ -e "$out" ]; do
        out="$dir/$stem-trim$n$ext"
        n=$((n + 1))
    done
elif [ -e "$out" ] && [ "$mode" != over ]; then
    printf '%s' "$out"
    exit 3
fi
case $codec in
pcm_* | flac | alac | wavpack) enc="-c:a $codec" rate= ;;
mp3) enc="-c:a libmp3lame" ;;
vorbis) enc="-c:a libvorbis" ;;
opus) enc="-c:a libopus" ;;
aac) enc="-c:a aac" ;;
*) enc= ;;
esac
case $rate in
"" | *[!0-9]*) ;;
*) enc="$enc -b:a $rate" ;;
esac
af= vol=
if [ -n "$gain" ]; then
    # (in the sound's own sample format after it: a 16 bit FLAC would come
    # out at 24 bits)
    fmt=$(ffprobe -v error -select_streams a:0 -show_entries stream=sample_fmt -of default=nw=1:nk=1 -i "$src" 2>/dev/null | head -n 1)
    vol="volume=$gain:precision=double\${fmt:+,aformat=sample_fmts=$fmt}"
    af="-af $vol"
fi
if [ "$fade" = 1 ]; then
    f=$(awk -v l="$len" 'BEGIN { f = l / 4; if (f > 0.5) f = 0.5; printf "%.3f", f }')
    at=$(awk -v l="$len" -v f="$f" 'BEGIN { printf "%.3f", l - f }')
    af="-af \${vol:+$vol,}afade=t=in:d=$f,afade=t=out:st=$at:d=$f"
fi
tmp="$dir/.$stem-trim.$$$ext"
pid=
trap 'rm -f -- "$tmp"' EXIT
# stopped, it stops ffmpeg first, then takes the half-made file away
trap '[ -n "$pid" ] && kill "$pid" 2>/dev/null && wait "$pid"; exit 1' TERM INT HUP
if [ -n "$pieces" ]; then
    # the pieces that stay, each trimmed from its own copy of the sound
    # (atrim is exact to the sample), faded 5 ms at the joins, then end
    # to end, and FADE over the whole
    graph=$(awk -v p="$pieces" -v fade="$fade" -v vol="$vol" 'BEGIN {
        n = split(p, s, " "); j = 0.005; total = 0
        g = "[0:a:0]asplit=" n
        for (i = 1; i <= n; i++) g = g "[s" i "]"
        for (i = 1; i <= n; i++) {
            split(s[i], e, ":"); d = e[2] - e[1]; total += d
            g = g sprintf(";[s%d]atrim=start=%.3f:end=%.3f,asetpts=PTS-STARTPTS", i, e[1], e[2])
            if (i > 1 && d > 2 * j) g = g sprintf(",afade=t=in:d=%.3f", j)
            if (i < n && d > 2 * j) g = g sprintf(",afade=t=out:st=%.3f:d=%.3f", d - j, j)
            g = g "[p" i "]"
        }
        g = g ";"
        for (i = 1; i <= n; i++) g = g "[p" i "]"
        g = g "concat=n=" n ":v=0:a=1"
        if (vol != "") g = g "," vol
        if (fade == 1) {
            f = total / 4; if (f > 0.5) f = 0.5
            g = g sprintf(",afade=t=in:d=%.3f,afade=t=out:st=%.3f:d=%.3f", f, total - f, f)
        }
        print g "[out]"
    }')
    ffmpeg -v error -nostdin -y -ss "$start" -t "$len" -i "$src" -filter_complex "$graph" -map "[out]" $pics -map_metadata 0 $enc "$tmp" &
else
    ffmpeg -v error -nostdin -y -ss "$start" -i "$src" -t "$len" -map 0:a:0 $pics -map_metadata 0 $enc $af "$tmp" &
fi
pid=$!
wait "$pid" || exit 4
pid=
[ -s "$tmp" ] || exit 4
if [ "$mode" = self ]; then
    # a cut from past the end (the file grew shorter since it was read)
    # is a file with no sound in it: the file is left as it is
    got=$(ffprobe -v error -show_entries format=duration -of csv=p=0 -i "$tmp" 2>/dev/null)
    awk -v d="$got" 'BEGIN { exit !(d + 0 > 0) }' || exit 4
    # written over, the file keeps who may read it
    chmod --reference="$out" -- "$tmp" 2>/dev/null || chmod 644 -- "$tmp"
fi
mv -f -- "$tmp" "$out" || exit 5
[ "$mode" = self ] && out=$shown
printf '%s' "$out"`

    Process {
        id: soundCutter

        stdout: StdioCollector {
            id: soundCutOut
        }
        stderr: StdioCollector {
            id: soundCutErr
        }
        onExited: code => {
            if (code === 0) {
                Sounds.play("copy");
                Toasts.show("Trimmed sound saved", soundCutOut.text, "graphic_eq", "ok", -1);
                root.soundTrimDone(root.soundCutSource, soundCutOut.text);
                return;
            }
            if (code === 3) {
                root.soundTrimClash(root.soundCutSource, soundCutOut.text);
                return;
            }
            Sounds.play("toast-error");
            const why = code === 127 ? "ffmpeg isn't installed" : code === 2 ? "The file is gone" : code === 5 ? "Couldn't write beside the file" : code === 6 ? "There is no sound in it" : code === 7 ? "Only a sound file can be saved over" : code === 8 ? "It holds more than the one sound: SAVE writes a copy" : code === 9 ? "The file can't be written to" : (soundCutErr.text.trim().split("\n").pop() || "ffmpeg couldn't cut it");
            Toasts.show("Sound not trimmed", why, "graphic_eq", "error", -1);
            root.soundTrimDone(root.soundCutSource, "");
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
        hashMode = "file";
        hashPath = localPath(path);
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

    // ---- scratch pad: base64, URL, JSON ------------------------------------
    property bool scratchOpen: false
    readonly property var scratchOps: [["b64enc", "BASE64 ▸"], ["b64dec", "◂ BASE64"], ["urlenc", "URL ▸"], ["urldec", "◂ URL"], ["pretty", "JSON PRETTY"], ["minify", "JSON MINIFY"]]

    readonly property string b64Letters: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

    // a text's UTF-8 bytes in base64 (Qt.btoa of a string is on its way
    // out, and says so in the log every time)
    function toBase64(text: string): string {
        const bytes = unescape(encodeURIComponent(text));
        let out = "";
        for (let i = 0; i < bytes.length; i += 3) {
            const a = bytes.charCodeAt(i);
            const b = i + 1 < bytes.length ? bytes.charCodeAt(i + 1) : -1;
            const c = i + 2 < bytes.length ? bytes.charCodeAt(i + 2) : -1;
            out += b64Letters[a >> 2] + b64Letters[((a & 3) << 4) | (b < 0 ? 0 : b >> 4)];
            out += b < 0 ? "==" : b64Letters[((b & 15) << 2) | (c < 0 ? 0 : c >> 6)] + (c < 0 ? "=" : b64Letters[c & 63]);
        }
        return out;
    }

    // the text base64 letters (no padding, no spaces) stand for, or null
    // when their bytes are not UTF-8
    function fromBase64(b: string): var {
        let bytes = "";
        let acc = 0;
        let bits = 0;
        for (let i = 0; i < b.length; i++) {
            acc = (acc << 6) | b64Letters.indexOf(b[i]);
            bits += 6;
            if (bits >= 8) {
                bits -= 8;
                bytes += String.fromCharCode((acc >> bits) & 255);
            }
        }
        try {
            return decodeURIComponent(escape(bytes));
        } catch (e) {
            return null;
        }
    }

    // one turn of the pad: { text, error }, one of the two empty
    function convert(op: string, text: string): var {
        const fail = why => ({
                    text: "",
                    error: why
                });
        try {
            switch (op) {
            case "b64enc":
                return {
                    text: toBase64(text),
                    error: ""
                };
            case "b64dec":
                {
                    // the URL-safe letters too, with or without its padding,
                    // and whatever spaces and line ends it was wrapped with
                    let b = text.replace(/\s+/g, "").replace(/-/g, "+").replace(/_/g, "/").replace(/=+$/, "");
                    if (b === "" || !/^[A-Za-z0-9+\/]*$/.test(b) || b.length % 4 === 1)
                        return fail("NOT BASE64");
                    const t = fromBase64(b);
                    return t === null ? fail("BASE64, BUT NOT OF A TEXT (NOT UTF-8)") : {
                        text: t,
                        error: ""
                    };
                }
            case "urlenc":
                return {
                    text: encodeURIComponent(text),
                    error: ""
                };
            case "urldec":
                return {
                    text: decodeURIComponent(text.replace(/\+/g, " ")),
                    error: ""
                };
            case "pretty":
                return {
                    text: JSON.stringify(JSON.parse(text), null, 4),
                    error: ""
                };
            case "minify":
                return {
                    text: JSON.stringify(JSON.parse(text)),
                    error: ""
                };
            }
        } catch (e) {
            return fail(op === "urldec" ? "NOT URL-ENCODED: A % WITHOUT ITS TWO DIGITS" : op === "pretty" || op === "minify" ? "NOT JSON: " + String(e.message ?? e).toUpperCase() : "COULD NOT BE TURNED");
        }
        return fail("NO SUCH TURN");
    }

    // ---- converter -------------------------------------------------------
    property bool converterOpen: false

    // `value` (a typed number) from one unit to another, by their keys in
    // Measures.js (any family that has both): the number as shown, or
    // why not
    function unitConvert(value: string, from: string, to: string): string {
        const v = Measures.read(value);
        if (isNaN(v))
            return "error: not a number";
        const fam = Measures.families.find(f => Measures.unit(f, from) && Measures.unit(f, to));
        if (!fam)
            return "error: no family has both " + from + " and " + to;
        return Measures.show(Measures.convert(fam, v, from, to));
    }

    // ---- regex tester ----------------------------------------------------
    property bool regexOpen: false

    // every match of `pattern` (JavaScript's regular expressions) in
    // `text`: { error, matches: [{ index, length, text, groups: [..] }],
    // names: [..], more } (`names`: each group's name, "" for a numbered
    // one; `more`: there were more than `most`)
    function regexRun(pattern: string, flags: string, text: string, most = 500): var {
        const out = {
            error: "",
            matches: [],
            names: [],
            more: false
        };
        if (pattern === "")
            return out;
        // the groups' names, by their number (the engine matches a named
        // group but keeps no list of the names): every "(" that isn't
        // escaped, in a class or a "(?:", "(?=", "(?!", "(?<=", "(?<!"
        for (let i = 0, inClass = false; i < pattern.length; i++) {
            const ch = pattern[i];
            if (ch === "\\")
                i++;
            else if (inClass)
                inClass = ch !== "]";
            else if (ch === "[")
                inClass = true;
            else if (ch === "(") {
                const named = /^\(\?<([A-Za-z_$][\w$]*)>/.exec(pattern.slice(i));
                if (named)
                    out.names.push(named[1]);
                else if (pattern[i + 1] !== "?")
                    out.names.push("");
            }
        }
        let re;
        try {
            re = new RegExp(pattern, flags.replace(/[^imsuy]/g, "") + "g");
        } catch (e) {
            out.error = String(e.message ?? e);
            return out;
        }
        const all = flags.includes("g");
        let m;
        while ((m = re.exec(text)) !== null) {
            if (out.matches.length >= most) {
                out.more = true;
                break;
            }
            out.matches.push({
                index: m.index,
                length: m[0].length,
                text: m[0],
                groups: m.slice(1).map(g => g === undefined ? null : g)
            });
            // an empty match would be found again at the same place for ever
            if (m[0].length === 0)
                re.lastIndex++;
            if (!all)
                break;
        }
        return out;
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
g=$(slurp </dev/null) || exit 3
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

        // pick a region of the screen and read the QR code in it, onto the
        // clipboard
        function qrread(): void {
            root.readQr();
        }
        // a QR code of the text on the clipboard
        function qrmake(): void {
            root.makeQr();
        }
        // the ruler, on or off
        function ruler(): void {
            root.lens = root.lens === "ruler" ? "" : "ruler";
        }
        // the magnifier, on or off
        function magnifier(): void {
            root.lens = root.lens === "magnifier" ? "" : "magnifier";
        }
        // the archive window, open or shut
        function archive(): void {
            root.archiveOpen = !root.archiveOpen;
        }
        // the checksum window, open or shut
        function hash(): void {
            if (root.hashOpen)
                root.closeHash();
            else
                root.hashOpen = true;
        }
        // the checksum window, on that file. A path starts from / or ~, and a
        // relative one from ~ ("$PWD/x" for here)
        function hashfile(path: string): void {
            root.hashOpen = true;
            root.sumFile(path);
        }
        // the same, on a text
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
        // the scratch pad, open or shut
        function scratch(): void {
            root.scratchOpen = !root.scratchOpen;
        }
        // b64enc, b64dec, urlenc, urldec, pretty or minify: the scratch pad's
        // turns, on that text, printed
        function convert(op: string, text: string): string {
            const r = root.convert(op, text);
            return r.error !== "" ? "error: " + r.error : r.text;
        }
        // the regex tester, open or shut
        function regex(): void {
            root.regexOpen = !root.regexOpen;
        }
        // the unit and time zone converter, open or shut
        function converter(): void {
            root.converterOpen = !root.converterOpen;
        }
        // a value from one unit to another, printed: unitconvert 3 mi km.
        // The units by their short names (the converter lists them)
        function unitconvert(value: string, from: string, to: string): string {
            return root.unitConvert(value, from, to);
        }
        // TRIM VIDEO, the video trimmer, open or shut
        function trim(): void {
            if (root.trimOpen)
                root.closeTrim();
            else
                root.openTrim("");
        }
        // TRIM VIDEO, on that video. A path starts from / or ~, and a
        // relative one from ~ ("$PWD/x" for here)
        function trimfile(path: string): void {
            root.openTrim(path);
        }
        // the sound trimmer, open or shut
        function soundtrim(): void {
            if (root.soundTrimOpen)
                root.closeSoundTrim();
            else
                root.openSoundTrim("");
        }
        // the sound trimmer, on that sound file (or a video's sound). A path
        // starts from / or ~, and a relative one from ~ ("$PWD/x" for here)
        function soundtrimfile(path: string): void {
            root.summonSoundTrim(path);
        }
        // put every instrument (the tool rack's later rows) away
        function close(): void {
            root.lens = "";
            root.archiveOpen = false;
            root.scratchOpen = false;
            root.regexOpen = false;
            root.converterOpen = false;
            root.closeHash();
            root.closeTrim();
            root.closeSoundTrim();
            root.qrMode = "";
        }
    }
}
