// modules/popouts/UpdatePanel.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components

// UPDATES: whether the running NixOS system is behind its flake, and how
// old the flake's inputs are (services/Updates.qml). The status says why a
// rebuild or a restart is pending; the inputs run oldest first, amber past
// half of alarms.flakeDays and red past it. REBUILD and UPDATE open a
// terminal on the commands (updates.rebuild, updates.update); the plant
// room (modules/plantroom) has the rest.
Panel {
    id: root

    // a terminal is opening: the popout can go
    signal done

    readonly property color tone: Updates.reboot ? Colours.accent : Updates.pending ? Colours.hazard : Colours.coolant
    readonly property int oldDays: Config.alarms.flakeDays

    function ageColour(at: real): color {
        const days = (Date.now() - at) / 86400000;
        if (oldDays > 0 && days >= oldDays)
            return Colours.accent;
        if (oldDays > 0 && days >= oldDays / 2)
            return Colours.hazard;
        return Colours.text;
    }

    title: "Updates"
    tag: Updates.generation ? "GENERATION " + Updates.generation : "NIXOS"
    accent: tone

    Component.onCompleted: Updates.check()

    ColumnLayout {
        width: Tokens.s(380)
        spacing: Tokens.s(8)

        // ---- the verdict --------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.s(10)

            Icon {
                text: Updates.reboot ? "restart_alt" : Updates.pending ? "system_update_alt" : "check_circle"
                fill: 1
                size: 26
                color: root.tone
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.s(2)

                Txt {
                    text: !Updates.checked ? "CHECKING…" : Updates.pending ? "REBUILD PENDING" : Updates.reboot ? "RESTART PENDING" : "UP TO DATE"
                    label: true
                    color: Colours.bright
                    font.pixelSize: Tokens.font.small
                    font.weight: Font.Bold
                }
                Txt {
                    Layout.fillWidth: true
                    text: (Updates.switched > 0 ? "SWITCHED " + Updates.age(Updates.switched) + " AGO" : "") + (Updates.version ? " · " + Updates.version : "")
                    label: true
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                    elide: Text.ElideRight
                }
            }
        }
        // why
        Repeater {
            model: Updates.reasons

            Txt {
                required property string modelData

                Layout.fillWidth: true
                text: "▸ " + modelData
                label: true
                color: root.tone
                font.pixelSize: Tokens.font.tiny
                wrapMode: Text.Wrap
            }
        }
        // the newest of the changed files
        Display {
            Layout.fillWidth: true
            visible: Updates.changedFiles.length > 0
            padX: Tokens.s(8)
            padY: Tokens.s(5)

            Column {
                width: parent.width

                Repeater {
                    model: Updates.changedFiles

                    Txt {
                        required property string modelData

                        width: parent.width
                        text: modelData
                        color: Colours.displayText
                        font.pixelSize: Tokens.font.tiny
                        elide: Text.ElideLeft
                    }
                }
                Txt {
                    visible: Updates.changed > Updates.changedFiles.length
                    text: "+ " + (Updates.changed - Updates.changedFiles.length) + " MORE"
                    color: Colours.displayLabel
                    font.pixelSize: Tokens.font.tiny
                }
            }
        }

        Divider {
            Layout.fillWidth: true
        }

        // ---- the inputs, oldest first ------------------------------------
        Txt {
            text: "FLAKE INPUTS · " + Updates.flake.replace(/^\/home\/[^/]+/, "~")
            label: true
            color: Colours.label
            font.pixelSize: Tokens.font.tiny
            elide: Text.ElideMiddle
            Layout.fillWidth: true
        }
        Repeater {
            model: Updates.inputs

            Item {
                id: input

                required property var modelData

                Layout.fillWidth: true
                implicitHeight: Math.max(inputName.implicitHeight, source.implicitHeight)

                Txt {
                    id: inputName

                    width: Tokens.s(150)
                    text: input.modelData.name
                    color: Colours.text
                    font.pixelSize: Tokens.font.tiny
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                }
                Txt {
                    id: source

                    x: inputName.width + Tokens.s(6)
                    width: parent.width - x - ageText.width - Tokens.s(10)
                    text: input.modelData.rev + "  " + input.modelData.source
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                    elide: Text.ElideRight
                }
                Txt {
                    id: ageText

                    anchors.right: parent.right
                    text: Updates.age(input.modelData.at)
                    color: root.ageColour(input.modelData.at)
                    font.pixelSize: Tokens.font.tiny
                    font.weight: Font.Bold
                }
            }
        }
        Txt {
            visible: Updates.inputs.length === 0
            text: "NO FLAKE.LOCK THERE"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }

        // ---- the keys ------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.s(4)
            spacing: Tokens.s(6)

            Key {
                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.s(34)
                text: "REBUILD"
                led: true
                lit: Updates.pending
                lamp: Colours.hazard
                onClicked: {
                    Updates.run("rebuild");
                    root.done();
                }
            }
            Key {
                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.s(34)
                text: "UPDATE INPUTS"
                onClicked: {
                    Updates.run("update");
                    root.done();
                }
            }
            Key {
                Layout.preferredWidth: Tokens.s(44)
                Layout.preferredHeight: Tokens.s(34)
                icon: "refresh"
                enabled: !Updates.checking
                onClicked: Updates.check()
            }
        }

        Divider {
            Layout.fillWidth: true
        }
        ListRow {
            Layout.fillWidth: true
            icon: "factory"
            text: "Plant room…"
            detail: "GENERATIONS · INPUTS · GARBAGE"
            accent: root.tone
            onClicked: {
                ShellState.plantRoomOpen = true;
                root.done();
            }
        }
    }
}
