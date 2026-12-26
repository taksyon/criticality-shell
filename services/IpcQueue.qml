// services/IpcQueue.qml
import QtQuick
import Quickshell
import Quickshell.Io

// Messages to another Quickshell of the shell's (the core to an app, an
// app to the core), over its IPC, one call at a time: two calls made at
// once arrive in either order, and "closed" overtaken by "sized" is wrong.
// A message is an object, {what, data, ...}; it goes as one word of
// percent-encoded JSON to the `say` of the target, since the IPC command
// line reads a word that starts with a bracket as a list. A call that is
// not answered, or could not be made, is made again a few times, then
// given up (`refused`), and so is a message too long to be sent, at once:
// the ones behind it always get their turn.
//
// A long one goes in pieces, a call each, which the other end's queue puts
// together (`joined`). Quickshell 0.3.2 reads a call from its socket only if
// all of it is there at the first look: past some 30 KB it is a matter of
// luck, and past the socket's buffer (212 KB, two bytes to a letter) it never
// is, so that the call is never answered.
Scope {
    id: root

    // what comes before the message: [command, ..., "ipc", "call", target, "say"]
    property list<string> to
    // nothing goes while it is held (the other end is not up yet)
    property bool held: false
    readonly property int count: waiting.length

    // given up on, and what the other end said to it ("" for nothing)
    signal refused(var message, string words)

    property var waiting: []
    // the one on its way, or the last that was
    property var sending: null
    property bool flying: false
    property int tries: 0
    readonly property int most: 3
    // the most letters to a message, and to a piece of one
    readonly property int longest: 131000
    readonly property int step: 12000
    // the pieces of `sending` still to go, and the long messages counted
    property var pieces: []
    property int number: 0
    // the other end is another process than had the first of them
    property bool afresh: false

    function wordOf(message: var): string {
        return encodeURIComponent(JSON.stringify(message));
    }
    // it is not too long to be sent
    function fits(message: var): bool {
        return wordOf(message).length <= longest;
    }
    function send(message: var): void {
        if (!fits(message)) {
            refused(message, "too long to be sent");
            return;
        }
        waiting = [...waiting, message];
        next();
    }
    // forget the ones that `test` picks, one on its way too
    function drop(test: var): void {
        waiting = waiting.filter(m => !test(m));
        if (flying && !waiting.includes(sending))
            call.running = false;
    }

    onHeldChanged: {
        if (held)
            afresh = true;
        next();
    }

    // the words a message goes as: itself, or
    // "+<sender's pid>.<message>.<piece>.<pieces>+<its part of it>" each
    function cut(message: var): var {
        const word = wordOf(message);
        if (word.length <= step)
            return [word];
        const n = Math.ceil(word.length / step);
        const id = Quickshell.processId + "." + ++number;
        return Array.from({
            length: n
        }, (_, i) => `+${id}.${i}.${n}+` + word.slice(i * step, (i + 1) * step));
    }
    // what has come of a long message from the other end: {id, pieces}
    property var coming: ({})
    // a word as it came in: a whole message's, or "" with more to come (or
    // for the last piece of one that was taken, said again)
    function joined(word: string): string {
        const m = /^\+(\d+\.\d+)\.(\d+)\.(\d+)\+/.exec(word);
        if (!m)
            return word;
        if (coming.id !== m[1])
            coming = {
                id: m[1],
                pieces: {}
            };
        coming.pieces[m[2]] = word.slice(m[0].length);
        const n = Number(m[3]);
        if (Object.keys(coming.pieces).length < n)
            return "";
        const whole = Array.from({
            length: n
        }, (_, i) => coming.pieces[i]).join("");
        coming.pieces = {};
        return whole;
    }

    function next(): void {
        if (held || waiting.length === 0 || flying || again.running)
            return;
        if (afresh || pieces.length === 0 || waiting[0] !== sending) {
            sending = waiting[0];
            pieces = cut(sending);
            afresh = false;
        }
        flying = true;
        call.command = to.concat([pieces[0]]);
        late.restart();
        call.running = true;
    }
    function ended(ok: bool, words: string): void {
        flying = false;
        late.stop();
        // (forgotten while it was on its way)
        if (waiting[0] !== sending) {
            tries = 0;
            next();
            return;
        }
        if (!ok && ++tries < most) {
            again.restart();
            return;
        }
        tries = 0;
        if (ok && pieces.length > 1) {
            pieces = pieces.slice(1);
            next();
            return;
        }
        const m = sending;
        pieces = [];
        waiting = waiting.slice(1);
        if (!ok)
            refused(m, words);
        next();
    }

    Process {
        id: call

        stdout: StdioCollector {
            id: said
        }
        // (the call fails where nobody of that path runs; one that was
        // answered with a complaint exits 0 all the same, but `say` says
        // nothing back)
        onExited: code => {
            const words = said.text.trim();
            root.ended(code === 0 && words === "", words);
        }
        // (one that could not be started at all never exits)
        onRunningChanged: if (!running)
            Qt.callLater(() => {
                if (root.flying && !call.running)
                    root.ended(false, "");
            })
    }
    Timer {
        id: again

        interval: 300
        onTriggered: root.next()
    }
    // the other end is there and does not answer: its main thread is held
    Timer {
        id: late

        interval: 5000
        onTriggered: call.running = false
    }
}
