// modules/popouts/UpdatePanel.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components
import qs.modules.dashboard

// UPDATES: whether the running NixOS system is behind its flake, and how
// old the flake's inputs are (services/Updates.qml). The status says why a
// rebuild or a restart is pending; the inputs run oldest first, amber past
// half of alarms.flakeDays and red past it. REBUILD and UPDATE INPUTS
// slide a terminal out of the panel's far side (a quarter of the screen
// wide, lines wrapping) and run updates.rebuild or updates.update in it:
// type the sudo password there. The panel stays out and keeps the keyboard
// while it runs; once it has finished, Enter closes the terminal and the
// panel. The plant room (modules/plantroom) has the rest.
Item {
    id: root

    // a terminal window or the plant room is opening, or the rebuild is
    // done with: the popout can go
    signal done
    // the popout should stay, and give the keyboard, while the rebuild runs
    signal pin
    signal lockRequested(bool on)

    // the popout drawer's lock: the key is on the panel inside
    property alias lockable: main.lockable
    property alias locked: main.locked
    readonly property color accent: main.accent

    // from Popouts: the screen's width (the terminal takes a quarter), the
    // bar's side (the terminal leaves by the other), and the plate's rim
    // past the panel, which the terminal's plate tucks under
    property real screenWidth: Tokens.s(1600)
    property bool barRight: false
    property real rim: Math.max(Tokens.s(12), Tokens.border.thickness + Tokens.s(4))

    // the terminal is out (or wanted out)
    property bool termOpen: false
    // what runs in it ("rebuild" or "update") and its script, fixed when
    // it starts
    property string which: ""
    property string script: ""
    // a rebuild or update is running: the popout holds (Popouts.held)
    readonly property bool holding: termOpen && (term.item?.running ?? false)

    // how far the terminal is out past the panel's edge, for Popouts (as
    // the annunciator's report tray)
    property real shown: termOpen ? fold.width : 0
    readonly property rect overhang: Qt.rect(barRight ? -shown : main.width, tray.y, shown, tray.height)

    Behavior on shown {
        Anim {
            duration: Tokens.anim.normal
        }
    }

    implicitWidth: main.implicitWidth
    implicitHeight: main.implicitHeight

    function runHere(what: string): void {
        if (termOpen)
            return;
        const s = Updates.script(what);
        if (!s)
            return;
        which = what;
        script = s;
        termOpen = true;
        Sounds.move("tray-out");
        root.pin();
    }

    function finished(): void {
        Updates.check();
        root.done();
    }

    // the terminal's plate, slid out of the panel's far side
    Item {
        id: tray

        x: root.barRight ? -width : main.width
        y: 0
        width: fold.width
        height: fold.height
        clip: true
        visible: root.shown > 0

        MachinedPlate {
            id: fold

            readonly property real pad: Tokens.s(16)

            // (never past the stop: a rebound would show a gap)
            x: root.barRight ? Math.max(0, width - root.shown) : Math.min(0, root.shown - width)
            edge: root.barRight ? "right" : "left"
            gusset: Tokens.s(10)
            cutStart: Tokens.s(14)
            cutEnd: Tokens.s(8)
            along: Math.max(Tokens.s(200), main.height - gusset * 2)
            out: Math.max(Tokens.s(320), Math.round(root.screenWidth * 0.25)) + root.rim
            accent: main.tone

            Loader {
                id: term

                // the plate's rim side is under the panel's plate
                x: root.barRight ? fold.pad : root.rim + fold.pad
                y: fold.gusset + Tokens.s(12)
                width: fold.width - root.rim - fold.pad * 2
                height: fold.height - fold.gusset * 2 - Tokens.s(24)
                active: root.termOpen

                sourceComponent: TerminalTray {
                    fill: true
                    name: root.which === "update" ? "nix flake update" : "nixos-rebuild"
                    program: "/bin/sh"
                    arguments: ["-c", root.script]
                    focused: hasKeys
                    onPressed: grabKeys()
                    onEnded: root.finished()
                    Component.onCompleted: {
                        start();
                        grabKeys();
                    }
                }
            }
        }
    }

    Panel {
        id: main

        onLockRequested: on => root.lockRequested(on)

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
                    color: main.tone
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
                    color: main.tone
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
                        color: main.ageColour(input.modelData.at)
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
                    onClicked: root.runHere("rebuild")
                }
                Key {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Tokens.s(34)
                    text: "UPDATE INPUTS"
                    enabled: !root.termOpen
                    onClicked: root.runHere("update")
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
                accent: main.tone
                onClicked: {
                    ShellState.plantRoomOpen = true;
                    root.done();
                }
            }
        }
    }
}
