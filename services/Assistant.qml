// services/Assistant.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Criticality
import qs.config

// Claude, for the assistant panel (modules/assistant): conversations (a
// tab each), each run through the Claude Code CLI (`claude -p`) with
// whatever account the CLI is signed in to. No API key, and nothing of
// claude.ai's own.
//
//   chat   Claude with no tools at all: it can't read a file or run a
//          command, and it gets none of the machine's Claude Code set-up
//          (settings, MCP servers, CLAUDE.md, skills)
//   code   Claude Code as it is in a terminal, working in
//          assistant.directory. Whatever it would stop and ask leave for
//          (a command, a write, a file outside the directory) is asked on
//          the panel: `ask` holds the question, respond() answers it.
//   codeb, codec, coded, codee
//          more Claude Code tabs, opened and closed on the panel (`pool`,
//          openTab, closeTab): each a conversation of its own, with its
//          own session and its own claude, at work beside the others.
//          The code tabs share one history (Channel.shelf). Each code tab
//          can have a folder of its own instead of assistant.directory
//          (setFolder), and is told its name, its folder and the other
//          code tabs (Channel.introduction). What one tab said can be
//          passed on to another as its next message (passTo).
//
// A message can carry pictures, PDFs and text files (attach, pasteClip):
// they go to Claude as content blocks beside the words. On the code tab a
// file that is none of those is named by its path, for Claude Code to read.
// A picture sent is kept on the log by its path (a row's `pics`), never its
// bytes, for the plate to show over the message; one pasted in stays in the
// cache for that (pruneClips).
// Each tab has its own model and effort (pickModel, effort), the code tab
// a permission mode (mode), and each keeps its past conversations
// (archive, resume), in a file of their own (archiveStore,
// assistant-archive.json) written only when one is put away, taken back,
// forgotten or named. The history lists beside them the conversations
// Claude Code keeps itself, had in a terminal or on another machine
// (lookOutside, Channel.takeOutside). dictate() records the microphone and has a speech
// recogniser (assistant.dictation: whisper.cpp) write it out.
//
// The code tab can have ultracode on (setUltracode): Claude may then run
// workflows of many subagents (the CLI's Workflow tool) at any effort. It
// is a setting of the CLI's, given each turn as --settings
// {"ultracode":true} and changed in a turn under way by an
// apply_flag_settings control request; checkUltracode() asks the CLI
// (get_settings, no model call) whether it can be had at all.
//
// Who answers on a tab is its engine (Channel.engine; assistant.engine and
// codeEngine, or as picked on the tab: setEngine):
//   claude  as above
//   codex   OpenAI's Codex CLI, by services/assistant-codex.py, a bridge
//           that takes and says the stream described below
//   local   an open model behind a server of your own: the same `claude`
//           CLI pointed at it by services/assistant-local.py, with a config
//           directory of its own, so nothing of your sign-in is near it
// All this file knows of the last two is another command line
// (Channel.cliArgs) and what they have not (usage figures, ultracode, past
// conversations kept elsewhere). A conversation belongs to the engine it
// was begun with (Channel.talkEngine, kept with it): its session means
// nothing to another, and is never handed to one.
//
// A reply that finishes while nobody is looking at its tab is `unseen`
// until the plate is opened on it (the plate clears it): the frame and the
// bay's key light orange for it. Kept past the shell (saveLive).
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
// shut once a result comes with nothing left in the background. A
// workflow's row also has how far it has got, by the phases of its script,
// and about how long it has left, worked out from that and the time gone
// (workflowStep): the CLI says neither in so many words.
//
// The conversations are shown on the plate out of the frame and in a
// window of its own (modules/assistant/AssistantWindow.qml, `windowOpen`,
// summonWindow), both at once if asked: one pane each (AssistantPane.qml).
// The window follows you as every window of an app does, and where it was
// is kept for the shell coming back after a restart, as the plate's is:
// both are its keeper's work (services/WindowKeep.qml), not done here.
//
// A turn is one process: started with the conversation's session id
// (--resume), handed the message on stdin, and gone once its result is in.
// So nothing idles between turns, and a conversation outlasts the shell.
//
// With assistant.detached that process is not the shell's child: a host of
// its own keeps it (services/assistant-host.py, `job`), and what the shell
// runs is a relay that prints the host's journal of the job. A shell that
// comes back (a restart, a crash, a rebuild) finds the job, takes the
// conversation back to where it stood when the job began and reads the
// journal from its first record (reattach, rewind, record): the reply so
// far, the tools, the agents, leave still to be given, messages waiting on
// claude's stdin are all as they were. What a record did the first time
// and must not do twice (a notification, an answer to claude) is left out
// while the journal is caught up with (`replaying`); what is still open
// at its end (leave asked, a reply not read) is then notified anew, for
// the notifications of the shell before this one went with it. The job
// and what is unread are kept in a small file of their own (saveLive),
// written at each send; the conversations in the state file as before.
//
// A message is on that file before it is on its way (keepLive), with the
// line for claude's stdin itself until the host has it, which the host says
// by writing it in the journal. The shell or the relay can go in between:
// the shell that comes back finds the message on the file and not in the
// journal, and sends it after the turn (recover). It is never sent while
// the first may yet arrive: one that does turns up in the journal, and is
// then not sent again (journaled).
//
// The stream is one JSON object a line (--output-format stream-json):
//   system/init         the session id
//   stream_event        the reply as it is written (text deltas)
//   assistant           each finished block: text, or a tool being used
//   system/task_*       an agent: started, progress, updated, notification
//   user                a tool's result
//   control_request     can_use_tool: leave is asked (--permission-prompt-tool
//                       stdio); answered with a control_response on stdin
//   control_response    the answer to a question asked on the side (/btw,
//                       AsideTalk), or an error to what was asked of it
//   rate_limit_event    how much of the plan's allowance is used
//   result              the turn is over
Singleton {
    id: root

    readonly property string command: Config.assistant.command || "claude"
    readonly property string home: Quickshell.env("HOME") ?? ""
    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || home + "/.local/state") + "/criticality"

    // ---- who answers ----

    // (anything else, in a setting or a file, is claude)
    readonly property var engines: ["claude", "codex", "local"]
    function engineOf(e: var): string {
        return engines.includes(e) ? e : "claude";
    }
    // as one is spoken of (`within` a sentence), and as the panel heads what
    // it says
    function engineCalled(e: string, within = false): string {
        return e === "codex" ? "Codex" : e === "local" ? (within ? "the open model" : "The open model") : "Claude";
    }
    function engineHead(e: string): string {
        return e === "codex" ? "CODEX" : e === "local" ? "LOCAL" : "CLAUDE";
    }
    // Nobody but Claude is about: every word of the panel's on the tabs as a
    // whole can name it.
    readonly property bool allClaude: engineOf(Config.assistant.engine) === "claude" && engineOf(Config.assistant.codeEngine) === "claude" && channels.every(c => !c.opened || c.engine === "claude")
    // what the key for another tab is called
    readonly property string newTabWords: "NEW " + ({
            claude: "CLAUDE CODE",
            codex: "CODEX",
            local: "LOCAL CODE"
        })[engineOf(Config.assistant.codeEngine)] + " TAB"
    // a tab's name with none given it, by its engine
    function tabName(key: string, engine: string): string {
        const n = pool.indexOf(key) + 1;
        if (n <= 0)
            return engine === "codex" ? "Codex Chat" : engine === "local" ? "Local" : "Claude";
        return (engine === "codex" ? "Codex" : engine === "local" ? "Local Code" : "Claude Code") + (n > 1 ? " " + n : "");
    }
    // where a conversation put away was had, as its row in the history says
    // it: the tab's name, and whose it is where that is not Claude's
    function rowTab(a: var, tools: bool): string {
        const engine = engineOf(a.engine);
        const c = channel(a.tab || "code");
        const tab = !tools ? "" : c.engine === engine ? c.title : tabName(c.key, engine).toUpperCase();
        const head = engine === "claude" ? "" : engineHead(engine);
        return head === "" || tab.startsWith(head) ? tab : head + (tab !== "" ? " · " + tab : "");
    }
    function commandOf(engine: string): string {
        return engine === "codex" ? codexCommand : command;
    }
    // (an open model is run through the claude CLI, with no sign-in)
    function installedOf(engine: string): bool {
        return engine === "codex" ? codexInstalled : installed;
    }
    function signedInOf(engine: string): bool {
        return engine === "codex" ? codexSignedIn : engine === "local" || signedIn;
    }
    // its command was not found, or its sign-in no longer good, as a turn
    // of its own found: asked again by check()
    function missing(engine: string): void {
        if (engine === "codex")
            codexInstalled = false;
        else
            installed = false;
    }
    function signedOut(engine: string): void {
        if (engine === "codex")
            codexSignedIn = false;
        else if (engine === "claude")
            signedIn = false;
    }

    readonly property var python: [Quickshell.env("CRITICALITY_PYTHON") || "python3"]
    readonly property string codexCommand: expand(String(Config.assistant.codexCommand || "codex"))
    readonly property var codexBridge: python.concat([Quickshell.shellDir + "/services/assistant-codex.py", "--command", codexCommand])
    // the server's address and key file, as both of the script's uses take
    // them
    readonly property string localUrl: String(Config.assistant.localUrl || "").trim() || "http://127.0.0.1:8080"
    readonly property var localServer: python.concat([Quickshell.shellDir + "/services/assistant-local.py", "--url", localUrl], Config.assistant.localKeyFile ? ["--key-file", expand(String(Config.assistant.localKeyFile))] : [])
    readonly property var localTools: Array.from(Config.assistant.localTools ?? []).map(t => String(t).trim()).filter(t => t !== "")
    // the claude CLI on the open model `model` ("": the server's first)
    function localClaude(model: string): var {
        return localServer.concat(["--config-dir", stateDir + "/assistant/local"], model !== "" ? ["--model", model] : [], ["--", command]);
    }

    // What the other two said when asked what they have (askEngine): Codex,
    // whether it is there and signed in, and its models, [{id, name,
    // default, efforts}]; the server, whether it answers (`localUp`: taken
    // as up until it was asked), and its models, [{id}]. `Why`: what is
    // wrong, in their words.
    property bool codexInstalled: true
    property bool codexSignedIn: true
    property string codexWhy: ""
    property var codexModels: []
    property bool localUp: true
    property string localWhy: ""
    property var localModels: []
    onCodexCommandChanged: {
        codexInstalled = codexSignedIn = true;
        codexWhy = "";
        codexModels = [];
    }

    function modelsOf(engine: string): var {
        return engine === "claude" ? models : [""].concat((engine === "codex" ? codexModels : localModels).map(m => m.id));
    }
    // (Codex's go by the model; an open model has none to pick)
    function effortsOf(engine: string, model: string): var {
        if (engine === "claude")
            return efforts;
        const m = engine === "codex" ? codexModels.find(m => model !== "" ? m.id === model : m.default) : null;
        return [""].concat(m?.efforts ?? []);
    }
    // the model a tab runs on with none named, as the menu says it
    function modelUnnamed(engine: string): string {
        if (engine === "claude")
            return "the CLI's own";
        if (engine === "codex")
            return codexModels.find(m => m.default)?.id ?? "Codex's own";
        return localModels[0]?.id ?? "the server's first";
    }

    // What an engine has is asked of it as a tab with it comes on show, or
    // its model menu up (the pane, by `engineAsk`), and before a send while
    // it can't be had (check): never by the clock. Again within ten seconds
    // only as what is asked has changed, or as it is `again` wanted.
    // Nothing is asked of claude here (check).
    function engineAsk(engine: string): string {
        return engine === "codex" ? JSON.stringify(codexBridge.concat(["--list"])) : engine === "local" ? JSON.stringify(localServer.concat(["--list"])) : "";
    }
    function askEngine(engine: string, again = false): void {
        if (engine === "codex")
            codexList.ask(engineAsk(engine), again);
        else if (engine === "local")
            localList.ask(engineAsk(engine), again);
    }

    component Lister: Process {
        id: its

        // the command as JSON: of the last one begun, and the one wanted
        // next ("" none)
        property string asked: ""
        property string next: ""
        property real at: 0
        // (null: nothing that can be read came)
        signal told(var said)

        function ask(what: string, again: bool): void {
            if (running) {
                // (the same: its answer is on its way, unless it hangs)
                if (what !== asked || Date.now() - at > 30000) {
                    next = what;
                    running = false;
                }
                return;
            }
            if (what === asked && !again && Date.now() - at < 10000)
                return;
            asked = what;
            at = Date.now();
            command = ["setpriv", "--pdeathsig", "TERM"].concat(JSON.parse(what));
            running = true;
        }

        onRunningChanged: if (!running && next !== "")
            Qt.callLater(() => {
                const what = next;
                next = "";
                if (what !== "")
                    ask(what, true);
            })
        stdout: StdioCollector {
            onStreamFinished: {
                if (its.next !== "")
                    return;
                let said = null;
                try {
                    said = JSON.parse(text);
                } catch (e) {}
                its.told(said && Array.isArray(said.models) ? said : null);
            }
        }
    }
    Lister {
        id: codexList

        onTold: said => {
            if (said === null) {
                Logger.warn("assistant", "Codex could not be asked what it has");
                return;
            }
            root.codexInstalled = said.installed !== false;
            root.codexSignedIn = said.signedIn !== false;
            root.codexWhy = String(said.why ?? "");
            root.codexModels = said.models.filter(m => m && m.id).map(m => ({
                        id: String(m.id),
                        name: String(m.name ?? m.id),
                        default: m.default === true,
                        efforts: Array.isArray(m.efforts) ? m.efforts.map(String) : []
                    }));
        }
    }
    Lister {
        id: localList

        onTold: said => {
            root.localUp = said?.up === true;
            root.localWhy = String(said?.why ?? "the model server could not be asked what it has");
            root.localModels = (said?.models ?? []).filter(m => m && m.id).map(m => ({
                        id: String(m.id)
                    }));
        }
    }

    // the CLI: looked for when the panel first opens (check)
    property bool checked: false
    property bool installed: true
    property bool signedIn: true
    // "max", "pro", ... as the CLI names the plan
    property string plan: ""
    // the plan's allowance in use, 0..1, as the CLI last told it; -1 not
    // known. The week's is the whole week's, as the plan's page on the
    // web shows it (the fullest of the week's limits where the CLI names
    // no whole week). (The CLI names a window only while the plan has it:
    // there may be no five hours.)
    property real used5h: -1
    property real used7d: -1
    // A weekly limit of its own that some requests count toward as well
    // (a model's), the fullest of them: it may run out first, and the web's
    // figure does not say so. One that nothing names is here only while it
    // is fuller than the whole week's; a named one always, at 0 too. -1
    // none. Its time to start over and its `since` as the week's.
    property real usedOwn: -1
    property real resetsOwn: 0
    property real sinceOwn: 0
    // whose it is, as "FABLE": the model a window names (seven_day_opus),
    // or the one a request that counted toward the scope ran on ("" not
    // known yet). Scopes are learned as requests claim them, and kept in
    // the state file: an event names a scope only by its id, and after a
    // restart it may be a while before a request on that model claims
    // it again.
    property string ownName: ""
    property var scopeNames: ({})
    // the names of the weekly limits of their own there are, as the CLI
    // listed them when it was asked (checkUsage): with a single one, a
    // limit an event tells by an id alone is that one
    property var ownNames: []
    // a name learned while save() could not write (before the state file
    // was read): written once it can
    property bool scopesUnsaved: false
    // when each starts over, epoch seconds (0: not known)
    property real resets5h: 0
    property real resets7d: 0
    // from when what is used has been used, epoch seconds: 0 the
    // window's own start, or when the figure was seen set back with its
    // window still running (an allowance given again)
    property real since5h: 0
    property real since7d: 0
    // when the last word on it came, epoch ms
    property real usedAt: 0

    // How much of a window has gone by, 0..1, at `at` (epoch ms): from
    // its start, or from `since` where the use began later than that.
    function paceGone(resets: real, span: real, at: real, since: real): real {
        const start = since > 0 && since < resets ? Math.max(since, resets - span) : resets - span;
        return Math.max(0, Math.min(1, (at / 1000 - start) / (resets - start)));
    }
    // Whether a limit will last until it starts over, at the pace it has
    // been used at: 0 no way it runs out, 1 not likely, 2 more likely
    // than not, 3 very likely, or it is out (-1: not known, or its time
    // to start over has passed and nothing newer was told).
    // `used` 0..1, `resets` epoch seconds, `span` the window's length in
    // seconds, `at` now in epoch ms, `since` as since7d.
    // (What is still to be used at this pace, over what is left: the
    // pace to come taken as half as uncertain as it is large, which puts
    // an even chance at 1, three in four at 1.5 and next to none at 0.5.
    // The first tenth of the time is reckoned as a tenth: too little has
    // gone by to call a pace.)
    function pace(used: real, resets: real, span: real, at: real, since = 0): int {
        if (used < 0 || resets <= 0 || span <= 0 || resets <= at / 1000)
            return -1;
        if (used >= 1)
            return 3;
        const gone = paceGone(resets, span, at, since);
        const more = used * (1 - gone) / Math.max(gone, 0.1);
        const q = more / (1 - used);
        return q < 0.5 ? 0 : q <= 1 ? 1 : q <= 1.5 ? 2 : 3;
    }
    // what a window's use comes to by its end at this pace, 0..: used,
    // and as much again for the time left as for the time gone (-1: not
    // known)
    function paceEnd(used: real, resets: real, span: real, at: real, since = 0): real {
        if (used < 0 || resets <= 0 || span <= 0 || resets <= at / 1000)
            return -1;
        const gone = paceGone(resets, span, at, since);
        return used + used * (1 - gone) / Math.max(gone, 0.1);
    }
    // The plan's use as a rate_limit_event tells it (`info`, its
    // rate_limit_info). An event leaves out a limit that was not
    // touched by the request it is about: the last word on a window
    // stands until a newer one, or until its time to start over is past.
    function counted(info: var, model = ""): void {
        const w = info?.unifiedWindows;
        if (!w || typeof w !== "object")
            return;
        const now = Date.now() / 1000;
        if (w.five_hour?.utilization !== undefined) {
            const used = Number(w.five_hour.utilization), resets = Number(w.five_hour.resetsAt ?? 0);
            since5h = began(used, resets, used5h, resets5h, since5h, now);
            used5h = used;
            resets5h = resets;
        }
        // The week's limits: the windows named seven_day... (the whole
        // week's is seven_day), and the scopes that start over when one
        // of those does: a limit kept for one kind of use is among the
        // windows only in the events of that use, and among the scopes
        // in the others. The fullest that is not the whole week's is the
        // week's own limit.
        let own = null;
        const times = [];
        for (const k in w) {
            if (!k.startsWith("seven_day") || w[k]?.utilization === undefined)
                continue;
            times.push(Number(w[k].resetsAt ?? 0));
            // (a window kept for a model has its name: seven_day_sonnet)
            const named = k.slice("seven_day_".length);
            if (k !== "seven_day" && (!own || Number(w[k].utilization) > own.used))
                own = {
                    used: Number(w[k].utilization),
                    resets: Number(w[k].resetsAt ?? 0),
                    name: named !== "" && models.includes(named) ? named.toUpperCase() : ""
                };
        }
        const scopes = info.usageScopes ?? {};
        // (a scope this request counted toward is its model's)
        const m = /^claude-([a-z]+)/.exec(String(model));
        if (scopes.claimed?.usage_scope && m && scopeNames[scopes.claimed.usage_scope] !== m[1].toUpperCase()) {
            scopeNames = Object.assign({}, scopeNames, {
                [scopes.claimed.usage_scope]: m[1].toUpperCase()
            });
            scopesUnsaved = true;
            save();
        }
        const listed = Object.entries(scopes.others ?? {}).map(([id, sc]) => Object.assign({
                usage_scope: id
            }, sc));
        for (const scope of [scopes.claimed].concat(listed)) {
            const when = Number(scope?.resets_at ?? 0);
            if (scope?.utilization !== undefined && when > 0 && times.includes(when) && (!own || Number(scope.utilization) > own.used))
                own = {
                    used: Number(scope.utilization),
                    resets: when,
                    name: scopeNames[scope.usage_scope] ?? ""
                };
        }
        const week = w.seven_day?.utilization !== undefined ? {
            used: Number(w.seven_day.utilization),
            resets: Number(w.seven_day.resetsAt ?? 0)
        } : own;
        if (week) {
            since7d = began(week.used, week.resets, used7d, resets7d, since7d, now);
            used7d = week.used;
            resets7d = week.resets;
            if (own && own !== week && own.name === "" && ownNames.length === 1)
                own.name = ownNames[0];
            if (own && own !== week && (own.name !== "" || own.used > week.used))
                ownIs(own, now);
            else if (ownName === "" || Math.abs(resetsOwn - week.resets) > 60)
                // (a named one this event says nothing of stands while the
                // week it is of does)
                ownIs(null, now);
        }
        usedAt = Date.now();
    }
    // the weekly limit of its own to show: {used, resets, name}, or none
    function ownIs(own: var, now: real): void {
        sinceOwn = own ? began(own.used, own.resets, ownName === own.name ? usedOwn : -1, resetsOwn, sinceOwn, now) : 0;
        usedOwn = own ? own.used : -1;
        resetsOwn = own ? own.resets : 0;
        ownName = own ? own.name : "";
    }
    // The same as the CLI tells it when it is asked (checkUsage: its
    // get_usage, what its own /usage shows): per cent, and times written
    // out. It has every limit there is, used or not, with its name.
    function toldUsage(said: var): void {
        const r = said?.rate_limits;
        if (said?.rate_limits_available !== true || !r)
            return;
        const now = Date.now() / 1000;
        const read = (percent, resets, name) => ({
                    used: Number(percent) / 100,
                    resets: Math.round((Date.parse(resets ?? "") || 0) / 1000),
                    name: name
                });
        const five = r.five_hour ? read(r.five_hour.utilization, r.five_hour.resets_at, "") : null;
        if (five && five.used >= 0) {
            since5h = began(five.used, five.resets, used5h, resets5h, since5h, now);
            used5h = five.used;
            resets5h = five.resets;
        }
        const week = r.seven_day ? read(r.seven_day.utilization, r.seven_day.resets_at, "") : null;
        if (week && week.used >= 0) {
            since7d = began(week.used, week.resets, used7d, resets7d, since7d, now);
            used7d = week.used;
            resets7d = week.resets;
        }
        const own = (Array.isArray(r.limits) ? r.limits : []).filter(l => l?.group === "weekly" && l.scope?.model?.display_name).map(l => read(l.percent, l.resets_at, String(l.scope.model.display_name).toUpperCase())).filter(l => l.used >= 0);
        ownNames = own.map(l => l.name);
        // (as full as each other: the first the CLI lists)
        ownIs(own.reduce((a, l) => !a || l.used > a.used ? l : a, null), now);
        usedAt = Date.now();
    }
    // from when a window's use counts, on a new word of it: its own
    // start (0) once it has started over, now when the figure is well
    // down with the window still running, else as it was
    function began(used: real, resets: real, was: real, wasResets: real, since: real, now: real): real {
        return resets !== wasResets ? 0 : was >= 0 && used < was - 0.05 ? now : since;
    }

    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || home + "/.cache") + "/criticality/assistant"

    // services/assistant-host.py: `host` to run or stop a job, `relay` the
    // same as a child that goes when the shell does (the job does not)
    readonly property var host: [Quickshell.env("CRITICALITY_PYTHON") || "python3", Quickshell.shellDir + "/services/assistant-host.py"]
    readonly property var relay: ["setpriv", "--pdeathsig", "TERM"].concat(host)
    // the relay leaves out what take() makes nothing of (the pieces of a
    // tool's input, more than half of what claude prints): not parsed here
    // to be thrown away. (The rig turns it off, to compare.)
    property bool lean: true
    // no host could be started: claude is the shell's own child from here on
    property bool hostFailed: false

    // The jobs there are, a line each, for `ipc call assistant jobs`: the
    // ones of this shell's conversations, and any other left running.
    function jobs(): string {
        // (no runtime directory: the script keeps no jobs then)
        if (!Quickshell.env("XDG_RUNTIME_DIR"))
            return "no jobs";
        // (a reader for each call: one that has read the file before
        // answers with what it read then)
        let all = [];
        const file = jobsReader.createObject(root);
        try {
            all = JSON.parse(file.text());
        } catch (err) {}
        file.destroy();
        // (the list is the script's, as it last wrote it: asked for anew)
        Quickshell.execDetached(host.concat(["list"]));
        const lines = [];
        for (const j of Array.isArray(all) ? all : []) {
            const mine = channel(j.key).job?.id === j.id && channel(j.key).key === j.key;
            lines.push(j.key + "-" + j.id + "  " + j.state + (j.exit !== null && j.exit !== undefined ? " (" + j.exit + ")" : "") + "  since " + Qt.formatDateTime(new Date(Number(j.since)), "yyyy-MM-dd hh:mm") + (mine ? "  this shell's" : "  stray") + (j.unit ? "  " + j.unit : ""));
        }
        return lines.length > 0 ? lines.join("\n") : "no jobs";
    }

    // Stop a job for good (claude, what it started, its host) and clear
    // its files: "chat-<id>" as `jobs` names it, a tab's key ("chat",
    // "code", "codeb", ...) for that conversation's, "all" for every one.
    function stopJob(which: string): string {
        const m = /^([a-z]+)(?:-([a-z0-9]+))?$/.exec(which);
        if (!m)
            return "no such job";
        for (const c of channels)
            if (c.job && (which === "all" || (m[1] === c.key && (m[2] === undefined || m[2] === c.job.id))))
                c.halt();
        Quickshell.execDetached(host.concat(["stop", "--forget"], which === "all" ? ["--all"] : ["--key", m[1]], m[2] !== undefined ? ["--id", m[2]] : []));
        return "stopping";
    }

    Component {
        id: jobsReader

        FileView {
            path: Quickshell.env("XDG_RUNTIME_DIR") + "/criticality/assistant/jobs"
            blockLoading: true
            printErrors: false
        }
    }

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
    // and what it said last, on any tab: for a tab where none has run yet
    property var commandsHeard: []

    function expand(path: string): string {
        return path === "~" ? home : path.startsWith("~/") ? home + path.slice(1) : path;
    }

    // Each folder the code tabs work in has a colour of its own, wherever a
    // tab's folder is named: tabs in one folder are in one colour. (None of
    // the reds and ambers, which say what a tab is doing; as many as there
    // can be tabs.) Which one goes by the folder's path, or the next free
    // one if another folder has that, and is kept while a tab is in it.
    readonly property var folderInks: [Colours.coolant, Colours.ion, Colours.uranium, Colours.flamingo, Colours.blue]
    property var folderSlots: ({})
    readonly property string foldersOpen: JSON.stringify(channels.filter(c => c.tools && c.opened).map(c => c.realDirectory))
    onFoldersOpenChanged: {
        const open = JSON.parse(foldersOpen);
        const next = {};
        for (const dir of open)
            if (dir in folderSlots)
                next[dir] = folderSlots[dir];
        for (const dir of open) {
            if (dir in next)
                continue;
            const taken = Object.values(next);
            let at = 0;
            for (let i = 0; i < dir.length; i++)
                at = (at * 31 + dir.charCodeAt(i)) % 65521;
            while (taken.includes(at % folderInks.length))
                at++;
            next[dir] = at % folderInks.length;
        }
        folderSlots = next;
    }
    function folderInk(c: var): color {
        return c.tools ? folderInks[folderSlots[c.realDirectory] ?? -1] ?? Colours.engraving : Colours.engraving;
    }

    readonly property Channel chat: chatChannel
    readonly property Channel code: codeChannel
    // The Claude Code tabs there can be: the first, always open, and four
    // more opened and closed on the plate (openTab, closeTab). A fixed
    // pool, so a tab's key (in the state files, a job's name and unit) is
    // the same from one shell to the next. Letters only: the host takes
    // no other key (services/assistant-host.py).
    readonly property var pool: ["code", "codeb", "codec", "coded", "codee"]
    // every tab, chat first, then the pool in its order
    readonly property var channels: [chatChannel, codeChannel, codeB, codeC, codeD, codeE]
    // the keys of the tabs open, in that order
    readonly property var openTabs: channels.filter(c => c.opened).map(c => c.key)
    readonly property bool busy: channels.some(c => c.busy)
    readonly property bool asking: channels.some(c => c.ask !== null)
    // a reply finished that has not been looked at yet
    readonly property bool unseen: channels.some(c => c.unseen)
    // agents at work on any tab
    readonly property int agentsRunning: channels.reduce((n, c) => n + c.agentsRunning, 0)
    // a tab whose CLI is still up after the reply, for work in the
    // background (agents, a command); it takes no message till that is done
    readonly property bool lingering: channels.some(c => c.lingering)
    // the tab that wants looking at: one asking leave (a code tab, in the
    // pool's order, before chat), then one with a reply not yet read
    // (chat, then the code tabs); "" for none
    readonly property string wanted: {
        const order = channels.slice(1).concat([chatChannel]);
        const asks = order.find(c => c.ask !== null);
        if (asks)
            return asks.key;
        const unread = channels.find(c => c.unseen);
        return unread ? unread.key : "";
    }
    // ultracode can be had on the first code tab with the model it has
    // now, as the CLI said when asked (checkUltracode): -1 not known, 0
    // no, 1 yes. Each tab has its own (Channel.ultracodeAvailable).
    readonly property int ultracodeAvailable: ultracodeFor(codeChannel.claudeModel)
    // what the CLI said, by model: {model: 0 | 1}
    property var ultracodeSaid: ({})
    // the model being asked about, and the ones waiting on that ask
    property string ultracodeProbing: ""
    property var ultracodeWaiting: []

    function ultracodeFor(model: string): int {
        const said = ultracodeSaid[model];
        return said === undefined ? -1 : said;
    }

    function channel(key: string): Channel {
        return channels.find(c => c.key === key) ?? chatChannel;
    }

    // a tab's key, as one is named (over IPC, in a file kept, by the
    // plate): itself while that tab is open, or before the state file is
    // read (which may open it); "code" for a Claude Code tab that is
    // closed; "" for no tab at all
    function tabFor(key: string): string {
        if (key === "chat")
            return key;
        if (!pool.includes(key))
            return "";
        return !loaded || channel(key).opened ? key : "code";
    }

    // Open the next Claude Code tab of the pool, a conversation of its own
    // with nothing said: its key, or "" with all five open.
    function openTab(): string {
        const c = channels.find(c => c.tools && !c.opened);
        if (!c)
            return "";
        c.clear();
        c.attachments = [];
        c.pickEngine = "";
        c.takePicks({});
        c.mode = "manual";
        c.ultracode = false;
        c.folder = "";
        c.label = "";
        c.opened = true;
        save();
        return c.key;
    }

    // Close a Claude Code tab of the pool: its conversation goes in the
    // code tabs' history, as a new one would put it there. Only while it
    // is idle: no turn, no claude up, no leave asked, nothing waiting to
    // be sent (the plate asks first, and stops it: Channel.closing). Says
    // "closed", or why not.
    function closeTab(key: string): string {
        if (key === "chat" || key === "code")
            return "kept: the " + (key === "chat" ? channel(key).title.toLowerCase() : "first " + channel(key).ownName.toLowerCase()) + " tab is always there";
        if (!pool.includes(key) || !channel(key).opened)
            return "no such tab: " + key + " (open: " + openTabs.join(" ") + ")";
        const c = channel(key);
        if (!c.idle)
            return "busy: " + c.title.toLowerCase() + " is at work; stop it first";
        c.closing = false;
        if (!c.shelve())
            return archiveStore.refusal;
        c.clear();
        // (its name goes with it: a closed tab has only its number)
        c.label = "";
        // (a picture pasted in is a file of its own, gone with the tab)
        for (const a of c.attachments)
            if (a.temp)
                Quickshell.execDetached(["rm", "-f", "--", a.path]);
        c.attachments = [];
        c.opened = false;
        if (lastTab === key)
            lastTab = "code";
        if (windowTab === key)
            windowTab = "code";
        save();
        return "closed";
    }

    // A conversation's name as the tab `c` can go by it: "" for one that is
    // another open tab's, or that the tabs have of themselves.
    function fitName(name: string, c: var): string {
        const label = cleanLabel(name);
        const low = label.toLowerCase();
        return /^claude( code( \d+)?)?$/.test(low) || channels.some(o => o !== c && o.opened && o.name.toLowerCase() === low) ? "" : label;
    }
    // A conversation as the history lists it: by the name you gave it, and
    // what it was about after that.
    function rowTitle(a: var): string {
        return a.name && a.name !== a.title ? a.name + " · " + a.title : String(a.title ?? "");
    }

    // A name of your own for a Claude Code tab, in place of CLAUDE CODE n:
    // on its key and in the tabs list, in its notifications, and what its
    // claude and the other tabs' are told it is called. Spaces run
    // together, `labelLength` characters at the most; "" (or its own
    // name) takes it back to its number. No two tabs open go by one name,
    // and none by a name the tabs have of themselves (Claude, Claude Code
    // 3). Kept with the tab; gone when the tab is closed. The conversation
    // on it has the name from then on (Channel.talkName), on other machines
    // too. Says "named", "unnamed", or why not.
    readonly property int labelLength: 20
    function cleanLabel(name: string): string {
        return String(name ?? "").replace(/\s+/g, " ").trim().slice(0, labelLength).trim();
    }
    function renameTab(key: string, name: string): string {
        if (key === "chat")
            return "kept: the " + channel(key).title.toLowerCase() + " tab has only that name";
        const c = channel(key);
        if (!pool.includes(key) || !c.opened)
            return "no such tab: " + key + " (code tabs open: " + openTabs.filter(k => k !== "chat").join(" ") + ")";
        let label = cleanLabel(name);
        const low = label.toLowerCase();
        if (low === c.ownName.toLowerCase())
            label = "";
        else if (/^claude( code( \d+)?)?$/.test(low) || (!allClaude && /^(codex( chat| \d+)?|local( code( \d+)?)?)$/.test(low)))
            return "taken: that is a name the tabs have of themselves";
        const other = label === "" ? null : channels.find(o => o !== c && o.opened && o.name.toLowerCase() === low);
        if (other)
            return "taken: " + other.key + " is called that";
        c.label = label;
        // (nothing said on it yet: the conversation takes it at the end of
        // its first turn, Channel.finish)
        c.talkName = c.session !== "" ? label : "";
        c.nameKept = false;
        c.keepName(true);
        save();
        return label === "" ? "unnamed" : "named";
    }

    // A Claude Code session started somewhere else (a terminal, another
    // machine's synced ~/.claude) taken up on a code tab, by its id: the
    // tab's next message resumes it. Only one made in the tab's folder
    // (claude keeps a folder's sessions in ~/.claude/projects/<folder,
    // each character not a letter or digit a dash>/<id>.jsonl, and
    // resumes one only there), with the tab idle, and not one another
    // tab has. What is on the plate goes to the history first, as for a
    // new conversation; what was said before is read from the transcript
    // (Channel.catchUp). Says "resumed", or why not.
    function resumeSession(key: string, id: string): string {
        const c = channel(key);
        if (!pool.includes(key) || !c.opened)
            return "no such tab: " + key + " (code tabs open: " + openTabs.filter(k => k !== "chat").join(" ") + ")";
        const sid = String(id ?? "").trim().toLowerCase();
        if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(sid))
            return "not a session id: " + id;
        if (!c.idle)
            return "busy: " + c.title.toLowerCase() + " is at work; stop it first";
        if (c.session === sid)
            return "resumed: " + c.title.toLowerCase() + " has it already";
        const other = channels.find(o => o !== c && o.opened && o.session === sid);
        if (other)
            return "taken: " + other.key + " has that session";
        const dir = c.directory;
        // (claude names it from its working directory, links resolved; one
        // over 200 characters it shortens with a hash, not found here)
        const file = projectsDir + "/" + c.realDirectory.replace(/[^A-Za-z0-9]/g, "-") + "/" + sid + ".jsonl";
        if (CodeFiles.probe(file).exists !== true)
            return "no session " + sid + " made in " + tilde(dir) + " (no " + tilde(file) + "): give the tab the folder it was made in first";
        if (!c.shelve())
            return archiveStore.refusal;
        c.clear();
        c.talkEngine = "claude";
        c.session = sid;
        c.sessionDir = dir;
        c.add("note", "took up session " + sid + ", made outside this panel: Claude remembers what was said");
        save();
        // (what was said, from the transcript)
        c.catchUp();
        return "resumed";
    }

    // The tabs open, a line each, for `ipc call assistant tabs`: the key,
    // the title, what it is doing, a code tab's folder, and its engine
    // where that is not claude.
    function tabs(): string {
        return channels.filter(c => c.opened).map(c => c.key + "  " + c.title + "  " + c.doing + (c.tools ? "  " + tilde(c.directory) : "") + (c.engine === "claude" ? "" : "  " + c.engine)).join("\n");
    }

    // What one who follows a tab from outside the shell reads, over and
    // over (`crit-remote`, services/assistant-remote.py), as JSON:
    //   tabs     the tabs open: [{key, title, doing, dir, engine}]
    //   wanted   the tab that wants you ("": none); last, the one shown last
    //   key      the tab this is about ("": no such tab, and nothing below)
    //   began    which conversation: rows are numbered within it
    //   end      the number of the row after the last one there is to read
    //   rows     those from `from` on, a few dozen at most (ask again from
    //            the last one's number and one): {n, role, body, tag,
    //            outcome, why}, and `cut`, how long the body was, where
    //            only its beginning is here
    //   outcomes how the tool calls of the rows in `open` ("12,15") stand
    //   status, queued  the status line; messages not taken up yet
    //   ask      the leave being asked, whole: {id, tool, summary, why,
    //            input}, or null
    // A reply still being written is not among the rows until it is whole.
    function follow(key: string, from: int, open: string): string {
        const out = {
            tabs: channels.filter(c => c.opened).map(c => ({
                        key: c.key,
                        title: c.title,
                        doing: c.doing,
                        dir: c.tools ? tilde(c.directory) : "",
                        engine: c.engine
                    })),
            wanted: wanted,
            last: lastTab,
            key: openTabs.includes(key) ? key : ""
        };
        if (out.key === "")
            return JSON.stringify(out);
        const c = channel(key);
        // (while a journal is read again the rows are taken off and put back)
        const end = c.replaying ? 0 : c.live >= 0 ? Math.min(c.live, c.log.count) : c.log.count;
        const rows = [];
        let room = 60000;
        for (let i = Math.max(0, from - c.origin); i < end && rows.length < 40 && room > 0; i++) {
            const r = c.log.get(i);
            const row = {
                n: c.origin + i,
                role: r.role,
                body: r.body.slice(0, 20000),
                tag: r.tag,
                outcome: r.outcome,
                why: r.why
            };
            if (r.body.length > row.body.length)
                row.cut = r.body.length;
            room -= row.body.length;
            rows.push(row);
        }
        const outcomes = {};
        for (const n of open.split(",")) {
            const i = Number(n) - c.origin;
            if (n !== "" && i >= 0 && i < end)
                outcomes[n] = c.log.get(i).outcome;
        }
        return JSON.stringify(Object.assign(out, {
            began: c.began,
            replaying: c.replaying,
            end: c.origin + end,
            rows: rows,
            outcomes: outcomes,
            status: c.status,
            queued: c.queue.length + c.later.length,
            ask: c.ask ? {
                id: c.ask.id,
                tool: c.ask.tool,
                summary: c.ask.summary,
                why: c.ask.why,
                input: c.ask.input
            } : null
        }));
    }

    // The leave asked on a tab answered from outside the shell: `how` is
    // allow, always (this tool from now on, in this conversation) or
    // refuse. By the id of what was asked, so that an answer on its way
    // while another thing comes to be asked is not taken for that one's.
    function answerLeave(key: string, id: string, how: string): string {
        if (!openTabs.includes(key))
            return "no such tab: " + key;
        if (!["allow", "always", "refuse"].includes(how))
            return "no such answer: " + how + " (allow always refuse)";
        const c = channel(key);
        if (!c.ask)
            return "nothing is asked there now";
        if (c.ask.id !== id)
            return "something else is asked there now";
        c.respond(how !== "refuse", how === "always");
        return how === "refuse" ? "refused" : "allowed";
    }

    // What the file at `path` says, put to a tab as a message (a file and
    // not an argument: Quickshell's command line splits one with brackets
    // and loses a long one now and then). Nothing on the screen moves, and
    // what is attached on the tab stays for the message it is for.
    function askFile(key: string, path: string): string {
        if (!openTabs.includes(key))
            return "no such tab: " + key;
        const file = messageReader.createObject(root, {
            path: path
        });
        const said = file.text();
        file.destroy();
        if (said.trim() === "")
            return "nothing to send: " + path + " is empty or not there";
        const c = channel(key);
        if (c.receive(said))
            return "sent";
        const lost = c.goneFolder();
        return lost !== "" ? "no folder: " + lost + " is not there" : "busy";
    }

    Component {
        id: messageReader

        FileView {
            blockLoading: true
            printErrors: false
        }
    }

    // there, and a folder
    function isFolder(path: string): bool {
        return path !== "" && CodeFiles.probe(path).dir === true;
    }

    // a path as the plate shows it: the home directory as ~
    function tilde(path: string): string {
        return Format.tilde(path);
    }

    // The folder a Claude Code tab works in, from its next message: a
    // folder that is there (a leading ~ is the home directory; one spelt
    // with . or .. is kept as it resolves), or "" for assistant.directory
    // again, as the setting's own folder is (the tab follows the setting).
    // Only while the tab is idle (a turn under way goes on where it
    // began). A conversation under way goes on in a new session there
    // (Channel.launch: a session is resumed only where it was made). Says
    // "set", "set: <the other tabs> work there too" (one tree, one git
    // index between them: Channel.sharing), or why not.
    function setFolder(key: string, path: string): string {
        const c = channel(key);
        if (!pool.includes(key) || !c.opened)
            return "no such tab: " + key + " (code tabs open: " + openTabs.filter(k => k !== "chat").join(" ") + ")";
        let dir = expand(path.trim());
        if (dir !== "" && !dir.startsWith("/"))
            return "not a full path: " + path;
        dir = dir.replace(/\/+$/, "") || (dir !== "" ? "/" : "");
        if (dir !== "") {
            const there = CodeFiles.probe(dir);
            if (!there.exists)
                return "no such folder: " + tilde(dir);
            if (!there.dir)
                return "not a folder: " + tilde(dir);
            if (dir.split("/").some(p => p === "." || p === ".."))
                dir = there.real;
            const setting = expand(String(Config.assistant.directory || "~")).replace(/\/+$/, "") || "/";
            if (dir === setting || there.real === CodeFiles.probe(setting).real)
                dir = "";
        }
        if (!c.idle)
            return "busy: " + c.title.toLowerCase() + " is at work; stop it first";
        const was = c.directory;
        c.folder = dir;
        // (a session is resumed only where it was made: Channel.launch)
        if (c.directory !== was && c.session !== "")
            c.add("note", "now working in " + tilde(c.directory) + (c.sessionDir === c.directory ? ", where this conversation was had: it goes on there" : ": the next message starts a new session there"));
        save();
        const others = c.sharing.map(o => o.title.toLowerCase());
        return others.length === 0 ? "set" : "set: " + others.join(", ") + (others.length === 1 ? " works" : " work") + (c.sharesFolder ? " there too" : " in the same repository too");
    }

    // Words said on one tab passed on to another code tab as its next
    // message, saying where they come from: a turn begun there (also with
    // agents still at work there after its reply), or, with that tab at
    // work, queued as a message sent there would be. Says "sent",
    // "queued", or why not (its folder gone, among them).
    function passTo(from: string, to: string, text: string): string {
        const src = channel(from);
        const dest = channel(to);
        if (!pool.includes(to) || !dest.opened)
            return "no such tab: " + to + " (code tabs open: " + openTabs.filter(k => k !== "chat").join(" ") + ")";
        if (to === from)
            return "the same tab: " + to;
        if (text.trim() === "")
            return "nothing to pass on";
        const lost = dest.goneFolder();
        if (lost !== "")
            return "the folder " + lost + " of " + dest.title.toLowerCase() + " is not there";
        // (Channel.deliver: queued in a turn, or with the CLI on its way out)
        const waits = dest.busy || ((dest.proc.running || dest.proc.attaching || dest.proc.due) && !dest.input);
        const said = "Passed on by the user from " + (src.tools || src.engine !== "claude" ? "the " + src.name + " tab" : "the Claude chat tab") + ":\n\n" + text.trim();
        if (!dest.receive(said))
            return "refused: " + dest.title.toLowerCase() + " can't take a message now";
        return waits ? "queued" : "sent";
    }

    // Work handed over from elsewhere in the shell by a key (a work order
    // from its card in the shift log): a new Claude Code tab, called
    // `name` if that is free, with `text` on the line of the assistant's
    // window as its first message and the pictures at `pictures` (paths)
    // attached to it. Not sent: a tab's folder, model and mode are picked
    // before its first message, and what a press on the wrong card laid
    // out costs nothing to drop. Enter sends it. Its tab's key, or ""
    // with `notTaken` saying why not.
    property string notTaken: ""
    function takeWork(text: string, pictures: var, name: string): string {
        notTaken = !Config.assistant.enabled ? "the assistant is off (assistant.enabled)" : !loaded ? "the assistant's conversations are not read yet: try again" : "";
        if (notTaken !== "")
            return "";
        const key = openTab();
        if (key === "") {
            notTaken = "all its Claude Code tabs are open: close one first";
            return "";
        }
        // (a name another tab has, or a tab's own, is not taken: its number then)
        renameTab(key, name);
        const c = channel(key);
        for (const p of pictures)
            c.attach(p);
        handOver("window", key, text, {});
        summonWindow(false, key);
        return key;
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

    // ---- the window ----

    // The assistant in a window of its own (shell.qml makes it while this
    // is set), and the tab it is on, which it keeps while it is shut.
    property bool windowOpen: false
    property string windowTab: "chat"
    // The editor (Procedures) laid beside the conversation in the window:
    // its EDITOR key, or `editor bench` while the window is where the
    // assistant is (Procedures.bench). It goes with the window: one shut
    // and opened again is without it, one put up again after a restart of
    // the shell has it (`benchBack`: the editor in it is then one that came
    // back, with its session and its unsaved edits as they were).
    property bool windowBench: false
    property bool benchBack: false
    onWindowOpenChanged: if (!windowOpen)
        windowBench = false
    onWindowBenchChanged: if (!windowBench)
        benchBack = false
    // The columns of the window laid out as a desk (modules/assistant,
    // PaneState `desk`): the tabs and past conversations at the left and
    // what is under way at the right, each unless folded away by its key.
    // Kept with the conversations.
    property bool deskSide: true
    property bool deskWork: true

    // The folders to pick a tab's from (modules/assistant, PaneState
    // `folderList`) by name, not as the system lists them. Kept with the
    // conversations.
    property bool foldersByName: false
    function sortFolders(byName: bool): void {
        foldersByName = byName;
        save();
    }

    // one of them ("side" or "work") folded away, or out again
    function foldDesk(which: string, away: bool): void {
        if (which === "side")
            deskSide = !away;
        else
            deskWork = !away;
        Sounds.move(away ? "tray-in" : "tray-out");
        save();
    }
    // The tab last on show, on a plate or in the window: where either
    // opens when it isn't asked for one. Kept with the conversations, so
    // it outlives the shell.
    property string lastTab: "chat"

    function onTab(tab: string): void {
        if (tabFor(tab) !== tab || tab === lastTab)
            return;
        lastTab = tab;
        // (a shut window opens on it)
        if (!windowOpen)
            windowTab = tab;
        save();
    }
    // its title, which is how the shell finds it among Hyprland's windows
    readonly property string windowTitle: "Assistant"
    // the window as Hyprland lists it: null off Hyprland, and until it is up
    readonly property HyprlandToplevel windowToplevel: windowOpen ? Hypr.shellToplevel(windowTitle) : null
    // It is where it can be seen: on a workspace that is showing (a special
    // one that is open counts), or pinned, which is on every one; and not
    // under another window that has gone fullscreen there. With the
    // keyboard it is seen whatever else; taken as seen where Hyprland
    // can't say. A window out of sight is not looking at its conversation:
    // a reply there is a new message.
    readonly property bool windowInView: {
        if (!windowOpen)
            return false;
        const t = windowToplevel;
        const ws = t?.workspace ?? null;
        if (!t || !ws || t.activated)
            return true;
        if (ws.hasFullscreen && !((t.lastIpcObject?.fullscreen ?? 0) > 0))
            return false;
        if (t.lastIpcObject?.pinned === true)
            return true;
        if (Hypr.isSpecial(ws))
            return Hypr.specialWorkspaceFor(ws.monitor ?? t.monitor)?.name === ws.name;
        return ws.active;
    }

    // Open the window, or follow you with it, as every window of an app
    // does (its keeper, services/WindowKeep.qml): open on another
    // workspace it comes to the one in front of you and takes the
    // keyboard; open on this one it takes the keyboard, or with `toggle`
    // (its key, ipc toggle) shuts.
    // `tab`: a tab's key to turn it to that one ("code" for a code tab
    // that is closed), "" as it is. Turned to another tab by a toggle, it
    // stays, as the plate does: its key with a reply waiting on another
    // tab goes over to that one.
    function summonWindow(toggle: bool, tab: string): void {
        if (!Config.assistant.enabled)
            return;
        const to = tabFor(tab);
        const turned = to !== "" && to !== windowTab;
        if (turned)
            windowTab = to;
        if (!windowOpen)
            check();
        Windows.summon("assistant", toggle && !turned);
    }

    // Out of the window, back onto the plate (the window's own key): the
    // plate on the screen in front of you comes out on the window's tab
    // with what was typed, and the window shuts. Where no plate can come
    // out (a fullscreen window there), the window stays.
    // The window is let go first and the plate takes the keyboard after
    // it (`docking`): the frame holds the keyboard by a focus grab, and as
    // a window with the keyboard shuts, the last on its workspace,
    // Hyprland looks for what is under the pointer now, finds nothing the
    // grab has, and ends the grab as a click elsewhere does. The plate
    // went away the moment it came, and the window with it.
    function dock(tab: string, text: string, others: var): void {
        handOver("plate", tab, text, others);
        docking = Hypr.available;
        ShellState.assistantRequested(false, tab);
        if (plateOut) {
            windowOpen = false;
        } else {
            handover = null;
            docking = false;
        }
    }
    // from the plate's coming out till Hyprland has let the window go: no
    // plate has the focus grab (modules/drawers/ContentWindow.qml)
    property bool docking: false
    readonly property bool undocked: docking && !windowOpen && Hypr.shellToplevel(windowTitle) === null
    onUndockedChanged: if (undocked)
        Qt.callLater(() => root.docking = false)
    // (never without the keyboard for long, whatever Hyprland says)
    Timer {
        running: root.docking
        interval: 600
        onTriggered: root.docking = false
    }

    // what the assistant takes with it from one place to the other: {to:
    // "plate" | "window", tab, text (what was typed), others (what was
    // typed on other tabs, by tab), reading (where the tab's conversation
    // was being read)}. The pane there takes it once it is on show.
    property var handover: null
    // Where each tab's conversation was last read, on any pane, for the
    // next to open there: null at its end (as with nothing here), or {tab,
    // row, key, spot} (TalkView `spot`). Written as the view is moved, in
    // place: nothing is told of it.
    property var readings: ({})

    function handOver(to: string, tab: string, text: string, others: var): void {
        handover = {
            to: to,
            tab: tab,
            text: text,
            others: others,
            reading: readings[tab] ?? null
        };
    }

    // The window's place and size, and its coming back after a restart,
    // are its keeper's (services/WindowKeep.qml; its entry in ShellApps
    // says `comesBack`, and that its tab goes with its place).
    // the shell is on its way out: what shuts now was not shut by you
    property bool leaving: false

    onWindowTabChanged: Windows.keeper("assistant")?.keep()

    Connections {
        target: LastCall

        function onCalled(): void {
            root.leaving = true;
            // (written whole, or as it was: a write under way is let end)
            store.waitForJob();
        }
    }

    // the panes on show (plates out, the window up), the one last given
    // the keyboard last: what is dictated, or pasted as words, goes there
    property var panes: []

    function present(pane: var, shown: bool): void {
        const rest = panes.filter(p => p !== pane);
        panes = shown ? rest.concat([pane]) : rest;
    }
    function isFront(pane: var): bool {
        return panes.length > 0 && panes[panes.length - 1] === pane;
    }

    // the plates out with a tab's conversation showing, and the window
    // where it can be seen: [{plate, tab}] (a tab in view gets no
    // notification)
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

    // ---- a workflow's progress and the time it has left ----
    //
    // The CLI says how far a workflow has got in each task_progress and in
    // its task_notification (`workflow_progress`: the whole list each
    // time, not what changed). It names every phase the script declares
    // (workflow_phase {index, title}) from the first message on, and each
    // agent the script has called so far (workflow_agent {index, label,
    // phaseIndex, phaseTitle, state, queuedAt, startedAt, durationMs,
    // tokens, ...}). The agents of a phase not reached yet are not in it,
    // so how many there will be is never known: how far it has got goes by
    // phases. Nothing in the stream says how long is left; that is worked
    // out here from the time gone and the share done.

    // time gone before an estimate is made at all (with an agent done)
    readonly property int workflowSettle: 5000
    // and the share done by then: a whole phase's, or this much of it all
    // when there are fewer phases than that would make sense of
    readonly property real workflowFirst: 0.25

    // an agent of the list is through (done, failed, skipped: any state
    // but start and progress, or a time it took)
    function workflowAgentOver(a: var): bool {
        const s = String(a?.state ?? "start");
        return a?.durationMs !== undefined || (s !== "start" && s !== "progress");
    }

    // what a list says: {phases, phase, title, units, done, running,
    // share, seen, open, alone, missing}. phases  declared (or reached);
    // phase  the latest one an agent is in (0 none yet), title its name;
    // units  agents called so far, done  through, running  started and
    // not through (the rest wait their turn); share  0..1 done, -1 not to
    // be told (no phases declared, or agents in none); seen, open  the
    // agents of `phase` called, and not through; alone  no earlier phase
    // has one not through; missing  agents left out of the list (its
    // numbers skip them).
    //
    // The share goes phase by phase, each by its agents through of those
    // called. A script may have agents of several phases at work at once
    // (each agent call names its phase: an item found, then fixed, while
    // the next is being found), so a phase before the latest counts whole
    // only once all of its agents are through; and while the phase before
    // it still has agents at work, as many again may come to this one, so
    // it is counted out of at least that many.
    function workflowProgress(list: var): var {
        const items = Array.isArray(list) ? list : [];
        // (phases by their index: 1, 2, ...)
        const titles = {};
        let declared = 0;
        for (const it of items)
            if (it?.type === "workflow_phase" && Number(it.index) > 0) {
                titles[Number(it.index)] = String(it.title ?? "");
                declared = Math.max(declared, Number(it.index));
            }
        const agents = items.filter(it => it?.type === "workflow_agent");
        const by = {};
        let done = 0;
        let running = 0;
        let phase = 0;
        let title = "";
        let last = 0;
        for (const a of agents) {
            const over = workflowAgentOver(a);
            if (over)
                done++;
            else if (a.startedAt || a.tokens)
                running++;
            last = Math.max(last, Number(a.index) || 0);
            const p = Number(a.phaseIndex) || 0;
            if (p <= 0)
                continue;
            by[p] = by[p] ?? {
                seen: 0,
                done: 0
            };
            by[p].seen++;
            if (over)
                by[p].done++;
            if (p >= phase) {
                phase = p;
                title = String(a.phaseTitle ?? "");
            }
        }
        const phases = Math.max(declared, phase);
        const open = p => by[p] ? by[p].seen - by[p].done : 0;
        let share = -1;
        if (declared > 0 && phase > 0) {
            let sum = 0;
            for (let p = 1; p <= phase; p++) {
                if (!by[p]) {
                    // (a phase gone by with no agent in the list)
                    sum += p < phase ? 1 : 0;
                    continue;
                }
                const more = open(p - 1) > 0 ? by[p - 1].seen : 0;
                sum += by[p].done / Math.max(by[p].seen, more);
            }
            share = Math.min(1, sum / phases);
        } else if (declared > 0 && agents.length === 0)
            share = 0;
        let alone = true;
        for (let p = 1; p < phase; p++)
            alone = alone && open(p) === 0;
        return {
            phases: phases,
            phase: phase,
            title: title || (titles[phase] ?? ""),
            units: agents.length,
            done: done,
            running: running,
            share: share,
            seen: by[phase]?.seen ?? 0,
            open: open(phase),
            alone: alone,
            missing: Math.max(0, last - agents.length)
        };
    }

    // ms left of a workflow at `t`, by its estimate (counting down from
    // when that was made), or -1 when there is none. Never below 0: an
    // estimate run out with the workflow still at work stays at 0 (past
    // its estimate) until the next step done says more
    function workflowLeft(a: var, t: real): real {
        if (!a || !(a.left >= 0))
            return -1;
        return Math.max(0, a.left - Math.max(0, t - (a.leftAt || t)));
    }

    // The estimate after a step: {left, leftAt}. From the time gone and the
    // share done, as if what is left goes at the pace so far; not made
    // until an agent is through, `workflowSettle` has gone by and a whole
    // phase's share is done (or `workflowFirst` of it all, if less), nor
    // while the phase at work calls its agents one at a time (`serial`:
    // how many more will come is anyone's guess). Between steps it counts
    // down as it stands (a message comes only when an agent starts or
    // ends, and one can work for minutes in silence): it is made again
    // only when the share has grown, and then half way from the old one
    // to the new, so one quick or slow agent does not throw it about; or
    // when it has run out, and then as it comes.
    function workflowEta(a: var, share: real, g: var, t: real): var {
        const none = {
            left: -1,
            leftAt: 0
        };
        const elapsed = t - Number(a?.started ?? t);
        const was = workflowLeft(a, t);
        const first = Math.min(workflowFirst, 1 / Math.max(1, Number(g?.phases) || 0));
        if (share < 0 || g?.serial || (was < 0 && (share < first || !(g?.done >= 1) || elapsed < workflowSettle)))
            return none;
        const raw = share >= 1 ? 0 : elapsed * (1 - share) / Math.max(share, 0.001);
        if (was <= 0)
            return {
                left: raw,
                leftAt: t
            };
        if (share <= Number(a.share))
            return {
                left: a.left,
                leftAt: a.leftAt
            };
        return {
            left: was + (raw - was) / 2,
            leftAt: t
        };
    }

    // what a workflow's row takes from a list the CLI sent at `t`; with
    // some of the list left out (`omitted`, or numbers the list skips: a
    // long run's) its counts are short, and how far it has got is not
    // told. The share never goes back (an agent called in the phase at
    // work lowers done of called). `crowd`, the most agents of the phase
    // at work not through at once, tells a phase that calls them one at a
    // time (`serial`: two or more called, never two at work together, no
    // earlier phase still at work).
    function workflowStep(a: var, list: var, omitted: int, t: real): var {
        const g = workflowProgress(list);
        const cut = Math.max(0, omitted, g.missing);
        let share = cut > 0 ? -1 : g.share;
        if (share >= 0 && Number(a?.share) >= 0)
            share = Math.max(Number(a.share), share);
        const crowd = g.phase === Number(a?.phase) ? Math.max(Number(a?.crowd) || 0, g.open) : g.open;
        const serial = g.phase > 0 && g.seen >= 2 && crowd <= 1 && g.alone;
        return Object.assign({
            phases: g.phases,
            phase: g.phase,
            phaseTitle: g.title,
            units: g.units,
            unitsDone: g.done,
            unitsRunning: g.running,
            omitted: cut,
            crowd: crowd,
            serial: serial,
            share: share
        }, workflowEta(a, share, {
            done: g.done,
            phases: g.phases,
            serial: serial
        }, t));
    }

    function check(engine = "claude"): void {
        // (an open model's command is claude's)
        if (engine !== "codex" && !auth.running)
            auth.running = true;
        askEngine(engine, true);
    }

    // ask the CLI whether ultracode can be had (dynamic workflows on, and
    // a model that has it): a control request with no message, so no turn
    // and nothing spent. Once for each model a code tab has (the first
    // tab's, unless one is named); asked again after one that got no
    // answer.
    function checkUltracode(model = undefined): void {
        const m = model === undefined ? codeChannel.claudeModel : String(model);
        if (ultracodeFor(m) >= 0)
            return;
        // (one at a time: the others asked once that one is done)
        if (ultraProbe.running) {
            if (ultracodeProbing !== m && !ultracodeWaiting.includes(m))
                ultracodeWaiting = ultracodeWaiting.concat([m]);
            return;
        }
        ultracodeProbing = m;
        let args = [root.command, "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose"];
        if (m !== "")
            args = args.concat(["--model", m]);
        ultraProbe.command = ["sh", "-c", (codeChannel.folder !== "" ? 'cd "$0"' : 'mkdir -p "$0" && cd "$0"') + ' || exit 126; command -v "$1" >/dev/null 2>&1 || exit 127; exec "$@"', codeChannel.directory].concat(args);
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
                    const said = Object.assign({}, root.ultracodeSaid);
                    said[root.ultracodeProbing] = applied.ultracodeAvailable ? 1 : 0;
                    root.ultracodeSaid = said;
                }
                // stdin shut: the CLI leaves
                ultraProbe.stdinEnabled = false;
            }
        }
        onExited: {
            ultraGiveUp.stop();
            // another model was picked while this one was being asked about
            if (root.ultracodeWaiting.length > 0) {
                const next = root.ultracodeWaiting[0];
                root.ultracodeWaiting = root.ultracodeWaiting.slice(1);
                Qt.callLater(root.checkUltracode, next);
            }
        }
    }

    Timer {
        id: ultraGiveUp

        interval: 20000
        onTriggered: if (ultraProbe.running)
            ultraProbe.running = false
    }

    // Ask the CLI how much of the plan is used: a control request with no
    // message, as checkUltracode's, so no turn and nothing spent. Events
    // tell of it only while Claude replies; this is for the panel at rest.
    // Asked when a pane comes on show with the last word older than a
    // minute, and every ten minutes while one stays.
    readonly property bool usageWanted: panes.length > 0 && signedIn && channels.some(c => c.opened && c.engine === "claude")
    // when it was last asked, epoch ms (a CLI too old to say is not asked
    // at every opening)
    property real usageAsked: 0
    onUsageWantedChanged: if (usageWanted && Date.now() - Math.max(usedAt, usageAsked) > 60000)
        Qt.callLater(checkUsage)

    function checkUsage(): void {
        if (usageProbe.running)
            return;
        usageAsked = Date.now();
        // (from a directory of the shell's own and with none of your
        // settings, so no hook or server of a project is started for it)
        usageProbe.command = ["sh", "-c", 'mkdir -p "$0" && cd "$0" || exit 126; command -v "$1" >/dev/null 2>&1 || exit 127; exec "$@"', root.cacheDir + "/usage", root.command, "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--no-session-persistence"];
        usageProbe.stdinEnabled = true;
        usageProbe.running = true;
        usageGiveUp.restart();
    }

    Timer {
        interval: 600000
        repeat: true
        running: root.usageWanted
        // (a turn has just told it: that is as good)
        onTriggered: if (Date.now() - root.usedAt > interval / 2)
            root.checkUsage()
    }

    Process {
        id: usageProbe

        onStarted: write(JSON.stringify({
            type: "control_request",
            request_id: "usage-check",
            request: {
                subtype: "get_usage"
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
                if (m.type !== "control_response" || m.response?.request_id !== "usage-check")
                    return;
                // (an older CLI answers with an error: the events go on
                // telling it)
                root.toldUsage(m.response?.response);
                // stdin shut: the CLI leaves
                usageProbe.stdinEnabled = false;
            }
        }
        onExited: usageGiveUp.stop()
    }

    Timer {
        id: usageGiveUp

        interval: 20000
        onTriggered: if (usageProbe.running)
            usageProbe.running = false
    }

    // what a tool is being used on, in a line
    // what a tool's call is for, in Claude's own words, where it says so
    // beside what it runs (a Bash command's `description`): "" where the
    // description is all the call has to show, and is its row already
    function purpose(tool: string, input: var): string {
        const d = input?.description;
        return d === undefined || d === null || String(d) === summary(tool, input) ? "" : String(d).trim();
    }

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
        // every tab but chat is Claude Code's
        readonly property bool tools: key !== "chat"
        // a name of your own for a Claude Code tab ("" for none: its
        // number), kept with the tab until it is closed (root.renameTab)
        property string label: ""
        // The name of the conversation on it, "" for none: the tab's own as
        // it was given or at the end of a turn there, or the one it came
        // with from the history or another machine. It goes with the
        // conversation, and the tab has its own again after it.
        property string talkName: ""
        // the name file beside the transcript (nameFile) has it
        property bool nameKept: false
        onSessionChanged: nameKept = false
        // the name the tab goes by ("": its number)
        readonly property string goesBy: talkName !== "" ? talkName : label
        // as the plate names it: CLAUDE, CLAUDE CODE, CLAUDE CODE 2 ... or
        // the name you gave it (CODEX CHAT, CODEX, CODEX 2; LOCAL, LOCAL
        // CODE, LOCAL CODE 2 with another engine)
        readonly property string title: name.toUpperCase()
        // the same where there is little room: CODE 2, CODEX 2, LOCAL 2
        readonly property string shortTitle: tools && goesBy !== "" ? title : engine === "codex" ? title.replace(" CHAT", "") : engine === "local" ? title.replace(" CODE", "") : title.replace("CLAUDE ", "")
        // and a notification: Claude, Claude Code, Claude Code 2 ...
        readonly property string name: tools && goesBy !== "" ? goesBy : ownName
        // (what it is called with no name given)
        readonly property string ownName: root.tabName(key, engine)

        // ---- who answers ----

        // as picked on the tab ("": as the setting says), kept with its
        // prefs
        property string pickEngine: ""
        // Who the conversation on it was begun with ("" for none begun):
        // set as its first message goes, kept with it here and in the
        // history. Whatever is picked or set since, it goes on with that.
        property string talkEngine: ""
        // One of an engine this shell does not know (a later shell's),
        // {engine, session, thread} as it was kept, or null: it can be read,
        // and is kept and put away as whose it is. Nobody is sent any of
        // it, and the next message begins a conversation of its own.
        property var foreign: null
        readonly property string engine: root.engineOf(talkEngine || pickEngine || String((tools ? Config.assistant.codeEngine : Config.assistant.engine) ?? ""))
        // over a reply of its
        readonly property string speaker: root.engineHead(engine)
        readonly property bool ready: root.installedOf(engine) && root.signedInOf(engine)
        readonly property var models: root.modelsOf(engine)
        readonly property var efforts: root.effortsOf(engine, model)
        // slash commands of the engine's own, and agents to send
        readonly property bool hasCommands: tools && engine !== "codex"
        readonly property bool hasAgents: tools && (engine === "claude" || (engine === "local" && (root.localTools.length === 0 || root.localTools.some(t => ["Agent", "Task", "Workflow"].includes(t)))))
        // The model and effort picked are the engine's: those of the one on
        // the tab are `pickModel` and `effort`, and the others' wait here,
        // {engine: {model, effort}}.
        property var picks: ({})
        property string picksOf: "claude"
        function allPicks(): var {
            return Object.assign({}, picks, {
                [picksOf]: {
                    model: pickModel,
                    effort: effort
                }
            });
        }
        function takePicks(all: var): void {
            picks = all;
            picksOf = engine;
            pickModel = String(all[engine]?.model ?? "");
            effort = String(all[engine]?.effort ?? "");
        }
        onEngineChanged: if (picksOf !== engine) {
            takePicks(allPicks());
            commands = [];
        }

        // Another engine for this tab, from the next message on. Only while
        // it is idle. What was said on it stays with the engine it was said
        // to: it is put away, as for a new conversation, and the tab begins
        // empty (one put away can be taken back, and goes on as it was).
        // Picked as the setting has it, the tab follows the setting. Says
        // "set", or why not.
        function setEngine(e: string): string {
            if (!root.engines.includes(e))
                return "no such engine: " + e + " (" + root.engines.join(" ") + ")";
            if (e !== engine) {
                if (!idle)
                    return "busy: " + title.toLowerCase() + " is at work; stop it first";
                if ((log.count > 0 || session !== "") && !reset())
                    return root.archiveStore.refusal;
            }
            pickEngine = e === root.engineOf((tools ? Config.assistant.codeEngine : Config.assistant.engine)) ? "" : e;
            root.save();
            return "set";
        }
        // the tab is on the plate (chat and the first code tab always are;
        // root.openTab, closeTab for the rest, kept in the state file)
        property bool opened: key === "chat" || key === "code"
        // nothing under way: no turn, no claude up (or a job's relay on its
        // way), no leave asked, nothing waiting to be sent, no file still
        // being read to go with a message. Only so can the tab be closed.
        readonly property bool idle: !busy && !proc.running && !proc.attaching && job === null && ask === null && queue.length === 0 && later.length === 0 && reading.length === 0
        // to be closed once it is idle (the plate's "are you sure?" said
        // yes to closing it at work: it has been stopped). A call of its
        // own for each tab (Qt.callLater runs one call of a function for
        // all made in the same pass); refused, as when the tab is at work
        // again by then, the closing is off.
        property bool closing: false
        onIdleChanged: {
            // (a moment on: the CLI has written the last of its turn)
            if (idle)
                newerSoon.restart();
            if (idle && closing)
                Qt.callLater(() => {
                    if (closing && root.closeTab(key) !== "closed")
                        closing = false;
                });
        }
        // what it is doing, in a word or two (ipc: assistant tabs)
        readonly property string doing: ask !== null ? "asking leave" : busy ? "working" : lingering ? "agents at work" : unseen ? "new message" : "idle"
        // ultracode can be had with this tab's model (root.checkUltracode)
        readonly property int ultracodeAvailable: tools && engine === "claude" ? root.ultracodeFor(model) : 0
        // what has been said: {role, body, tag, outcome, ref}
        //   role   you | claude | tool | note
        //   tag    a tool's name
        //   outcome  a tool's: run | ok | err | denied
        //   ref    a tool use's id
        // (a Transcript, C++: a ListModel's calls, and a change to one
        // field of one row tells the view only that)
        readonly property Transcript log: Transcript {
            onCountChanged: {
                if (count === 0)
                    ch.began = Date.now();
            }
        }
        // when the log was last empty, epoch ms: another conversation (or
        // another shell) has another, so one who follows it from outside
        // (root.follow) knows the row numbers they have are of no use
        property real began: Date.now()
        property string session: ""
        // where the session was made: it can only be resumed from there
        property string sessionDir: ""
        // Up to when this has what was said in its session, epoch ms: the
        // last word of its own claude, or the last row read from the
        // transcript. What the transcript has from after it was said
        // elsewhere (catchUp). 0: not known, one kept from before this was.
        property real known: 0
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
        // and a workflow's progress, as its last list said (root.workflowStep):
        //   phases  declared in its script (0: none, or not said yet)
        //   phase, phaseTitle  the latest one an agent is at work in
        //   units, unitsDone, unitsRunning  agents called so far, through,
        //           at work (-1 not said); more come with later phases
        //   omitted  agents the CLI left out of the list (a long run's: as
        //           it says, or as the list's numbers skip)
        //   crowd   the most agents of `phase` at work at once so far
        //   serial  `phase` calls its agents one at a time: no estimate
        //   share   0..1 done (by phases), never going back; 1 once done;
        //           -1 not to be told (no phases, a list cut short)
        //   left, leftAt  ms it has left, estimated at leftAt (epoch ms),
        //           counting down from then (root.workflowLeft); -1 while
        //           there is no estimate (yet, or while serial), and once
        //           it has ended
        property var agents: []
        readonly property int agentsRunning: agents.filter(a => a.status === "run").length
        // the workflows of those, in the order they began
        readonly property var workflowsRunning: agents.filter(a => a.kind === "workflow" && a.status === "run")
        // what the CLI has at work in the background, as it last said
        // (agents, workflows, commands): [{id, type}]; one process's
        property var background: []
        // stdin kept open after the reply, for the background's sake (or
        // for messages sent on that the CLI has yet to take up)
        property bool held: false
        // What Claude Code thinks you may say next (assistant.suggestions):
        // the CLI sends it a moment after a turn's result, from a
        // conversation's second turn on, so stdin is kept open that moment
        // longer (`hoping`, a few seconds at most: hope). The box to type
        // in shows it while it is empty, and Tab puts it there. Gone with
        // the next message, turn or conversation; not kept over a restart.
        property string suggestion: ""
        property bool hoping: false
        readonly property bool suggests: Config.assistant.suggestions && engine === "claude"
        function hoped(): void {
            hope.stop();
            if (!hoping)
                return;
            hoping = false;
            if (!busy && !held) {
                ask = null;
                shutInput();
            }
        }
        // sent while the CLI was up (a turn under way, or agents at work
        // after it), and not taken up yet: [{id, shown, said, line}]. The
        // CLI takes one up between two tool calls of the turn, or in a turn
        // of its own after it, and says so (--replay-user-messages): then
        // it goes on the log
        property var queue: []
        // sent while the CLI was leaving (stdin shut): for the next one
        property var later: []
        // The claude of this conversation, run apart from the shell
        // (assistant.detached), or null: {id, base, first, at, dir, engine,
        //   sent, later, always, results, seen}, kept for a shell that comes
        //   back (root.saveLive)
        //   id       the job's name, with the tab's key
        //   base     how many rows the log had when it was started
        //   first, at  the message it was started on, and when
        //   dir      the directory claude was started in
        //   engine   and whose it is (none: claude)
        //   sent     what was written to its stdin after that:
        //            [{id, shown, said, pics, line, hosted, taken}]
        //            (line: what was written, until the host has it, but
        //            for a large one (a picture's bytes); hosted: the host
        //            has it; taken: claude took it up)
        //   later, always  as the properties of those names
        //   results  how many of its replies were delivered
        //   seen     how many of them had been looked at
        property var job: null
        // The number, in the conversation as a whole, of the log's first
        // row: the state file keeps the last 300 rows, and says which row
        // its first one is, so that a job's `base` kept apart from it
        // (the small file) still names the same row.
        property int origin: 0
        // (as many as a transcript is read back with: ROWS in
        // assistant-sessions.py)
        readonly property int keeps: 300
        // claude's stdin is open
        property bool input: false
        // the journal of a job found again is being caught up with: what
        // it holds happened before, and is taken without being acted on
        property bool replaying: false
        // many rows said elsewhere are going on the log (takeNewer): the
        // panes have none of it until they are all there
        property bool filling: false
        // What is kept on file of this tab meanwhile (root.save, saveLive):
        // {job, unseen, conversation}, as they were before the journal was
        // begun, for half of it read is no state to come back to. null
        // when none is being read.
        property var kept: null
        // the ids of the messages the journal has shown so far, {id: true}
        property var heard: ({})
        // the lines of the messages waiting as the journal was begun, by
        // id: this shell's own, where it was only the relay that went
        property var lines: ({})
        // when the record being taken was written, epoch ms (0: now)
        property real stamp: 0
        // the turn is over but the CLI is still up for work in the
        // background, whose reports it brings back in a turn of its own
        // (not the moment it takes to leave after an ordinary reply)
        readonly property bool lingering: !busy && proc.running && (held || agentsRunning > 0)

        // Where a code tab works: the folder picked for it on the plate
        // (root.setFolder, kept with its prefs), or assistant.directory.
        // Chat works in a directory of the shell's own.
        property string folder: ""
        readonly property string directory: tools ? (folder !== "" ? folder : root.expand(String(Config.assistant.directory || "~"))) : root.stateDir + "/assistant"
        // the folder as it resolves (links followed), and the git tree it
        // is in ("" for none, or for a home directory kept in git, where
        // every folder would be in one)
        readonly property string realDirectory: tools ? (CodeFiles.probe(directory).real || directory) : ""
        readonly property string tree: {
            const t = tools ? CodeFiles.projectRoot(realDirectory, [".git"]) : "";
            return t === root.home || t === CodeFiles.probe(root.home).real ? "" : t;
        }
        // the other code tabs open that work in the same folder, however it
        // is spelt, or in the same git tree: one tree and one git index
        // between them
        readonly property var sharing: !tools || !opened ? [] : root.channels.filter(c => c !== ch && c.tools && c.opened && (c.realDirectory === realDirectory || (tree !== "" && c.tree === tree)))
        // (and all of them in this very folder, not only the same tree)
        readonly property bool sharesFolder: sharing.every(c => c.realDirectory === realDirectory)
        // those in another folder of the tree, which the folder's colour
        // does not tell
        readonly property var neighbours: sharing.filter(c => c.realDirectory !== realDirectory)
        // picked on the plate; "" leaves it to the config, then to the CLI
        property string pickModel: ""
        property string effort: ""
        // the model the CLI said it runs on at the last turn, as
        // "claude-fable-5-2" ("" not told)
        property string runModel: ""
        readonly property string model: pickModel || setModelName(engine)
        // as a key names it: an open model's is often a path
        readonly property string modelName: engine === "local" ? model.split("/").pop() : model
        // (what claude would run on here, whoever answers now)
        readonly property string claudeModel: engine === "claude" ? model : String(picks.claude?.model ?? "") || setModelName("claude")
        // the setting's
        function setModelName(e: string): string {
            const a = Config.assistant;
            return String((e === "codex" ? (tools ? a.codexCodeModel : a.codexModel) : e === "local" ? (tools ? a.localCodeModel : a.localModel) : tools ? a.codeModel : a.model) || "");
        }
        // manual | auto | edits | plan (the code tab's)
        property string mode: "manual"
        // the code tab's: Claude may run workflows of many subagents
        property bool ultracode: false
        // what is asked beside the conversation (/btw), and whether the
        // claude that is up can be asked it
        readonly property AsideTalk aside: AsideTalk {
            talk: ch
        }
        readonly property bool takesAsides: proc.running && input && !replaying
        // slash commands, as the CLI named them at the last turn
        property var commands: []
        // waiting to go with the next message:
        // {name, path, kind: image | pdf | text | path, media, data, temp}
        property var attachments: []
        property var reading: []
        // conversations put away: {title, at, session, dir, log, named, tab,
        // name}
        //   named  the title is Claude's few words on the whole of it, not
        //          its first message (assistant.nameModel)
        //   tab    the key of the tab it was on
        //   name   the name you gave it, or "" (talkName)
        // The code tabs share one: the first code tab's, where the others
        // put theirs (shelf), and which `history` is on each.
        property var archive: []
        readonly property var shelf: tools && key !== "code" ? root.code : ch
        // the history these tabs' key lists: the archive, and the
        // conversations Claude Code keeps that it does not have (each
        // `outside`, with its `file`: root.lookOutside), by the shelf's
        // key ("chat", "code")
        // (and those only with claude on the tab, whose they are)
        readonly property var history: root.withOutside(shelf.archive, shelf.key, engine === "claude")

        // the history on show on a pane: what Claude Code keeps is looked
        // for again (only then: nothing is read while no pane shows it)
        function lookOutside(): void {
            if (engine === "claude")
                root.lookOutside(shelf.key);
        }

        // The model, the permission mode and ultracode, changed from the
        // panel's keys. With no claude up they are the next one's, and
        // that is said on the conversation at once. One that is up is
        // asked to change over, the turn under way with it, and it is said
        // once claude has done it (switched), or that it has not.
        // The request's id says what was asked, so that a shell coming
        // back can tell from the answer in the journal.
        readonly property bool listening: proc.running && input && !replaying
        function order(what: string, to: string, request: var): void {
            if (listening)
                proc.say({
                    type: "control_request",
                    request_id: what + "-" + to + "-" + Date.now(),
                    request: request
                });
            else if (!replaying && !proc.attaching)
                note(what, to);
        }
        function setModel(m: string): void {
            if (pickModel === m)
                return;
            pickModel = m;
            // (an effort this model has not)
            if (engine !== "claude" && !efforts.includes(effort))
                effort = "";
            // (none named: the CLI's own)
            order("model", m, model === "" ? {
                subtype: "set_model"
            } : {
                subtype: "set_model",
                model: model
            });
            root.save();
        }
        // the mode before the one claude was asked for last
        property string modeWas: ""
        function setMode(m: string): void {
            if (!(m in root.modes))
                return;
            // (the same again: a claude that is up may have left it since,
            // as the plan mode is left by a plan agreed to. No switch to
            // say, and its answer is nobody's)
            if (m === mode) {
                if (listening)
                    proc.say({
                        type: "control_request",
                        request_id: "again-" + Date.now(),
                        request: {
                            subtype: "set_permission_mode",
                            mode: root.modes[m]
                        }
                    });
                return;
            }
            modeWas = mode;
            mode = m;
            order("mode", m, {
                subtype: "set_permission_mode",
                mode: root.modes[m]
            });
            root.save();
        }

        function setUltracode(on: bool): void {
            if (!tools || on === ultracode)
                return;
            ultracode = on;
            order("ultra", on ? "on" : "off", {
                subtype: "apply_flag_settings",
                settings: {
                    ultracode: on
                }
            });
            root.save();
        }

        // what claude answered to one of these; false: it was no answer to
        // one
        function switched(r: var): bool {
            const of = /^(model|mode|ultra)-(.*)-\d+$/.exec(String(r?.request_id ?? ""));
            if (!of)
                return false;
            const what = of[1], to = of[2];
            if (r.subtype !== "error") {
                note(what, to);
                return true;
            }
            const why = String(r.error ?? "refused");
            if (what === "ultra") {
                add("note", "ultracode: " + why);
            } else if (what === "model") {
                add("note", "not switched to " + called(to) + " in this turn (" + why + "): it has the next one");
            } else {
                add("note", "not switched to " + to + " mode: " + why);
                // (still the mode it was, which is what the key is to say)
                if (!replaying && mode === to && modeWas in root.modes) {
                    mode = modeWas;
                    root.save();
                }
            }
            return true;
        }
        function called(m: string): string {
            const set = m === "" ? setModelName(engine) : "";
            return m !== "" ? "model " + m : "the default model" + (set !== "" ? " (" + set + ")" : "");
        }
        // A switch, on the conversation: a row of the panel's own, tagged
        // with what was switched. Gone on from one to the next with nothing
        // said between, it is one row, on the last.
        function note(what: string, to: string): void {
            const said = what === "ultra" ? "ultracode " + to : "switched to " + (what === "model" ? called(to) : to + " mode");
            const tag = "set-" + what;
            const last = log.count > 0 ? log.get(log.count - 1) : null;
            if (last?.role === "note" && last.tag === tag) {
                log.setProperty(log.count - 1, "body", said);
                log.setProperty(log.count - 1, "at", now());
            } else {
                add("note", said, tag);
            }
            if (!replaying)
                root.save();
        }

        // ---- the desktop notification ----

        onUnseenChanged: {
            if (!unseen && noticeOf === "reply")
                withdraw();
            // (for a shell that comes back: not new to it)
            if (!unseen && job && !replaying)
                job.seen = proc.results;
            if (!replaying)
                root.saveLive();
        }
        onAskChanged: {
            if (ask !== null) {
                if (!replaying)
                    noticeSoon(false);
            } else if (noticeOf === "ask") {
                withdraw();
            }
        }
        onInViewChanged: {
            if (inView && noticeOf === "ask")
                withdraw();
            if (inView)
                newerSoon.start();
        }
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
                // (a switch is no word on how the turn went)
                if (r.role === "note" && r.tag !== "")
                    continue;
                if (failed ? r.role === "note" : r.role === "claude" && r.body.trim() !== "")
                    return i;
                if (any < 0 && r.role !== "tool")
                    any = i;
            }
            return any;
        }

        // post one, in place of the one up for this tab
        function post(kind: string): void {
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

        // (one naming of a conversation put away: Channel.nameLater)
        readonly property Component namerMaker: Component {
            Process {
                id: nm

                property var channel
                property real at: 0
                property string prompt: ""

                running: true
                stdinEnabled: true
                onStarted: {
                    write(prompt);
                    // stdin shut: the CLI takes the prompt and answers
                    stdinEnabled = false;
                }
                stdout: StdioCollector {
                    id: nameSaid
                }
                onExited: code => {
                    if (code === 0)
                        nm.channel.named(nm.at, nameSaid.text);
                    else
                        Logger.warn("assistant", `naming a conversation: exit ${code}`);
                    nm.destroy();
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
                            ShellState.assistantNoticed(ch.key);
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

        // now, or when the record being taken was written
        function now(): real {
            return stamp > 0 ? stamp : Date.now();
        }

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
                    started: now(),
                    ended: 0,
                    took: -1,
                    tokens: -1,
                    tools: -1,
                    last: "",
                    doing: "",
                    model: "",
                    summary: "",
                    phases: 0,
                    phase: 0,
                    phaseTitle: "",
                    units: -1,
                    unitsDone: -1,
                    unitsRunning: -1,
                    omitted: 0,
                    share: -1,
                    left: -1,
                    leftAt: 0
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
                    // (one with only an agent's count of tool calls,
                    // workflow_agent_tool_calls, leaves the progress be)
                    progressed(id, m, p);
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
                    windUp(id, p);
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
                        p.ended = now();
                    progressed(id, m, p);
                    windUp(id, p);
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

        // a workflow's list of phases and agents, into its row's patch
        function progressed(id: string, m: var, into: var): void {
            const a = agents.find(x => x.id === id);
            if (a && a.kind === "workflow" && Array.isArray(m.workflow_progress))
                Object.assign(into, root.workflowStep(a, m.workflow_progress, Number(m.workflow_progress_omitted ?? 0) || 0, now()));
        }

        // a workflow over (the patch says it is no longer at work): no
        // time left to tell; done, it is all done
        function windUp(id: string, into: var): void {
            if (into.status === undefined || into.status === "run")
                return;
            const a = agents.find(x => x.id === id);
            if (!a || a.kind !== "workflow")
                return;
            into.left = -1;
            into.leftAt = 0;
            if (into.status === "done")
                into.share = 1;
        }

        // the CLI gone: whatever it had not reported on is over too
        function orphan(): void {
            if (agentsRunning === 0)
                return;
            agents = agents.map(a => a.status !== "run" ? a : Object.assign({}, a, {
                    status: stopped ? "stopped" : "ended",
                    ended: now(),
                    left: -1,
                    leftAt: 0
                }));
        }

        // ---- attachments ----

        // Whether `path` is a picture this shell saved from the clipboard:
        // right in its cache folder, under the name the attach script
        // gives. Only such a file is ever removed after use: what says a
        // file is temporary is text read from a script, and the clipboard
        // is anyone's to fill.
        function ours(path: string): bool {
            const cut = path.lastIndexOf("/");
            return path.slice(0, cut) === root.cacheDir && /^clipboard-[0-9]{6}-[0-9]+\.(png|jpeg|webp|gif)$/.test(path.slice(cut + 1));
        }

        function attach(path: string, temp = false): void {
            if (path === "" || attachments.some(a => a.path === path) || reading.some(r => r.path === path))
                return;
            reading = reading.concat([
                {
                    path: path,
                    temp: temp && ours(path)
                }
            ]);
            readNext();
        }

        function readNext(): void {
            if (reader.running || reading.length === 0)
                return;
            reader.command = ["sh", root.attachScript, "read", reading[0].path, tools ? "code" : "chat"];
            reader.running = true;
        }

        function detach(i: int): void {
            const a = attachments[i];
            if (a?.temp)
                Quickshell.execDetached(["rm", "-f", "--", a.path]);
            attachments = attachments.filter((_, n) => n !== i);
        }

        // another name for one, given on the plate: what Claude is told
        // it is called (a picture has no name of its own to it otherwise)
        function rename(i: int, name: string): void {
            const to = name.replace(/[\n\r\t]+/g, " ").trim().slice(0, 120);
            if (!attachments[i] || to === "" || to === attachments[i].name)
                return;
            attachments = attachments.map((a, n) => n !== i ? a : Object.assign({}, a, {
                    name: to,
                    named: true
                }));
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
            onExited: root.timed("reading an attachment", arrived)
            function arrived(): void {
                const job = ch.reading[0];
                ch.reading = ch.reading.slice(1);
                const out = readSaid.text;
                const nl = out.indexOf("\n");
                const head = (nl < 0 ? out : out.slice(0, nl)).split(" ");
                const data = nl < 0 ? "" : out.slice(nl + 1);
                const name = job.path.split("/").pop();
                if (head[0] === "B")
                    ch.attachments = ch.attachments.concat([
                        {
                            name: name,
                            path: job.path,
                            kind: head[1] === "application/pdf" ? "pdf" : "image",
                            media: head[1],
                            data: data.trim(),
                            temp: job.temp
                        }
                    ]);
                else if (head[0] === "T")
                    ch.attachments = ch.attachments.concat([
                        {
                            name: name,
                            path: job.path,
                            kind: "text",
                            data: data,
                            temp: job.temp
                        }
                    ]);
                else if (head[0] === "P")
                    ch.attachments = ch.attachments.concat([
                        {
                            name: name,
                            path: job.path,
                            kind: "path",
                            temp: false
                        }
                    ]);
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
                    } else if (line.startsWith("E ")) {
                        // (a picture too long to send: said, not pasted as words)
                        ch.add("note", line.slice(2));
                        any = true;
                    }
                }
                if (!any)
                    root.pasteText();
            }
        }

        // ---- past conversations ----

        // put the conversation on the plate away: named by its first
        // message at once, and by Claude's few words on it once they come.
        // (`thread`: the session, where it is not Claude's; as in dump)
        // False, and nothing put away, while the archive file can't be read
        // (root.archiveStore: the caller leaves the conversation as it is);
        // true too when there is nothing to put away.
        function shelve(): bool {
            let title = "";
            let reply = "";
            let any = session !== "" || foreign !== null;
            for (let i = 0; i < log.count && title === ""; i++) {
                const r = log.get(i);
                any = any || r.role !== "note";
                if (r.role === "you")
                    title = r.body.split("\n")[0].slice(0, 120);
                else if (r.role === "claude" && reply === "")
                    reply = r.body.trim().split("\n")[0].slice(0, 120);
            }
            // (a turn so long that your message is no longer among the rows
            // kept: named by what is left of it)
            if (title === "" && any)
                title = talkName || reply || "A conversation with " + root.engineCalled(engine, true);
            if (title === "")
                return true;
            if (!root.archiveStore.canChange())
                return false;
            const at = Date.now();
            shelf.archive = [
                {
                    title: title,
                    at: at,
                    session: foreign ? foreign.session : engine === "claude" ? session : "",
                    thread: foreign ? foreign.thread : engine === "claude" ? "" : session,
                    dir: sessionDir,
                    log: dump().log,
                    engine: foreign?.engine || talkEngine || engine,
                    known: known,
                    named: false,
                    tab: key,
                    name: talkName,
                    nameKept: nameKept
                }
            ].concat(shelf.archive).slice(0, 40);
            root.saveArchive();
            nameLater(at);
            return true;
        }

        // What was said, for the name: your messages and Claude's replies,
        // the start and the end of a long one.
        function transcript(): string {
            let t = "";
            for (let i = 0; i < log.count; i++) {
                const m = log.get(i);
                if (m.role === "you" || m.role === "claude")
                    t += (m.role === "you" ? "User: " : engine === "claude" ? "Claude: " : "Assistant: ") + m.body + "\n\n";
            }
            return t.length > 8000 ? t.slice(0, 4000) + "\n[...]\n\n" + t.slice(-4000) : t;
        }

        // Ask a small model (assistant.nameModel) for a few words on it:
        // one turn, no tools, no session kept, in a directory of its own
        // so no CLAUDE.md is read. Nothing comes back, or the model is
        // "": the first message stays the name. A conversation with an open
        // model is named by that model: it is never sent to Anthropic; and
        // one with Codex keeps its first message.
        function nameLater(at: real): void {
            const model = String(Config.assistant.nameModel || "");
            const said = transcript();
            if (model === "" || said === "" || engine === "codex" || foreign !== null)
                return;
            // (a small model, given Claude Code's own long prompt, names that)
            const cli = engine === "local" ? root.localClaude(ch.model).concat(["-p", "--system-prompt", "You give conversations short names. You answer with the name alone."]) : [root.command, "-p", "--model", model];
            const prompt = "Name this conversation for a list of past conversations: three to six plain words saying what it was about, in sentence case, with no quotes and no full stop. Answer with the name alone.\n\n<conversation>\n" + said + "</conversation>";
            ch.namerMaker.createObject(ch, {
                channel: ch,
                at: at,
                prompt: prompt,
                command: ["sh", "-c", 'mkdir -p "$0" && cd "$0" || exit 126; command -v "$1" >/dev/null 2>&1 || exit 127; if command -v timeout >/dev/null 2>&1; then exec timeout 120 "$@"; fi; exec "$@"', root.cacheDir + "/namer"].concat(cli, ["--output-format", "text", "--no-session-persistence", "--tools", "", "--disable-slash-commands", "--strict-mcp-config"])
            });
        }

        // the name came: the archive row put away at `at` takes it
        function named(at: real, said: string): void {
            const line = said.split("\n").map(l => l.trim()).find(l => l !== "") ?? "";
            const name = line.replace(/^[#*\s]+/, "").replace(/^["'“‘]+|["'”’.]+$/g, "").trim().slice(0, 80);
            // (a side effect of putting it away: not refused aloud)
            if (name === "" || !root.archiveStore.canWrite() || !shelf.archive.some(a => a.at === at))
                return;
            shelf.archive = shelf.archive.map(a => a.at === at ? Object.assign({}, a, {
                    title: name,
                    named: true
                }) : a);
            root.saveArchive();
        }

        // the row `i` in `history` stands for, in the archive as it is once
        // the file was looked at (an outside change taken there may have
        // moved it): its place now, or -1 when it is gone (or refused)
        function placeOf(i: int): int {
            const want = history[i];
            if (!want || want.outside || !root.archiveStore.canChange())
                return -1;
            return shelf.archive.findIndex(a => a.at === (want.put ?? want.at) && a.title === want.title && a.session === want.session);
        }

        // take one back out: what is on the plate is put away in its place
        // (`i` in `history`: a code tab takes one put away by any of them)
        function resume(i: int): void {
            if (busy)
                return;
            // (one Claude Code keeps: read first, taken up once it is)
            if (history[i]?.outside) {
                root.readOutside(ch, history[i]);
                return;
            }
            const at = placeOf(i);
            if (at < 0)
                return;
            const old = shelf.archive[at];
            shelf.archive = shelf.archive.filter((_, n) => n !== at);
            shelve();
            root.saveArchive();
            clear();
            restore(old);
            goBack(String(old.dir ?? ""));
            root.save();
            catchUp();
        }

        // A conversation Claude Code keeps, read (root.readOutside): what
        // is on the plate is put away as for a new one, and this one put
        // on the plate with its session, to go on from the next message
        // (claude --resume, in the folder it was had in). Not with the tab
        // at work meanwhile, nor a session another tab has taken up since.
        function takeOutside(entry: var, j: var): void {
            const sid = String(j.session ?? "");
            if (busy || sid === "" || root.channels.some(c => c.opened && c.session === sid))
                return;
            if (!shelve())
                return;
            clear();
            restore({
                session: sid,
                // (chat's are only those of its own folder: root.lookOutside)
                dir: tools ? String(j.dir ?? entry.dir ?? "") : directory,
                first: j.first,
                known: j.log.reduce((a, r) => Math.max(a, Number(r?.at) || 0), 0),
                log: j.log
            });
            add("note", "from Claude Code's own record of it (" + root.tilde(String(entry.file)) + "): the next message goes on with its session");
            goBack(sessionDir);
            takeName();
            root.save();
        }

        // ---- its name, on every machine ----

        // The name you gave the conversation is kept beside its transcript,
        // in <session>.name.json ({"name": ""} for one taken back), so it is
        // wherever the transcript is synced. Not in the transcript, though
        // Claude Code has a record for that (custom-title): a claude no
        // shell knows of, in a terminal or on the other laptop, may be
        // writing there, and a line put in beside its own makes Syncthing
        // keep one of the two files and lose the other's turns. In a file of
        // its own the most there is to lose is a name.
        readonly property FileView nameFile: FileView {
            property int error: FileViewError.Success

            path: ch.tools && ch.transcriptFile !== "" ? ch.transcriptFile.replace(/jsonl$/, "name.json") : ""
            // (a few bytes, read and written there and then)
            preload: false
            blockAllReads: true
            blockWrites: true
            atomicWrites: true
            printErrors: false
            watchChanges: path !== ""
            onLoaded: error = FileViewError.Success
            onLoadFailed: err => error = err
            onSaveFailed: err => error = err
            onFileChanged: ch.nameSoon.restart()
        }
        readonly property Timer nameSoon: Timer {
            interval: 200
            onTriggered: ch.takeName()
        }

        // what the file holds: whether it is there, and the name (null: none
        // that can be read)
        function readName(): var {
            nameFile.error = FileViewError.Success;
            nameFile.reload();
            const text = nameFile.text();
            if (nameFile.error !== FileViewError.Success)
                return {
                    there: nameFile.error !== FileViewError.FileNotFound,
                    name: null
                };
            let name = null;
            try {
                name = JSON.parse(text)?.name;
            } catch (e) {}
            return {
                there: true,
                name: typeof name === "string" ? name : null
            };
        }

        // The name as the file has it, which may be from another machine. A
        // tab that was named with the conversation goes along with it.
        function takeName(): void {
            if (nameFile.path === "")
                return;
            const said = readName().name;
            if (said === null)
                return;
            const name = root.fitName(said, ch);
            const along = nameKept && label === talkName;
            nameKept = true;
            if (name === talkName)
                return;
            talkName = name;
            if (along && (name !== "" || said === ""))
                label = name;
            root.save();
        }

        // Put the conversation's name in the file: over the one there only
        // as you give it (`over`), else that one is taken. Not before there
        // is a transcript to go beside: at the end of a turn, then.
        function keepName(over = false): void {
            if (nameFile.path === "" || (!over && (nameKept || talkName === "")))
                return;
            const there = readName().there;
            if (there && !over) {
                takeName();
                return;
            }
            if ((!there && talkName === "") || CodeFiles.probe(transcriptFile).exists !== true)
                return;
            nameFile.error = FileViewError.Success;
            nameFile.setText(JSON.stringify({
                name: talkName
            }) + "\n");
            nameKept = nameFile.error === FileViewError.Success;
            if (!nameKept)
                Logger.warn("assistant", `couldn't write ${nameFile.path}: ${FileViewError.toString(nameFile.error)}; the conversation keeps its name on this machine only`);
        }

        // ---- carried on elsewhere ----

        // The transcript of its session ("": none, or not one of Claude
        // Code's), and how it was when it was last read: the path and size.
        readonly property string transcriptFile: opened && engine === "claude" ? root.transcriptOf(session, sessionDir) : ""
        property string lookedAt: ""
        // A message was sent before the transcript was read: the time in
        // which something may have been said elsewhere, {file, from, to,
        // sure}, or null (`sure`: `from` was `known`, not a guess)
        property var missed: null
        // The rows at the end were said elsewhere: the row of the note over
        // them, under which more go (a terminal's come a few at a time).
        // -1: they are the tab's own.
        property int elsewhere: -1
        // (it changes: at once while a turn of its own runs, and that is
        // no news; else by another claude, or Syncthing)
        readonly property FileView transcriptWatch: FileView {
            path: ch.transcriptFile
            // (never read here: it can be hundreds of MB)
            preload: false
            printErrors: false
            watchChanges: ch.transcriptFile !== ""
            // (not while nobody looks: it is read as the tab comes on show,
            // onInViewChanged, and a message sent before that says what may
            // have been missed, launch)
            onFileChanged: if (ch.idle && ch.inView)
                ch.newerSoon.start()
        }
        // (one reading for many changes, a file still being written)
        readonly property Timer newerSoon: Timer {
            interval: 1500
            onTriggered: ch.catchUp()
        }

        // The conversation may have been carried on elsewhere, in a
        // terminal or on another machine: what its transcript has and the
        // tab has not is read (root.readNewer) and added (takeNewer). Only
        // with the tab idle, and only a transcript that changed since.
        function catchUp(): void {
            if (root.loaded)
                takeName();
            if (!root.loaded || !idle || replaying || transcriptFile === "")
                return;
            const is = CodeFiles.probe(transcriptFile);
            const looked = transcriptFile + ":" + is.size;
            if (is.exists !== true || is.dir === true || looked === lookedAt)
                return;
            const last = lastSaid();
            root.readNewer({
                channel: ch,
                session: session,
                file: transcriptFile,
                looked: looked,
                // (a tab from before `known` was kept looks for its own
                // last message there, said within ten minutes of it)
                since: missed ? Math.min(missed.from, known) : known > 0 ? known : Math.max(0, last.at - 600000),
                // when its last message was, to be looked for there
                last: last.row >= 0 ? log.get(last.row).at : 0
            });
        }

        // its last message, yours or Claude's: its row (-1: none), and when
        // the last row that is not the panel's own was
        function lastSaid(): var {
            let row = -1;
            let at = 0;
            for (let i = 0; i < log.count; i++) {
                const m = log.get(i);
                if (m.role === "note")
                    continue;
                at = Math.max(at, m.at);
                if (m.role !== "tool" && m.tag === "")
                    row = i;
            }
            return {
                row: row,
                at: at
            };
        }

        // whether a row of the transcript is this row of the tab's
        function sameRow(mine: var, r: var): bool {
            const plain = t => String(t ?? "").replace(/(^|\n)⎘ [^\n]*$/, "").replace(/\s+/g, " ").trim().slice(0, 2000);
            return mine.role === r.role && plain(mine.body) === plain(r.body) && (!(mine.at > 0) || !(r.at > 0) || Math.abs(mine.at - r.at) < 600000);
        }

        // What of the transcript's rows the tab has not: those from after
        // `known`; for a tab from before that was kept, those after its own
        // last message, or, with that not found there, from the first
        // message of yours after it (in doubt, nothing).
        function newerRows(rows: var): var {
            if (known > 0) {
                const gap = missed?.file === transcriptFile ? rows.filter(r => r.at > missed.from && r.at < missed.to) : [];
                const from = missed?.sure ? 0 : gap.findIndex(r => r.role === "you");
                return (from < 0 ? [] : gap.slice(from)).concat(rows.filter(r => r.at > known));
            }
            const last = lastSaid();
            if (last.at === 0 && last.row < 0)
                return rows;
            const own = last.row >= 0 ? rows.findIndex(r => sameRow(log.get(last.row), r)) : -1;
            if (own >= 0)
                return rows.slice(own + 1).filter(r => r.at > last.at);
            const next = last.at > 0 ? rows.findIndex(r => r.role === "you" && r.at > last.at) : -1;
            return next >= 0 ? rows.slice(next) : [];
        }

        // The transcript as read, for the session and the file it was asked
        // for. The tab keeps every row of its own: the new ones go after
        // them, under a note that says where they are from. A restart brings
        // back the last `keeps` rows (dump), so of what was said elsewhere
        // only the end is taken where all of it would push the note and the
        // tab's own last rows out of those: the transcript has the rest,
        // and the note says so. The tab's own it may not have.
        function takeNewer(want: var, j: var): void {
            if (!idle || replaying || session !== want.session || transcriptFile !== want.file)
                return;
            lookedAt = want.looked;
            const rows = j.log.filter(r => r && ["you", "claude", "tool", "note"].includes(r.role));
            // (a call that had no result yet when it was read has one now)
            const went = {};
            for (const r of rows)
                if (r.role === "tool" && r.outcome === "ok")
                    went[r.at + " " + r.body] = true;
            for (let i = Math.max(0, log.count - rows.length); i < log.count; i++) {
                const m = log.get(i);
                if (m.role === "tool" && m.outcome === "err" && went[m.at + " " + m.body])
                    log.setProperty(i, "outcome", "ok");
            }
            const more = newerRows(rows);
            const last = lastSaid();
            const before = missed !== null && more.length > 0 && more[0].at < missed.to;
            // (what it knew ends here; read from later on, some is not read)
            const from = missed ? missed.from : known > 0 ? known : last.at;
            missed = null;
            if (more.length === 0)
                return;
            known = more.reduce((a, r) => Math.max(a, Number(r.at) || 0), known);
            // (more than a few: off the view, or it makes every one of them)
            filling = more.length > 20;
            const notes = [];
            if (last.row < 0 && last.at === 0) {
                // (nothing said on the tab, only the panel's own words on
                // where it is from: those go under it)
                for (let i = 0; i < log.count; i++)
                    notes.push(log.get(i).body);
                log.clear();
                origin = Math.max(0, Number(j.first) || 0);
                notes.push("what was said before is from Claude Code's own record of it (" + root.tilde(want.file) + ")");
                elsewhere = -1;
            } else {
                const record = "Claude Code's own record of it";
                const end = record + ", the end of it only: what came between is not shown";
                const at = elsewhere >= 0 ? elsewhere : log.count;
                const under = log.count - at - (elsewhere >= 0 ? 1 : 0);
                const over = Math.max(0, under + more.length - (keeps - 1 - Math.min(20, at)));
                const gone = rows[0].at > from && (j.first > 0 || j.whole !== true);
                const cut = over > 0 || gone;
                if (elsewhere < 0) {
                    more.splice(0, over);
                    add("note", "carried on outside this panel" + (before ? " before your last message" : "") + ": what follows is from " + (cut ? end : record) + inRecord(last.row, rows, want, j, gone));
                    elsewhere = at;
                } else if (cut) {
                    // (the oldest that came under the note before go first)
                    const old = Math.min(over, under);
                    log.remove(at + 1, old);
                    origin += old;
                    more.splice(0, over - old);
                    const said = log.get(at).body;
                    if (!said.includes(end))
                        log.setProperty(at, "body", said.replace(record, end));
                }
            }
            for (const r of more)
                add(String(r.role), String(r.body ?? ""), String(r.tag ?? ""), String(r.outcome ?? ""), "", Number(r.at) > 0 ? Number(r.at) : 0, String(r.why ?? ""));
            for (const n of notes)
                add("note", n);
            filling = false;
            root.save();
        }

        // What the note says of the tab's last message (its row; -1: none)
        // where the transcript has it not: looked for in the rows, and in
        // what was said about then before them (`beside`: null where it was
        // not read as far back as that). (`gone`: there is more between it
        // and the rows)
        function inRecord(row: int, rows: var, want: var, j: var, gone: bool): string {
            const mine = row >= 0 ? log.get(row) : null;
            if (mine === null || rows.concat(j.beside ?? []).some(r => sameRow(mine, r)))
                return "";
            if (rows[0].at <= mine.at || (Array.isArray(j.beside) && want.last === mine.at))
                return ". The last message over this is not in that record: Claude may not know of it";
            return gone ? ". Whether the last message over this is in that record could not be told" : "";
        }

        // A code tab goes back to the folder the conversation was had in,
        // where alone its session can go on (launch): the setting's when
        // that is the one, if that folder is still there.
        function goBack(made: string): void {
            if (tools && session !== "" && made !== "" && made !== directory) {
                if (root.isFolder(made)) {
                    folder = made === root.expand(String(Config.assistant.directory || "~")) ? "" : made;
                    add("note", "working in " + root.tilde(made) + " again, where this conversation was had");
                } else {
                    add("note", root.tilde(made) + ", where this conversation was had, is not there: the next message starts a new session in " + root.tilde(directory));
                }
            }
        }

        // The bin on a row: one put away is forgotten, and its session
        // (and one Claude Code keeps, which is never written to) is left
        // out of what is found there from then on (root.hiddenSessions).
        function forget(i: int): void {
            const want = history[i];
            if (want?.outside) {
                if (root.archiveStore.canChange()) {
                    root.hide(String(want.session));
                    root.saveArchive();
                }
                return;
            }
            const at = placeOf(i);
            if (at < 0)
                return;
            root.hide(String(shelf.archive[at].session ?? ""));
            shelf.archive = shelf.archive.filter((_, n) => n !== at);
            root.saveArchive();
        }

        // `at`: when it was said, epoch ms (0: not known, a conversation
        // kept from before messages were timed)
        // (`why`: what a tool's call is for, root.purpose)
        // (`pics`: the pictures a message of yours was sent with, as JSON:
        // [{path, name}], shown over its words; their paths only, never
        // their bytes, so the state file stays small)
        function add(role: string, body: string, tag = "", outcome = "", ref = "", at = -1, why = "", pics = ""): int {
            log.append({
                role: role,
                body: body,
                tag: tag,
                outcome: outcome,
                ref: ref,
                at: at >= 0 ? at : now(),
                why: why,
                pics: pics
            });
            return log.count - 1;
        }

        // a message as the CLI reads it: the pictures and papers first,
        // then the words. The id comes back when the CLI takes it up.
        function make(said: string, sent: var): var {
            const content = [];
            const paths = [];
            const pics = [];
            for (const a of sent) {
                // (a picture or a PDF goes as its bytes: the name you gave
                // it goes before it, in words)
                if (a.named && (a.kind === "image" || a.kind === "pdf"))
                    content.push({
                        type: "text",
                        text: (a.kind === "pdf" ? "Attached document" : "Attached picture") + " \"" + a.name + "\":"
                    });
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
                    paths.push(a.path + (a.named ? " (called \"" + a.name + "\")" : ""));
                // A picture is shown on the conversation by its path: one
                // pasted in is kept where it was saved (the cache, pruned
                // by age: pruneClips) for that, and any other temporary
                // file goes now.
                if (a.kind === "image")
                    pics.push({
                        path: a.path,
                        name: a.name
                    });
                else if (a.temp)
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
                pics: pics.length > 0 ? JSON.stringify(pics) : "",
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

        // What a code tab's claude is told of where it is, beside its own
        // system prompt (--append-system-prompt, each turn): the panel,
        // which tab it is and its folder, and the other code tabs open,
        // each a session of its own, and their folders. Kept short.
        function introduction(): string {
            const others = root.channels.filter(c => c !== ch && c.tools && c.opened);
            const kind = [ch].concat(others).every(c => c.engine === "claude") ? "Claude Code tab" : "code tab";
            return "Your replies are shown in a narrow side panel of the user's desktop shell, not a terminal: keep them short, and keep lines of code and tables narrow. " + "You are the panel's \"" + name + "\" tab, working in " + root.tilde(directory) + ". " + (others.length === 0 ? "No other " + kind + " is open." : "Other " + kind + "s open, each a session of its own: " + others.map(c => "\"" + c.name + "\" in " + root.tilde(c.directory)).join(", ") + ". The user may pass a message from one tab to another; it says so.") + (engine === "local" ? " " + whoItIs() : "");
        }

        // an open model is not to say it is Claude, whatever the program it
        // is run through says over this
        function whoItIs(): string {
            return "You are " + (model !== "" ? "the open model " + model : "an open model") + ", running on the user's own model server. You are not Claude, and were not made by Anthropic: Claude Code is only the program you are run through.";
        }

        // a CLI started on the first of these; the rest wait on its stdin
        function launch(entries: var): void {
            // (not in the middle of what was said to somebody else, unless
            // the history's file can't be read)
            if (foreign !== null && !reset())
                foreign = null;
            // (what was said elsewhere and is not read yet is read after
            // this turn: `known` moves past it now)
            if (missed === null && transcriptFile !== "" && transcriptFile + ":" + CodeFiles.probe(transcriptFile).size !== lookedAt)
                missed = {
                    file: transcriptFile,
                    from: known > 0 ? known : lastSaid().at,
                    to: Date.now(),
                    sure: known > 0
                };
            elsewhere = -1;
            // (the conversation's from here on)
            talkEngine = engine;
            const base = log.count;
            add("you", entries[0].shown, "", "", "", -1, "", entries[0].pics ?? "");
            begin("STARTING");
            if (session !== "" && sessionDir !== directory)
                session = "";
            queue = entries.slice(1);
            proc.message = entries.map(e => e.line).join("\n");
            proc.direct = inFolder(cliArgs());
            // (a new process: nothing in its background yet)
            background = [];
            held = false;
            proc.agentsBase = agents.length;
            // apart from the shell, as a job of its own; or as its child
            job = !Config.assistant.detached || root.hostFailed ? null : {
                id: Date.now().toString(36) + Math.floor(Math.random() * 1679616).toString(36),
                base: base,
                first: entries[0].shown,
                at: Date.now(),
                dir: directory,
                engine: engine,
                // (with no line: the host gets all of these or none)
                sent: entries.slice(1).map(e => slip(e, false)),
                results: 0,
                seen: 0
            };
            // On file before it is started: no job runs that a shell coming
            // back would not know of. (A job has the message itself, in the
            // small file; with none it is the log that keeps it.)
            if (job)
                root.keepLive();
            else
                root.save();
            run(job ? root.relay.concat(["run", "--key", key, "--id", job.id, "--first", String(entries.length)], root.lean ? ["--lean"] : [], ["--"], proc.direct) : proc.direct);
        }

        // The command line for this conversation as it stands (its engine,
        // session, model, effort, mode). An open model's is claude's, with
        // what puts it on the server before it (root.localClaude).
        function cliArgs(): var {
            if (engine === "codex")
                return codexArgs();
            const own = engine === "local";
            let args = (own ? root.localClaude(model) : [root.command]).concat(["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--replay-user-messages"]);
            if (session !== "" && sessionDir === directory)
                args = args.concat(["--resume", session]);
            if (model !== "" && !own)
                args = args.concat(["--model", model]);
            if (effort !== "" && !own)
                args = args.concat(["--effort", effort]);
            if (tools)
                args = args.concat(["--permission-mode", root.modes[mode] ?? "manual", "--permission-prompt-tool", "stdio", "--disallowedTools", "AskUserQuestion,EnterWorktree,ExitWorktree", "--append-system-prompt", introduction()]);
            // (Claude Code's whole list is a longer prompt than many a
            // local model has room for)
            if (tools && own && root.localTools.length > 0)
                args = args.concat(["--tools", root.localTools.join(",")]);
            // (a settings layer over the user's own, for this process)
            if (tools && ultracode && !own)
                args = args.concat(["--settings", JSON.stringify({
                        ultracode: true
                    })]);
            if (!tools)
                args = args.concat(["--tools", "", "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands", "--system-prompt", chatPrompt()]);
            if (suggests)
                args = args.concat(["--prompt-suggestions"]);
            return args;
        }
        function codexArgs(): var {
            let args = root.codexBridge;
            if (session !== "" && sessionDir === directory)
                args = args.concat(["--resume", session]);
            if (model !== "")
                args = args.concat(["--model", model]);
            if (effort !== "")
                args = args.concat(["--effort", effort]);
            return args.concat(tools ? ["--permission-mode", root.modes[mode] ?? "manual", "--instructions", introduction()] : ["--chat", "--instructions", chatPrompt()]);
        }
        // the whole system prompt of the tab that only talks
        function chatPrompt(): string {
            return (engine === "claude" ? "You are Claude, made by Anthropic, answering" : engine === "codex" ? "You are Codex, OpenAI's assistant, answering" : whoItIs() + " You are answering") + " in a narrow side panel of the user's Linux desktop shell. You have no tools here: you cannot read files, run commands or browse. Keep answers short and to the point, in Markdown, with lines of code kept narrow.";
        }
        // and as it is run, in the tab's folder
        function inFolder(args: var): var {
            // (a folder picked for the tab is not made again if it has gone)
            return ["sh", "-c", (folder !== "" ? 'cd "$0"' : 'mkdir -p "$0" && cd "$0"') + ' || exit 126; command -v "$1" >/dev/null 2>&1 || exit 127; exec "$@"', directory].concat(args);
        }

        // What the job keeps of a message for claude's stdin (job.sent),
        // with the line itself if the host may never get it. Not a large
        // one: the file is written while the shell waits.
        function slip(e: var, line: bool): var {
            const w = {
                id: e.id,
                shown: e.shown,
                said: e.said,
                pics: e.pics ?? ""
            };
            if (line && e.line.length < 256 * 1024)
                w.line = e.line;
            return w;
        }
        function noteSent(w: var): void {
            job.sent = job.sent.concat([w]);
            if (kept?.job)
                kept.job.sent = kept.job.sent.concat([Object.assign({}, w)]);
        }

        // start the process: claude itself, or the relay of a job
        function run(command: var): void {
            proc.due = false;
            proc.framed = job !== null;
            proc.hello = false;
            proc.over = false;
            proc.ended = false;
            proc.first = false;
            proc.results = 0;
            proc.command = command;
            replaying = false;
            kept = null;
            input = proc.message !== "";
            proc.stdinEnabled = true;
            proc.running = true;
        }

        // The shell is back and the job is still there, running or over:
        // its relay, from the journal's first record. The hello it begins
        // with rewinds the conversation; no hello, and the job is gone.
        function reattach(): void {
            if (!job || proc.running) {
                proc.attaching = false;
                return;
            }
            proc.message = "";
            // (a shell that has just come back has no agents listed)
            if (!proc.attaching)
                proc.agentsBase = 0;
            proc.attaching = true;
            run(root.relay.concat(["attach", "--key", key, "--id", job.id], root.lean ? ["--lean"] : []));
        }

        // The conversation as it stood when the job was started: what the
        // journal says is then taken from its first record, as it was the
        // first time.
        function rewind(): void {
            const j = job;
            const was = carried();
            kept = {
                job: Object.assign({}, was.job, {
                    sent: was.job.sent.map(e => Object.assign({}, e))
                }),
                unseen: was.unseen,
                conversation: dump()
            };
            heard = {};
            const own = {};
            for (const e of queue)
                own[e.id] = e.line;
            lines = own;
            replaying = true;
            if (log.count > j.base)
                log.remove(j.base, log.count - j.base);
            stamp = Number(j.at) || 0;
            add("you", String(j.first ?? ""));
            stamp = 0;
            begin("STARTING");
            queue = [];
            agents = agents.slice(0, proc.agentsBase);
            background = [];
            held = false;
            input = true;
        }

        // The journal is caught up with: from here on records are news.
        // What the shell before this one had decided and may not have got
        // to say is said now. (`whole` false: its relay keeps going away,
        // and the rest of the journal has not been read.)
        function caughtUp(whole = true): void {
            if (!replaying)
                return;
            // No more rows than a restart ever brought back (dump): the
            // oldest go, before the plate makes a row of each. (A long
            // job's thousands of rows took it tens of seconds.)
            const over = log.count - keeps;
            if (over > 0) {
                log.remove(0, over);
                origin += over;
                turnStart = Math.max(0, turnStart - over);
                if (live >= 0)
                    live = Math.max(-1, live - over);
                if (job)
                    job.base = Math.max(0, job.base - over);
            }
            recover(whole);
            replaying = false;
            kept = null;
            lines = {};
            proc.attaching = false;
            proc.retries = 0;
            flush();
            if (!input && proc.running)
                proc.write("C\n");
            if (stopped && busy) {
                kill.restart();
            } else if (stopped) {
                // (the turn was stopped with these waiting, and claude has
                // not gone on to them: as finish does. One typed since the
                // shell came back, with claude gone, starts the next.)
                const waiting = queue.filter(e => proc.running || heard[e.id]);
                queue = queue.filter(e => !waiting.includes(e));
                unsent(waiting);
                if (waiting.length > 0 && proc.running)
                    end();
            }
            // What is still to be answered or read is said again: the
            // notifications of the shell before this one went with it
            // (it is its own notification server), and rewind took back
            // the ones of this shell.
            const q = ask;
            if (q !== null && always.includes(q.tool))
                respond(true);
            else if (q !== null)
                noticeSoon(false);
            else if (unseen)
                noticeSoon(true);
            root.save();
        }

        // What was on its way to claude's stdin as the shell or the relay
        // went, and is not in the journal: the host never had it, or has
        // yet to read it (journaled). It waits until claude has left, as
        // one sent then does: by that time it is known which. One whose
        // line is not kept is only said, and so is each where the journal
        // was not read to its end. (One in `queue` was sent through the
        // relay that is there now.)
        function recover(whole: bool): void {
            const back = [];
            for (const e of job?.sent ?? []) {
                if (e.taken || e.hosted || heard[e.id] || queue.some(q => q.id === e.id) || later.some(q => q.id === e.id))
                    continue;
                const line = whole ? e.line ?? lines[e.id] : undefined;
                if (line)
                    back.push({
                        id: e.id,
                        shown: String(e.shown ?? ""),
                        said: String(e.said ?? ""),
                        pics: String(e.pics ?? ""),
                        line: line
                    });
                else
                    add("note", "may not have been sent: " + String(e.shown ?? ""));
            }
            if (back.length === 0)
                return;
            Logger.info("assistant", `${key}: ${back.length} sent as the shell or the relay went did not reach claude: sent again once it has left`);
            job.sent = job.sent.filter(e => !back.some(b => b.id === e.id));
            later = back.concat(later);
        }

        // A message to claude is in the journal, so the host has it. One
        // that waits to be sent again (recover) is not: it came late, with
        // the last of what the relay before this one had passed on.
        function journaled(text: string): void {
            // (the start only: a picture's line is megabytes long, and
            // `make` writes the id before the words)
            const id = /^\{\s*"type":\s*"user",\s*"uuid":\s*"([^"]+)"/.exec(text.slice(0, 120))?.[1] ?? "";
            if (id === "")
                return;
            const late = later.find(e => e.id === id);
            if (late) {
                later = later.filter(e => e !== late);
                noteSent(slip(late, false));
            }
            const w = (job?.sent ?? []).find(e => e.id === id);
            if (!w || w.hosted)
                return;
            w.hosted = true;
            delete w.line;
            if (queue.some(q => q.id === id))
                return;
            queue = queue.concat([
                {
                    id: id,
                    shown: String(w.shown ?? ""),
                    said: String(w.said ?? ""),
                    pics: String(w.pics ?? ""),
                    line: text
                }
            ]);
            // (stdin shut behind it: claude may leave without a look)
            if (!busy && input)
                begin("STARTING", true);
            root.keepLive();
        }

        // The job a shell came back for is not there (its host was killed,
        // or a logout or a reboot came between): the conversation stays as
        // it was last kept, and what never got an answer is said.
        function lost(): void {
            const j = job;
            job = null;
            proc.attaching = false;
            // (the relay of a turn begun here went, and its host with it)
            if (busy) {
                kill.stop();
                endLive();
                busy = false;
                ask = null;
                status = "";
            }
            // (the message it was started on, if the log was not kept since)
            if (j && log.count <= j.base) {
                stamp = Number(j.at) || 0;
                add("you", String(j.first ?? ""));
                stamp = 0;
            }
            add("note", "the turn under way when the shell went did not outlive it");
            // (what claude had taken up was sent, and is on the log)
            for (const e of Array.isArray(j?.sent) ? j.sent : [])
                if (!e.taken && !queue.some(q => q.id === e.id))
                    add("note", "not sent: " + String(e.shown ?? ""));
            unsent();
            // (a reply nobody had read, as on a start with no job)
            if (unseen)
                noticeSoon(true);
            root.save();
        }

        // One line of what the process prints: a record of a job's journal,
        // or claude's own words where it is the shell's child. Timed.
        function record(line: string): void {
            const past = replaying;
            const from = Date.now();
            root.timing = true;
            try {
                if (proc.framed)
                    takeRecord(line);
                else
                    take(line);
            } finally {
                root.timing = false;
                spent += Date.now() - from;
                spentPast = spentPast || past;
                // (all that came at once are taken in one go: one sum)
                if (!spending) {
                    spending = true;
                    Qt.callLater(tellSpent);
                }
            }
        }
        // ms the records of this turn of the event loop have taken, and
        // whether any was from a journal's past
        property real spent: 0
        property bool spentPast: false
        property bool spending: false
        function tellSpent(): void {
            const ms = spent;
            const past = spentPast;
            spent = 0;
            spentPast = false;
            spending = false;
            root.tellHeld((past ? "catching up (" : "taking the reply (") + key + ")", ms);
        }
        // a record as the relay prints it: `<kind> <epoch ms> <text>`
        // (services/assistant-host.py)
        function takeRecord(line: string): void {
            const b = line.indexOf(" ", 2);
            if (line[1] !== " " || b < 0)
                return;
            const text = line.slice(b + 1);
            if (line[0] === "H") {
                if (text.startsWith("hello ")) {
                    proc.hello = true;
                    if (proc.attaching)
                        rewind();
                } else if (text === "caught-up") {
                    caughtUp();
                } else if (text === "gone" || text.startsWith("gone ")) {
                    // (with why, if the host could still tell)
                    proc.over = true;
                    errors = (errors + "\nthe assistant's host is gone, and claude with it" + (text.length > 5 ? ": " + text.slice(5) : "")).slice(-600);
                }
                return;
            }
            stamp = Number(line.slice(2, b)) || 0;
            known = Math.max(known, stamp);
            switch (line[0]) {
            case "O":
                take(text);
                break;
            case "E":
                errors = (errors + "\n" + text).slice(-600);
                break;
            case "I":
                // (written by this shell, unless it is the journal's past
                // or came late from the one before)
                if (replaying)
                    wrote(text);
                else
                    journaled(text);
                break;
            case "C":
                if (replaying) {
                    settle.stop();
                    held = false;
                    input = false;
                    if (!busy)
                        ask = null;
                }
                break;
            case "N":
                // (the host's own word: one is for the log)
                if (!replaying && text.startsWith("no unit of its own"))
                    Logger.warn("assistant", `${key}: claude's host has ${text}: the job goes with whatever stops the shell's unit`);
                break;
            case "X":
                proc.over = true;
                break;
            }
            stamp = 0;
        }

        // A line the shell before this one wrote to claude's stdin, from
        // the journal: what it did here then is done again.
        function wrote(text: string): void {
            let m;
            try {
                m = JSON.parse(text);
            } catch (err) {
                return;
            }
            if (m.type === "user") {
                // (the first is the message the job was started on)
                const first = !proc.first;
                proc.first = true;
                const id = String(m.uuid ?? "");
                heard[id] = true;
                if (first || queue.some(q => q.id === id))
                    return;
                // (it came late, and the shell before this one went before
                // it saw that: not to be sent again)
                const late = later.find(e => e.id === id);
                if (late) {
                    later = later.filter(e => e !== late);
                    noteSent(slip(late, false));
                }
                const w = (job?.sent ?? []).find(e => e.id === id);
                if (w) {
                    w.hosted = true;
                    delete w.line;
                }
                const words = (Array.isArray(m.message?.content) ? m.message.content : []).filter(c => c.type === "text").map(c => String(c.text ?? "")).join("\n");
                queue = queue.concat([
                    {
                        id: id,
                        shown: String(w?.shown ?? words),
                        said: String(w?.said ?? words),
                        pics: String(w?.pics ?? ""),
                        line: text
                    }
                ]);
                if (!busy)
                    begin("STARTING", true);
            } else if (m.type === "control_response") {
                // leave given or refused then: not asked again
                const q = ask;
                if (q === null || q.id !== String(m.response?.request_id ?? ""))
                    return;
                ask = null;
                if (busy)
                    status = "WORKING";
                if (m.response?.response?.behavior === "deny")
                    mark(q.ref, "denied");
            } else if (m.type === "control_request" && m.request?.subtype === "interrupt") {
                if (busy) {
                    stopped = true;
                    ask = null;
                    status = "STOPPING";
                }
            }
        }

        // lines for claude's stdin
        function put(lines: string): void {
            proc.write(proc.framed ? lines.split("\n").map(l => "I " + l).join("\n") + "\n" : lines + "\n");
        }

        // shut claude's stdin: the CLI takes that as the end and leaves
        function shutInput(): void {
            input = false;
            if (!proc.framed)
                proc.stdinEnabled = false;
            else if (proc.running && !replaying)
                proc.write("C\n");
        }

        // End the process now. A job is stopped by its host (claude, and
        // what it started), and its files cleared: the relay going says
        // nothing to it.
        function end(): void {
            if (job) {
                // (the journal goes with the job: what was sent and has not
                // come by in it yet can't be told any more)
                if (replaying)
                    unsent(job.sent.filter(e => !e.taken && !queue.some(q => q.id === e.id)), "may not have been sent: ");
                Quickshell.execDetached(root.host.concat(["stop", "--forget", "--key", key, "--id", job.id]));
                job = null;
            }
            proc.ended = true;
            proc.attaching = false;
            if (proc.running)
                proc.running = false;
        }

        // a job's files, once it is over and its end is on the log
        function forgetJob(id: string): void {
            Quickshell.execDetached(root.host.concat(["forget", "--key", key, "--id", id]));
        }

        // stopped from outside the plate (ipc: assistant stopJob)
        function halt(): void {
            if (lingering) {
                stop();
                return;
            }
            if (busy) {
                stopped = true;
                ask = null;
            }
            end();
        }

        // With the CLI up (a turn under way, or agents at work after it)
        // the message goes to it at once and waits there: see `queue`.
        function send(text: string): bool {
            const said = text.trim();
            const sent = attachments;
            // (not before the files are read: the job they name would take the
            // place of this one's)
            if (!root.loaded || (said === "" && sent.length === 0) || reading.length > 0 || folderGone())
                return false;
            const e = root.timed("making a message", () => make(said, sent));
            attachments = [];
            deliver(e);
            return true;
        }

        // words passed on from another tab (root.passTo), or your last
        // message asked again (the pane's RETRY): sent as a message typed
        // here would be, leaving what is attached here for the message it
        // was attached to
        function receive(text: string): bool {
            const said = text.trim();
            if (!root.loaded || said === "" || folderGone())
                return false;
            deliver(make(said, []));
            return true;
        }

        // The folder picked for this tab is gone (moved, deleted, a drive
        // not there): a claude is not started in it, nor is one made
        // there. Said on the conversation once a message is tried (once
        // only, however many are). goneFolder: that folder as the plate
        // spells it, or "" (none picked, it is there, a claude already up).
        function goneFolder(): string {
            if (folder === "" || proc.running || proc.attaching || CodeFiles.probe(folder).dir)
                return "";
            return root.tilde(folder);
        }
        function folderGone(): bool {
            const lost = goneFolder();
            if (lost === "")
                return false;
            const said = "the folder " + lost + " is not there: pick another in the list of tabs";
            const last = log.count > 0 ? log.get(log.count - 1) : null;
            if (!last || last.role !== "note" || last.body !== said)
                add("note", said);
            return true;
        }

        function deliver(e: var): void {
            hope.stop();
            hoping = false;
            suggestion = "";
            if (!proc.running && !proc.attaching && !proc.due) {
                launch([e]);
            } else if (!input) {
                // (leaving after its reply: the next one has it)
                later = later.concat([e]);
                root.keepLive();
            } else {
                queue = queue.concat([e]);
                // (on file first: what is on its way can be lost)
                if (job) {
                    noteSent(slip(e, true));
                    root.keepLive();
                }
                put(e.line);
                // after the turn, it begins one
                if (!busy)
                    begin("STARTING", true);
            }
        }

        // the CLI has taken a queued message up: here it goes on the log
        function taken(id: string): void {
            const e = queue.find(q => q.id === id);
            if (!e)
                return;
            queue = queue.filter(q => q !== e);
            endLive();
            add("you", e.shown, "", "", "", -1, "", String(e.pics ?? ""));
            // (for a shell that comes back and finds the job lost: it was
            // sent, and is on the log)
            const w = (job?.sent ?? []).find(k => k.id === id);
            if (w && !w.taken) {
                w.taken = true;
                if (!replaying)
                    root.save();
            }
        }

        // queued, and now never to be read (stopped, or the CLI gone):
        // the words are kept on the log, to send again
        function unsent(some = null, word = "not sent: "): void {
            const lost = some ?? queue.concat(later);
            if (!some) {
                queue = [];
                later = [];
            }
            for (const e of lost)
                add("note", word + String(e.shown ?? ""));
        }

        // what waited for claude to leave starts the next one
        function startNext(): void {
            if (!proc.due)
                return;
            proc.due = false;
            const next = later;
            later = [];
            if (next.length > 0)
                launch(next);
        }

        // a turn under way: sent, or begun by the CLI itself (`own`: the
        // reply before it may not have been read yet, and an agent still
        // at work may be waiting for leave)
        function begin(word: string, own = false): void {
            settle.stop();
            hope.stop();
            hoping = false;
            suggestion = "";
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
            known = Math.max(known, now());
            switch (m.type) {
            case "system":
                if (m.subtype === "init") {
                    // a turn the CLI begins by itself, after the reply: an
                    // agent in the background is done, and its report goes
                    // to Claude
                    if (!busy && proc.running)
                        begin("THINKING", true);
                    session = String(m.session_id ?? session);
                    if (m.model)
                        runModel = String(m.model);
                    // (a job's own: the setting may have changed since)
                    sessionDir = String(job?.dir ?? directory);
                    if (Array.isArray(m.slash_commands) && m.slash_commands.length > 0) {
                        commands = m.slash_commands.map(c => String(c)).sort();
                        if (engine === "claude")
                            root.commandsHeard = commands;
                    }
                    // (it answered: whatever was found when it was asked)
                    if (engine === "local" && !replaying)
                        root.localUp = true;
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
                if (!m.parent_tool_use_id) {
                    // (which of its blocks are word to you on how the
                    // turn is going, as the CLI marks them)
                    const told = Array.isArray(m.narration_block_indexes) ? m.narration_block_indexes : [];
                    (m.message?.content ?? []).forEach((b, i) => block(b, told.includes(i)));
                }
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
                if (!switched(m.response))
                    aside.answered(m.response);
                break;
            case "rate_limit_event":
                if (engine === "claude")
                    root.counted(m.rate_limit_info, runModel);
                break;
            case "prompt_suggestion":
                // (one for a turn the next has overtaken is stale)
                if (!busy && !stopped)
                    suggestion = String(m.suggestion ?? "").trim();
                hoped();
                break;
            case "result":
                endLive();
                if (m.is_error && !stopped) {
                    add("note", String(m.result ?? m.subtype ?? "the turn failed"));
                    failed = true;
                    // (the bridge says so when Codex's sign-in is no longer
                    // good)
                    if (engine === "codex" && !replaying && /codex login/i.test(String(m.result ?? "")))
                        root.signedOut(engine);
                }
                finish();
                break;
            default:
                // (what the CLI sends that the panel does not know yet:
                // a message from another session, say, to be told apart)
                // (the shell's log, at debug level: logging.level, or
                // "assistant" in logging.debugCategories)
                if (Logger.wants("assistant"))
                    Logger.debug("assistant", `${key}: stream-json type ${JSON.stringify(m.type)} not taken: ${line.slice(0, 300)}`);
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
        // sure of), an update said along the way, or a tool going to work
        function block(b: var, told = false): void {
            if (b.type === "text") {
                const text = String(b.text ?? "");
                if (live >= 0) {
                    pending = text;
                    flush();
                } else if (text.trim() !== "" && !written.includes(text)) {
                    add("claude", text);
                    written = written.concat([text]);
                }
            } else if (b.type === "thinking" && told) {
                // word on how the turn is going: the CLI sends it as a
                // thinking block that carries the words, and says which
                // (narration_block_indexes; thinking proper is not shown,
                // words or none). A row of its own, marked as an update.
                const text = String(b.thinking ?? "").trim();
                if (text !== "") {
                    endLive();
                    add("claude", text, "update");
                }
            } else if (b.type === "tool_use") {
                endLive();
                status = "WORKING";
                add("tool", root.summary(b.name, b.input), String(b.name ?? ""), "run", String(b.id ?? ""), -1, root.purpose(b.name, b.input));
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
                    ended: now()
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
            if (!input) {
                add("note", "leave asked for " + String(req.tool_name ?? "a tool") + " after the reply: it can't be given now");
                return;
            }
            const q = {
                id: String(m.request_id),
                tool: String(req.tool_name ?? ""),
                input: req.input ?? {},
                ref: String(req.tool_use_id ?? ""),
                summary: root.summary(req.tool_name, req.input),
                // (Codex's reason: what it wants beyond its sandbox)
                why: engine === "codex" && req.input?.description && root.summary(req.tool_name, req.input) !== req.input.description ? String(req.input.description) : ""
            };
            // (from a journal's past: the answer given then comes after it)
            if (always.includes(q.tool) && !replaying) {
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
            if (allow && always && !ch.always.includes(q.tool)) {
                ch.always = ch.always.concat([q.tool]);
                // (kept with the job, for a shell that comes back to it)
                root.saveLive();
            }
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
                end();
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
            const nth = ++proc.results;
            if (stopped) {
                add("note", "stopped");
            } else if (replaying && job && nth <= job.results) {
                // a reply the shell before this one delivered: new only
                // if nobody had looked at it
                unseen = nth > job.seen;
            } else {
                unseen = true;
                // (a notification, unless it is seen straight away)
                noticeSoon(true);
                if (job)
                    job.results = nth;
            }
            busy = false;
            status = "";
            // (a conversation had on a tab with a name has that name, but
            // for one that has its own)
            if (tools && !nameKept) {
                if (talkName === "")
                    talkName = label;
                keepName();
            }
            // stdin shut: the CLI takes that as the end and leaves. Kept
            // open while it has work in the background: leave may yet be
            // asked for it, and the CLI hands its reports to Claude in a
            // turn of its own, whose result shuts it.
            // The same with messages waiting on it: it begins a turn for
            // the next (and if it doesn't, is let go: settle).
            // (In a journal's past neither is known yet: claude may have
            // gone on to them, and what is in `later` may have been said
            // after the stop. caughtUp sees to it.)
            if (stopped && !replaying && queue.length + later.length > 0) {
                unsent();
                if (proc.running)
                    end();
            }
            held = proc.running && (stopped ? replaying && queue.length > 0 : background.length > 0 || queue.length > 0);
            if (!held && suggests && proc.running && !stopped && !failed && !replaying) {
                // (the CLI has a suggestion to send yet: hoped() shuts it)
                hoping = true;
                hope.restart();
            } else if (!held) {
                ask = null;
                shutInput();
            } else if (background.length === 0) {
                settle.restart();
            }
            // (from a journal's past: once it is caught up with)
            if (!replaying)
                root.save();
        }

        // stdin shut after all, the background done and no turn begun
        function release(): void {
            settle.stop();
            held = false;
            if (!busy) {
                ask = null;
                shutInput();
            }
        }

        // a new conversation; the one on the plate is put away (archive)
        // (false: it can't be, and stays)
        function reset(): bool {
            if (!shelve())
                return false;
            clear();
            root.save();
            return true;
        }

        function clear(): void {
            aside.clear();
            hope.stop();
            hoping = false;
            suggestion = "";
            stopped = true;
            kill.stop();
            end();
            input = false;
            replaying = false;
            kept = null;
            log.clear();
            origin = 0;
            session = "";
            sessionDir = "";
            talkEngine = "";
            foreign = null;
            talkName = "";
            // (its own again: another tab may have been given it meanwhile)
            if (label !== "" && root.fitName(label, ch) === "")
                label = "";
            known = 0;
            lookedAt = "";
            missed = null;
            elsewhere = -1;
            always = [];
            agents = [];
            background = [];
            held = false;
            queue = [];
            later = [];
            proc.due = false;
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

        // (An id of Codex's or an open model's is the `thread`, never the
        // `session`: a shell from before there was any but Claude reads that
        // one, and would hand it to claude.)
        function dump(): var {
            const rows = [];
            for (let i = Math.max(0, log.count - keeps); i < log.count; i++) {
                const r = log.get(i);
                rows.push({
                    role: r.role,
                    body: r.body,
                    tag: r.tag,
                    outcome: r.outcome === "run" ? "err" : r.outcome,
                    at: r.at,
                    why: r.why,
                    pics: r.pics || undefined
                });
            }
            return {
                session: foreign ? foreign.session : engine === "claude" ? session : "",
                thread: foreign ? foreign.thread : engine === "claude" ? "" : session,
                dir: sessionDir,
                engine: foreign?.engine ?? talkEngine,
                name: talkName,
                nameKept: nameKept,
                known: known,
                first: origin + log.count - rows.length,
                log: rows
            };
        }

        // What a shell that comes back needs besides the conversation, in
        // a small file of its own (root.saveLive): the job, with `base`
        // as a row's number in the conversation as a whole, and whether
        // the last reply is still to be read. While a journal is caught up
        // with, as that stood before it, but for what was typed since.
        function carried(): var {
            if (kept)
                return {
                    job: Object.assign({}, kept.job, {
                        later: later,
                        always: always
                    }),
                    unseen: kept.unseen
                };
            return {
                job: job ? Object.assign({}, job, {
                    base: origin + job.base,
                    later: later,
                    always: always
                }) : null,
                unseen: unseen
            };
        }

        function rejoin(was: var): void {
            const j = was?.job;
            job = j && typeof j === "object" && /^[a-z0-9]+$/.test(String(j.id ?? "")) ? Object.assign({}, j, {
                base: Math.max(0, Math.min(log.count, (Number(j.base) || 0) - origin)),
                results: Number(j.results) || 0,
                seen: Number(j.seen) || 0,
                sent: Array.isArray(j.sent) ? j.sent.filter(e => e && typeof e === "object") : []
            }) : null;
            // (whose the job is, if the conversation itself was not kept since
            // it was begun)
            if (job)
                talkEngine = root.engineOf(j.engine);
            // (the tab's own from here on: a save before the job is found
            // again keeps them, and a second relay does not add them twice)
            if (job) {
                later = (Array.isArray(j.later) ? j.later : []).filter(e => typeof e?.line === "string");
                always = Array.isArray(j.always) ? j.always : [];
            }
            unseen = was?.unseen === true && log.count > 0;
        }

        // (`model` and `effort` are claude's, as they were before there was
        // another engine; the others' are in `picks`)
        function prefs(): var {
            const all = allPicks();
            const others = {};
            for (const e of root.engines)
                if (e !== "claude" && (all[e]?.model || all[e]?.effort))
                    others[e] = all[e];
            return {
                model: String(all.claude?.model ?? ""),
                effort: String(all.claude?.effort ?? ""),
                engine: pickEngine,
                picks: others,
                mode: mode,
                ultracode: ultracode,
                folder: folder,
                label: label
            };
        }

        function restore(j: var): void {
            if (!j)
                return;
            // (Whose it is. One kept with no word on it is from before there
            // was any but claude, if anything was said on it.)
            const said = Array.isArray(j.log) && j.log.length > 0;
            const whose = String(j.engine ?? "");
            foreign = whose !== "" && !root.engines.includes(whose) ? {
                engine: whose,
                session: String(j.session ?? ""),
                thread: String(j.thread ?? "")
            } : null;
            talkEngine = foreign ? "" : whose !== "" || j.engine === "" ? whose : said || j.session ? "claude" : "";
            session = foreign ? "" : String((engine === "claude" ? j.session : j.thread) ?? "");
            sessionDir = String(j.dir ?? "");
            talkName = tools ? root.fitName(String(j.name ?? ""), ch) : "";
            nameKept = j.nameKept === true;
            ch.known = Math.max(0, Number(j.known) || 0);
            origin = Math.max(0, Number(j.first) || 0);
            for (const r of Array.isArray(j.log) ? j.log : [])
                add(String(r.role ?? "note"), String(r.body ?? ""), String(r.tag ?? ""), String(r.outcome ?? ""), "", Number(r.at) > 0 ? Number(r.at) : 0, String(r.why ?? ""), String(r.pics ?? ""));
        }

        // the reply is put on the panel ten times a second, not at every
        // word: each time, its Markdown is laid out again
        readonly property Timer flusher: Timer {
            interval: 100
            onTriggered: root.timed("showing the reply (" + ch.key + ")", ch.flush)
        }

        // how long the CLI has, after the last of the background is done,
        // to begin the turn that hands Claude the reports
        readonly property Timer settle: Timer {
            interval: 5000
            onTriggered: if (!ch.busy && ch.held)
                ch.release()
        }

        // how long the CLI is kept for its suggestion after a reply: it
        // comes within a second when it comes
        readonly property Timer hope: Timer {
            interval: 4000
            onTriggered: ch.hoped()
        }

        readonly property Timer kill: Timer {
            interval: 2500
            onTriggered: if (proc.running)
                ch.end()
        }

        readonly property Process proc: Process {
            id: proc

            property string message
            // claude's own command: what a job's host runs, or the shell
            property var direct: []
            // this one is a job's relay: it prints records (ch.record)
            property bool framed: false
            // the relay found its job; claude is gone (the journal says
            // so); the shell ended this one itself
            property bool hello: false
            property bool over: false
            property bool ended: false
            // a relay for a job the shell came back to is wanted, or up
            // and not caught up yet; how often one went before its time
            property bool attaching: false
            property int retries: 0
            // a process is to be started on the next turn of the event
            // loop: what is sent until then waits (a key pressed as claude
            // left would start one of its own, and one of the two be lost)
            property bool due: false
            // the journal's first message to claude has gone by (replay)
            property bool first: false
            // the replies this process has finished
            property int results: 0
            // how many agents were listed before this process's own
            property int agentsBase: 0

            function say(o: var): void {
                if (running && ch.input && !ch.replaying)
                    ch.put(JSON.stringify(o));
            }

            stdinEnabled: true
            stdout: SplitParser {
                // (what a process still prints once the shell has ended
                // it is not for the conversation, which may be a new one)
                onRead: line => {
                    if (!proc.ended)
                        ch.record(line);
                }
            }
            stderr: SplitParser {
                onRead: line => ch.errors = (ch.errors + "\n" + line).slice(-600)
            }
            onStarted: if (message !== "")
                ch.put(message)
            onExited: (code, exitStatus) => {
                if (proc.framed && !proc.hello && !proc.ended) {
                    // (killed, before it could say whether there is a job:
                    // the host may be up with the message, so claude is
                    // not started on it again, but looked for)
                    const killed = Number(exitStatus) !== 0 || code === 143;
                    if (killed && root.leaving)
                        return;
                    if (killed && ch.job && proc.retries < 3) {
                        proc.retries++;
                        ch.input = false;
                        proc.attaching = true;
                        Qt.callLater(ch.reattach);
                    } else if (proc.attaching) {
                        ch.lost();
                    } else {
                        // no host could be started: claude as the shell's
                        // own child, this time and from here on
                        Logger.warn("assistant", `${ch.key}: no host for claude (${ch.errors.trim().split("\n").pop()}): it runs as the shell's child`);
                        root.hostFailed = true;
                        ch.job = null;
                        ch.errors = "";
                        ch.input = false;
                        proc.due = true;
                        Qt.callLater(ch.run, proc.direct);
                        // (with no job it is the log that has the message)
                        root.save();
                    }
                    return;
                }
                if (proc.framed && !proc.over && !proc.ended) {
                    // The relay went, not claude: the job carries on. A
                    // shell that is leaving says no more about it; one
                    // that stays takes the job up again.
                    if (root.leaving)
                        return;
                    if (ch.job && proc.retries < 3) {
                        proc.retries++;
                        ch.input = false;
                        proc.attaching = true;
                        Qt.callLater(ch.reattach);
                        return;
                    }
                    // (not to be had now; the job stays on record, for
                    // the next shell, or for the next message to end)
                    ch.errors = (ch.errors + "\nthe job's relay keeps going away").slice(-600);
                }
                // (a job that had ended before the shell came back)
                if (ch.replaying)
                    ch.caughtUp(proc.over || proc.ended);
                // (a job that is over: its files go once this is kept)
                if (proc.framed && ch.job && (proc.over || proc.ended)) {
                    Qt.callLater(ch.forgetJob, ch.job.id);
                    ch.job = null;
                }
                // (one whose relay is not to be had is still at work: what
                // was given to it is with claude, or may be)
                if (ch.job) {
                    ch.unsent(ch.queue, "may not have been sent: ");
                    ch.queue = [];
                }
                ch.orphan();
                ch.settle.stop();
                ch.held = false;
                ch.background = [];
                // gone after the reply: no leave left to give. What was
                // sent as it left (or it never took up) starts the next.
                if (!ch.busy) {
                    ch.ask = null;
                    ch.input = false;
                    ch.later = ch.queue.concat(ch.later);
                    ch.queue = [];
                    if (ch.later.length > 0) {
                        proc.due = true;
                        Qt.callLater(ch.startNext);
                    } else {
                        root.saveLive();
                    }
                    return;
                }
                // (what it wrote as it went is its own; a job's journal
                // says when that was)
                if (!proc.framed)
                    ch.known = Math.max(ch.known, Date.now());
                // gone without a result
                if (!ch.stopped)
                    ch.failed = true;
                if (code === 127) {
                    root.missing(ch.engine);
                } else if (!ch.stopped) {
                    const why = ch.errors.trim();
                    if (/log ?in|logged in|authenticat|api key/i.test(why))
                        root.signedOut(ch.engine);
                    // (A session that can't be resumed: the next turn starts
                    // one. Codex's only where there is no such thread: one it
                    // can't open for now, its config in the way say, goes on
                    // once that is put right.)
                    if ((ch.engine === "codex" ? /no conversation found/i : /no conversation found|session/i).test(why))
                        ch.session = "";
                    ch.add("note", why !== "" ? why.split("\n").pop() : (ch.engine === "codex" ? "codex" : "claude") + " left with code " + code);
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
    // the rest of the pool, open or not (root.pool)
    Channel {
        id: codeB

        key: "codeb"
    }
    Channel {
        id: codeC

        key: "codec"
    }
    Channel {
        id: codeD

        key: "coded"
    }
    Channel {
        id: codeE

        key: "codee"
    }

    property bool loaded: false

    // ---- how long the shell is held ----

    // All of this is done on the thread that draws the bar and the frame,
    // which stand still for as long as one piece of it takes. A piece that
    // takes longer than this (ms) is one line in the log, with what it was
    // and never a word of what was said: "held the shell 120 ms: catching
    // up (code)". Nothing ticks for it.
    readonly property int heldLimit: 50
    // a piece is being timed: one within it is part of it, not another
    property bool timing: false
    // the last line of each kind: {what: {at, ms}}
    property var heldTold: ({})

    function timed(what: string, work: var): var {
        if (timing)
            return work();
        const from = Date.now();
        timing = true;
        try {
            return work();
        } finally {
            timing = false;
            tellHeld(what, Date.now() - from);
        }
    }

    // (the same again within ten seconds only if it was longer: a slow
    // reply is laid out ten times a second)
    function tellHeld(what: string, ms: real): void {
        const last = heldTold[what];
        const at = Date.now();
        if (ms <= heldLimit || (last && at - last.at < 10000 && ms <= last.ms))
            return;
        heldTold[what] = {
            at: at,
            ms: ms
        };
        Logger.info("assistant", `held the shell ${Math.round(ms)} ms: ${what}`);
    }

    // The tabs and their conversations (assistant.json), at most turns'
    // events. Not the conversations put away: they are in their own file
    // (saveArchive), but for while that file does not hold them (not
    // there yet, gone, one that can't be read, or a change to it waiting
    // or not written), when they stay in their old place here too, so no
    // restart can lose them.
    function save(): void {
        if (loaded)
            timed("keeping the conversations", writeAll);
    }
    function writeAll(): void {
        // each tab open, by its key; `tabs` names them
        const out = {
            tabs: openTabs,
            tab: lastTab,
            desk: {
                side: deskSide,
                work: deskWork
            },
            foldersByName: foldersByName,
            scopes: scopeNames,
            commands: commandsHeard
        };
        // (asked now: called as archiveStore.pending changes, before the
        // binding of archiveHome has heard of it)
        const keepOld = !archiveHeld();
        // (the old place newer than the file that reads: taken over it at
        // the next start, takeArchive)
        if (keepOld && archiveStore.pending && archiveStore.broken === "")
            out.archiveWaiting = true;
        for (const c of channels)
            if (c.opened)
                // (one in the middle of a journal as it was before it:
                // Channel.kept)
                out[c.key] = Object.assign({}, c.kept?.conversation ?? c.dump(), {
                    prefs: c.prefs()
                }, keepOld && c.archive.length > 0 ? {
                    archive: c.archive
                } : {});
        store.setText(JSON.stringify(out));
        scopesUnsaved = false;
        saveLive();
    }

    // (a scope's name learned while save() could not write)
    function saveScopes(): void {
        if (scopesUnsaved)
            save();
    }

    onLoadedChanged: if (loaded)
        saveScopes()

    // The jobs and what is unread, in a small file beside the state file
    // (assistant-live.json): written at every send, where the state file
    // with every tab's conversation would be much more each time.
    function saveLive(): void {
        if (!loaded)
            return;
        const out = {};
        for (const c of channels)
            if (c.opened)
                out[c.key] = c.carried();
        liveStore.save(out);
        Qt.callLater(flushLive);
    }
    function flushLive(): void {
        timed("keeping what is under way", liveStore.flush);
    }

    // the same, and on the disk before this returns: before a message goes
    function keepLive(): void {
        saveLive();
        flushLive();
    }

    // the conversations have been read (store), or there are none
    property bool conversationsRead: false

    // both files read, whichever came first
    function start(): void {
        if (loaded || !conversationsRead || !liveStore.ready || !archiveStore.ready || archiveEarly)
            return;
        comeBack();
        loaded = true;
        // (carried on elsewhere while no shell was there)
        for (const c of channels)
            c.newerSoon.start();
    }

    // The jobs and what was unread, from the small file, once the
    // conversations are back. It is there also when the state file is not:
    // the first message ever is a job before any conversation was kept.
    function comeBack(): void {
        pruneClips();
        const live = liveStore.value;
        for (const c of channels) {
            // (a tab with a job is open, whatever the state file said)
            if (live?.[c.key]?.job)
                c.opened = true;
            if (!c.opened)
                continue;
            c.rejoin(live?.[c.key]);
            // its claude may still be at work, or have finished while no
            // shell was there
            c.reattach();
            // (a reply nobody had read: the notification of it went with
            // the shell before this one)
            if (c.unseen && !c.job)
                c.noticeSoon(true);
        }
    }

    // Pictures pasted in are kept in the cache after they are sent, for
    // the conversation to show them (Channel.make); those over a month old
    // go at each start, and their messages show a GONE tile in their place.
    function pruneClips(): void {
        Quickshell.execDetached(["find", cacheDir, "-maxdepth", "1", "-type", "f", "-name", "clipboard-*", "-mtime", "+30", "-delete"]);
    }

    // ---- Claude Code's own past conversations ----

    // The conversations the CLI keeps a transcript of, a file each in
    // <config dir>/projects/<project>/<session>.jsonl, wherever they were
    // had: on this panel, in a terminal, on another machine whose
    // ~/.claude is synced here. A tab's history lists them beside its own
    // (Channel.history: one the archive has is shown as the archive has
    // it, at the time it was last carried on). Looked for only while a
    // pane shows the history (lookOutside), read only when one is picked
    // (readOutside) or is a tab's own that changed (Channel.catchUp), never
    // written to (the name you give a conversation goes in a small file
    // beside it: Channel.nameFile). services/assistant-sessions.py does the
    // reading, off the shell's thread: the list goes by file names and times
    // and reads only the head and the end of a file, for its title and
    // folder.
    readonly property string projectsDir: (Quickshell.env("CLAUDE_CONFIG_DIR") || home + "/.claude") + "/projects"
    readonly property var sessionsHelper: [Quickshell.env("CRITICALITY_PYTHON") || "python3", Quickshell.shellDir + "/services/assistant-sessions.py"]
    // what was found, by the history it is in ("chat", "code"): newest
    // first, {session, title, at, dir, file, where, name}
    property var outside: ({
            chat: [],
            code: []
        })
    // how many listings and readings were made (the rig counts them)
    property int outsideLists: 0
    property int outsideReads: 0

    // the project folder claude keeps a folder's sessions in: its path
    // as it resolves, each character not a letter or digit a dash (one
    // over 200 characters it shortens with a hash, not found here)
    function projectOf(path: string): string {
        return (CodeFiles.probe(path).real || path).replace(/[^A-Za-z0-9]/g, "-");
    }

    // the transcript of a session made in `dir`, "" for no session of
    // Claude Code's (an id of any other shape makes no path)
    function transcriptOf(sid: string, dir: string): string {
        return dir !== "" && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(sid) ? projectsDir + "/" + projectOf(dir) + "/" + sid + ".jsonl" : "";
    }

    // List the conversations of one history ("chat": the chat tab's own
    // folder alone; "code": every other, but the namer's), at most
    // assistant.outsideSessions; of the sessions its archive has, only when
    // each last changed (archiveTimes).
    function lookOutside(scope: string): void {
        if (lister.running || !lister.read) {
            lister.next = scope;
            return;
        }
        const cap = Math.max(0, Math.floor(Number(Config.assistant.outsideSessions) || 0));
        if (cap === 0) {
            outside = Object.assign({}, outside, {
                [scope]: []
            });
            return;
        }
        const own = projectOf(chat.directory);
        let args = ["list", projectsDir, "--cap", String(cap), "--keep", projectOf(home)];
        args = args.concat(scope === "chat" ? ["--only", own] : ["--except", own, "--except", projectOf(cacheDir + "/namer")]);
        for (const a of (scope === "chat" ? chat : code).archive)
            if (a.session && (a.engine || "claude") === "claude")
                args = args.concat(["--time", String(a.session)]);
        for (const sid of hiddenSessions)
            args = args.concat(["--not", sid]);
        lister.scope = scope;
        lister.command = ["setpriv", "--pdeathsig", "TERM"].concat(sessionsHelper, args);
        lister.running = true;
    }

    // the sessions binned in a history: not listed from Claude Code's
    // own again (kept in the archive file, `hidden`, the newest last)
    property var hiddenSessions: []
    function hide(sid: string): void {
        if (sid !== "" && !hiddenSessions.includes(sid))
            hiddenSessions = hiddenSessions.concat([sid]).slice(-500);
    }

    // when the transcripts of the sessions put away last changed, by the
    // history and the session
    property var archiveTimes: ({})
    // and the names their name files have, by the same: given or changed on
    // another machine since, maybe
    property var archiveNames: ({})
    // The archive with each conversation that was carried on elsewhere
    // since it was put away at the time it was (`put`: when it was put
    // away, which is how the archive knows it), and in that order; each by
    // the name its name file has.
    function archiveInTime(archive: var, scope: string): var {
        const times = archiveTimes[scope] ?? {};
        const names = archiveNames[scope] ?? {};
        const seen = {};
        let any = false;
        const out = archive.map(was => {
            const name = names[was.session];
            const a = name === undefined || name === (was.name ?? "") ? was : Object.assign({}, was, {
                name: name
            });
            const at = Number(times[a.session]) || 0;
            // (put away twice: the newest is the one that goes on)
            if (!a.session || seen[a.session] || at <= (Number(a.at) || 0))
                return a;
            seen[a.session] = any = true;
            return Object.assign({}, a, {
                at: at,
                put: a.at
            });
        });
        return any ? out.sort((a, b) => (Number(b.at) || 0) - (Number(a.at) || 0)) : out;
    }

    // The history: the archive with what was found beside it, each once:
    // in time order, the archive's own order kept; none an open tab has,
    // none binned.
    // (`all` false: the archive alone)
    function withOutside(put: var, scope: string, all = true): var {
        const archive = archiveInTime(put, scope);
        if (!all)
            return archive;
        const kept = new Set(archive.map(a => String(a.session ?? "")).concat(channels.filter(c => c.opened).map(c => c.session), hiddenSessions));
        const found = (outside[scope] ?? []).filter(o => !kept.has(o.session));
        if (found.length === 0)
            return archive;
        const out = [];
        let i = 0;
        for (const a of archive) {
            while (i < found.length && found[i].at > (Number(a.at) || 0))
                out.push(Object.assign({
                    outside: true
                }, found[i++]));
            out.push(a);
        }
        while (i < found.length)
            out.push(Object.assign({
                outside: true
            }, found[i++]));
        return out;
    }

    Process {
        id: lister

        // the scope of the listing that runs: set with its command, and
        // changed only once its output is read
        property string scope: ""
        // asked for while one ran: made once it is done
        property string next: ""
        // the output of the last one started is read: the next waits for
        // that as well as the exit, two signals whose order is
        // Quickshell's (cleared once it starts, so one that never starts
        // holds nothing up)
        property bool read: true

        function advance(): void {
            if (running || !read || next === "")
                return;
            const n = next;
            next = "";
            root.lookOutside(n);
        }

        onStarted: read = false
        onRunningChanged: advance()
        stdout: StdioCollector {
            onStreamFinished: {
                let got = null;
                try {
                    got = JSON.parse(text);
                } catch (e) {}
                if (Array.isArray(got)) {
                    const times = {};
                    const names = {};
                    for (const o of got)
                        if (o.kept) {
                            times[o.session] = o.at;
                            if (o.name !== undefined)
                                names[o.session] = o.name;
                        }
                    root.archiveNames = Object.assign({}, root.archiveNames, {
                        [lister.scope]: names
                    });
                    root.archiveTimes = Object.assign({}, root.archiveTimes, {
                        [lister.scope]: times
                    });
                    root.outside = Object.assign({}, root.outside, {
                        [lister.scope]: got.filter(o => !o.kept)
                    });
                } else
                    Logger.warn("assistant", `Claude Code's past conversations in ${root.projectsDir} could not be listed`);
                root.outsideLists++;
                lister.read = true;
                lister.advance();
            }
        }
    }

    // A conversation found there, picked on `c`'s history: its transcript
    // read (one at a time), then taken up on the tab (Channel.takeOutside).
    function readOutside(c: var, entry: var): void {
        if (outsideReader.running)
            return;
        opening = {
            channel: c,
            entry: entry
        };
        outsideReader.command = ["setpriv", "--pdeathsig", "TERM"].concat(sessionsHelper, ["read", projectsDir, String(entry.file)]);
        outsideReader.running = true;
    }
    // the one being read: {channel, entry}
    property var opening: null
    Process {
        id: outsideReader

        stdout: StdioCollector {
            onStreamFinished: {
                const r = root.opening;
                root.opening = null;
                root.outsideReads++;
                let got = null;
                try {
                    got = JSON.parse(text);
                } catch (e) {}
                if (r && got && Array.isArray(got.log))
                    r.channel.takeOutside(r.entry, got);
                else if (r)
                    Logger.warn("assistant", `${r.entry.file} could not be read`);
            }
        }
    }

    // A tab's transcript read for what it has not (Channel.catchUp): one at
    // a time, a tab asked for again while it waits taken as asked last.
    // {channel, session, file, looked, since, last}
    property var newerWanted: []
    property var newerNow: null
    // how many were read (the rig counts them)
    property int newerReads: 0
    function readNewer(want: var): void {
        newerWanted = newerWanted.filter(w => w.channel !== want.channel).concat([want]);
        nextNewer();
    }
    function nextNewer(): void {
        if (newerNow !== null || newerReader.running || newerWanted.length === 0)
            return;
        newerNow = newerWanted[0];
        newerWanted = newerWanted.slice(1);
        newerReader.command = ["setpriv", "--pdeathsig", "TERM"].concat(sessionsHelper, ["read", projectsDir, newerNow.file, "--since", String(Math.floor(newerNow.since)), "--last", String(Math.floor(newerNow.last))]);
        newerReader.running = true;
    }
    Process {
        id: newerReader

        property bool begun: false
        // (the output read and the process gone, in whichever order; one
        // that never began has none, and holds nothing up)
        onStarted: begun = true
        onRunningChanged: {
            if (running)
                return;
            if (!begun)
                root.newerNow = null;
            begun = false;
            Qt.callLater(root.nextNewer);
        }
        stdout: StdioCollector {
            onStreamFinished: {
                const want = root.newerNow;
                root.newerNow = null;
                root.newerReads++;
                let got = null;
                try {
                    got = JSON.parse(text);
                } catch (e) {}
                if (want && got && Array.isArray(got.log)) {
                    root.timed("reading what was said elsewhere", () => want.channel.takeNewer(want, got));
                } else if (want) {
                    // (not again until it changes)
                    want.channel.lookedAt = want.looked;
                    Logger.warn("assistant", `${want.file} could not be read`);
                }
                Qt.callLater(root.nextNewer);
            }
        }
    }

    // ---- the conversations put away ----

    // the archive file holds them: read, or written by the shell, neither
    // gone since nor garbled, and no change to it waiting or failed to be
    // written (until then save() keeps them in assistant.json, their old
    // place, as well: the file holds the last version that was written)
    readonly property bool archiveHome: archiveHeld()
    function archiveHeld(): bool {
        return archiveStore.ready && archiveStore.value !== null && !archiveStore.missing && archiveStore.broken === "" && !archiveStore.pending;
    }
    // assistant.json was last saved with a change to the archive file not
    // written yet: its old place is newer than the file
    property bool archiveWaiting: false

    // each tab's `archive` by its key (the code tabs' on "code", where
    // they share theirs), only those that have any, and the sessions
    // binned (`hidden`, hiddenSessions)
    function archives(): var {
        const out = {};
        for (const c of channels)
            if (c.archive.length > 0)
                out[c.key] = c.archive;
        if (hiddenSessions.length > 0)
            out.hidden = hiddenSessions;
        return out;
    }

    // after a change to an archive (Channel.shelve, resume, forget, named),
    // made once archiveStore.canChange() (or canWrite) said it may be
    function saveArchive(): void {
        archiveStore.save(archives());
    }

    // The file read at the start, or changed by another program (outside).
    // One that reads is the truth. None at the start: what assistant.json
    // had in the old place (read into each tab already) is moved over,
    // once; one that can't be read is left as it is, and the old place's
    // are shown and kept there, until it is mended. One that reads at the
    // start but missed a change that could not be written (archiveWaiting)
    // gives way to the old place's, which are written to it. Never before
    // assistant.json is read: that read sets each tab's archive to the old
    // place's, so what was taken here would be gone, and written over by
    // the next one put away. It waits (archiveEarly) and is taken then.
    property bool archiveEarly: false
    function conversationsIn(): void {
        conversationsRead = true;
        if (archiveEarly) {
            archiveEarly = false;
            takeArchive(archiveStore.value, false);
        }
        start();
    }
    function takeArchive(value: var, outside: bool): void {
        if (!conversationsRead) {
            archiveEarly = true;
            return;
        }
        const waiting = archiveWaiting && !outside && archiveStore.broken === "";
        archiveWaiting = false;
        if (waiting) {
            Logger.info("assistant", `${archiveStore.path} missed a change that could not be written: the conversations put away kept in assistant.json are taken, and written to it`);
            saveArchive();
            return;
        }
        if (value === null) {
            if (!outside && archiveStore.broken === "" && Object.keys(archives()).length > 0) {
                Logger.info("assistant", `the conversations put away move from assistant.json to ${archiveStore.path}`);
                saveArchive();
            }
            return;
        }
        for (const c of channels)
            c.archive = Array.isArray(value[c.key]) ? value[c.key] : [];
        hiddenSessions = Array.isArray(value.hidden) ? value.hidden.map(String) : [];
    }

    // (Channel's way to it, and a check's)
    readonly property alias archiveStore: archiveFile

    StateFile {
        id: archiveFile

        name: "assistant-archive.json"
        tag: "assistant"
        onTaken: (value, outside) => {
            root.takeArchive(value, outside);
            root.start();
        }
        // (assistant.json keeps them in the old place while a change to
        // this waits or is not written, and lets go of them once it is)
        onPendingChanged: root.save()
    }

    StateFile {
        id: liveStore

        name: "assistant-live.json"
        tag: "assistant"
        // (the shell alone keeps it, and what it holds is the truth: also
        // over one that could not be read and was mended)
        follow: false
        // (written by flushLive, which says how long it took: with no wait
        // here the file's own timer comes before it, unseen. The timer is
        // for a write that has to be tried again.)
        delay: 100
        onTaken: (value, outside) => outside ? root.saveLive() : root.start()
    }

    FileView {
        id: store

        path: root.stateDir + "/assistant.json"
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                const j = JSON.parse(text());
                // the tabs open first (a file from before there were more
                // than two has none: chat and code)
                for (const c of root.channels)
                    c.opened = c.key === "chat" || c.key === "code" || (Array.isArray(j.tabs) && j.tabs.includes(c.key));
                for (const c of root.channels) {
                    const was = c.opened ? j[c.key] : null;
                    c.pickEngine = root.engines.includes(was?.prefs?.engine) ? was.prefs.engine : "";
                    c.restore(was);
                    const others = was?.prefs?.picks;
                    c.takePicks(Object.assign({}, others && typeof others === "object" ? others : {}, {
                        claude: {
                            model: String(was?.prefs?.model ?? ""),
                            effort: String(was?.prefs?.effort ?? "")
                        }
                    }));
                    if (String(was?.prefs?.mode ?? "") in root.modes)
                        c.mode = was.prefs.mode;
                    c.ultracode = c.tools && was?.prefs?.ultracode === true;
                    c.folder = c.tools ? String(was?.prefs?.folder ?? "") : "";
                    c.label = c.tools ? root.cleanLabel(String(was?.prefs?.label ?? "")) : "";
                    c.archive = Array.isArray(was?.archive) ? was.archive : [];
                }
                root.archiveWaiting = j.archiveWaiting === true;
                if (Array.isArray(j.commands) && root.commandsHeard.length === 0)
                    root.commandsHeard = j.commands.map(c => String(c));
                root.deskSide = j.desk?.side !== false;
                root.deskWork = j.desk?.work !== false;
                root.foldersByName = j.foldersByName === true;
                // the models' own limits, by scope, as requests claimed
                // them (one claimed before this file was read is newer)
                if (j.scopes && typeof j.scopes === "object") {
                    const names = {};
                    for (const id in j.scopes)
                        if (typeof j.scopes[id] === "string" && j.scopes[id] !== "")
                            names[id] = j.scopes[id];
                    root.scopeNames = Object.assign(names, root.scopeNames);
                }
                // (a tab closed since: the first code tab)
                if (j.tab === "chat" || root.pool.includes(j.tab))
                    root.lastTab = root.channel(j.tab).opened ? j.tab : "code";
                // (a window put back after a restart has its tab already,
                // unless that tab has been closed since)
                if (!root.windowOpen || !root.channel(root.windowTab).opened)
                    root.windowTab = root.lastTab;
                // the window's size was kept here once: its keeper takes
                // it, if it has none (after this file is read, which the
                // shell's start may be in the middle of)
                if (j.window?.w > 0 && j.window?.h > 0) {
                    const w = Number(j.window.w);
                    const h = Number(j.window.h);
                    Qt.callLater(() => Windows.seed("assistant", w, h));
                }
            } catch (err) {}
            root.conversationsIn();
        }
        onLoadFailed: {
            root.conversationsIn();
        }
    }
}
