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
// given up (`refused`), and so is a message too long for a command line, at
// once: the ones behind it always get their turn.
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
    // a word of a command line is 128 KB at most (Linux)
    readonly property int longest: 131000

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

    onHeldChanged: next()

    function next(): void {
        if (held || waiting.length === 0 || flying || again.running)
            return;
        sending = waiting[0];
        flying = true;
        call.command = to.concat([wordOf(sending)]);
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
        const m = sending;
        tries = 0;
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
