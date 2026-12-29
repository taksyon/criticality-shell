// modules/tools/TrimFrames.qml
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// Small pictures out of the videos of TRIM VIDEO's edit, for its strip and
// its rail of clips: some frames of each file, evenly along it, made once by
// ffmpeg one after another and kept while the window is out. A place in the
// file has the nearest of them.
Item {
    id: root

    // [{path, length}] of the edit's clips
    property var clips: []
    readonly property int count: 24
    readonly property string dir: Instruments.runtimeDir + "/trim"
    // by path: {n (its folder), length, shots: [the time each was made]}
    property var made: ({})
    property int folders: 0

    // the picture nearest `ms` of a file, "" till there is one
    function shot(path: string, ms: real): string {
        const m = made[path];
        if (!m)
            return "";
        const want = Math.max(0, Math.min(count - 1, Math.floor(ms / m.length * count)));
        for (let off = 0; off < count; off++)
            for (const i of [want - off, want + off])
                if (m.shots[i])
                    return "file://" + dir + "/" + m.n + "/frame-" + i + ".jpg?" + m.shots[i];
        return "";
    }

    // the file is another now
    function forget(path: string): void {
        const next = Object.assign({}, made);
        delete next[path];
        made = next;
        if (framer.path === path)
            framer.running = false;
        go();
    }

    onClipsChanged: go()
    function go(): void {
        if (framer.running)
            return;
        const c = clips.find(c => !made[c.path]);
        if (!c)
            return;
        made = Object.assign({}, made, {
            [c.path]: {
                n: ++folders,
                length: c.length,
                shots: []
            }
        });
        framer.path = c.path;
        framer.command = ["sh", "-c", `
command -v ffmpeg >/dev/null || exit 127
src=$1 dir=$2 n=$3 total=$4
[ "$5" = 1 ] && rm -rf -- "\${dir%/*}"
mkdir -p "$dir"
i=0
while [ $i -lt $n ]; do
    t=$(awk -v i=$i -v n=$n -v d=$total 'BEGIN { printf "%.3f", (i + 0.5) * d / n }')
    ffmpeg -v error -nostdin -y -ss "$t" -i "file:$src" -frames:v 1 -vf scale=-2:96 -q:v 6 "$dir/frame-$i.jpg" && [ -s "$dir/frame-$i.jpg" ] && echo $i
    i=$((i + 1))
done`, "trim-frames", c.path, dir + "/" + folders, String(count), (c.length / 1000).toFixed(3), folders === 1 ? "1" : "0"];
        framer.running = true;
    }

    Process {
        id: framer

        property string path

        stdout: SplitParser {
            onRead: line => {
                const m = root.made[framer.path];
                if (!m)
                    return;
                const shots = m.shots.slice();
                shots[Number(line)] = Date.now();
                root.made = Object.assign({}, root.made, {
                    [framer.path]: Object.assign({}, m, {
                        shots: shots
                    })
                });
            }
        }
        onExited: Qt.callLater(root.go)
    }
}
