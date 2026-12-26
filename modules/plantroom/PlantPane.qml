// modules/plantroom/PlantPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// THE PLANT ROOM: the NixOS system behind the update lamp, in a window
// (services/NixStore.qml, services/Updates.qml).
//   - GENERATIONS down the left, newest first, the running one and the one
//     booted marked. Pick one for what changed against the running system
//     (nix store diff-closures), SWITCH TO it, or DELETE it (pressed twice).
//   - FLAKE INPUTS, oldest first, each with an UPDATE key of its own.
//   - WASTE DISPOSAL: the store's size, a SURVEY of what garbage collection
//     would free, COLLECT and PURGE (old generations, then the garbage).
// Whatever needs root runs in a terminal (updates.*), where sudo asks; the
// window reads everything again once that terminal closes.
//   crit-shell ipc call plant-room toggle | open | close
Item {
    id: win

    // Escape with nothing of the pane's own left to back out of. No
    // window acts on it: Escape does not shut a window.
    signal dismissed

    Component.onCompleted: {
        NixStore.watching = true;
        Updates.check();
    }
    Component.onDestruction: NixStore.watching = false

    // the generation picked; 0 none (the newest that isn't running, once read)
    property int picked: 0
    // DELETE pressed once, for this generation
    property int deleteArmed: 0
    readonly property var pickedGen: NixStore.generations.find(g => g.gen === picked) ?? null

    // what comes back with the window after a restart (AppWindow.shows):
    // the generation picked, once they are read
    property int wanted: 0
    function leaves(): var {
        return {
            picked: wanted || picked
        };
    }
    function takes(c: var): void {
        wanted = Number(c.picked) || 0;
        repick();
    }
    function repick(): void {
        if (wanted === 0 || NixStore.generations.length === 0)
            return;
        if (NixStore.generations.some(g => g.gen === wanted))
            pick(wanted);
        wanted = 0;
    }

    function pick(gen: int): void {
        picked = gen;
        deleteArmed = 0;
        const cur = NixStore.current;
        if (cur && gen !== cur.gen)
            NixStore.compare(Math.min(gen, cur.gen), Math.max(gen, cur.gen));
        else if (cur) {
            // the running one: what it changed from the one before it
            const before = NixStore.generations.find(g => g.gen < gen);
            if (before)
                NixStore.compare(before.gen, gen);
        }
    }
    Connections {
        target: NixStore

        function onGenerationsChanged(): void {
            win.repick();
            if (!NixStore.generations.some(g => g.gen === win.picked) && NixStore.generations.length > 0)
                win.pick(NixStore.current?.gen ?? NixStore.generations[0].gen);
        }
    }

    function when(ms: real): string {
        const d = new Date(ms);
        const pad = n => (n < 10 ? "0" : "") + n;
        return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
    }
    function ageColour(at: real): color {
        const days = (Date.now() - at) / 86400000;
        const old = Config.alarms.flakeDays;
        if (old > 0 && days >= old)
            return Colours.accent;
        if (old > 0 && days >= old / 2)
            return Colours.hazard;
        return Colours.text;
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: win.dismissed()
        Keys.onPressed: event => {
            const gens = NixStore.generations;
            const i = gens.findIndex(g => g.gen === win.picked);
            if (event.key === Qt.Key_Down && i < gens.length - 1)
                win.pick(gens[i + 1].gen);
            else if (event.key === Qt.Key_Up && i > 0)
                win.pick(gens[i - 1].gen);
            else
                return;
            genList.positionViewAtIndex(gens.findIndex(g => g.gen === win.picked), ListView.Contain);
            event.accepted = true;
        }

        // ---- header ------------------------------------------------------
        Item {
            id: header

            x: Tokens.t(20)
            y: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            height: Tokens.t(44)

            Rectangle {
                width: Tokens.t(4)
                height: parent.height
                color: Updates.reboot ? Colours.accent : Updates.pending ? Colours.hazard : Colours.coolant
            }
            Column {
                x: Tokens.t(14)
                anchors.verticalCenter: parent.verticalCenter
                // (short of the keys: at the least width the line ran
                // under them)
                width: parent.width - x - headerKeys.width - Tokens.t(12)
                spacing: Tokens.t(3)

                Txt {
                    text: "PLANT ROOM"
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    text: [Updates.generation ? "GENERATION " + Updates.generation : "", Updates.version ? "NIXOS " + Updates.version : "", !Updates.checked ? "CHECKING…" : Updates.pending ? "REBUILD PENDING" : Updates.reboot ? "RESTART PENDING" : "UP TO DATE", NixStore.generations.length + " GENERATIONS ON FILE"].filter(s => !!s).join("  ·  ")
                    width: parent.width
                    elide: Text.ElideRight
                    label: true
                    color: Updates.pending || Updates.reboot ? Colours.hazard : Colours.coolant
                    font.pixelSize: Tokens.font.tiny
                }
            }
            Row {
                id: headerKeys

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(8)

                SetButton {
                    text: "REBUILD"
                    glyph: "construction"
                    tone: Colours.hazard
                    onClicked: Updates.run("rebuild")
                }
                SetButton {
                    text: "UPDATE INPUTS"
                    glyph: "system_update_alt"
                    onClicked: Updates.run("update")
                }
                SetButton {
                    glyph: "refresh"
                    text: "READ AGAIN"
                    enabled: !NixStore.loading
                    onClicked: {
                        Updates.check();
                        NixStore.load();
                        NixStore.measure();
                    }
                }
            }
        }

        // ---- generations -------------------------------------------------
        Item {
            id: left

            x: Tokens.t(20)
            y: header.y + header.height + Tokens.t(16)
            width: Math.round((parent.width - Tokens.t(60)) * 0.42)
            height: parent.height - y - Tokens.t(20)

            Txt {
                id: genTitle

                text: "GENERATIONS  ·  " + NixStore.generations.length + (NixStore.loading ? "  ·  READING…" : "")
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }

            ListView {
                id: genList

                y: genTitle.height + Tokens.t(8)
                width: parent.width
                height: parent.height - y
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: NixStore.generations
                spacing: Tokens.t(3)
                T.ScrollBar.vertical: SetScrollBar {}

                delegate: Item {
                    id: g

                    required property var modelData
                    readonly property bool chosen: win.picked === modelData.gen

                    width: genList.width - Tokens.t(12)
                    height: Tokens.t(40)

                    CutBox {
                        anchors.fill: parent
                        tr: Tokens.t(6)
                        color: g.chosen ? Colours.surface0 : genMouse.containsMouse ? Colours.plate : Colours.base
                        borderColor: g.chosen ? Colours.coolant : Colours.edge
                    }
                    Rectangle {
                        width: Tokens.t(3)
                        height: parent.height
                        color: g.modelData.current ? Colours.coolant : g.modelData.booted ? Colours.hazard : "transparent"
                    }
                    Txt {
                        id: genNo

                        x: Tokens.t(12)
                        anchors.verticalCenter: parent.verticalCenter
                        width: Tokens.t(52)
                        text: g.modelData.gen
                        color: g.modelData.current ? Colours.coolant : Colours.bright
                        font.pixelSize: Tokens.font.body
                        font.weight: Font.Bold
                    }
                    Column {
                        anchors.left: genNo.right
                        anchors.right: marks.left
                        anchors.rightMargin: Tokens.t(8)
                        anchors.verticalCenter: parent.verticalCenter

                        Txt {
                            width: parent.width
                            text: win.when(g.modelData.at) + "  ·  " + Updates.age(g.modelData.at) + " AGO"
                            elide: Text.ElideRight
                            color: Colours.text
                            font.pixelSize: Tokens.font.small
                        }
                        Txt {
                            width: parent.width
                            text: "NIXOS " + g.modelData.version + (g.modelData.kernel ? "  ·  LINUX " + g.modelData.kernel : "")
                            elide: Text.ElideRight
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    Row {
                        id: marks

                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.t(10)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.t(6)

                        Txt {
                            visible: g.modelData.current
                            text: "RUNNING"
                            label: true
                            color: Colours.coolant
                            font.pixelSize: Tokens.font.tiny
                        }
                        Txt {
                            visible: g.modelData.booted
                            text: "BOOTED"
                            label: true
                            color: Colours.hazard
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    MouseArea {
                        id: genMouse

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Sounds.play("tick");
                            win.pick(g.modelData.gen);
                        }
                    }
                }

                Coast {
                    target: genList
                }
            }
        }

        // ---- the right: the pick, the inputs, the waste ------------------
        Item {
            id: right

            x: left.x + left.width + Tokens.t(20)
            y: left.y
            width: parent.width - x - Tokens.t(20)
            height: left.height

            // the generation picked
            SetGroup {
                id: genBox

                width: parent.width
                height: Math.round(parent.height * 0.5) - Tokens.t(6)
                title: win.pickedGen ? "GENERATION " + win.pickedGen.gen + (win.pickedGen.current ? "  ·  RUNNING" : "") : "GENERATION"
                tone: win.pickedGen?.current ? Colours.coolant : Colours.label

                Item {
                    width: genBox.availableWidth
                    height: genBox.availableHeight

                    Row {
                        id: genKeys

                        anchors.right: parent.right
                        spacing: Tokens.t(8)

                        SetButton {
                            text: "SWITCH TO"
                            glyph: "swap_horiz"
                            tone: Colours.hazard
                            enabled: !!win.pickedGen && !win.pickedGen.current
                            tip: "Make it the system's again and switch to it, in a terminal (updates.switchGeneration)"
                            onClicked: NixStore.switchTo(win.picked)
                        }
                        SetButton {
                            text: win.deleteArmed === win.picked ? "DELETE: SURE?" : "DELETE"
                            glyph: "delete"
                            tone: Colours.accent
                            enabled: !!win.pickedGen && !win.pickedGen.current
                            onClicked: {
                                if (win.deleteArmed === win.picked) {
                                    NixStore.remove(win.picked);
                                    win.deleteArmed = 0;
                                } else {
                                    win.deleteArmed = win.picked;
                                }
                            }
                        }
                    }
                    Txt {
                        id: diffTitle

                        anchors.verticalCenter: genKeys.verticalCenter
                        width: parent.width - genKeys.width - Tokens.t(10)
                        text: NixStore.diffing ? "COMPARING…" : NixStore.diffFrom > 0 ? "CHANGES  " + NixStore.diffFrom + " → " + NixStore.diffTo + "  ·  " + NixStore.diff.length : "PICK A GENERATION"
                        elide: Text.ElideRight
                        label: true
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                    }

                    ListView {
                        id: diffList

                        y: genKeys.height + Tokens.t(8)
                        width: parent.width
                        height: parent.height - y
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: NixStore.diff
                        T.ScrollBar.vertical: SetScrollBar {}

                        delegate: Item {
                            id: d

                            required property var modelData

                            width: diffList.width - Tokens.t(12)
                            height: Tokens.t(20)

                            Txt {
                                id: dName

                                width: Math.round(parent.width * 0.36)
                                anchors.verticalCenter: parent.verticalCenter
                                text: d.modelData.name
                                elide: Text.ElideRight
                                color: Colours.text
                                font.pixelSize: Tokens.font.small
                            }
                            Txt {
                                x: dName.width + Tokens.t(8)
                                width: parent.width - x - dSize.width - Tokens.t(8)
                                anchors.verticalCenter: parent.verticalCenter
                                text: d.modelData.change
                                elide: Text.ElideMiddle
                                color: d.modelData.change.includes("∅ →") ? Colours.uranium : d.modelData.change.includes("→ ∅") ? Colours.accent : Colours.coolant
                                font.pixelSize: Tokens.font.small
                            }
                            Txt {
                                id: dSize

                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: d.modelData.size
                                color: d.modelData.grew ? Colours.hazard : Colours.uranium
                                font.pixelSize: Tokens.font.tiny
                            }
                        }

                        Coast {
                            target: diffList
                        }
                    }
                    Txt {
                        anchors.centerIn: diffList
                        visible: !NixStore.diffing && NixStore.diffFrom > 0 && NixStore.diff.length === 0
                        text: "THE SAME PACKAGES"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }

            // the flake's inputs
            SetGroup {
                id: inputBox

                y: genBox.height + Tokens.t(12)
                width: Math.round((parent.width - Tokens.t(12)) * 0.58)
                height: parent.height - y
                title: "FLAKE INPUTS  ·  " + Updates.flake.replace(/^\/home\/[^/]+/, "~")
                tone: Colours.label

                ListView {
                    id: inputList

                    width: inputBox.availableWidth
                    height: inputBox.availableHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: Updates.inputs
                    spacing: Tokens.t(2)
                    T.ScrollBar.vertical: SetScrollBar {}

                    delegate: Item {
                        id: inp

                        required property var modelData

                        width: inputList.width - Tokens.t(12)
                        height: Tokens.t(30)

                        Column {
                            width: parent.width - upd.width - ageText.width - Tokens.t(16)
                            anchors.verticalCenter: parent.verticalCenter

                            Txt {
                                width: parent.width
                                text: inp.modelData.name
                                elide: Text.ElideRight
                                color: Colours.text
                                font.pixelSize: Tokens.font.small
                                font.weight: Font.Bold
                            }
                            Txt {
                                width: parent.width
                                text: inp.modelData.rev + "  " + inp.modelData.source
                                elide: Text.ElideRight
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                            }
                        }
                        Txt {
                            id: ageText

                            anchors.right: upd.left
                            anchors.rightMargin: Tokens.t(8)
                            anchors.verticalCenter: parent.verticalCenter
                            text: Updates.age(inp.modelData.at)
                            color: win.ageColour(inp.modelData.at)
                            font.pixelSize: Tokens.font.tiny
                            font.weight: Font.Bold
                        }
                        SetButton {
                            id: upd

                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            implicitHeight: Tokens.t(22)
                            text: "UPDATE"
                            tip: "nix flake update " + inp.modelData.name
                            onClicked: NixStore.updateInput(inp.modelData.name)
                        }
                    }

                    Coast {
                        target: inputList
                    }
                }
            }

            // waste disposal
            SetGroup {
                id: wasteBox

                x: inputBox.width + Tokens.t(12)
                y: inputBox.y
                width: parent.width - x
                height: inputBox.height
                title: "WASTE DISPOSAL"
                tone: Colours.hazard

                // (it scrolls: in a short window its keys would hang
                // out of the box)
                Flickable {
                    id: wasteView

                    objectName: "wasteView"
                    width: wasteBox.availableWidth
                    height: wasteBox.availableHeight
                    clip: true
                    contentHeight: wasteColumn.height
                    boundsBehavior: Flickable.StopAtBounds

                    Coast {
                        target: wasteView
                    }

                    Column {
                        id: wasteColumn

                        width: wasteView.width
                        spacing: Tokens.t(8)

                        Txt {
                            width: parent.width
                            text: "STORE  " + NixStore.paths.toLocaleString() + " PATHS"
                            label: true
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                        RodBar {
                            width: parent.width
                            height: Tokens.t(8)
                            cells: 30
                            value: NixStore.fsSize > 0 ? NixStore.fsUsed / NixStore.fsSize : 0
                            colour: Colours.coolant
                            overFrom: 0.85
                        }
                        Txt {
                            width: parent.width
                            text: NixStore.size(NixStore.fsUsed) + " USED  ·  " + NixStore.size(NixStore.fsFree) + " FREE"
                            wrapMode: Text.Wrap
                            color: Colours.text
                            font.pixelSize: Tokens.font.small
                        }
                        Txt {
                            width: parent.width
                            text: NixStore.surveying ? "SURVEYING THE STORE… (A MINUTE OR TWO)" : NixStore.deadPaths < 0 ? "NOT SURVEYED" : NixStore.deadPaths.toLocaleString() + " DEAD PATHS  ·  " + NixStore.size(NixStore.deadBytes) + " TO FREE"
                            wrapMode: Text.Wrap
                            label: true
                            color: NixStore.surveying ? Colours.coolant : NixStore.deadBytes > 0 ? Colours.hazard : Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                        Flow {
                            width: parent.width
                            spacing: Tokens.t(6)

                            SetButton {
                                text: "SURVEY"
                                glyph: "search"
                                enabled: !NixStore.surveying
                                tip: "What garbage collection would free (walks every root: slow)"
                                onClicked: NixStore.survey()
                            }
                            SetButton {
                                text: "COLLECT"
                                glyph: "delete_sweep"
                                tone: Colours.hazard
                                tip: "Delete what nothing holds (updates.collect)"
                                onClicked: NixStore.collect()
                            }
                            SetButton {
                                text: "PURGE > " + Config.updates.keepDays + "D"
                                glyph: "local_fire_department"
                                tone: Colours.accent
                                tip: "Delete the generations older than " + Config.updates.keepDays + " days, then the garbage (updates.purge)"
                                onClicked: NixStore.purge()
                            }
                        }
                    }
                }
            }
        }
    }
}
