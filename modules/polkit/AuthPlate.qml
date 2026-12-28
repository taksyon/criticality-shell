// modules/polkit/AuthPlate.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.config
import qs.services
import qs.components
import qs.modules.lock

// TWO-KEY AUTHORISATION: the polkit agent's plate (services/Polkit.qml).
// A program asked the system for something that needs a password; it says
// what, and for whom. Key one is the operator (the identity to answer as,
// picked with the arrows where polkit offers more than one), key two the
// passkey, loaded as fuel rods the way the lock's is. Enter authorises,
// Escape (or ABORT) refuses. Whatever polkit's PAM stack says (a finger on
// the reader, a second factor) shows under the field.
PanelWindow {
    id: root

    readonly property var flow: Polkit.flow
    // (a plain array: polkit's list is a QList, which has no indexOf)
    readonly property var identities: {
        const l = flow?.identities;
        const out = [];
        for (let i = 0; i < (l?.length ?? 0); i++)
            out.push(l[i]);
        return out;
    }
    readonly property int identityIndex: Math.max(0, identities.indexOf(flow?.selectedIdentity ?? null))
    readonly property bool visibleReply: !!flow && flow.isResponseRequired && flow.responseVisible

    function stepIdentity(by: int): void {
        const n = identities.length;
        if (!flow || n < 2 || Polkit.busy)
            return;
        flow.selectedIdentity = identities[((identityIndex + by) % n + n) % n];
        Polkit.reset();
    }

    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "criticality-polkit"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    // the room dims while the request stands
    Rectangle {
        anchors.fill: parent
        color: Colours.alpha(Colours.crust, 0.55)
    }
    // (clicks off the plate do nothing: a request is answered or refused)
    MouseArea {
        anchors.fill: parent
        onPressed: keys.forceActiveFocus()
    }

    Item {
        id: keys

        anchors.fill: parent
        focus: true
        Component.onCompleted: forceActiveFocus()

        Keys.onPressed: event => {
            const ctrl = event.modifiers & Qt.ControlModifier;
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                Polkit.submit();
            else if (event.key === Qt.Key_Escape) {
                Sounds.play("dismiss");
                Polkit.cancel();
            } else if (ctrl && (event.key === Qt.Key_U || event.key === Qt.Key_Backspace))
                Polkit.clear();
            else if (event.key === Qt.Key_Backspace)
                Polkit.backspace();
            else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down)
                root.stepIdentity(event.key === Qt.Key_Down ? 1 : -1);
            else if (!ctrl && event.text.length > 0 && /^[^\x00-\x1f\x7f]+$/.test(event.text))
                Polkit.type(event.text);
            else
                return;
            event.accepted = true;
        }
    }

    Item {
        id: card

        anchors.centerIn: parent
        width: body.width + Tokens.s(20) * 2
        height: body.height + Tokens.s(20) * 2

        MouseArea {
            anchors.fill: parent
            onPressed: keys.forceActiveFocus()
        }

        CutBox {
            anchors.fill: parent
            tl: Tokens.s(22)
            br: Tokens.s(22)
            color: Colours.frame
            borderColor: Polkit.fault ? Colours.accent : Colours.edgeStrong
        }
        // hazard tape along the top: this is the system's own door
        HazardStripes {
            x: Tokens.s(26)
            y: 0
            width: parent.width - Tokens.s(52)
            height: Tokens.s(5)
            colour: Polkit.phase === "granted" ? Colours.uranium : Colours.hazard
            opacity: 0.8
        }

        Column {
            id: body

            x: Tokens.s(20)
            y: Tokens.s(20)
            width: passkey.implicitWidth
            spacing: Tokens.s(12)

            PowerOn {
                target: body
            }

            // TWO-KEY AUTHORISATION ............ POLKIT
            Item {
                width: parent.width
                height: Tokens.s(20)

                Rectangle {
                    width: Tokens.s(3)
                    height: parent.height
                    color: Colours.hazard
                }
                Txt {
                    x: Tokens.s(12)
                    anchors.verticalCenter: parent.verticalCenter
                    text: "TWO-KEY AUTHORISATION"
                    color: Colours.text
                    font.pixelSize: Tokens.font.body
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: Polkit.faults > 0 ? Polkit.faults + (Polkit.faults === 1 ? " FAULT" : " FAULTS") : "SYSTEM REQUEST"
                    label: true
                    color: Polkit.faults > 0 ? Colours.accent : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }

            // what is asked, and by what
            Row {
                width: parent.width
                spacing: Tokens.s(14)

                Item {
                    id: appIcon

                    readonly property string path: Quickshell.iconPath(root.flow?.iconName ?? "", true)

                    width: Tokens.s(40)
                    height: Tokens.s(40)

                    IconImage {
                        anchors.fill: parent
                        visible: appIcon.path.length > 0
                        source: appIcon.path
                        // icon-theme lookups off the GUI thread crash
                        asynchronous: false
                    }
                    Icon {
                        anchors.centerIn: parent
                        visible: appIcon.path.length === 0
                        text: "admin_panel_settings"
                        fill: 1
                        size: 34
                        color: Colours.hazard
                    }
                }
                Column {
                    width: parent.width - appIcon.width - parent.spacing
                    spacing: Tokens.s(4)

                    Txt {
                        width: parent.width
                        text: root.flow?.message ?? ""
                        wrapMode: Text.Wrap
                        color: Colours.bright
                        font.pixelSize: Tokens.font.body
                    }
                    Txt {
                        width: parent.width
                        text: root.flow?.actionId ?? ""
                        elide: Text.ElideMiddle
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }

            Divider {
                width: parent.width
            }

            // key one: the operator
            Item {
                width: parent.width
                height: Tokens.s(30)

                Lamp {
                    id: keyOne

                    anchors.verticalCenter: parent.verticalCenter
                    text: "KEY 1"
                    lit: !!root.flow?.selectedIdentity
                    lampColour: Colours.coolant
                }
                Txt {
                    anchors.left: keyOne.right
                    anchors.leftMargin: Tokens.s(12)
                    anchors.right: idKeys.left
                    anchors.rightMargin: Tokens.s(8)
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property var who: root.flow?.selectedIdentity ?? null
                    text: who ? (who.isGroup ? "GROUP  " : "OPERATOR  ") + String(who.displayName || who.string).toUpperCase() + (who.displayName && who.displayName !== who.string ? "  ·  " + who.string : "") : "NO OPERATOR"
                    elide: Text.ElideRight
                    color: Colours.text
                    font.pixelSize: Tokens.font.small
                }
                // more than one may answer: step through them
                Row {
                    id: idKeys

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.s(6)
                    visible: root.identities.length > 1

                    Key {
                        width: Tokens.s(30)
                        height: Tokens.s(26)
                        icon: "expand_less"
                        tip: "The account before"
                        onClicked: root.stepIdentity(-1)
                    }
                    Key {
                        width: Tokens.s(30)
                        height: Tokens.s(26)
                        icon: "expand_more"
                        tip: "The next account"
                        onClicked: root.stepIdentity(1)
                    }
                }
            }

            // key two: the passkey
            Row {
                spacing: Tokens.s(12)

                Lamp {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "KEY 2"
                    lit: Polkit.buffer.length > 0 || Polkit.busy
                    alarm: Polkit.fault
                    lampColour: Polkit.fault ? Colours.accent : Polkit.phase === "granted" ? Colours.uranium : Colours.hazard
                }
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    text: (root.flow?.inputPrompt || "Password").replace(/:\s*$/, "").toUpperCase()
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }
            Passkey {
                id: passkey

                auth: Polkit
                // a reply that isn't secret is shown as typed, below
                visible: !root.visibleReply
            }
            // a reply PAM wants seen (a one-time code, a username)
            Rectangle {
                visible: root.visibleReply
                width: passkey.implicitWidth
                height: passkey.implicitHeight
                color: Colours.crust
                border.color: Colours.edgeStrong
                border.width: 1

                Txt {
                    x: Tokens.s(20)
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x * 2
                    text: Polkit.buffer + "▌"
                    elide: Text.ElideLeft
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large
                }
            }

            // what PAM says: a fingerprint, a fault
            Txt {
                width: parent.width
                visible: text.length > 0
                text: (Polkit.phase === "rejected" ? "PASSKEY REJECTED" + (root.flow?.supplementaryMessage ? " · " : "") : "") + (root.flow?.supplementaryMessage ?? "").toUpperCase()
                wrapMode: Text.Wrap
                label: true
                color: Polkit.fault || root.flow?.supplementaryIsError ? Colours.accent : Polkit.scanning ? Colours.coolant : Colours.label
                font.pixelSize: Tokens.font.tiny
            }

            Row {
                anchors.right: parent.right
                spacing: Tokens.s(8)

                Key {
                    width: Tokens.s(120)
                    height: Tokens.s(34)
                    text: "ABORT"
                    onClicked: Polkit.cancel()
                }
                Key {
                    width: Tokens.s(150)
                    height: Tokens.s(34)
                    text: Polkit.phase === "granted" ? "GRANTED" : Polkit.phase === "checking" ? "VERIFYING" : "AUTHORISE"
                    led: true
                    lit: Polkit.buffer.length > 0 || Polkit.busy
                    lamp: Polkit.phase === "granted" ? Colours.uranium : Colours.hazard
                    enabled: !Polkit.busy
                    onClicked: {
                        Polkit.submit();
                        keys.forceActiveFocus();
                    }
                }
            }
            Txt {
                text: "↵ AUTHORISE   ESC ABORT" + (root.identities.length > 1 ? "   ↑↓ OPERATOR" : "")
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
        }
    }
}
