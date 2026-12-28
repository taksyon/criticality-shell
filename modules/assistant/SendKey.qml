// modules/assistant/SendKey.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// The key that sends what is typed to Claude; while a reply is coming it
// stops it, unless there is something typed: that is sent on, to wait its
// turn (Assistant: queue).
Key {
    id: sendKey

    required property PaneState pane
    readonly property bool filled: (sendKey.pane.entry?.text ?? "").trim() !== "" || sendKey.pane.talk.attachments.length > 0
    // (after the reply, while agents work on in the background, it stops
    // them)
    readonly property bool stops: (sendKey.pane.talk.busy || sendKey.pane.talk.lingering) && !sendKey.filled

    objectName: "sendKey"
    strong: true
    icon: sendKey.stops ? "stop" : "arrow_upward"
    tip: sendKey.stops ? "Stop (Ctrl+C)" : "Send (Enter)"
    iconSize: 22
    lit: sendKey.stops
    lamp: Colours.accent
    enabled: sendKey.stops || (sendKey.pane.ready && sendKey.filled)
    onClicked: {
        if (sendKey.stops)
            sendKey.pane.stopAsked(false);
        else
            sendKey.pane.send();
        sendKey.pane.engage();
    }
}
