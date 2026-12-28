// modules/assistant/BankOptions.qml
import QtQuick
import qs.config
import qs.services

// What the assistant's bank has to choose from (who answers and the model,
// the effort, the permission mode, the slash commands) and what taking one
// does: the rows of the menu that rises from a key (BankMenu), and the keys
// of a page of the low pane's menu (LowMenu).
QtObject {
    id: options

    required property PaneState pane
    // the effort is chosen by itself; else with the model
    property bool effortApart: true

    readonly property var stock: [
        {
            key: "manual",
            detail: "asks before it acts"
        },
        {
            key: "auto",
            detail: "acts, asks when unsure"
        },
        {
            key: "edits",
            detail: "edits files unasked"
        },
        {
            key: "plan",
            detail: "plans, changes nothing"
        }
    ]
    // Who answers on the tab. Another begins a new conversation (Assistant's
    // Channel.setEngine), and only once the one on it is not at work. (`lit`
    // for its lamp, but the keyboard begins at the model: `aside`.)
    function engines(): var {
        const talk = options.pane.talk;
        const idle = talk.idle, begun = talk.talkEngine !== "";
        return Assistant.engines.map(e => {
            const on = talk.engine === e;
            const about = ({
                    claude: "by Claude Code",
                    codex: "OpenAI's models",
                    local: "on your own server"
                })[e];
            return {
                label: ({
                        claude: "Claude",
                        codex: "Codex",
                        local: "Open model"
                    })[e],
                detail: on ? about : !idle ? "once this one is done" : begun ? "in a new conversation" : about,
                lit: on,
                aside: true,
                enabled: on || idle,
                engine: e
            };
        });
    }
    // (none for an open model, but for the default)
    readonly property var efforts: options.pane.talk.efforts.map(e => ({
                label: e === "" ? "default" : e,
                lit: options.pane.talk.effort === e,
                effort: e
            }))
    readonly property var models: options.pane.talk.models.map(m => ({
                label: m === "" ? "default" : m,
                detail: m === "" ? (options.pane.talk.setModelName(options.pane.talk.engine) || Assistant.modelUnnamed(options.pane.talk.engine)) : "",
                lit: options.pane.talk.pickModel === m,
                model: m
            }))
    readonly property var ultracode: options.pane.talk.tools ? [
        {
            label: "off",
            lit: !options.pane.ultraOn,
            ultra: false
        },
        {
            label: "on",
            detail: options.pane.talk.ultracodeAvailable !== 0 ? "workflows of subagents" : options.pane.talk.ultracode ? "asked for, not to be had here" : "not to be had here",
            lit: options.pane.ultraOn,
            ultra: true
        }
    ] : [
        {
            label: "off",
            detail: "on the claude code tab only",
            lit: true,
            enabled: false
        }
    ]

    function headed(words: string): var {
        return {
            head: true,
            label: words
        };
    }
    // what there is to pick on "model", "effort", "mode" or "commands"
    function itemsOf(menu: string): var {
        switch (menu) {
        case "model":
            return [headed("ENGINE")].concat(engines(), [headed("MODEL")], models, effortApart || efforts.length < 2 ? [] : [headed("EFFORT")].concat(efforts), options.pane.talk.engine === "claude" ? [headed("ULTRACODE")].concat(ultracode) : []);
        case "effort":
            return efforts;
        case "mode":
            return stock.map(m => ({
                        label: m.key,
                        detail: m.detail,
                        lit: options.pane.talk.mode === m.key,
                        mode: m.key
                    }));
        case "commands":
            return options.pane.slash.names.map(c => ({
                        label: "/" + c,
                        command: c
                    }));
        }
        return [];
    }
    function titleOf(menu: string): string {
        return ({
                model: effortApart ? "MODEL" : "MODEL AND EFFORT",
                effort: "EFFORT",
                mode: "PERMISSION MODE",
                commands: "COMMANDS"
            })[menu] ?? "";
    }
    // one of them taken. (The menu it was on is the caller's to put away:
    // before this for ultracode, which may ask first.)
    function take(it: var): void {
        const talk = options.pane.talk;
        if (it.command !== undefined) {
            // into what is being typed, for anything to be added
            options.pane.entry.text = "/" + it.command + " ";
            options.pane.entry.cursorPosition = options.pane.entry.length;
        } else if (it.mode !== undefined) {
            talk.setMode(it.mode);
        } else if (it.engine !== undefined) {
            options.pane.pickEngine(it.engine);
        } else if (it.ultra !== undefined) {
            options.pane.ultra(it.ultra);
        } else if (it.model !== undefined) {
            options.pane.pick("model", it.model);
        } else {
            options.pane.pick("effort", it.effort);
        }
    }
}
