// services/Touchpad.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// When a finger leaves the touchpad. The pointer says nothing of it: a
// touchpad reaches a window as a pointer that moves and then stops, and
// libinput's gestures start at two fingers. So it is read from the
// touchpad itself, as Tablet reads the hinge: `libinput record` on that one
// device as the user, which needs the input group (without it there is
// nothing to read, and `lifted` never comes). Nothing but the touch, how
// many fingers and the pad's own click is kept of it.
//
// Read only while something wants it (`watchers`, counted up and down by
// who does: the service bay while its rail is out). The reader dies with
// the shell (setpriv --pdeathsig).
Singleton {
    id: root

    property int watchers: 0
    readonly property bool active: watchers > 0
    // the touchpads that can be read, as /dev/input/event*
    property var devices: []
    // a finger is on it, as far as has been read
    property bool down: false

    // a finger has been put down
    signal touched
    // the last finger has gone. `alone`: there was only ever the one, and
    // the pad was not pressed; not a scroll, a gesture or a click
    signal lifted(bool alone)

    property bool plain: true

    onActiveChanged: {
        down = false;
        plain = true;
        if (active)
            find.running = true;
    }

    // a line of the recording:
    //   - [  0, 12345,   1, 330,       0] # EV_KEY / BTN_TOUCH  0
    function read(line: string): void {
        const m = line.match(/\[ *\d+, *\d+, *1, *(\d+), *(\d+)\]/);
        if (!m)
            return;
        const code = Number(m[1]), on = m[2] !== "0";
        if (code !== 330) {
            // BTN_LEFT, or two fingers and more
            if (on)
                plain = false;
            return;
        }
        down = on;
        if (on) {
            plain = true;
            touched();
        } else {
            lifted(plain);
            plain = true;
        }
    }

    // looked for again each time, for one plugged in since
    Process {
        id: find

        command: ["sh", "-c", `
            for c in /sys/class/input/event*; do
              n=$(cat "$c/dev" 2>/dev/null) || continue
              grep -qs '^E:ID_INPUT_TOUCHPAD=1' "/run/udev/data/c$n" || continue
              [ -r "/dev/input/\${c##*/}" ] && echo "/dev/input/\${c##*/}"
            done
            true`]
        stdout: StdioCollector {
            onStreamFinished: {
                const found = text.split("\n").filter(l => l !== "");
                if (found.join() !== root.devices.join())
                    root.devices = found;
            }
        }
    }

    // (grep: the finger's every movement is in the recording too)
    Variants {
        model: root.active ? root.devices : []

        Process {
            required property string modelData

            running: true
            command: ["sh", "-c", `setpriv --pdeathsig TERM stdbuf -oL libinput record "$1" 2>/dev/null | grep --line-buffered -E '^ *- \\[ *[0-9]+, *[0-9]+, *1, *(272|328|330|333|334|335),'`, "sh", modelData]
            stdout: SplitParser {
                onRead: line => root.read(line)
            }
        }
    }
}
