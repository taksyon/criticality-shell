// services/Polkit.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Polkit
import Criticality
import qs.config

// The polkit authentication agent: when a program asks the system for
// something it needs a password for (mounting a disk, pkexec, a printer,
// fprintd-enroll), polkit asks this session's agent, and the shell puts up
// the two-key authorisation plate (modules/polkit/AuthPlate.qml). The
// conversation itself is polkit's PAM stack (polkit-1): a fingerprint or a
// second factor there comes through as its messages and prompts.
//
// Only one agent can serve a session. With another already registered
// (hyprpolkitagent, polkit-gnome, polkit-kde) this one can't, and says so
// in the log: stop that one, or set polkit.enabled to false.
//
// It also stands in for the lock's Auth to the passkey field (Passkey.qml):
// buffer, phase, fault, busy, scanning, looking and `rejected`.
//   crit-shell ipc call polkit status | cancel
Singleton {
    id: root

    readonly property bool enabled: Config.polkit.enabled
    readonly property bool registered: agent?.isRegistered ?? false
    readonly property AuthFlow flow: agent?.flow ?? null
    // a request is waiting on an answer
    readonly property bool active: !!flow && !flow.isCompleted
    // the plate stays a moment after a grant, to show it
    property bool closing: false
    readonly property bool shown: active || closing

    // ---- what the passkey field reads ---------------------------------
    property string buffer: ""
    // idle, checking, granted, rejected, prompt (a reply that isn't a
    // password), error
    property string phase: "idle"
    readonly property bool busy: phase === "checking" || phase === "granted"
    readonly property bool fault: phase === "rejected" || phase === "error"
    // PAM is waiting on the fingerprint reader
    readonly property bool scanning: !!flow && !flow.isResponseRequired && /finger|swipe|touch the|place your/i.test(flow.supplementaryMessage)
    readonly property bool looking: false
    // tries that failed, this request
    property int faults: 0
    // Enter came before PAM asked for the passkey (it was still waiting
    // on the fingerprint reader, say): sent as soon as it asks
    property bool waiting: false

    signal rejected
    signal succeeded

    onRejected: Sounds.play("auth-fail")

    function type(text: string): void {
        if (!active || busy)
            return;
        if (fault)
            phase = flow?.isResponseRequired && flow.responseVisible ? "prompt" : "idle";
        Sounds.play("passkey");
        buffer += text;
    }
    function backspace(): void {
        if (!busy)
            buffer = buffer.slice(0, -1);
    }
    function clear(): void {
        if (!busy)
            buffer = "";
    }
    function submit(): void {
        if (!active || busy)
            return;
        if (!flow.isResponseRequired) {
            // not asked yet: held until it is
            waiting = buffer.length > 0;
            return;
        }
        send();
    }
    function send(): void {
        waiting = false;
        phase = "checking";
        const b = buffer;
        buffer = "";
        flow.submit(b);
    }
    function cancel(): void {
        if (flow && !flow.isCompleted)
            flow.cancelAuthenticationRequest();
        reset();
    }
    function reset(): void {
        buffer = "";
        phase = "idle";
        waiting = false;
        faults = 0;
    }

    // a fresh request: a clean field
    onFlowChanged: {
        // (gone after a grant: the plate keeps showing it until `settle`)
        if (!flow && closing)
            return;
        closing = false;
        settle.stop();
        reset();
        if (flow) {
            Logger.info("polkit", `request: ${flow.actionId} (${flow.message})`);
            Sounds.play("advisory");
        }
    }

    Connections {
        target: root.flow

        function onIsResponseRequiredChanged(): void {
            const f = root.flow;
            if (!f?.isResponseRequired)
                return;
            if (root.phase === "checking")
                root.phase = f.responseVisible ? "prompt" : "idle";
            else if (f.responseVisible && !root.fault)
                root.phase = "prompt";
            if (root.waiting && !f.responseVisible)
                root.send();
        }
        function onAuthenticationFailed(): void {
            root.faults++;
            root.phase = "rejected";
            root.buffer = "";
            root.waiting = false;
            root.rejected();
            Logger.info("polkit", `refused: ${root.flow?.actionId ?? ""}`);
        }
        function onAuthenticationSucceeded(): void {
            root.phase = "granted";
            root.closing = true;
            Sounds.play("auth-ok");
            Logger.info("polkit", `granted: ${root.flow?.actionId ?? ""}`);
            root.succeeded();
            settle.restart();
        }
        function onAuthenticationRequestCancelled(): void {
            Logger.info("polkit", `withdrawn: ${root.flow?.actionId ?? ""}`);
            root.reset();
        }
    }
    // the grant stays on show a moment
    Timer {
        id: settle

        interval: 550
        onTriggered: {
            root.closing = false;
            root.reset();
        }
    }

    // The agent itself, only while it is wanted: made, it registers with
    // polkit for this session; destroyed, it lets go
    property PolkitAgent agent: null
    Component {
        id: agentComp

        PolkitAgent {}
    }
    function arm(): void {
        if (enabled && !agent) {
            agent = agentComp.createObject(root);
            check.restart();
        } else if (!enabled && agent) {
            agent.destroy();
            agent = null;
        }
    }
    onEnabledChanged: arm()
    Component.onCompleted: arm()

    // registration is asynchronous: once it has had time, say if it failed
    Timer {
        id: check

        interval: 4000
        onTriggered: if (root.agent && !root.agent.isRegistered)
            Logger.warn("polkit", "couldn't register as this session's polkit agent: another agent (hyprpolkitagent, polkit-gnome, ...) probably has it. Stop that one, or set polkit.enabled to false")
    }
    onRegisteredChanged: if (registered)
        Logger.info("polkit", "registered as the session's polkit agent")

    IpcHandler {
        target: "polkit"

        // whether the shell is the polkit agent, and what is asking
        function status(): string {
            if (!root.enabled)
                return "off (polkit.enabled)";
            if (!root.registered)
                return "not registered: another agent has this session?";
            const f = root.flow;
            return f ? `asking: ${f.actionId}\n  ${f.message}\n  as ${f.selectedIdentity?.string ?? "?"}${f.supplementaryMessage ? "\n  " + f.supplementaryMessage : ""}` : "registered, idle";
        }
        // refuse what is asking
        function cancel(): string {
            if (!root.flow)
                return "none";
            root.cancel();
            return "cancelled";
        }
    }
}
