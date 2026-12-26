// modules/assistant/BankMenu.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The bank's menus (model, effort, mode, commands): one plate rising
// from the key pressed, over the conversation, kept inside the pane.
PlateMenu {
    id: bankMenu

    required property PaneState pane
    required property KeyBank bank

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
    readonly property var commandNames: bankMenu.pane.talk.commands.length > 0 ? bankMenu.pane.talk.commands : Assistant.stockCommands

    objectName: "bankMenu"
    visible: bankMenu.pane.menu !== "" && bankMenu.pane.shown
    z: 20
    anchor: bankMenu.pane.menu === "model" ? bankMenu.bank.modelKey : bankMenu.pane.menu === "effort" ? bankMenu.bank.effortKey : bankMenu.pane.menu === "mode" ? bankMenu.bank.modeKey : bankMenu.pane.menu === "commands" ? bankMenu.bank.commandKey : null
    title: bankMenu.pane.menu === "model" ? (bankMenu.bank.roomy ? "MODEL" : "MODEL AND EFFORT") : bankMenu.pane.menu === "effort" ? "EFFORT" : bankMenu.pane.menu === "mode" ? "PERMISSION MODE" : bankMenu.pane.menu === "commands" ? "COMMANDS" : ""
    items: bankMenu.pane.menu === "model" ? Assistant.models.map(m => ({
                label: m === "" ? "default" : m,
                detail: m === "" ? ((bankMenu.pane.talk.tools ? Config.assistant.codeModel : Config.assistant.model) || "the CLI's own") : "",
                lit: bankMenu.pane.talk.pickModel === m,
                model: m
            })).concat(bankMenu.bank.roomy ? [] : [
        {
            head: true,
            label: "EFFORT"
        }
    ], bankMenu.bank.roomy ? [] : Assistant.efforts.map(e => ({
                label: e === "" ? "default" : e,
                lit: bankMenu.pane.talk.effort === e,
                effort: e
            })), [
        {
            head: true,
            label: "ULTRACODE"
        }
    ], bankMenu.pane.talk.tools ? [
        {
            label: "off",
            lit: !bankMenu.pane.ultraOn,
            ultra: false
        },
        {
            label: "on",
            detail: bankMenu.pane.talk.ultracodeAvailable !== 0 ? "workflows of subagents" : bankMenu.pane.talk.ultracode ? "asked for, not to be had here" : "not to be had here",
            lit: bankMenu.pane.ultraOn,
            ultra: true
        }
    ] : [
        {
            label: "off",
            detail: "on the claude code tab only",
            lit: true,
            enabled: false
        }
    ]) : bankMenu.pane.menu === "effort" ? Assistant.efforts.map(e => ({
                label: e === "" ? "default" : e,
                lit: bankMenu.pane.talk.effort === e,
                effort: e
            })) : bankMenu.pane.menu === "mode" ? stock.map(m => ({
                label: m.key,
                detail: m.detail,
                lit: bankMenu.pane.talk.mode === m.key,
                mode: m.key
            })) : bankMenu.pane.menu === "commands" ? commandNames.map(c => ({
                label: "/" + c,
                command: c
            })) : []
    onDismissed: {
        bankMenu.pane.menu = "";
        bankMenu.pane.engage();
    }
    onPicked: index => {
        const it = items[index];
        if (it.command !== undefined) {
            // into what is being typed, for anything to be added
            bankMenu.pane.entry.text = "/" + it.command + " ";
            bankMenu.pane.entry.cursorPosition = bankMenu.pane.entry.length;
        } else if (it.mode !== undefined) {
            bankMenu.pane.talk.setMode(it.mode);
        } else if (it.ultra !== undefined) {
            bankMenu.pane.menu = "";
            bankMenu.pane.ultra(it.ultra);
            return;
        } else if (it.model !== undefined) {
            bankMenu.pane.talk.pickModel = it.model;
            if (bankMenu.pane.talk.tools)
                Assistant.checkUltracode(bankMenu.pane.talk.model);
            Assistant.save();
        } else {
            bankMenu.pane.talk.effort = it.effort;
            Assistant.save();
        }
        bankMenu.pane.menu = "";
        bankMenu.pane.engage();
    }
}
