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
// not answered is made again a few times, then given up (`refused`).
Scope {
    id: root

    // what comes before the message: [command, ..., "ipc", "call", target, "say"]
    property list<string> to
    // nothing goes while it is held (the other end is not up yet)
    property bool held: false
    readonly property int count: waiting.length

    // given up on
    signal refused(var message)

    property var waiting: []
    // the one on its way
    property var sending: null
    property int tries: 0
    readonly property int most: 3

    function send(message: var): void {
        waiting = [...waiting, message];
        next();
    }
    // forget the ones that `test` picks, one on its way too
    function drop(test: var): void {
        waiting = waiting.filter(m => !test(m));
        if (call.running && !waiting.includes(sending))
            call.running = false;
    }

    onHeldChanged: next()

    function next(): void {
        if (held || waiting.length === 0 || call.running || again.running)
            return;
        sending = waiting[0];
        call.command = to.concat([encodeURIComponent(JSON.stringify(sending))]);
        call.running = true;
        late.restart();
    }
    function ended(ok: bool): void {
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
            refused(m);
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
        onExited: code => root.ended(code === 0 && said.text.trim() === "")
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
