// modules/popouts/UpdatePanel.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components

// UPDATES: whether the running NixOS system is behind its flake, and how
// old the flake's inputs are (services/Updates.qml). The status says why a
// rebuild or a restart is pending, in a readout that keeps its height
// whatever a check finds, so nothing on the panel moves under the pointer; the inputs run oldest first, amber past
// half of alarms.flakeDays and red past it. REBUILD and UPDATE INPUTS
// slide a terminal out of the panel's far side (`columns` letters wide, or as wide as the screen leaves it; longer
// lines wrap) and run updates.rebuild or updates.update in it:
// type the sudo password there. The terminal is the popout drawer's
// (Popouts' `run`), lent to the panel while it is out: the panel goes as
// any other does (a click elsewhere, Escape, another panel) while the
// command runs, the command goes on, and the panel shows it again when it
// comes back (a hover's leaves the keyboard where it is: a press on the
// screen keeps the panel and gives it the keys). It is on the screen it
// started on; the panel on another says so. Once it has finished, Enter
// closes the terminal and the panel. EDIT opens the flake file
// (updates.flakeFile) in the default editor. The plant room (modules/plantroom)
// has the rest.
Item {
    id: root

    // the plant room is opening: the popout can go
    signal done
    // REBUILD or UPDATE INPUTS: run the script in the drawer's terminal
    // (named so on its strip), and keep the popout, with the keyboard
    signal runRequested(string name, string script)
    signal lockRequested(bool on)

    // the popout drawer's lock: the key is on the panel inside
    property alias lockable: main.lockable
    property alias locked: main.locked
    readonly property color accent: main.accent

    // from Popouts: the screen's width (the terminal takes a quarter where
    // nothing says how much room there is), the bar's side (the terminal
    // leaves by the other), the plate's rim past the panel, which the
    // terminal's plate tucks under, and how far past the drawer's edge the
    // screen leaves room on that side (0: not said)
    property real screenWidth: Tokens.s(1600)
    property bool barRight: false
    property real rim: Math.max(Tokens.s(12), Tokens.border.thickness + Tokens.s(4))
    property real room: 0

    // How wide the terminal is: a line of a rebuild as nix writes them (a
    // store path being built or fetched, with the words round it) is about
    // some 110 letters; the terminal is 80 wide, as terminals are, so the
    // longer ones wrap and the plate does not lie across the screen.
    // Narrower where the screen has no room for it, never less than the
    // least.
    readonly property int columns: 80
    readonly property real least: Tokens.s(320)
    readonly property real termWidth: {
        const wanted = Math.ceil(columns * cell.advanceWidth) + Tokens.s(16) + fold.pad * 2;
        const most = room > 0 ? Math.max(least, Math.floor(room)) : Math.max(least, Math.round(screenWidth * 0.25));
        return Math.min(wanted, most);
    }

    // a letter of the terminal's screen (TerminalTray's face and size)
    TextMetrics {
        id: cell

        font.family: Tokens.font.fixed
        font.pixelSize: Math.max(6, Math.round(Config.terminal.fontSize * Tokens.font.scale))
        text: "M"
    }

    // from Popouts: the run's terminal, null while there is none; it is
    // put in `termSlot` while the panel is out
    property Item session: null
    readonly property alias termSlot: slot
    // the terminal is out
    readonly property bool termOpen: !!session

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
        // (one run at a time, on any screen)
        if (termOpen || Updates.panelRun)
            return;
        const s = Updates.script(what);
        if (!s)
            return;
        Sounds.move("tray-out");
        root.runRequested(what === "update" ? "nix flake update" : "nixos-rebuild", s);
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
            out: root.termWidth + root.rim
            accent: main.tone

            // where the run's terminal goes (Popouts puts it in)
            Item {
                id: slot

                // the plate's rim side is under the panel's plate
                x: root.barRight ? fold.pad : root.rim + fold.pad
                y: fold.gusset + Tokens.s(12)
                width: fold.width - root.rim - fold.pad * 2
                height: fold.height - fold.gusset * 2 - Tokens.s(24)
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
            // why, and what changed: the files, the newest first, and under
            // a submodule its commits since the switch by their titles. A
            // readout of a set number of lines, so the panel keeps its
            // size (and everything on it its place) when a check comes
            // back with something else: more than that scrolls.
            Display {
                id: why

                readonly property int rows: 6
                readonly property var lines: {
                    const out = Updates.reasons.map(r => ({
                                text: "▸ " + r,
                                why: true
                            }));
                    let listed = 0;
                    for (const f of Updates.changedFiles) {
                        listed++;
                        const c = Updates.commitsOf(f);
                        if (!c) {
                            out.push({
                                text: f
                            });
                            continue;
                        }
                        out.push({
                            text: c.repo + " · " + c.count + (c.count === 1 ? " COMMIT" : " COMMITS"),
                            head: true
                        });
                        for (const t of c.titles)
                            out.push({
                                text: t.text,
                                commit: true,
                                merge: t.merge
                            });
                        if (c.count > c.titles.length)
                            out.push({
                                text: "+ " + (c.count - c.titles.length) + " EARLIER",
                                commit: true,
                                more: true
                            });
                    }
                    // (the last line says how many more files there are)
                    if (Updates.changed > listed)
                        out.push({
                            text: "+ " + (Updates.changed - listed) + " MORE",
                            more: true
                        });
                    return out;
                }

                Layout.fillWidth: true
                padX: Tokens.s(8)
                padY: Tokens.s(5)

                Item {
                    width: parent.width
                    implicitHeight: line.implicitHeight * why.rows

                    // (one line's height)
                    Txt {
                        id: line

                        visible: false
                        text: "X"
                        font.pixelSize: Tokens.font.tiny
                    }
                    Txt {
                        anchors.centerIn: parent
                        visible: why.lines.length === 0
                        text: !Updates.checked ? "CHECKING…" : "NOTHING CHANGED SINCE THE SWITCH"
                        color: Colours.displayLabel
                        font.pixelSize: Tokens.font.tiny
                    }
                    Flickable {
                        id: whyView

                        objectName: "updateWhy"
                        anchors.fill: parent
                        contentHeight: whyList.height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        Column {
                            id: whyList

                            // (room for the mark at the far edge)
                            width: whyView.width - Tokens.s(6)

                            Repeater {
                                model: why.lines

                                Txt {
                                    required property var modelData

                                    width: parent.width
                                    // a commit's title sits in under its repository
                                    leftPadding: modelData.commit ? Tokens.s(10) : 0
                                    text: modelData.text
                                    textFormat: Text.PlainText
                                    color: modelData.why ? Colours.lit(main.tone) : modelData.more ? Colours.displayLabel : modelData.merge ? Colours.displayCoolant : Colours.displayText
                                    font.pixelSize: Tokens.font.tiny
                                    font.weight: modelData.head ? Font.Bold : Font.Normal
                                    // (a path keeps its end, a title its start, a
                                    // repository's line both: its path and how many)
                                    elide: modelData.head ? Text.ElideMiddle : modelData.why || modelData.more || modelData.commit ? Text.ElideRight : Text.ElideLeft
                                }
                            }
                        }

                        Coast {
                            target: whyView
                        }
                    }
                    // how far down the list the readout is, while there is
                    // more of it than shows
                    Rectangle {
                        visible: whyView.contentHeight > whyView.height + 1
                        x: parent.width - width
                        y: (whyView.height - height) * whyView.contentY / Math.max(1, whyView.contentHeight - whyView.height)
                        width: Tokens.s(2)
                        height: Math.max(Tokens.s(8), whyView.height * whyView.height / Math.max(1, whyView.contentHeight))
                        color: Colours.displayLabel
                        opacity: 0.7
                    }
                }
            }

            Divider {
                Layout.fillWidth: true
            }

            // ---- the inputs, oldest first ------------------------------------
            Txt {
                text: "FLAKE INPUTS · " + Format.tilde(Updates.flake)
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
                    enabled: !Updates.panelRun
                    lit: Updates.pending
                    lamp: Colours.hazard
                    onClicked: root.runHere("rebuild")
                }
                Key {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Tokens.s(34)
                    text: "UPDATE INPUTS"
                    enabled: !Updates.panelRun
                    onClicked: root.runHere("update")
                }
                Key {
                    objectName: "updateEdit"
                    Layout.preferredHeight: Tokens.s(34)
                    text: "EDIT"
                    onClicked: {
                        Updates.edit();
                        root.done();
                    }
                }
                Key {
                    Layout.preferredWidth: Tokens.s(44)
                    Layout.preferredHeight: Tokens.s(34)
                    icon: "refresh"
                    tip: "Look for updates now"
                    enabled: !Updates.checking
                    onClicked: Updates.check()
                }
            }
            // the run is on another screen's panel (the terminal is that
            // drawer's): there to type in it, or to see it end
            Txt {
                Layout.fillWidth: true
                visible: Updates.panelRun && !root.termOpen
                text: "RUNNING ON " + (Updates.panelRunScreen || "ANOTHER SCREEN").toUpperCase() + " · OPEN THIS PANEL THERE"
                label: true
                color: Colours.hazard
                font.pixelSize: Tokens.font.tiny
                elide: Text.ElideRight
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
                    ShellApps.find("plant").open();
                    root.done();
                }
            }
        }
    }
}
