// services/AppProcess.qml
import QtQuick
import Quickshell
import Quickshell.Io
import Criticality

// The keeper of one app that runs as a process of its own (a ShellApp with
// `process`): started the first time its window is opened, told to show and
// hide its window as the app's flag says, started again if it dies with
// the window open, and let go when it ends by itself while hidden
// (services/CoreLink.qml, windows.keepAlive).
//
// It is a child of the core and never outlives it, so whatever restarts the
// shell, a key, crit-shell-restart, a rebuild, restarts its apps with it, on
// the new build. A death signal (setpriv --pdeathsig) tells it when the core
// has died, and its stdin, a pipe the core holds, when the core has crashed
// and been relaunched in the same process, whose child it still is; either
// way it writes what waits and quits (the plugin's AppLine). Its window is
// this shell's to every part that asks (Hypr.ours).
Scope {
    id: root

    required property ShellApp modelData
    readonly property ShellApp app: modelData
    // how this build is run (AppProcesses, still being made when its
    // keepers are, hands it to them)
    required property list<string> command
    // nothing of a crashed core's is left to run beside it (AppProcesses)
    required property bool clear
    readonly property bool wanted: app.isOpen
    // the process, 0 with none (the wrappers exec, so it is Quickshell's
    // own from the start)
    readonly property int pid: run.processId ?? 0
    // (the rig shuts its pipe, to see it end)
    readonly property alias child: run
    // what waits to be told to it, and what has come of a long word of its
    readonly property alias line: queue
    // it has said it is up: messages go from here
    property bool up: false
    // what its window was last told to be, and which showing that is
    property bool showing: false
    property int turn: 0
    // it has work that stopping it would lose
    property bool unsaved: false

    // deaths with the window open, in the last minute: past the limit it
    // is left shut, so that one that dies as it starts does not go round
    property var deaths: []
    readonly property int mostDeaths: 3

    onWantedChanged: follow()
    onClearChanged: follow()
    Component.onCompleted: follow()

    function follow(): void {
        if (!wanted) {
            again.stop();
            if (up && showing) {
                showing = false;
                queue.send({
                    what: "hide"
                });
            }
        } else if (!run.running) {
            if (!again.running && clear)
                start();
        } else if (up && !showing) {
            const s = size();
            showing = true;
            turn++;
            // (one not gone yet is overtaken by this one)
            queue.send({
                what: "show",
                data: {
                    turn: turn,
                    w: s[0],
                    h: s[1]
                }
            });
        }
    }

    // A word of the app's own for it. It waits until the app is up, and does
    // not start it: open its window for that
    function tell(what: string, data: var): void {
        queue.send({
            what: what,
            data: data ?? {}
        });
    }
    // end it, whatever it holds (it is started again if its window is to be
    // open): it writes what waits and quits, and one that does not answer is
    // ended by its own watch (AppLine.GraceMs)
    function stop(): void {
        run.signal(15);
    }

    // the size kept for its window, [0, 0] for its own first size
    function size(): var {
        const k = Windows.keeper(app.key);
        return [k?.openW ?? 0, k?.openH ?? 0];
    }

    // What it wants picked (its services/ has apps/common/FilePicker.qml): the
    // core's file picker is asked, and says what became of it. {its ticket:
    // the picker's}, and the last it asked with: a message is sent again
    // when its answer is late, and would be a second picker
    property var picks: ({})
    property int lastPick: 0
    function pick(ticket: int, what: var): void {
        if (ticket <= lastPick)
            return;
        lastPick = ticket;
        picks[ticket] = FilePicker.ask(Object.assign({}, what, {
            owner: root,
            several: true
        }), answer => {
            if (!(ticket in picks))
                return;
            delete picks[ticket];
            tellPicked(ticket, answer);
        });
    }
    function tellPicked(ticket: int, answer: var): void {
        const message = {
            what: "picked",
            // (said with it from the first, or it would be longer sent
            // again than it was found to fit)
            again: false,
            data: {
                ticket: ticket,
                answer: answer
            }
        };
        if (!queue.fits(message)) {
            Toasts.show("Too many files at once", `${answer.paths.length} were picked for ${app.title}, more than can be handed to it. Pick the folder, or fewer.`, "error", "warn", -1);
            message.data.answer = {
                ok: false,
                path: "",
                paths: [],
                replace: false,
                filter: null,
                choices: []
            };
        }
        queue.send(message);
    }
    function unpick(ticket: int): void {
        const at = picks[ticket];
        // (forgotten first: it is not to be told what it knows)
        delete picks[ticket];
        if (at !== undefined)
            FilePicker.cancel(at);
    }

    // this core has had one of it before (a core before this one had it,
    // where its window came back after a restart: `back`)
    property bool ran: false
    // what the one starting is given: its first line on stdin, not its
    // environment, which all it starts would inherit (AppLine.begin)
    property var giving: ({})

    function start(): void {
        const s = size();
        up = false;
        unsaved = false;
        ended = false;
        // (it comes up with its window on show)
        showing = true;
        turn++;
        run.command = ["setpriv", "--pdeathsig", "TERM", ...command, "app", app.process];
        giving = {
            core: Quickshell.processId,
            title: app.title,
            turn: turn,
            w: s[0],
            h: s[1],
            again: ran,
            back: Windows.keeper(app.key)?.cameBack ?? false
        };
        ran = true;
        run.running = true;
    }

    function hear(what: string, data: var): void {
        if (what === "up") {
            up = true;
            follow();
        } else if (what === "closed") {
            // (shut before it had the last "show": that one stands)
            if (data.turn !== turn || !showing)
                return;
            showing = false;
            app.close();
        } else if (what === "sized")
            Windows.keeper(app.key)?.sized(Number(data.w), Number(data.h));
        else if (what === "unsaved")
            unsaved = data.on === true;
        else if (what === "zoom")
            Zoom.set(app.key, Number(data.factor));
        else if (what === "toast")
            Toasts.show(String(data.title ?? ""), String(data.message ?? ""), String(data.icon ?? ""), String(data.level ?? ""), Number(data.timeout ?? -1), data.from);
        else if (what === "set") {
            const why = ShellJson.putAll(data.changes ?? {}, data.along);
            if (why)
                Toasts.show("Setting not saved", why, "error", "error", -1);
        } else if (what === "pick")
            pick(Number(data.ticket), data.what ?? {});
        else if (what === "unpick")
            unpick(Number(data.ticket));
        else if (what === "opened")
            FilePicker.opened(String(data.caller ?? ""), String(data.path ?? ""));
        else if (what === "open")
            ShellApps.find(String(data.app ?? ""))?.open();
        else if (what === "link")
            Links.open(String(data.url ?? ""), data.other === true);
        else if (app.hears)
            app.hears(what, data);
        else
            Logger.warn("apps", `${app.process} says "${what}", which nothing here hears`);
    }

    // its end has been dealt with
    property bool ended: true

    function died(code: int): void {
        if (ended)
            return;
        ended = true;
        up = false;
        showing = false;
        unsaved = false;
        // (what it was to be shown by is said anew as it starts, and who
        // wanted a file picked is gone; a word of the app's own not taken yet
        // waits for the next one)
        queue.drop(m => !wanted || ["show", "hide", "picked"].includes(m.what));
        for (const ticket of Object.keys(picks))
            unpick(Number(ticket));
        lastPick = 0;
        if (!wanted) {
            Logger.info("apps", `${app.process} ended while hidden (${code})`);
            return;
        }
        const now = Date.now();
        deaths = deaths.filter(t => now - t < 60000).concat([now]);
        if (deaths.length > mostDeaths) {
            Logger.error("apps", `${app.process} ended ${deaths.length} times in a minute (${code} the last): left shut`);
            deaths = [];
            // (what brings it down may be in what it was given back)
            ran = false;
            queue.drop(m => true);
            app.close();
            Toasts.show(app.title + " keeps stopping", `It ended ${mostDeaths + 1} times in a minute and is left shut. Open it to try again; crit-shell app ${app.process} log shows why.`, "error", "error", -1);
            return;
        }
        Logger.warn("apps", `${app.process} ended with its window open (${code}): started again`);
        again.interval = 250 * deaths.length;
        again.restart();
    }

    Timer {
        id: again

        onTriggered: root.follow()
    }

    Process {
        id: run

        // (held open, and never written to again: its end is the core's)
        stdinEnabled: true
        // (a core relaunched after a crash has in its first environment what
        // its root file's pragma set, and would hand it on)
        environment: ({
                CRITICALITY_ROLE: null
            })
        onStarted: write(JSON.stringify(root.giving) + "\n")
        onExited: code => root.died(code)
        // (a program that is not there never exits)
        onRunningChanged: if (!running)
            Qt.callLater(() => {
                if (!running)
                    root.died(-1);
            })
    }

    IpcQueue {
        id: queue

        to: [...command, "app", root.app.process, "ipc", "--pid", String(root.pid), "call", "app", "say"]
        held: !root.up
        onRefused: (m, words) => {
            Logger.warn("apps", `${root.app.process} did not take "${m.what}"${words ? ": " + words : ""}`);
            if (!root.up || words !== "")
                return;
            // (somebody there waits for this one: it is told once it
            // answers, and you once that it does not)
            if (m.what === "picked") {
                const said = m.again;
                m.again = true;
                queue.send(m);
                if (said)
                    return;
            }
            Toasts.show(root.app.title + " does not answer", `crit-shell ipc call app-host kill ${root.app.process} ends it.`, "error", "warn", -1);
        }
    }
}
