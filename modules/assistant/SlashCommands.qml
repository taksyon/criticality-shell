// modules/assistant/SlashCommands.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.services

// The slash commands the assistant knows: which of them can be used on the
// pane's tab, which only a terminal's Claude Code has, and what the pane's
// own do. The box colours one as it is typed (MessageBox), the / menu lists
// those there are (BankOptions).
QtObject {
    id: slash

    required property PaneState pane

    // the pane's own, on both kinds of tab: /btw (PaneState askAside),
    // /engine, /model and /effort (run)
    readonly property var own: ["btw", "effort", "engine", "model"]
    // Claude Code's: as it named them last, or what it has as it comes (an
    // open model's is a Claude Code of its own, without what yours has)
    readonly property var claudes: slash.pane.talk.commands.length > 0 ? slash.pane.talk.commands : Assistant.commandsHeard.length > 0 && slash.pane.talk.engine === "claude" ? Assistant.commandsHeard : Assistant.stockCommands
    // those that can be used here, for the menu (the CLAUDE tab has none
    // of Claude Code's, nor has Codex)
    readonly property var names: own.concat(slash.pane.talk.hasCommands ? claudes.filter(c => !own.includes(c)) : [])
    // Claude Code's own that need its terminal: it names the rest itself
    // at each turn, so this only says which words are commands at all.
    // One of them it does name is one that can be used here.
    readonly property var terminal: ["add-dir", "agents", "autocompact", "bug", "chrome", "clear", "color", "config", "copy", "desktop", "diff", "doctor", "exit", "export", "fast", "feedback", "focus", "fork", "goal", "help", "hooks", "ide", "install-github-app", "install-slack-app", "keybindings", "login", "logout", "mcp", "memory", "mobile", "passes", "permissions", "plan", "plugin", "powerup", "privacy-settings", "quit", "release-notes", "reload-plugins", "remote-control", "remote-env", "rename", "resume", "rewind", "sandbox", "skills", "stats", "status", "statusline", "stickers", "stop", "tasks", "teleport", "terminal-setup", "theme", "tui", "upgrade", "usage", "vim", "voice", "web-setup", "workflows"]

    // The command a message begins with, or null: where it is on its first
    // line, its name, and `here` (false: only in a terminal). A word that is
    // no command (a path, a slip) is null, as the words of any message.
    function read(text: string): var {
        const m = /^([ \t]*)\/([A-Za-z][\w:-]*)(?=\s|$)/.exec(text.slice(0, 200));
        if (!m)
            return null;
        const here = names.includes(m[2]);
        if (!here && !terminal.includes(m[2]) && !claudes.includes(m[2]))
            return null;
        return {
            start: m[1].length,
            length: m[2].length + 1,
            name: m[2],
            here: here
        };
    }

    // /engine, /model and /effort: alone, their menu; with one of its rows, that
    // picked. "" when it was neither, "done", or "no": there is no such one
    // (said on the conversation, the words left in the box to put right).
    function run(text: string): string {
        const m = /^\s*\/(engine|model|effort)(?:\s+(\S[\s\S]*))?$/.exec(text.replace(/\s+$/, ""));
        if (!m)
            return "";
        const talk = slash.pane.talk;
        const menu = m[1];
        const arg = (m[2] ?? "").trim().toLowerCase();
        if (arg === "") {
            // (who answers is picked at the head of the model menu)
            slash.pane.showMenu(menu === "engine" ? "model" : menu);
            return "done";
        }
        if (menu === "engine")
            return slash.pane.pickEngine(arg) ? "done" : "no";
        const to = arg === "default" ? "" : arg;
        if (menu === "effort" && arg === "ultracode" && talk.tools && talk.engine === "claude") {
            if (talk.ultracodeAvailable === 0) {
                talk.add("note", "ultracode is not to be had here");
                return "no";
            }
            slash.pane.ultra(true);
            return "done";
        }
        const all = menu === "model" ? talk.models : talk.efforts;
        // (a server's names are spelt as they please)
        const at = all.findIndex(o => o.toLowerCase() === to);
        if (at < 0) {
            talk.add("note", "no " + menu + " " + arg + " here: " + all.map(o => o || "default").join(", "));
            return "no";
        }
        slash.pane.pick(menu, all[at]);
        return "done";
    }
}
