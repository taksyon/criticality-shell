// modules/assistant/KeyBank.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The keys under the assistant's conversation:
// attach · commands · agents · model and effort · mode · dictate.
// (In a low pane they are a menu instead: LowMenu.)
Row {
    id: bank

    required property PaneState pane
    // in the box to type in, on a desk (Composer): each key as wide as its
    // words, dictation at the far end by the send key
    property bool natural: false
    // (what the menus rise from: BankMenu, AgentPlate)
    readonly property alias commandKey: commandKey
    readonly property alias agentKey: agentKey
    readonly property alias modelKey: modelKey
    readonly property alias effortKey: effortKey
    readonly property alias modeKey: modeKey

    readonly property real small: bank.natural ? Tokens.s(34) : Tokens.s(42)
    readonly property real tall: bank.pane.low ? Tokens.s(28) : bank.natural ? Tokens.s(30) : Tokens.s(34)
    // the effort key of its own only where the model key keeps
    // room for its name; narrower (the floated window), effort is
    // a part of the model menu
    readonly property bool roomy: width >= Tokens.s(470)
    // the agents and mode keys as wide as their names, unless
    // that leaves the model key too little to read (the narrowest
    // plate or window): then they keep only a glyph, and the
    // mode's name is in its tip
    readonly property real agentsFull: Math.ceil(agentsWide.implicitWidth) + Tokens.s(16)
    readonly property real modeFull: Math.ceil(modeWide.implicitWidth) + Tokens.s(16)
    readonly property bool compact: width - small * 3 - agentsFull - modeFull - (roomy ? effortKey.width + spacing : 0) - spacing * 5 < Tokens.s(100)
    // what the other keys leave the model key
    readonly property real modelRoom: Math.max(0, width - small * 3 - agentKey.width - (effortKey.visible ? effortKey.width + spacing : 0) - modeKey.width - spacing * (natural ? 6 : 5))

    // Whether the pointer is over a key of the bank. A key that
    // can't be pressed hears no hover of its own, and a glyph
    // still wants its tip to say what it is (and why it is grey).
    function over(key: Item): bool {
        if (!bankHover.hovered)
            return false;
        const p = bankHover.point.position;
        return p.x >= key.x && p.x < key.x + key.width && p.y >= key.y && p.y < key.y + key.height;
    }

    width: parent.width
    spacing: Tokens.s(6)

    HoverHandler {
        id: bankHover
    }

    Txt {
        id: agentsWide

        visible: false
        text: "AGENTS 99"
        label: true
        font.pixelSize: Tokens.font.small
        font.weight: Font.Bold
    }
    // (the widest legend the mode key can show: every mode's name,
    // and NO TOOLS on the chat tab)
    Txt {
        id: modeWide

        visible: false
        text: Object.keys(Assistant.modes).concat(["NO TOOLS"]).join("\n")
        label: true
        font.pixelSize: Tokens.font.small
        font.weight: Font.Bold
    }
    Txt {
        id: effortWide

        visible: false
        text: "MEDIUM"
        label: true
        font.pixelSize: Tokens.font.small
        font.weight: Font.Bold
    }

    Key {
        id: attachKey

        objectName: "attachKey"
        width: bank.small
        height: bank.tall
        cut: Tokens.s(4)
        strong: true
        icon: "attach_file"
        iconSize: 18
        latch: true
        lit: bank.pane.sheet === "files"
        lamp: Colours.peach
        onClicked: bank.pane.toggleSheet("files")

        SetTip {
            want: bank.natural && attachKey.hovered && !attachKey.pressed && !attachKey.lit
            text: "Attach files to the next message"
        }
    }
    // slash commands: Claude Code's (the tab that only talks has none, nor
    // has Codex)
    Key {
        id: commandKey

        objectName: "commandKey"
        width: bank.small
        height: bank.tall
        cut: Tokens.s(4)
        strong: true
        text: "/"
        fontSize: Tokens.font.large
        enabled: bank.pane.talk.hasCommands
        latch: true
        lit: bank.pane.menu === "commands"
        lamp: Colours.peach
        onClicked: bank.pane.toggleMenu("commands")

        SetTip {
            objectName: "commandTip"
            want: bank.pane.talk.tools && !commandKey.enabled ? bank.over(commandKey) : bank.natural && commandKey.hovered && !commandKey.pressed && !commandKey.lit
            text: commandKey.enabled || !bank.pane.talk.tools ? "Claude Code's slash commands" : "No slash commands of Codex's here: /model, /effort and /engine can be typed"
        }
    }
    // the agents Claude has set going (Claude Code's), and
    // how many are at work (compact: the count in the glyph's
    // place while there are any)
    Key {
        id: agentKey

        objectName: "agentKey"
        // (as wide with a count as without: the model
        // key beside it doesn't jump)
        width: bank.compact ? bank.small : bank.agentsFull
        height: bank.tall
        cut: Tokens.s(4)
        strong: true
        text: bank.compact ? (bank.pane.talk.agentsRunning > 0 ? String(bank.pane.talk.agentsRunning) : "") : bank.pane.talk.agentsRunning > 0 ? "AGENTS " + bank.pane.talk.agentsRunning : "AGENTS"
        icon: bank.compact && bank.pane.talk.agentsRunning === 0 ? "smart_toy" : ""
        iconSize: 18
        fontSize: Tokens.font.small
        enabled: bank.pane.talk.hasAgents
        latch: true
        led: bank.pane.talk.hasAgents
        ledLit: bank.pane.talk.agentsRunning > 0
        // (its list is a column of the desk's where that has room)
        lit: bank.pane.agentsOut || bank.pane.workShown
        lamp: lit ? Colours.peach : Colours.hazard
        onClicked: bank.pane.toggleAgents()

        SetTip {
            objectName: "agentTip"
            want: bank.pane.talk.tools && !agentKey.enabled ? bank.over(agentKey) : bank.compact && (agentKey.enabled ? agentKey.hovered && !agentKey.pressed : bank.over(agentKey))
            text: !bank.pane.talk.tools ? "No agents on this tab: it has no tools" : !agentKey.enabled ? (bank.pane.talk.engine === "codex" ? "No agents to follow with Codex" : "No agents: the open model has no tool to send them with (assistant.localTools)") : "Agents" + (bank.pane.talk.agentsRunning > 0 ? `: ${bank.pane.talk.agentsRunning} at work` : "")
        }
    }
    Key {
        id: modelKey

        objectName: "modelKey"
        width: bank.natural ? Math.min(implicitWidth, bank.modelRoom) : bank.modelRoom
        height: bank.tall
        cut: Tokens.s(4)
        strong: true
        // (ULTRA first, where it can't be cut short)
        text: (bank.pane.ultraOn ? "ULTRA · " : "") + (bank.pane.talk.modelName || "MODEL") + (!bank.roomy && bank.pane.talk.effort ? " · " + bank.pane.talk.effort : "")
        fontSize: Tokens.font.small
        latch: true
        lit: bank.pane.menu === "model"
        lamp: Colours.peach
        onClicked: bank.pane.toggleMenu("model")
    }
    Key {
        id: effortKey

        objectName: "effortKey"
        visible: bank.roomy
        width: Math.ceil(effortWide.implicitWidth) + Tokens.s(16)
        height: bank.tall
        cut: Tokens.s(4)
        strong: true
        text: bank.pane.talk.effort || "EFFORT"
        fontSize: Tokens.font.small
        enabled: bank.pane.talk.efforts.length > 1
        latch: true
        lit: bank.pane.menu === "effort"
        lamp: Colours.peach
        onClicked: bank.pane.toggleMenu("effort")

        SetTip {
            want: !effortKey.enabled && bank.over(effortKey)
            text: bank.pane.talk.engine === "local" ? "An open model has no effort to pick" : "Codex has not said which efforts this model has"
        }
    }
    // the permission mode, from a menu (compact: a glyph for it)
    Key {
        id: modeKey

        objectName: "modeKey"
        readonly property var glyphs: ({
                manual: "back_hand",
                auto: "bolt",
                edits: "edit_document",
                plan: "checklist"
            })

        width: bank.compact ? bank.small : bank.modeFull
        height: bank.tall
        cut: Tokens.s(4)
        strong: true
        text: bank.compact ? "" : bank.pane.talk.tools ? bank.pane.talk.mode : "NO TOOLS"
        icon: bank.compact ? (bank.pane.talk.tools ? modeKey.glyphs[bank.pane.talk.mode] ?? "tune" : "block") : ""
        iconSize: 18
        fontSize: Tokens.font.small
        enabled: bank.pane.talk.tools
        led: bank.pane.talk.tools
        lit: bank.pane.talk.tools && bank.pane.talk.mode !== "manual"
        lamp: bank.pane.modeHue(bank.pane.talk.mode)
        latch: true
        onClicked: bank.pane.toggleMenu("mode")

        SetTip {
            objectName: "modeTip"
            want: bank.compact && (modeKey.enabled ? modeKey.hovered && !modeKey.pressed : bank.over(modeKey))
            text: bank.pane.talk.tools ? "Permission mode: " + bank.pane.talk.mode : "No tools on this tab, so no permission mode"
        }
    }
    // (what is left over, on a desk: dictation keeps to the far end)
    Item {
        visible: bank.natural
        width: Math.max(0, bank.modelRoom - modelKey.width)
        height: 1
    }
    Key {
        id: dictateKey

        objectName: "dictateKey"
        width: bank.small
        height: bank.tall
        cut: Tokens.s(4)
        strong: true
        icon: Assistant.dictating === "rec" ? "stop" : "mic"
        iconSize: 18
        lit: Assistant.dictating !== ""
        lamp: Assistant.dictating === "rec" ? Colours.accent : Colours.hazard
        enabled: Assistant.dictating !== "work"
        onClicked: {
            Assistant.dictate();
            bank.pane.engage();
        }

        SetTip {
            want: bank.natural && dictateKey.hovered && !dictateKey.pressed
            text: Assistant.dictating === "rec" ? "Stop, and write out what was said (Ctrl+D)" : "Dictate (Ctrl+D)"
        }
    }
}
