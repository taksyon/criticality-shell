// modules/hardware/PortWizard.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The calibration of the port map, a step at a time: everything out,
// something into any port, where that port is, out again, the next, and a
// look at the whole before it is saved. The steps and what is found are the
// plugin's (PortCalibration, services/Ports.wizard); this asks and shows.
Item {
    id: root

    readonly property var wizard: Ports.wizard
    readonly property string step: wizard.step
    readonly property var found: wizard.found
    readonly property bool asksMerge: step === "place" && wizard.mergeWith >= 0

    // what is being placed, as it stands in the form
    property string side: ""
    property real position: 0.5
    property string type: "other"
    // (a label nobody typed follows the type and the side)
    property string typed: ""
    readonly property string label: typed || wizard.suggestLabel(type, side)

    // (each step is met once: a second half coming in while one is placed
    // must not undo what was put in)
    onStepChanged: enter()
    Component.onCompleted: enter()
    function enter(): void {
        view.contentY = 0;
        if (step !== "place")
            return;
        // (from the wizard itself: the binding above may not have been told yet)
        const f = wizard.found;
        side = f.side;
        position = f.position;
        type = f.type || "other";
        typed = f.label;
        from.text = "";
        whole.text = "";
    }
    // the distances, once both make sense
    function measure(): void {
        const d = parseFloat(from.text.replace(",", ".")), all = parseFloat(whole.text.replace(",", "."));
        if (side !== "" && isFinite(d) && isFinite(all) && all > 0 && d >= 0 && d <= all)
            position = d / all;
    }

    readonly property var titles: ({
            start: Ports.map.battery ? "Unplug everything" : "Is this a laptop?",
            plug: "Plug a device into any port you haven't done yet",
            settle: "Something came in: one moment",
            several: "More than one device came in",
            known: "This port is placed already",
            place: "Where is this port?",
            unplug: "Unplug it again",
            review: "Look it over"
        })

    Flickable {
        id: view

        objectName: "wizardView"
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
            spacing: Tokens.t(12)

            Item {
                id: card

                width: parent.width
                height: ask.height + Tokens.t(24)

                CutBox {
                    anchors.fill: parent
                    tr: Tokens.t(12)
                    color: Colours.plate
                    borderColor: root.step === "several" ? Colours.hazard : Colours.ion
                }
                Column {
                    id: ask

                    x: Tokens.t(14)
                    y: Tokens.t(12)
                    width: parent.width - Tokens.t(28)
                    spacing: Tokens.t(9)

                    Item {
                        width: parent.width
                        height: Math.max(title.height, count.height)

                        Txt {
                            id: title

                            objectName: "wizardTitle"
                            width: parent.width - count.width - Tokens.t(10)
                            text: root.wizard.single ? "Where is this port?" : root.titles[root.step] ?? ""
                            wrapMode: Text.Wrap
                            color: Colours.bright
                            font.pixelSize: Tokens.font.body
                            font.weight: Font.Bold
                        }
                        Txt {
                            id: count

                            anchors.right: parent.right
                            visible: !root.wizard.single && root.step !== "start"
                            text: root.wizard.expected > 0 ? `${root.wizard.done} of ${root.wizard.expected} ports` : root.wizard.done === 1 ? "1 port done" : root.wizard.done + " ports done"
                            label: true
                            color: Colours.ion
                            font.pixelSize: Tokens.font.tiny
                        }
                    }

                    // ---- what to do ----
                    Txt {
                        width: parent.width
                        visible: text !== ""
                        text: {
                            const f = root.found, w = root.wizard;
                            const what = f.name + (f.speed ? ", " + f.speed : "");
                            switch (root.step) {
                            case "start":
                                // (a desktop's case can be called a laptop's,
                                // by its firmware or by hand)
                                if (!Ports.map.battery)
                                    return "Leave everything plugged in for now: no battery can be seen, so without its cables this machine would go off, or lose its screen, keyboard and mouse. If it is no laptop, press Cancel and pick Tower or Small box over the map. If it is one, leave its charger in, take out the rest and go on.";
                                return w.stillPlugged.length > 0 ? "Take out every cable and device, the charger and headphones too. Still plugged in: " + w.stillPlugged.join(", ") + ". If one of these is built into the laptop, go on: it will be taken as part of it." : "Nothing is plugged in any more. Go on.";
                            case "plug":
                                return w.stuck ? "Nothing has come in for a while. Try another device from the list, or another cable: one made only for charging carries no data. A port that nothing shows up on can be placed by hand." : "Take them in any order. Nothing is saved until the end.";
                            case "settle":
                                return "Leave it in while the rest of it is found.";
                            case "several":
                                return "Which port is which can't be told that way. Unplug them all, then plug in one at a time.";
                            case "known":
                                return `Detected: ${what}. That is “${f.label}” (${Ports.spot(f.side, f.position).toLowerCase()}).` + (f.added ? " Its other half was found with this device, and is added to it." : "");
                            case "place":
                                if (root.asksMerge)
                                    return `“${w.placed[w.mergeWith]?.label ?? ""}” is at that spot already. Is this the same port? A port can show up as two, one for USB 2 devices and one for USB 3.`;
                                return (f.name ? `Detected: ${what}. ` : f.manual ? "Nothing is plugged in for this one, so it will be shown without a live state. " : "") + (f.source === "firmware" ? "The firmware says it is where the mark is: that is often wrong. Is it right?" : f.source === "shipped" ? "The shell's layout for this model has it where the mark is. Is it right?" : "Press on the edge of the drawing where the port is, or drag the mark along it.") + (f.hint && !f.side ? ` (The sound card's setup says ${f.hint}.)` : "");
                            case "unplug":
                                return "Then go on to the next port.";
                            case "review":
                                return w.placed.length === 0 ? "No port has been placed." : "Save this if it looks like your laptop. Any port can be done again.";
                            }
                            return "";
                        }
                        wrapMode: Text.Wrap
                        color: Colours.text
                        font.pixelSize: Tokens.font.small
                    }
                    PortTries {
                        width: parent.width
                        visible: root.step === "start" || root.step === "plug"
                    }

                    // ---- the form ----
                    Flow {
                        width: parent.width
                        visible: root.step === "place" && !root.asksMerge
                        spacing: Tokens.t(10)

                        component Named: Column {
                            property string name

                            spacing: Tokens.t(3)

                            Txt {
                                text: parent.name
                                label: true
                                color: Colours.label
                                font.pixelSize: Tokens.font.tiny
                            }
                        }
                        Named {
                            name: "Kind"

                            SetCombo {
                                width: Tokens.t(130)
                                options: Ports.types
                                value: root.type
                                onPicked: v => root.type = v
                            }
                        }
                        Named {
                            name: "Label"

                            SetField {
                                width: Tokens.t(180)
                                maximumLength: 40
                                value: root.label
                                onPicked: t => root.typed = t.trim()
                            }
                        }
                        Named {
                            name: root.side === "back" || root.side === "front" ? "From the left, mm" : "From the hinge, mm"

                            SetField {
                                id: from

                                objectName: "fromHinge"
                                width: Tokens.t(130)
                                scratch: true
                                hint: "optional"
                                onTextEdited: root.measure()
                            }
                        }
                        Named {
                            name: "Whole side, mm"

                            SetField {
                                id: whole

                                objectName: "wholeSide"
                                width: Tokens.t(130)
                                scratch: true
                                hint: "optional"
                                onTextEdited: root.measure()
                            }
                        }
                    }
                    Txt {
                        visible: root.step === "place" && !root.asksMerge
                        text: root.side === "" ? "No place marked yet" : Ports.spot(root.side, root.position)
                        color: root.side === "" ? Colours.hazard : Colours.ion
                        font.pixelSize: Tokens.font.small
                    }
                    Txt {
                        width: parent.width
                        visible: root.wizard.error !== ""
                        text: root.wizard.error
                        wrapMode: Text.Wrap
                        color: Colours.accent
                        font.pixelSize: Tokens.font.small
                    }

                    // ---- the keys ----
                    Flow {
                        width: parent.width
                        spacing: Tokens.t(8)

                        SetButton {
                            visible: root.step === "start"
                            text: root.wizard.stillPlugged.length > 0 ? "Go on anyway" : "Everything is out"
                            tone: root.wizard.stillPlugged.length > 0 ? Colours.hazard : Colours.coolant
                            glyph: "arrow_forward"
                            onClicked: root.wizard.next()
                        }
                        SetButton {
                            visible: root.step === "place" && !root.asksMerge
                            enabled: root.side !== ""
                            glyph: "check"
                            text: root.found.source && root.side === root.found.side && root.position === root.found.position ? "Looks right" : "It is here"
                            // (a click on a key takes a field's text in only
                            // as the field is left, which a press does first)
                            onClicked: root.wizard.place(root.type, root.label, root.side, root.position)
                        }
                        SetButton {
                            visible: root.asksMerge
                            glyph: "check"
                            text: "The same port"
                            onClicked: root.wizard.merge()
                        }
                        SetButton {
                            visible: root.asksMerge
                            text: "Another port"
                            onClicked: root.wizard.separate()
                        }
                        SetButton {
                            visible: root.step === "known"
                            glyph: "check"
                            text: "Leave it"
                            onClicked: root.wizard.skip()
                        }
                        SetButton {
                            visible: root.step === "known"
                            text: "Place it anew"
                            onClicked: root.wizard.replace()
                        }
                        SetButton {
                            visible: root.step === "place" && !root.wizard.single && !root.asksMerge
                            text: "Skip it"
                            onClicked: root.wizard.skip()
                        }
                        SetButton {
                            visible: root.step === "plug"
                            text: "Place this port manually"
                            tone: root.wizard.stuck ? Colours.hazard : Colours.coolant
                            onClicked: root.wizard.manual()
                        }
                        SetButton {
                            visible: root.step === "plug" || root.step === "unplug"
                            enabled: root.wizard.placed.length > 0
                            glyph: "flag"
                            text: "Finish"
                            onClicked: root.wizard.finish()
                        }
                        SetButton {
                            visible: root.step === "review"
                            enabled: root.wizard.placed.length > 0
                            glyph: "save"
                            text: "Save"
                            onClicked: root.wizard.save()
                        }
                        SetButton {
                            visible: root.step === "review"
                            text: "More ports"
                            onClicked: root.wizard.more()
                        }
                        SetButton {
                            text: "Cancel"
                            tone: Colours.accent
                            onClicked: root.wizard.cancel()
                        }
                    }
                }
            }

            PortDiagram {
                objectName: "wizardDiagram"
                width: parent.width
                height: Math.max(leastHeight, root.step === "review" ? Math.min(Tokens.t(400), view.height * 0.6) : view.height - card.height - Tokens.t(16))
                visible: root.step !== "start"
                ports: root.wizard.placed
                placing: root.step === "place" && !root.asksMerge
                markSide: root.side
                markPosition: root.position
                onMarked: (side, position) => {
                    root.side = side;
                    root.position = position;
                    from.text = "";
                }
            }

            // ---- the table, at the end ----
            Repeater {
                model: root.step === "review" ? root.wizard.placed : []

                PortRow {
                    id: row

                    required property var modelData
                    required property int index

                    width: page.width
                    icon: Ports.typeOf(modelData.type).icon
                    title: modelData.label
                    doing: Ports.typeOf(modelData.type).l + ", " + Ports.spot(modelData.side, modelData.position).toLowerCase()
                    note: !modelData.mapped ? "Placed by hand: no live state." : Ports.lacks(modelData)

                    SetButton {
                        text: "Redo"
                        onClicked: root.wizard.redo(row.index)
                    }
                    SetToolButton {
                        glyph: "delete"
                        tip: "Take this port off the map"
                        onClicked: root.wizard.remove(row.index)
                    }
                }
            }
        }
    }
}
