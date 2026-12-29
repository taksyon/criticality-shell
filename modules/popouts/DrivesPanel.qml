// modules/popouts/DrivesPanel.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components

// CASK HANDLING: the removable drives (services/Drives.qml). A plate per
// drive, with its volumes under it: label, filesystem, size, and where it
// is mounted with how full; a key to mount or unmount each, one to open it
// in the file manager, and EJECT, which unmounts (and locks) all of it and
// powers the drive off, so it can be pulled. With something in the way of
// that (files not saved, a program using it), what it is and the keys to
// answer with come out under the drive. An encrypted volume asks for
// its passphrase in a field under it; unlocked, it is mounted.
Panel {
    id: root

    // typing a passphrase: keep the popout, and give it the keyboard
    signal pin

    // the volume whose passphrase is being asked for, by device
    property string asking: ""

    title: "Cask Handling"
    tag: Drives.drives.length === 0 ? "NO CASKS" : Drives.drives.length + (Drives.drives.length === 1 ? " CASK" : " CASKS") + " · " + Drives.mounted + " MOUNTED"
    accent: Colours.coolant

    Component.onCompleted: Drives.watching = true
    Component.onDestruction: Drives.watching = false

    ColumnLayout {
        width: Tokens.s(400)
        spacing: Tokens.s(10)

        Txt {
            visible: Drives.drives.length === 0
            Layout.fillWidth: true
            text: "NO REMOVABLE DRIVES IN THE BAY"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.small
        }

        Repeater {
            model: Drives.drives

            ColumnLayout {
                id: drive

                required property var modelData
                required property int index
                // on its way out (services/DriveOut)
                readonly property var way: Drives.outs[modelData.path] ?? null
                readonly property string doing: {
                    if (!way || way.asks)
                        return "WAITING";
                    // (under this it is over before it is read)
                    if (way.stage === "writing" && way.left > 16000000)
                        return "WRITING, UP TO " + Drives.size(way.left) + " LEFT";
                    return {
                        saving: "SAVING…",
                        closing: "CLOSING WHAT USES IT…",
                        writing: "WRITING…"
                    }[way.stage] ?? (way.power ? "EJECTING…" : "UNMOUNTING…");
                }
                readonly property bool working: !!Drives.busy[modelData.path] || modelData.volumes.some(v => !!Drives.busy[v.device])

                Layout.fillWidth: true
                spacing: Tokens.s(6)

                Divider {
                    Layout.fillWidth: true
                    visible: drive.index > 0
                }

                // the drive: what it is, and EJECT
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.s(10)

                    Icon {
                        text: drive.modelData.bus === "usb" ? "usb" : drive.modelData.bus === "sdio" || /card|sd|mmc/i.test(drive.modelData.model) ? "sd_card" : "hard_drive"
                        fill: 1
                        size: 24
                        color: drive.modelData.volumes.some(v => v.mountPoints.length > 0) ? Colours.coolant : Colours.label
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        Txt {
                            Layout.fillWidth: true
                            text: Drives.name(drive.modelData)
                            elide: Text.ElideRight
                            color: Colours.bright
                            font.pixelSize: Tokens.font.body
                            font.weight: Font.Bold
                        }
                        Txt {
                            Layout.fillWidth: true
                            text: [Drives.size(drive.modelData.size), drive.modelData.bus.toUpperCase(), drive.way ? drive.doing : drive.working ? "WORKING…" : ""].filter(s => !!s).join("  ·  ")
                            label: true
                            color: drive.working ? Colours.hazard : Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    Key {
                        Layout.preferredWidth: Tokens.s(84)
                        Layout.preferredHeight: Tokens.s(30)
                        text: "EJECT"
                        icon: "eject"
                        iconSize: 16
                        led: true
                        lamp: Colours.hazard
                        lit: drive.working
                        enabled: !drive.working
                        onClicked: Drives.eject(drive.modelData)
                    }
                }

                // on its way out, and something is in the way: what, and what
                // to do about it
                ColumnLayout {
                    id: question

                    objectName: "driveQuestion"
                    Layout.fillWidth: true
                    Layout.leftMargin: Tokens.s(12)
                    visible: drive.way?.asks ?? false
                    spacing: Tokens.s(6)

                    Txt {
                        Layout.fillWidth: true
                        text: drive.way?.heading ?? ""
                        label: true
                        wrapMode: Text.Wrap
                        color: Colours.hazard
                        font.pixelSize: Tokens.font.small
                    }
                    Repeater {
                        // (the first few: it may be a whole workspace)
                        model: question.visible ? drive.way.lines.slice(0, 5) : []

                        Txt {
                            required property var modelData

                            Layout.fillWidth: true
                            text: modelData.name + (modelData.does ? " " + modelData.does : "")
                            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            color: Colours.text
                            font.pixelSize: Tokens.font.small
                        }
                    }
                    Txt {
                        visible: question.visible && drive.way.lines.length > 5
                        text: "and " + ((drive.way?.lines.length ?? 0) - 5) + " more"
                        color: Colours.label
                        font.pixelSize: Tokens.font.small
                    }
                    Txt {
                        Layout.fillWidth: true
                        text: drive.way?.note ?? ""
                        wrapMode: Text.Wrap
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.s(8)

                        Key {
                            objectName: "driveYes"
                            Layout.fillWidth: true
                            Layout.preferredHeight: Tokens.s(30)
                            visible: (drive.way?.answer ?? "") !== ""
                            fontSize: Tokens.font.tiny
                            text: drive.way?.answer ?? ""
                            led: true
                            ledLit: true
                            lamp: drive.way?.stage === "unsaved" ? Colours.coolant : Colours.hazard
                            onClicked: drive.way.yes()
                        }
                        Key {
                            objectName: "driveCancel"
                            Layout.preferredWidth: Tokens.s(92)
                            Layout.preferredHeight: Tokens.s(30)
                            fontSize: Tokens.font.tiny
                            text: "CANCEL"
                            onClicked: drive.way.cancel()
                        }
                    }
                }

                // its volumes
                Repeater {
                    model: drive.modelData.volumes

                    ColumnLayout {
                        id: vol

                        required property var modelData
                        readonly property var v: modelData
                        readonly property bool isMounted: v.mountPoints.length > 0
                        readonly property string busy: Drives.busy[v.device] ?? ""
                        readonly property bool asked: root.asking === v.device

                        Layout.fillWidth: true
                        Layout.leftMargin: Tokens.s(12)
                        spacing: Tokens.s(4)

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.s(8)

                            Icon {
                                text: vol.v.encrypted ? (vol.v.unlocked ? "lock_open" : "lock") : "folder"
                                size: 16
                                color: vol.isMounted ? Colours.coolant : Colours.engraving
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                Txt {
                                    Layout.fillWidth: true
                                    text: Drives.volumeName(vol.v) + "  " + [vol.v.fsType, Drives.size(vol.v.size), vol.v.readOnly ? "READ ONLY" : ""].filter(s => !!s).join(" · ").toUpperCase()
                                    elide: Text.ElideRight
                                    color: Colours.text
                                    font.pixelSize: Tokens.font.small
                                }
                                Txt {
                                    Layout.fillWidth: true
                                    text: vol.busy && drive.way ? drive.doing : vol.busy ? vol.busy.toUpperCase() + "ING…" : vol.isMounted ? vol.v.mountPoints[0] : vol.v.encrypted && !vol.v.unlocked ? "LOCKED" : "NOT MOUNTED"
                                    elide: Text.ElideMiddle
                                    label: !vol.isMounted || !!vol.busy
                                    color: vol.busy ? Colours.hazard : vol.isMounted ? Colours.coolant : Colours.engraving
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                            // open it in the file manager
                            Key {
                                visible: vol.isMounted
                                Layout.preferredWidth: Tokens.s(30)
                                Layout.preferredHeight: Tokens.s(26)
                                icon: "folder_open"
                                tip: "Open it in the file manager"
                                iconSize: 15
                                onClicked: Drives.open(vol.v.mountPoints[0])
                            }
                            Key {
                                Layout.preferredWidth: Tokens.s(92)
                                Layout.preferredHeight: Tokens.s(26)
                                fontSize: Tokens.font.tiny
                                text: vol.v.encrypted && !vol.v.unlocked ? "UNLOCK" : vol.isMounted ? "UNMOUNT" : vol.v.encrypted && !vol.v.mountable ? "LOCK" : "MOUNT"
                                led: true
                                lamp: Colours.coolant
                                lit: vol.isMounted
                                enabled: !vol.busy
                                onClicked: {
                                    const v = vol.v;
                                    if (v.encrypted && !v.unlocked) {
                                        root.asking = vol.asked ? "" : v.device;
                                        if (root.asking)
                                            root.pin();
                                    } else if (vol.isMounted) {
                                        Drives.unmount(v);
                                    } else if (v.encrypted && !v.mountable) {
                                        Drives.lock(v);
                                    } else {
                                        Drives.mount(v, false);
                                    }
                                }
                            }
                        }
                        // how full
                        RodBar {
                            Layout.fillWidth: true
                            Layout.leftMargin: Tokens.s(24)
                            Layout.preferredHeight: Tokens.s(6)
                            visible: vol.isMounted && vol.v.total > 0
                            cells: 40
                            value: vol.v.total > 0 ? vol.v.used / vol.v.total : 0
                            colour: Colours.coolant
                            overFrom: 0.9
                        }
                        Txt {
                            Layout.leftMargin: Tokens.s(24)
                            visible: vol.isMounted && vol.v.total > 0
                            text: Drives.size(vol.v.total - vol.v.used) + " FREE OF " + Drives.size(vol.v.total)
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                        // an unmounted, unlocked volume can be locked again
                        Txt {
                            Layout.leftMargin: Tokens.s(24)
                            visible: vol.v.unlocked && !vol.isMounted && vol.v.mountable && !vol.busy
                            text: "LOCK IT AGAIN"
                            label: true
                            color: lockMouse.containsMouse ? Colours.text : Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                            font.underline: lockMouse.containsMouse

                            MouseArea {
                                id: lockMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play("key-down", 0.7);
                                    Drives.lock(vol.v);
                                }
                            }
                        }

                        // the passphrase, for a locked one
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Tokens.s(24)
                            visible: vol.asked
                            spacing: Tokens.s(6)

                            onVisibleChanged: {
                                phrase.text = "";
                                if (visible)
                                    phrase.forceActiveFocus();
                            }

                            Display {
                                id: field

                                Layout.fillWidth: true
                                Layout.preferredHeight: Tokens.s(30)
                                padY: 0
                                field: phrase

                                Item {
                                    width: field.width - field.padX * 2
                                    height: Tokens.s(30)

                                    TextInput {
                                        id: phrase

                                        Keys.forwardTo: [phraseMenu]

                                        TextScroll {}
                                        FieldMenu {
                                            id: phraseMenu
                                        }

                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        echoMode: TextInput.Password
                                        passwordCharacter: "•"
                                        color: Colours.displayText
                                        font.family: Tokens.font.mono
                                        font.pixelSize: Tokens.font.body
                                        clip: true
                                        onAccepted: go()
                                        Keys.onEscapePressed: root.asking = ""

                                        function go(): void {
                                            if (text.length === 0)
                                                return;
                                            Drives.unlock(vol.v, text);
                                            text = "";
                                            root.asking = "";
                                        }

                                        Txt {
                                            visible: phrase.text.length === 0
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "PASSPHRASE"
                                            color: Colours.displayLabel
                                            font.pixelSize: Tokens.font.tiny
                                            font.letterSpacing: Tokens.font.tracking
                                        }
                                    }
                                }
                            }
                            Key {
                                Layout.preferredWidth: Tokens.s(30)
                                Layout.preferredHeight: Tokens.s(30)
                                icon: "arrow_forward"
                                tip: "Unlock"
                                iconSize: 16
                                lit: phrase.text.length > 0
                                lamp: Colours.coolant
                                onClicked: phrase.go()
                            }
                        }
                    }
                }
            }
        }
    }
}
