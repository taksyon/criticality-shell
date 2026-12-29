// modules/hardware/PortDeskWizard.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The calibration of a desktop's port map: the parts of the case, the
// ports drawn on them, which port each thing that is plugged in is in, the
// empty ones with a stick carried from port to port behind the machine, and
// a look at the whole before it is saved. Nothing that is needed is asked
// to be unplugged. The steps and what is found are the plugin's
// (DeskCalibration, services/Ports.deskWizard); this asks and shows.
Item {
    id: root

    readonly property var wizard: Ports.deskWizard
    readonly property string step: wizard.step
    readonly property bool away: wizard.listening !== ""

    // the part and the port picked on the drawing, and the kind of port
    // that a press on the drawing puts there
    property string part: ""
    property int chosen: 0
    property string arm: ""
    readonly property var partNow: wizard.modules.find(m => m.id === part) ?? null
    readonly property var portNow: wizard.placed.find(p => p.key === chosen) ?? null
    readonly property var things: wizard.things
    readonly property var thing: things.find(t => t.key === wizard.asking) ?? null
    readonly property var untold: things.filter(t => t.portKey === 0)
    // of those, what may be in one of the ports that are numbered as empty
    readonly property var among: untold.filter(t => t.among)
    readonly property var dead: wizard.placed.filter(p => !p.linked && !["power", "ps2", "serial", "optical"].includes(p.type))
    // what the kernel has on a part that is not drawn on it
    readonly property var owed: wizard.modules.filter(m => !m.absent && (Object.keys(m.knows).length > 0 || m.front > 0))
    // the screen that is asked about, where the compositor has it by the
    // kernel's name
    readonly property var askedScreen: step === "occupied" && thing?.connector ? Quickshell.screens.find(s => s.name === thing.connector) ?? null : null
    function known(m: var): string {
        return Object.entries(m.knows).map(([t, n]) => `${n} ${Ports.typeOf(t).l}`).join(", ");
    }

    onStepChanged: {
        view.contentY = 0;
        part = "";
        arm = "";
        if (step !== "draw")
            chosen = 0;
        // (a socket is small on a whole case: a part at a time is bigger)
        desk.zoom = step === "draw" ? wizard.modules.find(m => m.kind === "board" && !m.absent)?.id ?? "" : "";
    }
    // a port of the map's, picked on the drawing of the ports
    function choose(row: var): void {
        chosen = wizard.placed.find(p => p.label === row.label && p.module === row.module)?.key ?? 0;
        desk.zoom = row.module;
    }

    readonly property var steps: [
        {
            v: "shape",
            l: "1  The case"
        },
        {
            v: "draw",
            l: "2  Its ports"
        },
        {
            v: "occupied",
            l: "3  What is plugged in"
        },
        {
            v: "empty",
            l: "4  The empty ports"
        },
        {
            v: "review",
            l: "5  Save"
        }
    ]
    readonly property var titles: ({
            resume: "Go on where you left off?",
            shape: "Put the parts where they are on your machine",
            draw: "Draw the ports",
            occupied: wizard.tracing === "gone" ? "Which port did it come out of?" : thing ? `Which port is “${thing.name}” in?` : untold.length > 0 ? "The rest can wait" : "Everything that is plugged in has its port",
            empty: "Now the empty ports, from behind the machine",
            review: "Look it over"
        })

    Loader {
        active: root.askedScreen !== null
        sourceComponent: ScreenSign {
            screen: root.askedScreen
            connector: root.thing?.connector ?? ""
        }
    }

    component Said: Txt {
        width: parent.width
        wrapMode: Text.Wrap
        color: Colours.text
        font.pixelSize: Tokens.font.small
    }
    component Named: Column {
        id: named

        property string name

        spacing: Tokens.t(3)

        Txt {
            text: named.name
            label: true
            color: Colours.label
            font.pixelSize: Tokens.font.tiny
        }
    }

    Flickable {
        id: view

        objectName: "deskWizardView"
        anchors.fill: parent
        clip: true
        contentHeight: page.height
        boundsBehavior: Flickable.StopAtBounds

        Coast {
            target: view
        }

        Column {
            id: page

            width: view.width
            spacing: Tokens.t(10)

            PortTabs {
                id: stepper

                width: parent.width
                visible: root.step !== "resume"
                tabs: root.steps
                value: root.step
                onPicked: v => root.wizard.go(v)
            }

            Item {
                id: card

                width: parent.width
                height: ask.height + Tokens.t(22)

                CutBox {
                    anchors.fill: parent
                    tr: Tokens.t(12)
                    color: Colours.plate
                    borderColor: root.wizard.listening === "several" ? Colours.hazard : Colours.ion
                }
                Column {
                    id: ask

                    x: Tokens.t(14)
                    y: Tokens.t(11)
                    width: parent.width - Tokens.t(28)
                    spacing: Tokens.t(8)

                    Txt {
                        objectName: "deskTitle"
                        width: parent.width
                        visible: !root.away
                        text: root.titles[root.step] ?? ""
                        wrapMode: Text.Wrap
                        color: Colours.bright
                        font.pixelSize: Tokens.font.body
                        font.weight: Font.Bold
                    }

                    // ---- resume ----
                    Said {
                        visible: root.step === "resume"
                        text: "An unfinished calibration of this machine was kept. Nothing of it is on the map yet."
                    }

                    // ---- 1: the case ----
                    Said {
                        visible: root.step === "shape"
                        text: "Drag the parts to where they are, as seen from behind. A photo of the back, taken with a phone now, saves going behind it for each question. Nothing has to be unplugged, and nothing is saved until the end. Sockets at the front or on top need a panel of their own: add one here."
                    }
                    Flow {
                        width: parent.width
                        visible: root.step === "shape"
                        spacing: Tokens.t(10)

                        Named {
                            name: "The machine is a"

                            SetCombo {
                                objectName: "wizardView"
                                width: Tokens.t(140)
                                options: Ports.views
                                value: root.wizard.view
                                onPicked: v => root.wizard.setView(v)
                            }
                        }
                        Named {
                            name: "Ports elsewhere"

                            Row {
                                spacing: Tokens.t(6)

                                SetCombo {
                                    id: panelFace

                                    width: Tokens.t(120)
                                    options: Ports.faces
                                    value: "front"
                                    onPicked: v => value = v
                                }
                                SetButton {
                                    glyph: "add"
                                    text: "Add a panel"
                                    onClicked: {
                                        const id = root.wizard.addPanel(panelFace.value);
                                        desk.zoom = "";
                                        desk.face = panelFace.value;
                                        root.part = id;
                                    }
                                }
                            }
                        }
                        Named {
                            name: "Power supply"
                            visible: root.wizard.view === "tower"

                            SetButton {
                                glyph: "swap_vert"
                                text: "At the other end"
                                onClicked: root.wizard.flipSupply()
                            }
                        }
                    }
                    Flow {
                        width: parent.width
                        visible: root.step === "shape"
                        enabled: root.partNow !== null
                        opacity: enabled ? 1 : 0.4
                        spacing: Tokens.t(10)

                        Named {
                            name: "Name of this part"

                            SetField {
                                objectName: "partName"
                                width: Tokens.t(200)
                                maximumLength: 40
                                value: root.partNow?.name ?? ""
                                onPicked: t => root.wizard.nameModule(root.part, t)
                            }
                        }
                        Named {
                            name: !root.partNow ? "Press a part of the drawing" : root.partNow.what || root.partNow.there || "This part"

                            Row {
                                spacing: Tokens.t(6)

                                SetButton {
                                    glyph: "rotate_90_degrees_cw"
                                    text: "Turn"
                                    onClicked: root.wizard.turnModule(root.part)
                                }
                                SetButton {
                                    visible: root.partNow?.kind === "card" && !root.partNow.absent
                                    text: "It is on the motherboard"
                                    tip: "No card in a slot: its ports are among the motherboard's own"
                                    onClicked: root.wizard.toBoard(root.part)
                                }
                                SetButton {
                                    visible: root.partNow?.kind === "panel" || root.partNow?.absent === true
                                    glyph: "delete"
                                    text: "Remove"
                                    tone: Colours.accent
                                    onClicked: root.wizard.removeModule(root.part)
                                }
                            }
                        }
                    }
                    Repeater {
                        model: root.step === "shape" ? root.wizard.onBoard : []

                        Item {
                            id: taken

                            required property var modelData

                            width: ask.width
                            height: Math.max(isCard.height, takenAs.height)

                            Txt {
                                id: takenAs

                                width: parent.width - isCard.width - Tokens.t(10)
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Taken for part of the motherboard: " + taken.modelData.name
                                wrapMode: Text.Wrap
                                color: Colours.label
                                font.pixelSize: Tokens.font.tiny
                            }
                            SetButton {
                                id: isCard

                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: "It is a card"
                                onClicked: root.wizard.toCard(taken.modelData.slot)
                            }
                        }
                    }

                    // ---- 2: its ports ----
                    Said {
                        visible: root.step === "draw"
                        text: root.arm === "" ? "Pick a kind of port here, then press where it is on the part, or press and drag it into place. The box over the drawing at the right goes from part to part." : `Press on the drawing for each ${Ports.typeOf(root.arm).l} port, as many as there are. Press the kind again when they are all there.`
                    }
                    Flow {
                        width: parent.width
                        visible: root.step === "draw"
                        spacing: Tokens.t(6)

                        Repeater {
                            model: Ports.deskTypes

                            ChipKey {
                                id: kind

                                required property var modelData

                                objectName: "kind-" + modelData.v
                                on: root.arm === modelData.v
                                width: Tokens.t(44) + kindWord.implicitWidth
                                height: Tokens.t(30)
                                color: on ? Colours.surface1 : hovered ? Colours.surface0 : Colours.base
                                borderColor: on ? Colours.ion : Colours.edge
                                box.tl: Tokens.t(5)
                                box.br: Tokens.t(5)
                                onClicked: root.arm = on ? "" : modelData.v

                                PortSocket {
                                    x: Tokens.t(20)
                                    y: parent.height / 2
                                    grain: Math.min(Tokens.t(24) / size[0], Tokens.t(17) / size[1])
                                    type: kind.modelData.v
                                    ink: kind.on ? Colours.bright : Colours.label
                                }
                                Txt {
                                    id: kindWord

                                    x: Tokens.t(38)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: kind.modelData.l
                                    color: kind.on ? Colours.bright : Colours.text
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                        }
                    }
                    Repeater {
                        model: root.step === "draw" ? root.owed : []

                        Item {
                            id: more

                            required property var modelData
                            readonly property bool names: Object.keys(modelData.knows).some(t => !["usb-a", "usb-c", "sd"].includes(t))

                            width: ask.width
                            height: Math.max(moreText.height, putIn.visible ? putIn.height : 0)

                            Txt {
                                id: moreText

                                width: parent.width - (putIn.visible ? putIn.width + Tokens.t(10) : 0)
                                anchors.verticalCenter: parent.verticalCenter
                                text: {
                                    const m = more.modelData, said = [];
                                    if (Object.keys(m.knows).length > 0)
                                        said.push(`The kernel has more on “${m.name}” than is drawn: ${root.known(m)}.`);
                                    if (m.knows["usb-a"])
                                        said.push("Some of the USB may be sockets on the board, inside the case.");
                                    if (m.front > 0)
                                        said.push(`${m.front === 1 ? "One sound jack is" : m.front + " sound jacks are"} at the front of the case, which has no panel yet: add one at step 1.`);
                                    return said.join(" ");
                                }
                                wrapMode: Text.Wrap
                                color: Colours.label
                                font.pixelSize: Tokens.font.tiny
                            }
                            SetButton {
                                id: putIn

                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                visible: more.names
                                glyph: "add"
                                text: "Draw the named ones"
                                tip: "Network, sound and screens: drag them into place"
                                onClicked: root.wizard.drawKnown(more.modelData.id)
                            }
                        }
                    }
                    Flow {
                        width: parent.width
                        visible: root.step === "draw"
                        enabled: root.portNow !== null
                        opacity: enabled ? 1 : 0.4
                        spacing: Tokens.t(10)

                        Named {
                            name: "Kind"

                            SetCombo {
                                width: Tokens.t(140)
                                options: Ports.deskTypes
                                value: root.portNow?.type ?? "other"
                                onPicked: v => root.wizard.setPort(root.chosen, v, root.portNow.label)
                            }
                        }
                        Named {
                            name: "Label"

                            SetField {
                                objectName: "portLabel"
                                width: Tokens.t(190)
                                maximumLength: 40
                                value: root.portNow?.label ?? ""
                                onPicked: t => root.wizard.setPort(root.chosen, root.portNow.type, t)
                            }
                        }
                        Named {
                            name: !root.portNow ? "Press a port of the drawing" : root.portNow.linked ? "Linked" + (root.portNow.connected ? ": " + root.portNow.deviceName : "") : Ports.mute(root.portNow.type) ? "It has no live state" : "Not linked yet"

                            Row {
                                spacing: Tokens.t(6)

                                SetButton {
                                    glyph: "rotate_90_degrees_cw"
                                    text: "Turn"
                                    onClicked: root.wizard.turnPort(root.chosen)
                                }
                                SetButton {
                                    glyph: "delete"
                                    text: "Remove"
                                    tone: Colours.accent
                                    onClicked: {
                                        root.wizard.removePort(root.chosen);
                                        root.chosen = 0;
                                    }
                                }
                            }
                        }
                    }

                    // ---- 3: what is plugged in ----
                    Said {
                        visible: root.step === "occupied"
                        text: {
                            const w = root.wizard, t = root.thing;
                            if (w.tracing === "out")
                                return `Unplug “${t?.name ?? "it"}” and see which port it comes out of.` + (t?.warn ? " " + t.warn : "");
                            if (w.tracing === "gone")
                                return "It is out. Put it back into the same port, then press that port on the drawing.";
                            if (w.tracing === "back")
                                return "It is back. Press the port it is in on the drawing.";
                            if (!t)
                                return root.untold.length > 0 ? `${root.untold.length} left for later: they are in the list below, and can be told their ports another day.` : "Go on to the empty ports.";
                            return "Press the port on the drawing. " + (t.traces ? "If you don't know, press UNPLUG IT AND SEE before you touch it: it looks once more whether it may come out." + (t.warn ? " " + t.warn : "") : t.screen ? (root.askedScreen ? `It is the screen with “${t.connector}” at its top now. ` : "") + "A screen is never to be unplugged for this: follow its cable." : `Leave it plugged in, as ${t.why}: follow its cable, or look at your photo.`);
                        }
                    }
                    Flow {
                        width: parent.width
                        visible: root.step === "occupied" && root.thing !== null
                        spacing: Tokens.t(8)

                        SetButton {
                            visible: root.thing?.traces === true && ["", "looking"].includes(root.wizard.tracing)
                            glyph: "eject"
                            text: "Unplug it and see"
                            tip: root.thing?.warn ?? ""
                            onClicked: root.wizard.trace()
                        }
                        SetButton {
                            // (a screen, a cable or a jack is never on a
                            // socket of the board)
                            visible: ["", "looking"].includes(root.wizard.tracing) && !root.thing?.screen && !/^(net|jack)-/.test(root.thing?.key ?? "")
                            glyph: "visibility_off"
                            text: "It is inside the machine"
                            tip: root.thing?.hub ? "A hub on the board: what is plugged into it still counts" : "On a socket of the board, as lights and pumps are: it is left off the map"
                            onClicked: root.wizard.isInside()
                        }
                        SetButton {
                            text: "Later"
                            onClicked: root.wizard.later()
                        }
                    }

                    // ---- 4: the empty ones ----
                    // (somebody behind the machine would find them full)
                    Said {
                        objectName: "deskAmong"
                        visible: root.step === "empty" && !root.away && root.among.length > 0
                        color: Colours.hazard
                        text: {
                            const n = root.among.length, one = n === 1;
                            return `${one ? "One thing that is plugged in has" : n + " things that are plugged in have"} no port told: ${root.among.map(t => t.name).join(", ")}. ${one ? "Its port is" : "Their ports are"} among these numbers, and nothing is to be pulled out for this. Tell ${one ? "it" : "them"} at step 3, or press ${one ? "that port" : "those ports"} on the drawing to leave ${one ? "it" : "them"} out.`;
                        }
                    }
                    SetButton {
                        visible: root.step === "empty" && !root.away && root.among.length > 0
                        glyph: "arrow_back"
                        text: root.among.length === 1 ? "Tell its port first" : "Tell their ports first"
                        onClicked: root.wizard.go("occupied")
                    }
                    Said {
                        visible: root.step === "empty" && !root.away
                        text: root.wizard.sequence.length === 0 ? "No port is left to find." : root.wizard.heard.what ? "Was a port passed over? Drag what was heard to the port it was in: the rest moves with it. Start goes on from there." : "Take a spare USB stick with nothing on it that you need, or a spare dongle, and headphones and a spare network cable if those ports are in the round. All that is plugged in now stays in, so not the dongle of your keyboard or mouse. Press Start and go behind the machine: put it into port 1, wait for the sound, take it out, then port 2, and so on by the numbers on the drawing. No need to look at the screen."
                    }
                    Said {
                        visible: root.step === "empty" && !root.away && root.wizard.sequence.length > 0
                        color: Colours.label
                        text: "A port that has something in it already, or that nothing shows up on: leave it as it is, go back to the one before, take the stick out and in twice within five seconds, and that port is left out." + (Sounds.on ? "" : " The shell's sounds are off, so nothing will be heard behind the machine: turn them on first (Settings, Sounds).")
                    }
                    Flow {
                        width: parent.width
                        visible: root.step === "empty" && !root.away && root.wizard.sequence.length > 0
                        spacing: Tokens.t(8)

                        Repeater {
                            model: [["linked", "Found, go on"], ["already", "Wrong or done before"], ["remind", "Still waiting"], ["skipped", "Next one left out"], ["done", "All done"]]

                            SetButton {
                                required property var modelData

                                glyph: "volume_up"
                                text: modelData[1]
                                onClicked: Ports.cue(modelData[0])
                            }
                        }
                    }
                    // (to be read from the floor behind a desk)
                    Txt {
                        objectName: "deskNext"
                        width: parent.width
                        visible: root.away
                        text: {
                            const w = root.wizard, n = w.sequence[w.next - 1];
                            return w.listening === "several" ? "Take out what you just put in" : w.listening === "settling" ? "Something is in: wait…" : n ? `Now port ${n.number}: ${n.label}` : "Going on…";
                        }
                        wrapMode: Text.Wrap
                        color: root.wizard.listening === "several" ? Colours.hazard : Colours.bright
                        font.pixelSize: Tokens.font.huge
                        font.weight: Font.Bold
                    }
                    Txt {
                        objectName: "deskHeard"
                        width: parent.width
                        visible: root.away || (root.step === "empty" && text !== "")
                        text: {
                            const h = root.wizard.heard, at = `port ${h.number} (${h.label})`;
                            switch (h.what) {
                            case "linked":
                                return `Heard ${h.name} in ${at}`;
                            case "already":
                                return `That is ${at}, which is done already`;
                            case "skipped":
                                return `Left out: ${at}`;
                            case "odd":
                                return `Heard ${h.name}, which goes into none of the ports left`;
                            case "several":
                                return "More than one thing came in at once: put one in at a time";
                            case "done":
                                return "That was the last one";
                            }
                            return root.away ? "Nothing heard yet" : "";
                        }
                        wrapMode: Text.Wrap
                        color: ["already", "odd", "several"].includes(root.wizard.heard.what) ? Colours.hazard : Colours.coolant
                        font.pixelSize: root.away ? Tokens.font.large : Tokens.font.small
                    }

                    // ---- 5: save ----
                    Said {
                        visible: root.step === "review"
                        text: {
                            const n = root.wizard.placed.length;
                            const said = [`${n} ${n === 1 ? "port" : "ports"} drawn` + (root.dead.length > 0 ? `, ${root.dead.length} of them with no live state yet: nothing has been found in them.` : ".")];
                            if (root.untold.length > 0)
                                said.push(`No port told for: ${root.untold.map(t => t.name).join(", ")}.`);
                            return said.join(" ") + " Save it if it looks like your machine; anything can be changed later.";
                        }
                    }
                    Item {
                        width: parent.width
                        height: Math.max(over.height, putAway.height)
                        visible: root.step === "review" && root.wizard.rest.length > 0

                        Said {
                            id: over

                            width: parent.width - putAway.width - Tokens.t(12)
                            anchors.verticalCenter: parent.verticalCenter
                            text: `The kernel has ${root.wizard.rest.length} more with nothing in them and no port drawn: ${root.wizard.rest.join(", ")}. If every port of the case is drawn, they are inside it.`
                            color: Colours.label
                        }
                        SetButton {
                            id: putAway

                            objectName: "hideRest"
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            glyph: "visibility_off"
                            text: "Leave them off the map"
                            onClicked: root.wizard.hideRest()
                        }
                    }
                    Said {
                        visible: root.wizard.error !== ""
                        text: root.wizard.error
                        color: Colours.accent
                    }

                    // ---- the keys ----
                    Flow {
                        width: parent.width
                        spacing: Tokens.t(8)

                        SetButton {
                            visible: root.step === "resume"
                            glyph: "arrow_forward"
                            text: "Go on"
                            onClicked: root.wizard.resume()
                        }
                        SetButton {
                            visible: root.step === "resume"
                            text: "Start over"
                            onClicked: root.wizard.startOver()
                        }
                        SetButton {
                            visible: root.step === "empty" && !root.away && root.wizard.sequence.some(s => !s.linked && !s.passed)
                            glyph: "play_arrow"
                            text: "Start"
                            onClicked: root.wizard.listen()
                        }
                        SetButton {
                            visible: root.away
                            glyph: "stop"
                            text: "Stop"
                            onClicked: root.wizard.stop()
                        }
                        SetButton {
                            visible: root.away && root.wizard.next > 0
                            glyph: "skip_next"
                            text: "Leave this one out"
                            onClicked: root.wizard.skip()
                        }
                        SetButton {
                            visible: !root.away && ["shape", "draw", "occupied", "empty"].includes(root.step)
                            glyph: "arrow_forward"
                            text: "Next"
                            onClicked: root.wizard.go(root.steps[root.steps.findIndex(s => s.v === root.step) + 1].v)
                        }
                        SetButton {
                            visible: root.step === "review"
                            enabled: root.wizard.placed.length > 0
                            glyph: "save"
                            text: "Save"
                            onClicked: root.wizard.save()
                        }
                        SetButton {
                            text: "Cancel"
                            tip: "What you have done so far is kept for the next time; the map stays as it is"
                            tone: Colours.accent
                            onClicked: root.wizard.cancel()
                        }
                    }
                }
            }

            Item {
                id: sheet

                // what was heard beside the numbers it was heard at
                readonly property bool round: root.step === "empty" && !root.away && !!root.wizard.heard.what
                readonly property bool beside: round && width >= Tokens.t(640)

                width: parent.width
                height: Math.max(round ? heard.height : 0, desk.y + desk.height)
                visible: root.step !== "resume"

                PortSequence {
                    id: heard

                    width: sheet.beside ? Math.round(sheet.width * 0.46) : sheet.width
                    visible: sheet.round
                }
                PortDesk {
                    id: desk

                    objectName: "wizardDesk"
                    x: sheet.beside ? heard.width + Tokens.t(14) : 0
                    y: sheet.round && !sheet.beside ? heard.height + Tokens.t(10) : 0
                    width: sheet.width - x
                    height: Math.max(leastHeight, view.height - stepper.height - card.height - Tokens.t(24))
                    view: root.wizard.view
                    modules: root.wizard.modules
                    ports: root.wizard.placed
                    numbers: root.step === "empty"
                    labels: root.step !== "shape" && root.step !== "draw"
                    edits: root.step === "shape" ? "parts" : root.step === "draw" ? "ports" : ""
                    part: root.part
                    chosen: root.portNow?.id ?? ""
                    arm: root.arm
                    adds: (type, module, fx, fy) => root.chosen = root.wizard.addPort(module, type, fx, fy)
                    onPortClicked: p => {
                        if (root.step === "occupied")
                            root.wizard.answer(p.key);
                        else if (root.step !== "empty" && !root.away)
                            root.chosen = p.key;
                        else if (!root.away)
                            root.wizard.leaveOut(p.key);
                    }
                    onPartPicked: id => root.part = id
                    onPortMoved: (key, fx, fy) => root.wizard.movePort(key, fx, fy)
                    onPartMoved: (id, fx, fy) => root.wizard.moveModule(id, fx, fy)
                    onPartSized: (id, w, h) => root.wizard.sizeModule(id, w, h)
                }
            }

            // ---- what is plugged in, and where ----
            Repeater {
                model: root.step === "occupied" ? root.things : []

                PortRow {
                    id: told

                    required property var modelData

                    width: page.width
                    icon: modelData.screen ? "monitor" : modelData.hub ? "device_hub" : modelData.key.startsWith("net-") ? "settings_ethernet" : modelData.key.startsWith("jack-") ? "headphones" : "usb"
                    title: modelData.name
                    doing: modelData.port ? "in " + modelData.port : modelData.key === root.wizard.asking ? "being asked about" : modelData.later ? "later" : "not told yet"
                    live: modelData.port !== ""

                    SetButton {
                        visible: told.modelData.key !== root.wizard.asking
                        text: told.modelData.port ? "Change" : "Tell"
                        onClicked: root.wizard.ask(told.modelData.key)
                    }
                }
            }
            Repeater {
                model: root.step === "occupied" ? root.wizard.inside : []

                PortRow {
                    id: hid

                    required property var modelData

                    width: page.width
                    icon: "visibility_off"
                    title: modelData.name
                    doing: "inside the machine"

                    SetButton {
                        text: "It has a port"
                        onClicked: root.wizard.notInside(hid.modelData.id)
                    }
                }
            }
        }
    }
}
