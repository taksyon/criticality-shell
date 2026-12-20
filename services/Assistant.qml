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
// A turn is one process: started with the conversation's session id
// (--resume), handed the message on stdin, and gone once its result is in.
// So nothing idles between turns, and a conversation outlasts the shell.
//
// The stream is one JSON object a line (--output-format stream-json):
//   system/init         the session id
//   stream_event        the reply as it is written (text deltas)
//   assistant           each finished block: text, or a tool being used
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

    readonly property Channel chat: chatChannel
    readonly property Channel code: codeChannel
    readonly property bool busy: chat.busy || code.busy
    readonly property bool asking: chat.ask !== null || code.ask !== null

    function channel(key: string): Channel {
        return key === "code" ? codeChannel : chatChannel;
    }

    function check(): void {
        if (!auth.running)
            auth.running = true;
    }

    // what a tool is being used on, in a line
    function summary(tool: string, input: var): string {
        const i = input ?? {};
        const said = i.command ?? i.file_path ?? i.notebook_path ?? i.pattern ?? i.url ?? i.query ?? i.description ?? i.prompt ?? i.skill;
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

        readonly property string directory: {
            if (!tools)
                return root.stateDir + "/assistant";
            const d = String(Config.assistant.directory || "");
            return d === "" || d === "~" ? root.home : d.startsWith("~/") ? root.home + d.slice(1) : d;
        }
        readonly property string model: String((tools ? Config.assistant.codeModel : Config.assistant.model) || "")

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

        function send(text: string): bool {
            const said = text.trim();
            if (busy || said === "" || proc.running)
                return false;
            add("you", said);
            busy = true;
            stopped = false;
            status = "STARTING";
            live = -1;
            pending = "";
            written = [];
            errors = "";
            ask = null;
            if (session !== "" && sessionDir !== directory)
                session = "";
            let args = [root.command, "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages"];
            if (session !== "")
                args = args.concat(["--resume", session]);
            if (model !== "")
                args = args.concat(["--model", model]);
            if (tools)
                args = args.concat(["--permission-prompt-tool", "stdio", "--disallowedTools", "AskUserQuestion,EnterPlanMode,ExitPlanMode,EnterWorktree,ExitWorktree", "--append-system-prompt", "Your replies are shown in a narrow side panel of the user's desktop shell, not a terminal: keep them short, and keep lines of code and tables narrow."]);
            else
                args = args.concat(["--tools", "", "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands", "--system-prompt", "You are Claude, made by Anthropic, answering in a narrow side panel of the user's Linux desktop shell. You have no tools here: you cannot read files, run commands or browse. Keep answers short and to the point, in Markdown, with lines of code kept narrow."]);
            proc.message = JSON.stringify({
                type: "user",
                message: {
                    role: "user",
                    content: said
                }
            });
            proc.command = ["sh", "-c", 'mkdir -p "$0" && cd "$0" || exit 126; command -v "$1" >/dev/null 2>&1 || exit 127; exec "$@"', directory].concat(args);
            proc.stdinEnabled = true;
            proc.running = true;
            return true;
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
                    session = String(m.session_id ?? session);
                    sessionDir = directory;
                    status = "THINKING";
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
                for (const b of Array.isArray(m.message?.content) ? m.message.content : [])
                    if (b.type === "tool_result")
                        mark(String(b.tool_use_id ?? ""), b.is_error ? "err" : "ok");
                break;
            case "control_request":
                asked(m);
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
                if (m.is_error && !stopped)
                    add("note", String(m.result ?? m.subtype ?? "the turn failed"));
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
            }
        }

        function mark(ref: string, outcome: string): void {
            for (let i = log.count - 1; i >= 0; i--) {
                const row = log.get(i);
                if (row.role === "tool" && row.ref === ref) {
                    if (row.outcome === "run")
                        log.setProperty(i, "outcome", outcome);
                    return;
                }
            }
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
            status = "WORKING";
            answer(q, allow);
        }

        // stop the turn: asked first, then made to
        function stop(): void {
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
            if (stopped)
                add("note", "stopped");
            busy = false;
            ask = null;
            status = "";
            // stdin shut: the CLI takes that as the end and leaves
            proc.stdinEnabled = false;
            root.save();
        }

        // a new conversation
        function reset(): void {
            stopped = true;
            kill.stop();
            if (proc.running)
                proc.running = false;
            log.clear();
            session = "";
            always = [];
            busy = false;
            ask = null;
            status = "";
            live = -1;
            pending = "";
            root.save();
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
                if (!ch.busy)
                    return;
                // gone without a result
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
        store.setText(JSON.stringify({
            chat: chatChannel.dump(),
            code: codeChannel.dump()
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
                chatChannel.restore(j.chat);
                codeChannel.restore(j.code);
            } catch (err) {}
            root.loaded = true;
        }
        onLoadFailed: root.loaded = true
    }
}
