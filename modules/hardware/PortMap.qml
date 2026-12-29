// modules/hardware/PortMap.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// THE PORT MAP, the penetrations' first page: a laptop with a line to each
// of its ports, and what is plugged into each (services/Ports).
//   - What is known of where they are, and CALIBRATE, which goes round them
//     with you (PortWizard).
//   - The laptop (PortDiagram). Point at a port or its label for its
//     details; press it to keep them up and place that port alone.
//   - Below it the ports whose place nothing gives, and what the kernel has
//     that can't be told to be a port.
// A desktop has its case drawn instead (PortDesk), a calibration of its own
// (PortDeskWizard) and a note for each card that came or went.
Item {
    id: root

    readonly property var map: Ports.map
    readonly property var nowhere: map.ports.filter(p => p.side === "")
    // every port on the drawing is where the user put it
    readonly property bool confirmed: map.calibrated && !map.ports.some(p => p.side !== "" && !p.calibrated)
    property string chosen: ""
    readonly property var detail: map.ports.find(p => p.id === ((map.laptop ? diagram.hot : desk.hot) || chosen)) ?? null
    // a desktop's cards that are not as they were
    readonly property var changed: map.modules.filter(m => m.state !== "")
    readonly property var exported: map.modules.filter(m => m.exports)

    PortWizard {
        id: wizard

        anchors.fill: parent
        visible: Ports.wizard.step !== "idle"
    }
    Loader {
        id: deskWizard

        anchors.fill: parent
        active: Ports.deskWizard.step !== "idle"
        sourceComponent: PortDeskWizard {}
    }

    Flickable {
        id: view

        objectName: "portMap"
        anchors.fill: parent
        visible: !Ports.calibrating
        clip: true
        contentHeight: page.height
        boundsBehavior: Flickable.StopAtBounds

        Coast {
            target: view
        }

        Column {
            id: page

            width: view.width
            spacing: Tokens.t(8)

            // ---- what is known, and the way to know it ----
            Item {
                id: head

                width: parent.width
                height: Math.max(said.height, keys.height)
                visible: root.map.reads > 0

                Column {
                    id: said

                    width: parent.width - keys.width - Tokens.t(12)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.t(3)

                    Txt {
                        width: parent.width
                        text: root.map.machine
                        elide: Text.ElideRight
                        color: Colours.bright
                        font.pixelSize: Tokens.font.body
                        font.weight: Font.Bold
                    }
                    Txt {
                        objectName: "portsKnown"
                        width: parent.width
                        text: root.confirmed ? "Port positions confirmed by you" : root.map.calibrated ? "Some port positions not confirmed (≈)" : root.map.ports.some(p => p.positionSource === "firmware") ? "Port positions not confirmed: approximate, reported by firmware. Calibrate if they look wrong." : "Port positions not confirmed"
                        wrapMode: Text.Wrap
                        color: root.confirmed ? Colours.coolant : Colours.hazard
                        font.pixelSize: Tokens.font.small
                    }
                }
                Row {
                    id: keys

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.t(8)

                    // (nothing to ask of a machine whose firmware says it is a
                    // laptop)
                    SetCombo {
                        objectName: "drawnAs"
                        visible: !root.map.viewSure
                        anchors.verticalCenter: parent.verticalCenter
                        width: Tokens.t(120)
                        options: Ports.views
                        value: root.map.view
                        onPicked: v => {
                            const wrong = root.map.chooseView(v);
                            if (wrong)
                                Toasts.show("The view stays as it is", wrong, "cable", "error", -1);
                        }
                    }
                    SetButton {
                        visible: root.map.laptop && root.map.calibrated
                        glyph: "download"
                        text: "Export layout"
                        tip: "A file for others who have this model"
                        onClicked: FilePicker.ask({
                            caller: "ports",
                            owner: root,
                            mode: "save",
                            title: "Export the port layout",
                            name: root.map.exportName(),
                            ending: "json"
                        }, answer => {
                            if (!answer.ok)
                                return;
                            const wrong = root.map.exportLayout(answer.path);
                            Toasts.show(wrong ? "Layout not exported" : "Layout exported", wrong || answer.path, "cable", wrong ? "error" : "ok", -1);
                        })
                    }
                    SetButton {
                        visible: root.map.calibrated
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Recalibrate"
                        onClicked: Ports.calibrate()
                    }
                    Key {
                        visible: !root.map.calibrated
                        strong: true
                        led: true
                        lit: true
                        lamp: Colours.hazard
                        icon: "adjust"
                        text: "Calibrate"
                        onClicked: Ports.calibrate()
                    }
                }
            }
            Txt {
                width: parent.width
                visible: text !== ""
                text: root.map.layoutError ? root.map.layoutError + " Calibrate to make a new one." : ""
                wrapMode: Text.Wrap
                color: Colours.hazard
                font.pixelSize: Tokens.font.small
            }

            // ---- the laptop ----
            PortDiagram {
                id: diagram

                objectName: "portDiagram"
                width: parent.width
                // (some room for the lists under it, when there are any)
                height: Math.max(leastHeight, Math.min(view.height - head.height - about.height - Tokens.t(24), root.nowhere.length + root.map.unresolved.length > 0 ? view.height * 0.6 : view.height))
                visible: root.map.reads > 0 && root.map.laptop
                ports: root.map.laptop ? root.map.ports : []
                chosen: root.chosen
                onClicked: id => root.chosen = root.chosen === id ? "" : id

                Txt {
                    x: diagram.body.x
                    width: diagram.body.width
                    y: diagram.body.y + diagram.body.height * 0.77 - height / 2
                    visible: diagram.shown.length === 0
                    text: "No port has a place yet"
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: Colours.hazard
                    font.pixelSize: Tokens.font.small
                    font.weight: Font.Bold
                }
            }

            // ---- or the desktop ----
            Repeater {
                model: root.changed

                PortRow {
                    required property var modelData

                    width: page.width
                    icon: "warning"
                    title: modelData.name
                    doing: modelData.state === "new" ? "new here" : modelData.state === "gone" ? "no longer in the machine" : "another is in its place"
                    note: modelData.state === "new" ? "Its ports have no place yet: Recalibrate, and draw them on it." : modelData.kind === "card" ? "Its ports are off the map and their places are kept, for when it is back." + (modelData.there ? ` In its slot now: ${modelData.there}.` : "") : `This layout was made on another board than ${modelData.there}: Recalibrate.`
                }
            }
            PortDesk {
                id: desk

                objectName: "portDesk"
                width: parent.width
                // (some room for the list under it, while it is all there is)
                height: Math.max(leastHeight, root.map.ports.some(p => p.side !== "") ? view.height - head.height - about.height - Tokens.t(24) : view.height * 0.6)
                visible: root.map.reads > 0 && !root.map.laptop
                modules: root.map.laptop ? [] : root.map.modules
                ports: root.map.laptop ? [] : root.map.ports
                chosen: root.chosen
                onPortClicked: p => root.chosen = root.chosen === p.id ? "" : p.id
            }

            // ---- the one pointed at ----
            Item {
                id: about

                width: parent.width
                height: Tokens.t(46)
                visible: root.map.reads > 0 && root.map.ports.some(p => p.side !== "")

                Txt {
                    anchors.centerIn: parent
                    visible: root.detail === null
                    text: "Point at a port for its details"
                    color: Colours.label
                    font.pixelSize: Tokens.font.small
                }
                Column {
                    anchors.left: parent.left
                    anchors.right: acts.left
                    anchors.rightMargin: Tokens.t(10)
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.detail !== null
                    spacing: Tokens.t(3)

                    Txt {
                        width: parent.width
                        text: root.detail ? `${root.detail.label} (${Ports.typeOf(root.detail.type).l})  ·  ${Ports.state(root.detail)}` : ""
                        elide: Text.ElideRight
                        color: root.detail?.connected ? Colours.coolant : Colours.text
                        font.pixelSize: Tokens.font.small
                    }
                    Txt {
                        width: parent.width
                        text: root.detail ? `${Ports.spot(root.detail.side, root.detail.position)}. ${Ports.sure(root.detail)}.` : ""
                        elide: Text.ElideRight
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                    }
                }
                Row {
                    id: acts

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.chosen !== "" && root.detail !== null
                    spacing: Tokens.t(8)

                    SetButton {
                        visible: !root.map.laptop
                        glyph: "visibility_off"
                        text: "Internal (hide)"
                        tip: "Not a port of the case: a socket on the board, or one the card doesn't have"
                        onClicked: {
                            const id = root.chosen;
                            root.chosen = "";
                            root.hide(id);
                        }
                    }
                    SetButton {
                        text: root.map.laptop ? "Recalibrate this port" : "Change this port"
                        onClicked: {
                            const row = root.detail, id = root.chosen;
                            root.chosen = "";
                            if (root.map.laptop) {
                                Ports.wizard.only(id);
                                return;
                            }
                            Ports.deskWizard.change();
                            deskWizard.item?.choose(row);
                        }
                    }
                }
            }

            // ---- those with no place ----
            Txt {
                visible: root.nowhere.length > 0
                text: "Position unknown"
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }
            Repeater {
                model: root.nowhere

                PortRow {
                    id: row

                    required property var modelData

                    width: page.width
                    icon: Ports.typeOf(modelData.type).icon
                    title: modelData.label
                    doing: Ports.state(modelData)
                    live: modelData.connected
                    note: modelData.possible ? "Possible port: " + (["hdmi", "displayport", "dvi", "vga"].includes(modelData.type) ? "nothing has ever been in it, and a card can say it has more than it does." : "the firmware doesn't say whether it is a real one.") : modelData.hint && root.map.laptop ? `The sound card's setup says ${modelData.hint}.` : ""

                    SetButton {
                        visible: root.map.laptop
                        text: "Place it"
                        onClicked: Ports.wizard.only(row.modelData.id)
                    }
                    SetToolButton {
                        glyph: "visibility_off"
                        tip: root.map.laptop ? "Not a real port: hide it" : "Internal, or not a real port: hide it"
                        onClicked: root.hide(row.modelData.id)
                    }
                }
            }
            Txt {
                width: parent.width
                visible: root.map.viaDock.length > 0
                text: "Via dock, port unknown: " + root.map.viaDock.join(", ")
                wrapMode: Text.Wrap
                color: Colours.text
                font.pixelSize: Tokens.font.small
            }
            Txt {
                width: parent.width
                visible: root.map.unresolved.length > 0
                text: "Unresolved: these belong to ports of this machine, but which ones can't be told" + (!root.map.laptop ? "" : root.map.calibrated ? " until other devices have been tried in them: a round with a USB 2 dongle and one with a USB 3 drive finds them all" : " until you calibrate")
                label: true
                wrapMode: Text.Wrap
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }
            Repeater {
                model: root.map.unresolved

                PortRow {
                    id: loose

                    required property var modelData

                    width: page.width
                    icon: modelData.kind === "typec" ? "cable" : "usb"
                    title: modelData.what
                    doing: modelData.connected ? modelData.deviceName : "Empty"
                    live: modelData.connected

                    SetToolButton {
                        glyph: "visibility_off"
                        tip: "Leave it out of this list"
                        onClicked: root.hide(loose.modelData.id)
                    }
                }
            }

            // ---- a part's layout, for others who have it ----
            Txt {
                visible: root.exported.length > 0
                text: "Layouts for others with the same part"
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }
            Repeater {
                model: root.exported

                PortRow {
                    id: part

                    required property var modelData

                    width: page.width
                    icon: "developer_board"
                    title: modelData.what || modelData.name
                    doing: modelData.ports === 1 ? "1 port" : modelData.ports + " ports"

                    SetButton {
                        glyph: "download"
                        text: "Export layout"
                        onClicked: FilePicker.ask({
                            caller: "ports",
                            owner: root,
                            mode: "save",
                            title: "Export the port layout of " + (part.modelData.what || part.modelData.name),
                            name: root.map.exportModuleName(part.modelData.id),
                            ending: "json"
                        }, answer => {
                            if (!answer.ok)
                                return;
                            const wrong = root.map.exportModule(part.modelData.id, answer.path);
                            Toasts.show(wrong ? "Layout not exported" : "Layout exported", wrong || Format.tilde(answer.path), "cable", wrong ? "error" : "ok", -1);
                        })
                    }
                }
            }
        }
    }
    function hide(id: string): void {
        const wrong = map.hide(id);
        if (wrong)
            Toasts.show("Port not hidden", wrong, "cable", "error", -1);
    }
    Txt {
        anchors.centerIn: parent
        visible: root.map.reads === 0
        text: "SURVEYING…"
        label: true
        color: Colours.label
    }
}
