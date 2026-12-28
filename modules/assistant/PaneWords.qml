// modules/assistant/PaneWords.qml
import QtQuick
import qs.config
import qs.services

// How the assistant's pane says things, with no state of its own: what a
// stretch of tool calls did, a workflow's name, stage, tokens and time
// left, an agent as a row of a list, when something was said and how long
// it took, and the faces and sizes of what is read. PaneState is made of this, so every part of the
// pane asks it as `pane`.
Item {
    id: words

    // "Read 4 files, ran 3 commands, edited 2 files": what a stretch of
    // calls did, by the kind of each call, in the order each kind first
    // came. A file read twice is one file.
    function toolSummary(calls: var): string {
        const kinds = [];
        const by = ({});
        const count = (kind, one, many, what) => {
            if (!by[kind]) {
                by[kind] = {
                    one: one,
                    many: many,
                    seen: [],
                    n: 0
                };
                kinds.push(kind);
            }
            const k = by[kind];
            if (what === undefined || !k.seen.includes(what)) {
                k.n++;
                if (what !== undefined)
                    k.seen.push(what);
            }
        };
        for (const c of calls) {
            const t = c.tag;
            if (t === "Read")
                count("read", "read 1 file", "read %n files", c.body);
            else if (t === "Edit" || t === "MultiEdit" || t === "NotebookEdit")
                count("edit", "edited 1 file", "edited %n files", c.body);
            else if (t === "Write")
                count("write", "wrote 1 file", "wrote %n files", c.body);
            else if (t === "Delete")
                // (Codex's: Claude Code has no tool for it)
                count("delete", "deleted 1 file", "deleted %n files", c.body);
            else if (t === "Bash" || t === "BashOutput" || t === "KillShell")
                count("bash", "ran 1 command", "ran %n commands");
            else if (t === "Grep" || t === "Glob")
                count("find", "searched once", "searched %n times");
            else if (t === "WebFetch")
                count("fetch", "fetched 1 page", "fetched %n pages");
            else if (t === "WebSearch")
                count("web", "searched the web once", "searched the web %n times");
            else if (t === "Agent" || t === "Task")
                count("agent", "started 1 agent", "started %n agents");
            else if (t === "TodoWrite")
                count("todo", "updated the to-do list", "updated the to-do list %n times");
            else
                count("other", "used 1 other tool", "used %n other tools");
        }
        const s = kinds.map(k => by[k].n === 1 ? by[k].one : by[k].many.replace("%n", by[k].n)).join(", ");
        return s.charAt(0).toUpperCase() + s.slice(1);
    }

    // where a conversation Claude Code keeps was had, by the entrypoint
    // its transcript names (the panel's own, here or on another machine,
    // is a program's: elsewhere)
    function whereHad(entry: string): string {
        return entry === "cli" ? "IN A TERMINAL" : String(entry).indexOf("vscode") >= 0 ? "IN VS CODE" : "ELSEWHERE";
    }

    // a workflow, as its line names it: the script's name (or what it is
    // for)
    function workflowName(a: var): string {
        return a.type || a.description || "workflow";
    }
    // the stage it is in, as the tip on its name says it: "Stage 2 of 3:
    // check", as much of that as is known
    function workflowStage(a: var): string {
        const title = String(a.phaseTitle ?? "").trim();
        if (a.phases > 0)
            return "Stage " + Math.max(1, a.phase) + " of " + a.phases + (title !== "" ? ": " + title : "");
        return title !== "" ? "Stage: " + title : "No stage said yet";
    }

    // what a workflow's line says of its time at `t`: ESTIMATING until
    // there is an estimate, then ABOUT 4 MIN LEFT, ABOUT 1 H 05 MIN LEFT,
    // UNDER A MINUTE LEFT, and PAST ITS ESTIMATE once that has run out
    // with it still at work; with no share to go by, or a phase calling
    // its agents one at a time, how many of its agents so far are
    // through, or how long it has run
    function workflowWords(a: var, t: real): string {
        if (!(a.share >= 0) || a.serial)
            return a.units > 0 ? a.unitsDone + "/" + a.units + " AGENTS DONE" : "RUNNING " + words.clock(t - (a.started || t));
        const left = Assistant.workflowLeft(a, t);
        if (left < 0)
            return "ESTIMATING";
        if (left <= 0)
            return "PAST ITS ESTIMATE";
        if (left < 60000)
            return "UNDER A MINUTE LEFT";
        const m = Math.round(left / 60000);
        return m < 60 ? "ABOUT " + m + " MIN LEFT" : "ABOUT " + Math.floor(m / 60) + " H " + String(m % 60).padStart(2, "0") + " MIN LEFT";
    }

    // the tokens a workflow has spent so far, all its agents', for its
    // line: 640 TOK, 41.2K TOK, 412K TOK, 1.24M TOK; nothing until the CLI
    // has said
    function workflowTokens(a: var): string {
        const n = Number(a?.tokens);
        if (!(n >= 0))
            return "";
        if (n < 1000)
            return Math.round(n) + " TOK";
        if (n < 99950)
            return (n / 1000).toFixed(1) + "K TOK";
        if (n < 999500)
            return Math.round(n / 1000) + "K TOK";
        return (n / 1000000).toFixed(2) + "M TOK";
    }

    // when a message was said: the time, with the day before it when that
    // isn't today
    function saidAt(at: real): string {
        const d = new Date(at);
        const today = d.toDateString() === new Date().toDateString();
        return Qt.formatDateTime(d, today ? "hh:mm" : "d MMM hh:mm");
    }

    // a time taken, as m:ss (h:mm:ss past the hour)
    function clock(ms: real): string {
        const t = Math.max(0, Math.floor(ms / 1000));
        const h = Math.floor(t / 3600);
        const m = Math.floor(t / 60) % 60;
        const sec = String(t % 60).padStart(2, "0");
        return h > 0 ? h + ":" + String(m).padStart(2, "0") + ":" + sec : m + ":" + sec;
    }

    // a permission mode's colour: red for one that acts by itself
    function modeHue(mode: string): color {
        return mode === "plan" ? Colours.coolant : mode === "auto" ? Colours.accent : Colours.hazard;
    }

    // a local file as a URL an Image reads: each part of the path escaped,
    // so a name with # or ? in it is still the file's
    function fileUrl(path: string): string {
        return path === "" ? "" : "file://" + path.split("/").map(encodeURIComponent).join("/");
    }

    // The faces and sizes of what is read: the config's, or the shell's
    // own where it names none ("" and 0).
    function face(name: string): string {
        return name !== "" ? name : Tokens.font.mono;
    }
    function size(px: int, own: int): int {
        return px > 0 ? Math.max(6, Tokens.font.px(px)) : own;
    }
    readonly property string messageFace: face(Config.assistant.messageFont)
    readonly property int messagePx: size(Config.assistant.messageFontSize, Tokens.font.body)
    readonly property string codeFace: face(Config.assistant.codeFont)
    readonly property int codePx: size(Config.assistant.codeFontSize, Tokens.font.small)
    readonly property string commandFace: face(Config.assistant.commandFont)
    readonly property int commandPx: size(Config.assistant.commandFontSize, Tokens.font.small)
    readonly property string summaryFace: face(Config.assistant.summaryFont)
    readonly property int summaryPx: size(Config.assistant.summaryFontSize, Tokens.font.tiny)

    // the agents list: those at work, then those finished, latest first
    function agentRows(list: var): var {
        const at = list.filter(a => a.status === "run");
        const done = list.filter(a => a.status !== "run").reverse();
        let rows = [];
        if (at.length > 0)
            rows = rows.concat([
                {
                    head: true,
                    label: "AT WORK"
                }
            ], at.map(a => words.agentRow(a)));
        if (done.length > 0)
            rows = rows.concat([
                {
                    head: true,
                    label: "FINISHED"
                }
            ], done.map(a => words.agentRow(a)));
        return rows;
    }

    // an agent as a row of the agents list
    // (a running one's time ticks in the row itself, from `since`: the
    // list stays as it is from one second to the next)
    function agentRow(a: var): var {
        const took = a.status === "run" ? -1 : a.took >= 0 ? a.took : a.ended > 0 ? a.ended - a.started : -1;
        const word = ({
                run: "RUNNING",
                done: "DONE",
                failed: "FAILED",
                stopped: "STOPPED",
                ended: "ENDED"
            })[a.status] ?? a.status.toUpperCase();
        const said = [a.type + (a.kind === "workflow" ? " workflow" : "") + (a.background ? " · background" : "") + (a.depth > 1 ? " · nested" : "")];
        if (a.model !== "")
            said.push(a.model.replace(/^claude-/, ""));
        if (a.tools >= 0)
            said.push(a.tools + (a.tools === 1 ? " tool" : " tools"));
        if (a.tokens >= 0)
            said.push((a.tokens >= 1000 ? (a.tokens / 1000).toFixed(1) + "k" : a.tokens) + " tokens");
        if (a.kind === "workflow" && a.status === "run" && a.phases > 0)
            said.push("stage " + Math.max(1, a.phase) + " of " + a.phases + (a.phaseTitle ? ": " + a.phaseTitle : ""));
        if (a.kind === "workflow" && a.units > 0)
            said.push(a.unitsDone + " of " + a.units + " agents through");
        if (a.status === "run" && a.last !== "")
            said.push(a.last + (a.doing !== "" ? ": " + a.doing : ""));
        else if (a.status !== "run" && a.summary !== "")
            said.push(a.summary.replace(/\s+/g, " "));
        return {
            label: a.description || a.type || "agent",
            detail: word + (took >= 0 ? " " + words.clock(took) : ""),
            since: a.status === "run" ? a.started : 0,
            note: said.filter(t => t.trim() !== "").join(" · "),
            icon: a.kind === "workflow" ? "account_tree" : a.background ? "schedule" : "smart_toy",
            lit: a.status === "run",
            ref: a.ref,
            act: a.ref !== "" ? "visibility" : "",
            actTip: "Where it was set going, in the conversation"
        };
    }
}
