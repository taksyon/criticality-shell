// modules/assistant/HeadMenu.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The header's more key's plate: the header's other keys (focus mode,
// on a code tab, and the key to the assistant's other place), a small
// plate of keys dropped from it, as the reply menu is a plate of keys
// by the words. From the box, Up and Down (Tab) go from key to key,
// Enter or Space presses the one ringed, and Escape, the more key
// again or a press anywhere else put it up: never the plate or the
// window.
Item {
    id: headMenu

    required property PaneState pane
    required property Item header

    // the keys on show, top to bottom, and the one the keyboard is on
    readonly property var keys: [focusKey, popKey].filter(k => k.visible)
    property int current: 0

    function keyPressed(event: var): bool {
        if (!visible || (event.modifiers & Qt.ControlModifier))
            return false;
        const n = keys.length;
        switch (event.key) {
        case Qt.Key_Up:
        case Qt.Key_Backtab:
            current = (current + n - 1) % n;
            break;
        case Qt.Key_Down:
        case Qt.Key_Tab:
            current = (current + 1) % n;
            break;
        case Qt.Key_Return:
        case Qt.Key_Enter:
        case Qt.Key_Space:
            if (keys[current])
                keys[current].clicked();
            break;
        case Qt.Key_Escape:
            headMenu.pane.headOpen = false;
            break;
        default:
            return false;
        }
        return true;
    }

    anchors.fill: parent
    visible: headMenu.pane.headOpen && headMenu.pane.shown
    z: 20
    onVisibleChanged: current = 0
    onKeysChanged: current = Math.min(current, Math.max(0, keys.length - 1))

    // a press anywhere but on the plate puts it up
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: {
            headMenu.pane.headOpen = false;
            headMenu.pane.engage();
        }
        onWheel: wheel => wheel.accepted = true
    }
    Plate {
        id: headPlate

        objectName: "headMenu"
        x: Math.max(0, parent.width - width)
        y: headMenu.header.height + Tokens.s(6)
        width: headCol.width + Tokens.s(12)
        height: headCol.height + Tokens.s(14)
        color: Colours.plateRaised
        accent: Colours.peach
        cut: Tokens.s(4)

        // (its own presses stop here)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }
        // the key the keyboard is on
        Rectangle {
            readonly property Item on: headMenu.keys[headMenu.current] ?? null

            objectName: "headMenuRing"
            visible: on !== null
            x: headCol.x - Tokens.s(3)
            y: headCol.y + (on?.y ?? 0) - Tokens.s(3)
            width: headCol.width + Tokens.s(6)
            height: (on?.height ?? 0) + Tokens.s(6)
            color: "transparent"
            border.width: 1
            border.color: Colours.alpha(Colours.peach, 0.7)
        }
        Column {
            id: headCol

            readonly property real wide: Math.max(focusKey.visible ? focusKey.implicitWidth : 0, popKey.implicitWidth)

            x: Tokens.s(6)
            y: Tokens.s(8)
            width: wide
            spacing: Tokens.s(6)

            // focus mode (assistant.focus): a stretch of tool calls
            // as one summary row; a code tab's key only, as only a
            // code tab runs tools. Kept in shell.json, as the
            // setting is.
            Key {
                id: focusKey

                objectName: "focusKey"
                visible: headMenu.pane.talk.tools
                width: headCol.wide
                height: Tokens.s(30)
                cut: Tokens.s(4)
                strong: true
                icon: "summarize"
                iconSize: 15
                text: "FOCUS MODE"
                fontSize: Tokens.font.tiny
                latch: true
                lit: Config.assistant.focus
                lamp: Colours.uranium
                onHoveredChanged: if (hovered)
                    headMenu.current = headMenu.keys.indexOf(focusKey)
                onClicked: {
                    const on = !Config.assistant.focus;
                    // (at once; the file's change follows and says the same)
                    Config.assistant.focus = on;
                    const why = ShellJson.put("assistant.focus", on);
                    if (why)
                        Toasts.show("Focus mode not saved", why, "error", "error", -1);
                    headMenu.pane.headOpen = false;
                    headMenu.pane.engage();
                }

                SetTip {
                    want: focusKey.hovered && !focusKey.pressed
                    text: Config.assistant.focus ? "Focus mode: every tool call again" : "Focus mode: a summary row for each stretch of tool calls"
                }
            }
            // to its other place: off the plate into a window of its
            // own, or out of the window back onto the plate
            Key {
                id: popKey

                objectName: "popKey"
                width: headCol.wide
                height: Tokens.s(30)
                cut: Tokens.s(4)
                strong: true
                // (the plate's side of the screen: the left with the bar on the right)
                icon: !headMenu.pane.windowed ? "open_in_new" : Config.bar.side === "right" ? "dock_to_left" : "dock_to_right"
                iconSize: 15
                text: headMenu.pane.windowed ? "ONTO THE PLATE" : "INTO A WINDOW"
                fontSize: Tokens.font.tiny
                onHoveredChanged: if (hovered)
                    headMenu.current = headMenu.keys.indexOf(popKey)
                onClicked: {
                    headMenu.pane.headOpen = false;
                    headMenu.pane.popRequested();
                }

                SetTip {
                    want: popKey.hovered && !popKey.pressed
                    text: headMenu.pane.windowed ? "Back onto the plate out of the frame" : "Out into a window of its own"
                }
            }
        }
    }
}
