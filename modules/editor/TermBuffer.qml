// modules/editor/TermBuffer.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config
import qs.services
import qs.components

// A tab with an editor of the user's own in it (editor.engine: "nvim",
// "vim" or a command): the plugin's Terminal running it on the file, in
// the project folder, behind the same glass as the text. The keys are the
// program's, all but the few the pane keeps (EditorPane: the vty, the tree,
// the text, the tabs).
//
// nvim is started with --listen on a socket of its own: the files opened
// after the first go into it (--remote-expr, :drop), its unsaved buffers
// are asked of it before the tab closes, and the files it has open are
// the session's. Vim gets a tab a file, and is told to quit with
// :confirm qall, asking for itself. Both set their title to
// crit:<buffers unsaved>:<file shown>, which names the tab and counts the
// unsaved without asking. Any other program gets a tab a file and is quit
// from inside.
//
// The tab goes when the program ends.
Item {
    id: tb

    property var pane: null
    // what runs: ["nvim", ...arguments of the user's own] (the program
    // found on PATH), and which kind it is: "nvim", "vim" or "command"
    property var command: []
    property string kind: "command"
    // the file it was opened on, then the one it shows (from its title)
    property string path: ""
    // the line to start on, 0-based (-1: none)
    property int line: -1
    // nvim's socket
    property string socket: ""
    // nvim has started and answers on the socket
    property bool ready: false
    // the program has ended (the tab is going)
    property bool over: false
    // the buffers with unsaved edits (nvim's title says; for Vim and the
    // rest, 1 when the title has a "+" in it)
    property int modified: 0
    // nvim's files: [{path, line (0-based), modified}], asked after its
    // title changes
    property var files: []
    // files asked for before nvim answered: [{path, line}]; and the ones
    // it didn't take the first time
    property var waiting: []
    property var retried: []
    // what the close question calls it
    property string askName: ""

    // what the tab strip and the pane read of a buffer
    readonly property bool external: true
    readonly property string name: path !== "" ? path.slice(path.lastIndexOf("/") + 1) : (command[0] ?? "").slice((command[0] ?? "").lastIndexOf("/") + 1)
    readonly property bool dirty: modified > 0
    readonly property var doc: ({
            missing: false,
            readOnly: false,
            recovered: false
        })
    readonly property alias running: term.running
    readonly property alias screen: term
    readonly property alias hoverFocus: hoverFocus

    // the program ended (its tab goes)
    signal ended(int status)

    function focusText(): void {
        term.forceActiveFocus();
    }

    // the program, started once the tab has a size
    function begin(): void {
        let args = command.slice(1);
        // the title names the tab and counts the unsaved buffers
        if (kind === "nvim" || kind === "vim")
            args = args.concat(["-c", "set title", "-c", "let &titlestring=\"crit:%{len(filter(getbufinfo(),'v:val.changed'))}:%F\""]);
        if (kind === "nvim")
            args = ["--listen", socket].concat(args);
        if (line >= 0)
            args.push("+" + (line + 1));
        if (path !== "")
            args = args.concat(kind === "command" ? [path] : ["--", path]);
        term.program = command[0];
        term.arguments = args;
        term.start();
        if (kind === "nvim")
            wake.start();
    }

    // another file, in this nvim (false: this one can't take it)
    function take(file: string, at: int): bool {
        if (kind !== "nvim" || over)
            return false;
        if (!ready) {
            waiting = waiting.concat([
                {
                    path: file,
                    line: at
                }
            ]);
            return true;
        }
        const cmd = "drop " + (at >= 0 ? "+" + (at + 1) + " " : "");
        // (named from nvim's folder, as it names the files it was started on)
        remote(["--remote-expr", "execute('" + cmd + "' . fnameescape(fnamemodify('" + file.replace(/'/g, "''") + "', ':~:.')))"], out => {
            // not taken (nvim busy starting, or the socket not up yet):
            // once more in a second, then said
            if (out !== null || over)
                return;
            if (!retried.includes(file)) {
                retried = retried.concat([file]);
                again.start();
                waiting = waiting.concat([
                    {
                        path: file,
                        line: at
                    }
                ]);
            } else
                Toasts.show(name, "nvim didn't take " + file.slice(file.lastIndexOf("/") + 1), "terminal", "warn", 5000, Procedures.toastFrom);
        });
        return true;
    }

    // a vimscript expression evaluated in nvim, its answer to `then`
    // (null when it couldn't be asked)
    function ask(expr: string, then: var): void {
        remote(["--remote-expr", expr], then);
    }
    // one call at a time, in the order asked (two files dropped in at once
    // land in that order)
    property var calls: []
    property bool calling: false
    function remote(args: var, then: var): void {
        calls = calls.concat([
            {
                args: args,
                then: then
            }
        ]);
        if (!calling)
            nextCall();
    }
    function nextCall(): void {
        if (calls.length === 0) {
            calling = false;
            return;
        }
        const c = calls[0];
        calls = calls.slice(1);
        calling = true;
        const p = asker.createObject(tb, {
            command: [command[0], "--server", socket].concat(c.args),
            then: c.then
        });
        p.running = true;
    }

    // the tab closing (its close key, Ctrl+W from the pane): nvim is asked
    // what is unsaved and the pane asks the user; Vim is told to quit and
    // asks for itself; anything else is left to be quit from inside
    function close(force: bool): void {
        if (!term.running) {
            over = true;
            ended(0);
            return;
        }
        if (kind === "nvim") {
            if (force) {
                ask("execute('qall!')", null);
                return;
            }
            ask("json_encode(map(filter(getbufinfo(), 'v:val.changed'), 'v:val.name'))", answer => {
                let names = [];
                try {
                    names = JSON.parse(answer ?? "[]");
                } catch (e) {
                    names = [];
                }
                if (answer === null) {
                    // no answer: Vim's own question, in the tab
                    term.send("\x1c\x0e:confirm qall\r");
                    tb.focusText();
                    return;
                }
                if (names.length === 0) {
                    // (a terminal or acwrite buffer can stop a plain qall:
                    // then nvim's own question)
                    ask("execute('qall')", out => {
                        if (out === null && term.running) {
                            term.send("\x1c\x0e:confirm qall\r");
                            tb.focusText();
                        }
                    });
                    return;
                }
                tb.askName = names.length === 1 ? (names[0] || "[No Name]").slice(names[0].lastIndexOf("/") + 1) : names.length + " files";
                tb.pane.ask("close", names, tb);
            });
        } else if (kind === "vim") {
            term.send("\x1c\x0e:confirm qall\r");
            focusText();
        } else
            Toasts.show(name, "Quit " + command[0].slice(command[0].lastIndexOf("/") + 1) + " from inside it: its tab closes with it", "terminal", "info", 4000, Procedures.toastFrom);
    }
    // the close question answered: SAVE writes everything first
    function answer(choice: string): void {
        if (choice === "save")
            ask("execute('wall | qall')", out => {
                // a write that failed leaves it running: the tab says why
                if (out === null && term.running)
                    tb.focusText();
            });
        else if (choice === "discard")
            ask("execute('qall!')", null);
    }

    // what the title says
    function heard(title: string): void {
        const m = /^crit:(\d+):(.*)$/.exec(title);
        if (m) {
            modified = parseInt(m[1], 10);
            if (m[2] !== "")
                path = m[2];
        } else if (title !== "") {
            // Vim's own title: "name + (dir) - VIM", "+" when it is modified
            const v = /^(.*?) ([-+=]+ )?\((.*)\) - N?VIM\d*$/i.exec(title);
            if (v) {
                modified = v[2] && v[2].includes("+") ? 1 : 0;
                if (v[1] !== "" && !v[1].startsWith("["))
                    path = v[3].replace(/^~/, Procedures.home).replace(/\/$/, "") + "/" + v[1];
            }
        }
        if (kind === "nvim" && !ready) {
            ready = true;
            wake.stop();
            flush();
        }
        if (kind === "nvim")
            listing.restart();
        if (pane)
            pane.termHeard(tb);
    }
    function flush(): void {
        const w = waiting;
        waiting = [];
        for (const f of w)
            take(f.path, f.line);
    }

    // nvim answers on its socket before it has drawn: the files waiting go
    // in once it does (its title), or after a while regardless
    Timer {
        id: wake

        interval: 3000
        onTriggered: {
            tb.ready = true;
            tb.flush();
        }
    }
    // a file it didn't take, tried again
    Timer {
        id: again

        interval: 1000
        onTriggered: tb.flush()
    }
    // the files nvim has open, once its title has settled
    Timer {
        id: listing

        interval: 300
        onTriggered: tb.ask("json_encode(map(filter(getbufinfo({'buflisted': 1}), 'v:val.name !=# \"\"'), '[v:val.name, v:val.lnum, v:val.changed]'))", answer => {
            if (answer === null)
                return;
            try {
                tb.files = JSON.parse(answer).map(f => ({
                            path: f[0],
                            line: Math.max(0, f[1] - 1),
                            modified: f[2] === 1
                        }));
            } catch (e) {
                return;
            }
            if (tb.pane)
                tb.pane.termHeard(tb);
        })
    }

    Component {
        id: asker

        Process {
            id: p

            property var then: null

            environment: ({
                    NVIM: null
                })
            stdout: StdioCollector {
                id: out
            }
            // the answer, once: a nvim that doesn't serve its socket (a
            // plugin's input() up, a long call) is given up on after
            // `patience`, as no answer, so the calls behind it go on
            property bool done: false
            function finish(text: var): void {
                if (done)
                    return;
                done = true;
                if (p.then)
                    p.then(text);
                tb.nextCall();
            }
            property Timer patience: Timer {
                interval: 2500
                running: p.running && !p.done
                onTriggered: {
                    p.finish(null);
                    p.running = false;
                }
            }
            onExited: code => {
                p.finish(code === 0 ? out.text.replace(/\n$/, "") : null);
                p.destroy();
            }
        }
    }

    // ---- the glass ------------------------------------------------------------
    Display {
        anchors.fill: parent
        padding: 1

        Item {
            id: room

            width: tb.width - 2
            height: tb.height - 2

            Terminal {
                id: term

                objectName: "engineTerm"
                x: Tokens.t(6)
                y: Tokens.t(4)
                width: parent.width - Tokens.t(12)
                height: parent.height - Tokens.t(8)
                textureSize: Zoom.texture(term)
                font.family: Procedures.face
                font.pixelSize: Math.max(6, Math.round(Config.editor.fontSize * Tokens.font.scale))
                workingDirectory: Procedures.root || Procedures.dirOf(tb.path)
                scrollback: 200
                foreground: Colours.displayText
                cursorColor: Colours.displayCoolant
                selectionColor: Colours.alpha(Colours.displayCoolant, 0.35)
                palette: [Colours.displayGrid, Colours.displayAccent, Colours.displayUranium, Colours.displayHazard, Colours.displayBlue, Colours.displayIon, Colours.displayCoolant, Colours.displayLabel, Qt.lighter(Colours.displayGrid, 2.2), Qt.lighter(Colours.displayAccent, 1.25), Qt.lighter(Colours.displayUranium, 1.25), Qt.lighter(Colours.displayHazard, 1.25), Qt.lighter(Colours.displayBlue, 1.25), Qt.lighter(Colours.displayIon, 1.25), Colours.displaySky, Colours.displayText]

                onTitleChanged: tb.heard(title)
                onPressed: {
                    forceActiveFocus();
                    if (tb.pane)
                        tb.pane.showTerm(tb);
                }
                onBell: Sounds.play("bell")
                onExited: status => {
                    tb.over = true;
                    tb.ended(status);
                }
                onSelected: text => Quickshell.execDetached(["wl-copy", "--primary", "--", text])
                onCopyRequested: {
                    const text = selectedText();
                    if (text)
                        Quickshell.execDetached(["wl-copy", "--", text]);
                }
                onPasteRequested: primary => {
                    if (clip.running)
                        return;
                    clip.command = primary ? ["wl-paste", "--no-newline", "--primary"] : ["wl-paste", "--no-newline"];
                    clip.running = true;
                }
                // the keys the pane keeps go past it (its Shortcuts take
                // them first); this only marks the tab the one in use
                onActiveFocusChanged: if (activeFocus && tb.pane)
                    tb.pane.showTerm(tb)
            }
        }
    }
    // the keys as the pointer comes in, and the light while they are here
    HoverFocus {
        id: hoverFocus

        when: !!tb.pane && !tb.pane.keysHeld
        onEntered: tb.focusText()
        onHoveredChanged: tb.pane?.crossed(tb, hovered)
    }
    FocusEdge {
        objectName: "editorTextEdge"
        on: term.activeFocus
        tone: Colours.displayCoolant
    }
    Process {
        id: clip

        stdout: StdioCollector {
            onStreamFinished: term.paste(text)
        }
    }
}
