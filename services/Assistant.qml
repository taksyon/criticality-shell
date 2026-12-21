// services/Assistant.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// Claude, for the assistant panel (modules/assistant): two conversations,
// each run through the Claude Code CLI (`claude -p`) with whatever account
// the CLI is signed in to. No API key, and nothing of claude.ai's own.
//
//   chat   Claude with no tools at all: it can't read a file or run a
//          command, and it gets none of the machine's Claude Code set-up
//          (settings, MCP servers, CLAUDE.md, skills)
//   code   Claude Code as it is in a terminal, working in
//          assistant.directory. Whatever it would stop and ask leave for
//          (a command, a write, a file outside the directory) is asked on
//          the panel: `ask` holds the question, respond() answers it.
//
// A message can carry pictures, PDFs and text files (attach, pasteClip):
// they go to Claude as content blocks beside the words. On the code tab a
// file that is none of those is named by its path, for Claude Code to read.
// Each tab has its own model and effort (pickModel, effort), the code tab
// a permission mode (mode), and each keeps its past conversations
// (archive, resume). dictate() records the microphone and has a speech
// recogniser (assistant.dictation: whisper.cpp) write it out.
//
// The code tab can have ultracode on (setUltracode): Claude may then run
// workflows of many subagents (the CLI's Workflow tool) at any effort. It
// is a setting of the CLI's, given each turn as --settings
// {"ultracode":true} and changed in a turn under way by an
// apply_flag_settings control request; checkUltracode() asks the CLI
// (get_settings, no model call) whether it can be had at all.
//
// A reply that finishes while nobody is looking at its tab is `unseen`
// until the plate is opened on it (the plate clears it): the frame and the
// bay's key light orange for it. Not kept past the shell.
//
// Such a reply is also a desktop notification (assistant.notify), and so
// is leave asked on a tab that isn't in view: one a tab, a newer one
// taking the place of the one up. Clicked, it brings the plate out on the
// tab with the reply in view (pointTo); the reply seen another way, or the
// leave given, takes it back. It is posted with notify-send, which waits
// on it (--wait) and is gone once it is closed: SIGTERM leaves the
// notification up for a newer one to replace (-r), SIGINT closes it.
//
// Each channel keeps the agents Claude has set going in the conversation
// (`agents`: the Agent tool and workflows), from the stream's system
// task_* events. An agent sent to the background outlives the turn's
// result: the CLI stays up for it (`lingering`) and, once it is done,
// begins a turn of its own to hand its report to Claude, which the
// channel takes as a turn like any other. Its stdin is kept open till
// then (`held`), so leave the agents ask for can still be given, and is
// shut once a result comes with nothing left in the background.
//
// A turn is one process: started with the conversation's session id
// (--resume), handed the message on stdin, and gone once its result is in.
// So nothing idles between turns, and a conversation outlasts the shell.
//
// The stream is one JSON object a line (--output-format stream-json):
//   system/init         the session id
//   stream_event        the reply as it is written (text deltas)
//   assistant           each finished block: text, or a tool being used
//   system/task_*       an agent: started, progress, updated, notification
//   user                a tool's result
//   control_request     can_use_tool: leave is asked (--permission-prompt-tool
//                       stdio); answered with a control_response on stdin
//   rate_limit_event    how much of the plan's allowance is used
//   result              the turn is over
Singleton {
    id: root

    readonly property string command: Config.assistant.command || "claude"
    readonly property string home: Quickshell.env("HOME") ?? ""
    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || home + "/.local/state") + "/criticality"

    // the CLI: looked for when the panel first opens (check)
    property bool checked: false
    property bool installed: true
    property bool signedIn: true
    // "max", "pro", ... as the CLI names the plan
    property string plan: ""
    // the plan's allowance in use, 0..1; -1 not known yet
    property real used5h: -1
    property real used7d: -1

    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || home + "/.cache") + "/criticality/assistant"

    // the clipboard held words, not a picture or files: paste them as usual
    signal pasteText
    // what was dictated, to go in where the cursor is
    signal dictated(string text)
    // "", "rec" (the microphone is open) or "work" (being written out)
    property string dictating: ""
    // a word about the last dictation that came to nothing
    property string dictationNote: ""

    readonly property var models: ["", "fable", "opus", "sonnet", "haiku"]
    readonly property var efforts: ["", "low", "medium", "high", "xhigh", "max"]
    // the code tab's permission modes, as the plate names them, and the CLI's
    readonly property var modes: ({
            manual: "manual",
            auto: "auto",
            edits: "acceptEdits",
            plan: "plan"
        })
    // what a slash command can be until the CLI has said what it has
    readonly property var stockCommands: ["compact", "context", "cost", "init", "review", "security-review"]

    function expand(path: string): string {
        return path === "~" ? home : path.startsWith("~/") ? home + path.slice(1) : path;
    }

    readonly property Channel chat: chatChannel
    readonly property Channel code: codeChannel
    readonly property bool busy: chat.busy || code.busy
    readonly property bool asking: chat.ask !== null || code.ask !== null
    // a reply finished that has not been looked at yet
    readonly property bool unseen: chat.unseen || code.unseen
    // agents at work on either tab
    readonly property int agentsRunning: chat.agentsRunning + code.agentsRunning
    // a tab whose CLI is still up after the reply, for work in the
    // background (agents, a command); it takes no message till that is done
    readonly property bool lingering: chat.lingering || code.lingering
    // the tab that wants looking at: one asking leave, then one with a
    // reply not yet read; "" for neither
    readonly property string wanted: code.ask !== null ? "code" : chat.ask !== null ? "chat" : chat.unseen ? "chat" : code.unseen ? "code" : ""
    // ultracode can be had on the code tab with the model it has now, as
    // the CLI said when asked (checkUltracode): -1 not known, 0 no, 1 yes
    readonly property int ultracodeAvailable: ultracodeAskedFor === codeChannel.model ? ultracodeSaid : -1
    // what the CLI last said, and for which model
    property int ultracodeSaid: -1
    property string ultracodeAskedFor: ""
    // the model being asked about, and another ask waiting on that one
    property string ultracodeProbing: ""
    property bool ultracodeAgain: false

    function channel(key: string): Channel {
        return key === "code" ? codeChannel : chatChannel;
    }

    // The plate that is out, for the shell coming back after a restart (an
    // update, a crash) to put it out again as it was: {screen, tab, locked,
    // engaged}, in $XDG_RUNTIME_DIR, so only for this session.
    property var plateOut: null

    function plateKept(): var {
        try {
            const j = JSON.parse(plateFile.text());
            return j && j.screen ? j : null;
        } catch (err) {
            return null;
        }
    }
    function keepPlate(o: var): void {
        plateOut = o;
        plateFile.setText(JSON.stringify(o));
    }
    function dropPlate(screen: string): void {
        // (not another screen's, nor one kept that is yet to be put back)
        if (!plateOut || plateOut.screen !== screen)
            return;
        plateOut = null;
        plateFile.setText("{}");
    }

    FileView {
        id: plateFile

        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/criticality-assistant-plate"
        blockLoading: true
        printErrors: false
    }

    // the plates out with a tab's conversation showing: [{plate, tab}]
    // (a tab in view gets no notification)
    property var lookers: []

    function look(plate: var, tab: string): void {
        const rest = lookers.filter(l => l.plate !== plate);
        lookers = tab === "" ? rest : rest.concat([
            {
                plate: plate,
                tab: tab
            }
        ]);
    }

    // a notification was clicked: the plate out on that tab is to show
    // this row of its conversation (-1 for none)
    signal pointTo(string key, int row)

    // a reply as a notification's body: plain words, not Markdown, about
    // 200 characters of its start, with what notification markup (< &) and
    // notify-send (\) would take as their own spelt out
    function noticeText(md: string): string {
        let t = String(md ?? "").replace(/```[^\n]*\n?/g, "").replace(/`([^`\n]*)`/g, "$1").replace(/!?\[([^\]]*)\]\([^)]*\)/g, "$1").replace(/^[ \t]*(#{1,6}|>|[-*+]|\d+[.)])[ \t]+/gm, "").replace(/(\*\*|__|~~|\*)(\S(?:[^\n]*?\S)?)\1/g, "$2").replace(/\s+/g, " ").trim();
        if (t.length > 200) {
            const cut = t.slice(0, 200);
            const space = cut.lastIndexOf(" ");
            t = (space > 140 ? cut.slice(0, space) : cut).replace(/[\s.,;:]+$/, "") + "…";
        }
        return t.replace(/\\/g, "\\\\").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }

    function check(): void {
        if (!auth.running)
            auth.running = true;
    }

    // ask the CLI whether ultracode can be had (dynamic workflows on, and
    // a model that has it): a control request with no message, so no turn
    // and nothing spent. Once for each model the code tab has; asked again
    // after one that got no answer.
    function checkUltracode(): void {
        const m = codeChannel.model;
        if (ultracodeAvailable >= 0)
            return;
        // (one at a time: asked again once that one is done)
        if (ultraProbe.running) {
            if (ultracodeProbing !== m)
                ultracodeAgain = true;
            return;
        }
        ultracodeProbing = m;
        let args = [root.command, "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose"];
        if (m !== "")
            args = args.concat(["--model", m]);
        ultraProbe.command = ["sh", "-c", 'mkdir -p "$0" && cd "$0" || exit 126; command -v "$1" >/dev/null 2>&1 || exit 127; exec "$@"', codeChannel.directory].concat(args);
        ultraProbe.stdinEnabled = true;
        ultraProbe.running = true;
        ultraGiveUp.restart();
    }

    Process {
        id: ultraProbe

        onStarted: write(JSON.stringify({
            type: "control_request",
            request_id: "ultra-check",
            request: {
                subtype: "get_settings"
            }
        }) + "\n")
        stdout: SplitParser {
            onRead: line => {
                let m;
                try {
                    m = JSON.parse(line);
                } catch (err) {
                    return;
                }
                if (m.type !== "control_response" || m.response?.request_id !== "ultra-check")
                    return;
                const applied = m.response?.response?.applied;
                if (applied && applied.ultracodeAvailable !== undefined) {
                    root.ultracodeSaid = applied.ultracodeAvailable ? 1 : 0;
                    root.ultracodeAskedFor = root.ultracodeProbing;
                }
                // stdin shut: the CLI leaves
                ultraProbe.stdinEnabled = false;
            }
        }
        onExited: {
            ultraGiveUp.stop();
            // the model changed while it was being asked about
            if (root.ultracodeAgain) {
                root.ultracodeAgain = false;
                Qt.callLater(root.checkUltracode);
            }
        }
    }

    Timer {
        id: ultraGiveUp

        interval: 20000
        onTriggered: if (ultraProbe.running)
            ultraProbe.running = false
    }

    // what a tool is being used on, in a line
    function summary(tool: string, input: var): string {
        const i = input ?? {};
        const said = i.command ?? i.plan ?? i.file_path ?? i.notebook_path ?? i.pattern ?? i.url ?? i.query ?? i.description ?? i.prompt ?? i.skill;
        if (said !== undefined)
            return String(said);
        const raw = JSON.stringify(i);
        return raw === "{}" ? "" : raw;
    }

    Process {
        id: auth

        command: ["sh", "-c", 'command -v "$1" >/dev/null 2>&1 || exit 127; exec "$1" auth status', "sh", root.command]
        stdout: StdioCollector {
            id: authSaid
        }
        onExited: code => {
            root.checked = true;
            root.installed = code !== 127;
            let j = null;
            try {
                j = JSON.parse(authSaid.text);
            } catch (err) {}
            // (an older CLI with no `auth status`: taken as signed in, and
            // the first turn says otherwise)
            root.signedIn = root.installed && (j ? !!j.loggedIn : code === 0);
            root.plan = String(j?.subscriptionType ?? "");
        }
    }

    // services/assistant-attach.sh reads a file to attach, and the clipboard
    readonly property string attachScript: Quickshell.shellDir + "/services/assistant-attach.sh"

    // ---- dictation ----

    // start, or stop and write out what was said
    function dictate(): void {
        if (dictating === "rec") {
            recorder.stopping = true;
            recorder.running = false;
        } else if (dictating === "") {
            dictationNote = "";
            recorder.command = ["sh", "-c", 'mkdir -p "$1" && exec parecord --rate=16000 --channels=1 --format=s16le --file-format=wav "$1/dictation.wav"', "sh", cacheDir];
            recorder.stopping = false;
            recorder.running = true;
            dictating = "rec";
        }
    }

    Process {
        id: recorder

        property bool stopping: false

        onExited: {
            if (root.dictating !== "rec")
                return;
            // it left by itself: no sound server, no microphone
            if (!stopping) {
                root.dictating = "";
                root.dictationNote = "THE MICROPHONE WOULD NOT OPEN";
                return;
            }
            const cmd = Array.from(Config.assistant.dictation ?? []).map(a => root.expand(String(a)));
            if (cmd.length === 0) {
                root.dictating = "";
                return;
            }
            root.dictating = "work";
            writer.command = ["sh", "-c", 'command -v "$1" >/dev/null 2>&1 || exit 127; exec "$@"', "sh"].concat(cmd, [root.cacheDir + "/dictation.wav"]);
            writer.running = true;
        }
    }

    Process {
        id: writer

        stdout: StdioCollector {
            id: writerSaid
        }
        stderr: StdioCollector {
            id: writerErr
        }
        onExited: code => {
            root.dictating = "";
            Quickshell.execDetached(["rm", "-f", "--", root.cacheDir + "/dictation.wav"]);
            // (whisper marks silence and noises in brackets)
            const text = writerSaid.text.replace(/\[[^\]]*\]|\([^)]*\)/g, " ").replace(/\s+/g, " ").trim();
            if (code === 0 && text !== "") {
                root.dictated(text);
            } else {
                root.dictationNote = code === 127 ? "NO SPEECH RECOGNISER: " + (Config.assistant.dictation?.[0] ?? "") : code !== 0 ? "DICTATION FAILED" : "NOTHING HEARD";
                if (code !== 0)
                    Logger.warn("assistant", `dictation: exit ${code}: ${writerErr.text.trim().split("\n").pop()}`);
            }
        }
    }

    component Channel: Scope {
        id: ch

        required property string key
        readonly property bool tools: key === "code"
        // what has been said: {role, body, tag, outcome, ref}
        //   role   you | claude | tool | note
        //   tag    a tool's name
        //   outcome  a tool's: run | ok | err | denied
        //   ref    a tool use's id
        readonly property ListModel log: ListModel {}
        property string session: ""
        // where the session was made: it can only be resumed from there
        property string sessionDir: ""
        property bool busy: false
        // leave being asked: {id, tool, input, summary}, or null
        property var ask: null
        // tools given leave for the rest of the conversation
        property var always: []
        // in a word, for the panel's status line
        property string status: ""
        // the reply being written: its row in the log, and what has come
        property int live: -1
        property string pending: ""
        // blocks of this turn already on the log, so one isn't put twice
        property var written: []
        property bool stopped: false
        property string errors: ""
        // a reply finished and nobody has looked at it yet (the plate on
        // this tab clears it)
        property bool unseen: false
        // where this turn's rows begin in the log, and whether it failed
        property int turnStart: 0
        property bool failed: false
        // the plate is out on this tab with the conversation showing
        readonly property bool inView: root.lookers.some(l => l.tab === key)
        // the desktop notification up for this tab: what it is about (""
        // none, "reply" or "ask") and the notify-send waiting on it
        property string noticeOf: ""
        property var noticeProc: null
        // to be posted once the plate has had its look (noticeLater)
        property bool dueReply: false
        property bool dueAsk: false
        readonly property bool notifies: Config.assistant.notify
        // the agents set going in this conversation (not kept past the
        // shell): {id, ref, kind, type, description, background, depth,
        //   status, started, ended, took, tokens, tools, last, doing,
        //   model, summary}
        //   id      the CLI's task id ("" until it has said)
        //   ref     the Agent tool use's id
        //   kind    agent | workflow
        //   status  run | done | failed | stopped | ended (the CLI left
        //           without a word on it)
        //   started, ended  epoch ms; took ms, as the CLI counts (-1 not said)
        //   tokens, tools   -1 until the CLI says
        //   last    the last tool it used; doing  what that was for
        property var agents: []
        readonly property int agentsRunning: agents.filter(a => a.status === "run").length
        // what the CLI has at work in the background, as it last said
        // (agents, workflows, commands): [{id, type}]; one process's
        property var background: []
        // stdin kept open after the reply, for the background's sake (or
        // for messages sent on that the CLI has yet to take up)
        property bool held: false
        // sent while the CLI was up (a turn under way, or agents at work
        // after it), and not taken up yet: [{id, shown, said, line}]. The
        // CLI takes one up between two tool calls of the turn, or in a turn
        // of its own after it, and says so (--replay-user-messages): then
        // it goes on the log
        property var queue: []
        // sent while the CLI was leaving (stdin shut): for the next one
        property var later: []
        // the turn is over but the CLI is still up for work in the
        // background, whose reports it brings back in a turn of its own
        // (not the moment it takes to leave after an ordinary reply)
        readonly property bool lingering: !busy && proc.running && (held || agentsRunning > 0)

        readonly property string directory: tools ? root.expand(String(Config.assistant.directory || "~")) : root.stateDir + "/assistant"
        // picked on the plate; "" leaves it to the config, then to the CLI
        property string pickModel: ""
        property string effort: ""
        readonly property string model: pickModel || String((tools ? Config.assistant.codeModel : Config.assistant.model) || "")
        // manual | auto | edits | plan (the code tab's)
        property string mode: "manual"
        // the code tab's: Claude may run workflows of many subagents
        property bool ultracode: false
        // slash commands, as the CLI named them at the last turn
        property var commands: []
        // waiting to go with the next message:
        // {name, path, kind: image | pdf | text | path, media, data, temp}
        property var attachments: []
        property var reading: []
        // conversations put away: {title, at, session, dir, log}
        property var archive: []

        function setMode(m: string): void {
            if (!(m in root.modes))
                return;
            mode = m;
            // a turn under way changes over at once
            if (busy)
                proc.say({
                    type: "control_request",
                    request_id: "mode-" + Date.now(),
                    request: {
                        subtype: "set_permission_mode",
                        mode: root.modes[m]
                    }
                });
            root.save();
        }

        function setUltracode(on: bool): void {
            if (!tools)
                return;
            ultracode = on;
            // (stdin open: a turn under way, or one the CLI may yet begin)
            if (proc.running)
                proc.say({
                    type: "control_request",
                    request_id: "ultra-" + Date.now(),
                    request: {
                        subtype: "apply_flag_settings",
                        settings: {
                            ultracode: on
                        }
                    }
                });
            root.save();
        }

        // ---- the desktop notification ----

        onUnseenChanged: if (!unseen && noticeOf === "reply")
            withdraw()
        onAskChanged: {
            if (ask !== null)
                noticeSoon(false);
            else if (noticeOf === "ask")
                withdraw();
        }
        onInViewChanged: if (inView && noticeOf === "ask")
            withdraw()
        onNotifiesChanged: if (!notifies)
            withdraw()

        // a reply finished, or leave asked: looked at once the plate has
        // had its chance to see it (it clears `unseen` a moment after)
        function noticeSoon(reply: bool): void {
            if (reply)
                dueReply = true;
            else
                dueAsk = true;
            noticeLater.restart();
        }

        // the row a notification about this turn's reply points to: its
        // last words from Claude, or the note it failed with
        function replyRow(): int {
            let any = -1;
            for (let i = log.count - 1; i >= Math.max(0, turnStart); i--) {
                const r = log.get(i);
                if (failed ? r.role === "note" : r.role === "claude" && r.body.trim() !== "")
                    return i;
                if (any < 0 && r.role !== "tool")
                    any = i;
            }
            return any;
        }

        // post one, in place of the one up for this tab
        function post(kind: string): void {
            const name = tools ? "Claude Code" : "Claude";
            let summary, body, icon, label;
            let row = -1;
            if (kind === "ask") {
                summary = name + " asks leave";
                body = ask.tool + (ask.summary !== "" ? ": " + ask.summary : "");
                icon = "dialog-question";
                label = "Answer it";
            } else {
                row = replyRow();
                summary = failed ? name + ": the reply failed" : name + " replied";
                body = row >= 0 ? log.get(row).body : failed ? "No reply came." : "";
                icon = failed ? "dialog-error" : "mail-message-new";
                label = "Show the reply";
            }
            // (a newer one replaces it in place, if its id is known; if not,
            // it is closed)
            const old = noticeProc;
            const over = old ? old.nid : 0;
            if (old) {
                if (over > 0) {
                    old.stale = true;
                    old.signal(15);
                } else {
                    drop(old);
                }
            }
            noticeOf = kind;
            noticeProc = noticeMaker.createObject(ch, {
                row: row,
                command: ["notify-send", "-a", "Criticality", "-i", icon, "-A", "default=" + label, "-p", "--wait"].concat(over > 0 ? ["-r", String(over)] : [], ["--", summary, root.noticeText(body)])
            });
        }

        // take the one up back
        function withdraw(): void {
            const p = noticeProc;
            noticeProc = null;
            noticeOf = "";
            if (p)
                drop(p);
        }

        function drop(p: var): void {
            p.stale = true;
            // (closed once it has said its id)
            if (p.nid > 0)
                shut(p);
            else
                p.dropped = true;
        }

        function shut(p: var): void {
            // out of the shell's own event log too: nothing to keep there
            if (Notifs.serving) {
                const e = Notifs.list.find(x => x.notification?.id === p.nid);
                if (e)
                    Notifs.dismiss(e);
            }
            // (notify-send closes it at SIGINT, and leaves)
            if (p.running)
                p.signal(2);
        }

        readonly property Timer noticeLater: Timer {
            interval: 250
            onTriggered: {
                const reply = ch.dueReply;
                const asked = ch.dueAsk;
                ch.dueReply = false;
                ch.dueAsk = false;
                if (!ch.notifies)
                    return;
                if (ch.ask !== null) {
                    if (asked && !ch.inView)
                        ch.post("ask");
                } else if (reply && ch.unseen && !ch.inView) {
                    ch.post("reply");
                }
            }
        }

        // one notify-send: it prints the notification's id, then "default"
        // if it is clicked, and leaves once the notification is closed
        readonly property Component noticeMaker: Component {
            Process {
                id: np

                // the log row it points to
                property int row: -1
                property int nid: 0
                // replaced, or taken back: what it says is no longer heard
                property bool stale: false
                // taken back before it had said its id
                property bool dropped: false
                // has said its id (0 if no notification server took it)
                property bool said: false

                running: true
                stdout: SplitParser {
                    onRead: line => {
                        const said = line.trim();
                        if (!np.said && /^\d+$/.test(said)) {
                            np.said = true;
                            np.nid = Number(said);
                            if (np.nid <= 0) {
                                // nothing took it (no notification server):
                                // notify-send would wait for good for a
                                // close that never comes
                                np.stale = true;
                                if (ch.noticeProc === np) {
                                    ch.noticeProc = null;
                                    ch.noticeOf = "";
                                }
                                np.signal(15);
                            } else if (np.dropped) {
                                ch.shut(np);
                            }
                        } else if (said === "default" && !np.stale) {
                            ShellState.assistantRequested(false, ch.key);
                            root.pointTo(ch.key, np.row);
                        }
                    }
                }
                onExited: {
                    if (ch.noticeProc === np) {
                        ch.noticeProc = null;
                        ch.noticeOf = "";
                    }
                    // (what it printed last may be read after this)
                    np.destroy(2000);
                }
            }
        }

        // ---- agents ----

        // an agent's row, found by task id or tool use id; made if `make`
        function track(id: string, ref: string, patch: var, make: bool): void {
            // by task id; by the tool use only a row with no task id yet
            // (another task naming the same tool use is a row of its own)
            let i = id !== "" ? agents.findIndex(a => a.id === id) : -1;
            if (i < 0 && ref !== "")
                i = agents.findIndex(a => a.ref === ref && (a.id === "" || id === ""));
            if (i < 0 && !make)
                return;
            const list = agents.slice();
            const known = {};
            if (id !== "")
                known.id = id;
            if (ref !== "")
                known.ref = ref;
            if (i < 0)
                list.push(Object.assign({
                    id: "",
                    ref: "",
                    kind: "agent",
                    type: "",
                    description: "",
                    background: false,
                    depth: 1,
                    status: "run",
                    started: Date.now(),
                    ended: 0,
                    took: -1,
                    tokens: -1,
                    tools: -1,
                    last: "",
                    doing: "",
                    model: "",
                    summary: ""
                }, patch, known));
            else
                list[i] = Object.assign({}, list[i], patch, known);
            agents = list.slice(-60);
        }

        // what the CLI calls an agent's state, in the panel's words
        function agentState(s: var): string {
            switch (String(s ?? "")) {
            case "completed":
                return "done";
            case "failed":
                return "failed";
            case "stopped":
            case "killed":
                return "stopped";
            case "running":
            case "pending":
                return "run";
            }
            return "";
        }

        // the usage the CLI reports with progress and at the end
        function usage(u: var, into: var): var {
            if (u?.total_tokens !== undefined)
                into.tokens = Number(u.total_tokens);
            if (u?.tool_uses !== undefined)
                into.tools = Number(u.tool_uses);
            if (u?.duration_ms !== undefined)
                into.took = Number(u.duration_ms);
            return into;
        }

        function task(m: var): void {
            const id = String(m.task_id ?? "");
            switch (m.subtype) {
            case "task_started":
                {
                    // (a subagent's own commands, and the CLI's housekeeping,
                    // are not agents)
                    const kind = m.task_type === "local_workflow" ? "workflow" : m.task_type === "local_agent" ? "agent" : "";
                    if (kind === "" || id === "" || m.owned_by_subagent || m.skip_transcript || m.ambient)
                        return;
                    track(id, String(m.tool_use_id ?? ""), {
                        kind: kind,
                        type: String(m.workflow_name ?? m.subagent_type ?? ""),
                        description: String(m.description ?? ""),
                        background: !!m.is_backgrounded,
                        depth: Number(m.spawn_depth ?? 1),
                        status: "run"
                    }, true);
                }
                break;
            case "task_progress":
                {
                    const p = usage(m.usage, {});
                    if (m.last_tool_name)
                        p.last = String(m.last_tool_name);
                    if (m.description)
                        p.doing = String(m.description).replace(/^Running /, "");
                    track(id, "", p, false);
                }
                break;
            case "task_updated":
                {
                    const p = {};
                    const s = agentState(m.patch?.status);
                    if (s !== "")
                        p.status = s;
                    if (m.patch?.end_time)
                        p.ended = Number(m.patch.end_time);
                    if (m.patch?.is_backgrounded !== undefined)
                        p.background = !!m.patch.is_backgrounded;
                    track(id, "", p, false);
                }
                break;
            case "task_notification":
                {
                    const p = usage(m.usage, {});
                    const s = agentState(m.status);
                    if (s !== "")
                        p.status = s;
                    if (m.summary)
                        p.summary = String(m.summary);
                    const a = agents.find(x => x.id === id);
                    if (a && !a.ended)
                        p.ended = Date.now();
                    track(id, "", p, false);
                }
                break;
            case "background_tasks_changed":
                {
                    // the whole set, each time
                    const all = Array.isArray(m.tasks) ? m.tasks : [];
                    background = all.map(t => ({
                                id: String(t.task_id ?? ""),
                                type: String(t.task_type ?? "")
                            }));
                    // when the background ones began, by the CLI's clock
                    for (const t of all)
                        if (t.start_time)
                            track(String(t.task_id ?? ""), "", {
                                started: Number(t.start_time),
                                background: true
                            }, false);
                    // all done after the reply: the CLI begins a turn for
                    // their reports straight away; if it doesn't, let it go
                    if (all.length === 0 && held && !busy)
                        settle.restart();
                }
                break;
            }
        }

        // the CLI gone: whatever it had not reported on is over too
        function orphan(): void {
            if (agentsRunning === 0)
                return;
            agents = agents.map(a => a.status !== "run" ? a : Object.assign({}, a, {
                    status: stopped ? "stopped" : "ended",
                    ended: Date.now()
                }));
        }

        // ---- attachments ----

        function attach(path: string, temp = false): void {
            if (path === "" || attachments.some(a => a.path === path) || reading.some(r => r.path === path))
                return;
            reading = reading.concat([{
                    path: path,
                    temp: temp
                }]);
            readNext();
        }

        function readNext(): void {
            if (reader.running || reading.length === 0)
                return;
            reader.command = ["sh", root.attachScript, "read", reading[0].path, key];
            reader.running = true;
        }

        function detach(i: int): void {
            const a = attachments[i];
            if (a?.temp)
                Quickshell.execDetached(["rm", "-f", "--", a.path]);
            attachments = attachments.filter((_, n) => n !== i);
        }

        // a picture or files off the clipboard; words are left to the plate
        function pasteClip(): void {
            if (!clip.running)
                clip.running = true;
        }

        readonly property Process reader: Process {
            stdout: StdioCollector {
                id: readSaid
            }
            onExited: {
                const job = ch.reading[0];
                ch.reading = ch.reading.slice(1);
                const out = readSaid.text;
                const nl = out.indexOf("\n");
                const head = (nl < 0 ? out : out.slice(0, nl)).split(" ");
                const data = nl < 0 ? "" : out.slice(nl + 1);
                const name = job.path.split("/").pop();
                if (head[0] === "B")
                    ch.attachments = ch.attachments.concat([{
                            name: name,
                            path: job.path,
                            kind: head[1] === "application/pdf" ? "pdf" : "image",
                            media: head[1],
                            data: data.trim(),
                            temp: job.temp
                        }]);
                else if (head[0] === "T")
                    ch.attachments = ch.attachments.concat([{
                            name: name,
                            path: job.path,
                            kind: "text",
                            data: data,
                            temp: job.temp
                        }]);
                else if (head[0] === "P")
                    ch.attachments = ch.attachments.concat([{
                            name: name,
                            path: job.path,
                            kind: "path",
                            temp: false
                        }]);
                else
                    ch.add("note", name + ": " + (head.slice(1).join(" ") || "could not be read"));
                ch.readNext();
            }
        }

        readonly property Process clip: Process {
            command: ["sh", root.attachScript, "clip", root.cacheDir]
            stdout: StdioCollector {
                id: clipSaid
            }
            onExited: {
                let any = false;
                for (const line of clipSaid.text.split("\n")) {
                    if (line.startsWith("I ")) {
                        ch.attach(line.slice(2), true);
                        any = true;
                    } else if (line.startsWith("F ")) {
                        ch.attach(line.slice(2));
                        any = true;
                    }
                }
                if (!any)
                    root.pasteText();
            }
        }

        // ---- past conversations ----

        function shelve(): void {
            let title = "";
            for (let i = 0; i < log.count && title === ""; i++)
                if (log.get(i).role === "you")
                    title = log.get(i).body.split("\n")[0].slice(0, 120);
            if (title === "")
                return;
            archive = [{
                    title: title,
                    at: Date.now(),
                    session: session,
                    dir: sessionDir,
                    log: dump().log
                }].concat(archive).slice(0, 40);
        }

        // take one back out: what is on the plate is put away in its place
        function resume(i: int): void {
            const old = archive[i];
            if (!old || busy)
                return;
            archive = archive.filter((_, n) => n !== i);
            shelve();
            clear();
            restore(old);
            root.save();
        }

        function forget(i: int): void {
            archive = archive.filter((_, n) => n !== i);
            root.save();
        }

        function add(role: string, body: string, tag = "", outcome = "", ref = ""): int {
            log.append({
                role: role,
                body: body,
                tag: tag,
                outcome: outcome,
                ref: ref
            });
            return log.count - 1;
        }

        // a message as the CLI reads it: the pictures and papers first,
        // then the words. The id comes back when the CLI takes it up.
        function make(said: string, sent: var): var {
            const content = [];
            const paths = [];
            for (const a of sent) {
                if (a.kind === "image")
                    content.push({
                        type: "image",
                        source: {
                            type: "base64",
                            media_type: a.media,
                            data: a.data
                        }
                    });
                else if (a.kind === "pdf")
                    content.push({
                        type: "document",
                        source: {
                            type: "base64",
                            media_type: a.media,
                            data: a.data
                        }
                    });
                else if (a.kind === "text")
                    content.push({
                        type: "text",
                        text: "File " + a.name + ":\n```\n" + a.data + "\n```"
                    });
                else
                    paths.push(a.path);
                if (a.temp)
                    Quickshell.execDetached(["rm", "-f", "--", a.path]);
            }
            const words = said + (paths.length > 0 ? (said === "" ? "" : "\n\n") + "Attached files:\n" + paths.map(f => "- " + f).join("\n") : "");
            if (words !== "")
                content.push({
                    type: "text",
                    text: words
                });
            const id = "xxxxxxxx-xxxx-4xxx-8xxx-xxxxxxxxxxxx".replace(/x/g, () => Math.floor(Math.random() * 16).toString(16));
            return {
                id: id,
                said: said,
                shown: said + (sent.length > 0 ? (said === "" ? "" : "\n") + "⎘ " + sent.map(a => a.name).join(", ") : ""),
                line: JSON.stringify({
                    type: "user",
                    uuid: id,
                    message: {
                        role: "user",
                        content: content
                    }
                })
            };
        }

        // a CLI started on the first of these; the rest wait on its stdin
        function launch(entries: var): void {
            add("you", entries[0].shown);
            begin("STARTING");
            if (session !== "" && sessionDir !== directory)
                session = "";
            let args = [root.command, "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--replay-user-messages"];
            if (session !== "")
                args = args.concat(["--resume", session]);
            if (model !== "")
                args = args.concat(["--model", model]);
            if (effort !== "")
                args = args.concat(["--effort", effort]);
            if (tools)
                args = args.concat(["--permission-mode", root.modes[mode] ?? "manual", "--permission-prompt-tool", "stdio", "--disallowedTools", "AskUserQuestion,EnterWorktree,ExitWorktree", "--append-system-prompt", "Your replies are shown in a narrow side panel of the user's desktop shell, not a terminal: keep them short, and keep lines of code and tables narrow."]);
            // (a settings layer over the user's own, for this process)
            if (tools && ultracode)
                args = args.concat(["--settings", JSON.stringify({
                        ultracode: true
                    })]);
            if (!tools)
                args = args.concat(["--tools", "", "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands", "--system-prompt", "You are Claude, made by Anthropic, answering in a narrow side panel of the user's Linux desktop shell. You have no tools here: you cannot read files, run commands or browse. Keep answers short and to the point, in Markdown, with lines of code kept narrow."]);
            queue = entries.slice(1);
            proc.message = entries.map(e => e.line).join("\n");
            proc.command = ["sh", "-c", 'mkdir -p "$0" && cd "$0" || exit 126; command -v "$1" >/dev/null 2>&1 || exit 127; exec "$@"', directory].concat(args);
            // (a new process: nothing in its background yet)
            background = [];
            held = false;
            proc.stdinEnabled = true;
            proc.running = true;
        }

        // With the CLI up (a turn under way, or agents at work after it)
        // the message goes to it at once and waits there: see `queue`.
        function send(text: string): bool {
            const said = text.trim();
            const sent = attachments;
            if ((said === "" && sent.length === 0) || reading.length > 0)
                return false;
            const e = make(said, sent);
            attachments = [];
            if (!proc.running) {
                launch([e]);
            } else if (!proc.stdinEnabled) {
                // (leaving after its reply: the next one has it)
                later = later.concat([e]);
            } else {
                queue = queue.concat([e]);
                proc.write(e.line + "\n");
                // after the turn, it begins one
                if (!busy)
                    begin("STARTING", true);
            }
            return true;
        }

        // the CLI has taken a queued message up: here it goes on the log
        function taken(id: string): void {
            const e = queue.find(q => q.id === id);
            if (!e)
                return;
            queue = queue.filter(q => q !== e);
            endLive();
            add("you", e.shown);
        }

        // queued, and now never to be read (stopped, or the CLI gone):
        // the words are kept on the log, to send again
        function unsent(): void {
            const lost = queue.concat(later);
            queue = [];
            later = [];
            for (const e of lost)
                add("note", "not sent: " + e.shown);
        }

        // a turn under way: sent, or begun by the CLI itself (`own`: the
        // reply before it may not have been read yet, and an agent still
        // at work may be waiting for leave)
        function begin(word: string, own = false): void {
            settle.stop();
            busy = true;
            stopped = false;
            if (!own) {
                unseen = false;
                ask = null;
            }
            turnStart = log.count;
            failed = false;
            status = ask !== null ? "WAITING FOR LEAVE" : word;
            live = -1;
            pending = "";
            written = [];
            errors = "";
        }

        // the reply so far, onto its row
        function flush(): void {
            if (live >= 0 && live < log.count && pending !== log.get(live).body)
                log.setProperty(live, "body", pending);
        }

        function endLive(): void {
            flush();
            flusher.stop();
            if (live >= 0)
                written = written.concat([pending]);
            live = -1;
            pending = "";
        }

        function take(line: string): void {
            let m;
            try {
                m = JSON.parse(line);
            } catch (err) {
                return;
            }
            switch (m.type) {
            case "system":
                if (m.subtype === "init") {
                    // a turn the CLI begins by itself, after the reply: an
                    // agent in the background is done, and its report goes
                    // to Claude
                    if (!busy && proc.running)
                        begin("THINKING", true);
                    session = String(m.session_id ?? session);
                    sessionDir = directory;
                    if (Array.isArray(m.slash_commands) && m.slash_commands.length > 0)
                        commands = m.slash_commands.map(c => String(c)).sort();
                    if (ask === null)
                        status = "THINKING";
                } else if (String(m.subtype ?? "").startsWith("task_") || m.subtype === "background_tasks_changed") {
                    task(m);
                }
                break;
            case "stream_event":
                // (a subagent's own words aren't the reply)
                if (!m.parent_tool_use_id)
                    stream(m.event ?? {});
                break;
            case "assistant":
                if (!m.parent_tool_use_id)
                    for (const b of m.message?.content ?? [])
                        block(b);
                break;
            case "user":
                if (m.isReplay) {
                    taken(String(m.uuid ?? ""));
                    break;
                }
                for (const b of Array.isArray(m.message?.content) ? m.message.content : []) {
                    if (b.type !== "tool_result")
                        continue;
                    mark(String(b.tool_use_id ?? ""), b.is_error ? "err" : "ok");
                    // an Agent tool's own result: what it came to
                    const r = m.tool_use_result;
                    if (!m.parent_tool_use_id && r && typeof r === "object") {
                        const p = {};
                        if (r.resolvedModel)
                            p.model = String(r.resolvedModel);
                        if (r.totalTokens !== undefined)
                            p.tokens = Number(r.totalTokens);
                        if (r.totalToolUseCount !== undefined)
                            p.tools = Number(r.totalToolUseCount);
                        if (r.totalDurationMs !== undefined)
                            p.took = Number(r.totalDurationMs);
                        if (Object.keys(p).length > 0)
                            track("", String(b.tool_use_id ?? ""), p, false);
                    }
                }
                break;
            case "control_request":
                asked(m);
                break;
            case "control_response":
                // ultracode refused in a turn under way
                if (m.response?.subtype === "error" && String(m.response?.request_id ?? "").startsWith("ultra-"))
                    add("note", "ultracode: " + String(m.response.error ?? "refused"));
                break;
            case "rate_limit_event":
                {
                    const w = m.rate_limit_info?.unifiedWindows ?? {};
                    if (w.five_hour?.utilization !== undefined)
                        root.used5h = Number(w.five_hour.utilization);
                    if (w.seven_day?.utilization !== undefined)
                        root.used7d = Number(w.seven_day.utilization);
                }
                break;
            case "result":
                endLive();
                if (m.is_error && !stopped) {
                    add("note", String(m.result ?? m.subtype ?? "the turn failed"));
                    failed = true;
                }
                finish();
                break;
            }
        }

        function stream(e: var): void {
            if (e.type === "content_block_start") {
                const kind = e.content_block?.type;
                status = kind === "text" ? "WRITING" : kind === "tool_use" ? "WORKING" : "THINKING";
                if (kind === "text" && live < 0) {
                    pending = "";
                    live = add("claude", "");
                }
            } else if (e.type === "content_block_delta" && e.delta?.type === "text_delta") {
                if (live < 0)
                    live = add("claude", "");
                pending += e.delta.text;
                flusher.start();
            } else if (e.type === "content_block_stop") {
                endLive();
            }
        }

        // a finished block: the whole of a text (what was streamed, made
        // sure of), or a tool going to work
        function block(b: var): void {
            if (b.type === "text") {
                const text = String(b.text ?? "");
                if (live >= 0) {
                    pending = text;
                    flush();
                } else if (text.trim() !== "" && !written.includes(text)) {
                    add("claude", text);
                    written = written.concat([text]);
                }
            } else if (b.type === "tool_use") {
                endLive();
                status = "WORKING";
                add("tool", root.summary(b.name, b.input), String(b.name ?? ""), "run", String(b.id ?? ""));
                // an agent set going (the CLI's system/task_started says
                // the rest; the tool is "Task" to older CLIs)
                if ((b.name === "Agent" || b.name === "Task") && b.id && !agents.some(a => a.ref === String(b.id)))
                    track("", String(b.id), {
                        kind: "agent",
                        type: String(b.input?.subagent_type ?? ""),
                        description: String(b.input?.description ?? ""),
                        background: !!b.input?.run_in_background,
                        model: String(b.input?.model ?? "")
                    }, true);
            }
        }

        function mark(ref: string, outcome: string): void {
            for (let i = log.count - 1; i >= 0; i--) {
                const row = log.get(i);
                if (row.role === "tool" && row.ref === ref) {
                    if (row.outcome === "run")
                        log.setProperty(i, "outcome", outcome);
                    break;
                }
            }
            // an agent that never started (refused, or turned away)
            const a = agents.find(x => x.ref === ref);
            if (a && a.id === "" && a.status === "run")
                track("", ref, {
                    status: outcome === "ok" ? "done" : outcome === "denied" ? "stopped" : "failed",
                    ended: Date.now()
                }, false);
        }

        function asked(m: var): void {
            const req = m.request ?? {};
            if (req.subtype !== "can_use_tool") {
                proc.say({
                    type: "control_response",
                    response: {
                        subtype: "error",
                        request_id: m.request_id,
                        error: "not supported by this panel"
                    }
                });
                return;
            }
            // (stdin already shut: the answer could never get there)
            if (!proc.stdinEnabled) {
                add("note", "leave asked for " + String(req.tool_name ?? "a tool") + " after the reply: it can't be given now");
                return;
            }
            const q = {
                id: String(m.request_id),
                tool: String(req.tool_name ?? ""),
                input: req.input ?? {},
                ref: String(req.tool_use_id ?? ""),
                summary: root.summary(req.tool_name, req.input)
            };
            if (always.includes(q.tool)) {
                answer(q, true);
                return;
            }
            ask = q;
            if (busy)
                status = "WAITING FOR LEAVE";
        }

        function answer(q: var, allow: bool): void {
            proc.say({
                type: "control_response",
                response: {
                    subtype: "success",
                    request_id: q.id,
                    response: allow ? {
                        behavior: "allow",
                        updatedInput: q.input
                    } : {
                        behavior: "deny",
                        message: "The user refused this on the desktop panel."
                    }
                }
            });
            if (!allow)
                mark(q.ref, "denied");
        }

        // leave given or refused; `always`: and for this tool from now on
        function respond(allow: bool, always = false): void {
            const q = ask;
            if (!q)
                return;
            ask = null;
            if (allow && always && !ch.always.includes(q.tool))
                ch.always = ch.always.concat([q.tool]);
            if (busy)
                status = "WORKING";
            answer(q, allow);
        }

        // stop the turn: asked first, then made to. After the turn, with
        // agents (or a command) still at work in the background, it ends
        // them; not a CLI merely leaving after its reply.
        function stop(): void {
            if (lingering) {
                stopped = true;
                settle.stop();
                held = false;
                ask = null;
                add("note", agentsRunning > 0 ? "agents stopped" : "background work stopped");
                proc.running = false;
                return;
            }
            if (!busy)
                return;
            stopped = true;
            ask = null;
            status = "STOPPING";
            if (proc.running) {
                proc.say({
                    type: "control_request",
                    request_id: "stop-" + Date.now(),
                    request: {
                        subtype: "interrupt"
                    }
                });
                kill.restart();
            } else {
                finish();
            }
        }

        function finish(): void {
            kill.stop();
            endLive();
            // a tool still down as running never reported back
            for (let i = log.count - 1; i >= 0 && log.get(i).role !== "you"; i--)
                if (log.get(i).role === "tool" && log.get(i).outcome === "run")
                    log.setProperty(i, "outcome", stopped ? "denied" : "err");
            // done, or failed, it is a reply to read (the plate, if it is
            // open on this tab, clears it at once)
            if (stopped) {
                add("note", "stopped");
            } else {
                unseen = true;
                // (a notification, unless it is seen straight away)
                noticeSoon(true);
            }
            busy = false;
            status = "";
            // stdin shut: the CLI takes that as the end and leaves. Kept
            // open while it has work in the background: leave may yet be
            // asked for it, and the CLI hands its reports to Claude in a
            // turn of its own, whose result shuts it.
            // The same with messages waiting on it: it begins a turn for
            // the next (and if it doesn't, is let go: settle).
            if (stopped && queue.length + later.length > 0) {
                unsent();
                if (proc.running)
                    proc.running = false;
            }
            held = !stopped && proc.running && (background.length > 0 || queue.length > 0);
            if (!held) {
                ask = null;
                proc.stdinEnabled = false;
            } else if (background.length === 0) {
                settle.restart();
            }
            root.save();
        }

        // stdin shut after all, the background done and no turn begun
        function release(): void {
            settle.stop();
            held = false;
            if (!busy) {
                ask = null;
                proc.stdinEnabled = false;
            }
        }

        // a new conversation; the one on the plate is put away (archive)
        function reset(): void {
            shelve();
            clear();
            root.save();
        }

        function clear(): void {
            stopped = true;
            kill.stop();
            if (proc.running)
                proc.running = false;
            log.clear();
            session = "";
            sessionDir = "";
            always = [];
            agents = [];
            background = [];
            held = false;
            queue = [];
            later = [];
            settle.stop();
            unseen = false;
            busy = false;
            ask = null;
            noticeLater.stop();
            dueReply = false;
            dueAsk = false;
            withdraw();
            status = "";
            live = -1;
            pending = "";
        }

        function dump(): var {
            const rows = [];
            for (let i = Math.max(0, log.count - 300); i < log.count; i++) {
                const r = log.get(i);
                rows.push({
                    role: r.role,
                    body: r.body,
                    tag: r.tag,
                    outcome: r.outcome === "run" ? "err" : r.outcome
                });
            }
            return {
                session: session,
                dir: sessionDir,
                log: rows
            };
        }

        function prefs(): var {
            return {
                model: pickModel,
                effort: effort,
                mode: mode,
                ultracode: ultracode
            };
        }

        function restore(j: var): void {
            if (!j)
                return;
            session = String(j.session ?? "");
            sessionDir = String(j.dir ?? "");
            for (const r of Array.isArray(j.log) ? j.log : [])
                add(String(r.role ?? "note"), String(r.body ?? ""), String(r.tag ?? ""), String(r.outcome ?? ""));
        }

        // the reply is put on the panel ten times a second, not at every
        // word: each time, its Markdown is laid out again
        readonly property Timer flusher: Timer {
            interval: 100
            onTriggered: ch.flush()
        }

        // how long the CLI has, after the last of the background is done,
        // to begin the turn that hands Claude the reports
        readonly property Timer settle: Timer {
            interval: 5000
            onTriggered: if (!ch.busy && ch.held)
                ch.release()
        }

        readonly property Timer kill: Timer {
            interval: 2500
            onTriggered: if (proc.running)
                proc.running = false
        }

        readonly property Process proc: Process {
            id: proc

            property string message

            function say(o: var): void {
                if (running && stdinEnabled)
                    write(JSON.stringify(o) + "\n");
            }

            stdinEnabled: true
            stdout: SplitParser {
                onRead: line => ch.take(line)
            }
            stderr: SplitParser {
                onRead: line => ch.errors = (ch.errors + "\n" + line).slice(-600)
            }
            onStarted: write(message + "\n")
            onExited: code => {
                ch.orphan();
                ch.settle.stop();
                ch.held = false;
                ch.background = [];
                // gone after the reply: no leave left to give. What was
                // sent as it left (or it never took up) starts the next.
                if (!ch.busy) {
                    ch.ask = null;
                    const next = ch.queue.concat(ch.later);
                    ch.queue = [];
                    ch.later = [];
                    if (next.length > 0)
                        Qt.callLater(ch.launch, next);
                    return;
                }
                // gone without a result
                if (!ch.stopped)
                    ch.failed = true;
                if (code === 127) {
                    root.installed = false;
                } else if (!ch.stopped) {
                    const why = ch.errors.trim();
                    if (/log ?in|logged in|authenticat|api key/i.test(why))
                        root.signedIn = false;
                    // (a session that can't be resumed: the next turn starts one)
                    if (/no conversation found|session/i.test(why))
                        ch.session = "";
                    ch.add("note", why !== "" ? why.split("\n").pop() : "claude left with code " + code);
                    Logger.warn("assistant", `${ch.key}: exit ${code}: ${why}`);
                }
                ch.finish();
                ch.unsent();
            }
        }
    }

    Channel {
        id: chatChannel

        key: "chat"
    }
    Channel {
        id: codeChannel

        key: "code"
    }

    property bool loaded: false

    function save(): void {
        if (!loaded)
            return;
        const all = c => Object.assign(c.dump(), {
                prefs: c.prefs(),
                archive: c.archive
            });
        store.setText(JSON.stringify({
            chat: all(chatChannel),
            code: all(codeChannel)
        }));
    }

    FileView {
        id: store

        path: root.stateDir + "/assistant.json"
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                const j = JSON.parse(text());
                for (const [c, was] of [[chatChannel, j.chat], [codeChannel, j.code]]) {
                    c.restore(was);
                    c.pickModel = String(was?.prefs?.model ?? "");
                    c.effort = String(was?.prefs?.effort ?? "");
                    if (String(was?.prefs?.mode ?? "") in root.modes)
                        c.mode = was.prefs.mode;
                    c.ultracode = c.tools && was?.prefs?.ultracode === true;
                    c.archive = Array.isArray(was?.archive) ? was.archive : [];
                }
            } catch (err) {}
            root.loaded = true;
        }
        onLoadFailed: root.loaded = true
    }
}
