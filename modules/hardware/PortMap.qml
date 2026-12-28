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
//     that can't be told to be a port. On a machine that is no laptop, a
//     list of the ports and no drawing.
Item {
    id: root

    readonly property var map: Ports.map
    readonly property var nowhere: map.ports.filter(p => p.side === "" || !map.laptop)
    // every port on the drawing is where the user put it
    readonly property bool confirmed: map.calibrated && !map.ports.some(p => p.side !== "" && !p.calibrated)
    property string chosen: ""
    readonly property var detail: map.ports.find(p => p.id === (diagram.hot || chosen)) ?? null

    PortWizard {
        id: wizard

        anchors.fill: parent
        visible: Ports.calibrating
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
                        visible: root.map.laptop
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
                        visible: root.map.laptop && root.map.calibrated
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Recalibrate"
                        onClicked: Ports.calibrate()
                    }
                    Key {
                        visible: root.map.laptop && !root.map.calibrated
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

            // ---- the one pointed at ----
            Item {
                id: about

                width: parent.width
                height: Tokens.t(46)
                visible: diagram.visible && diagram.shown.length > 0

                Txt {
                    anchors.centerIn: parent
                    visible: root.detail === null
                    text: "Point at a port for its details"
                    color: Colours.label
                    font.pixelSize: Tokens.font.small
                }
                Column {
                    anchors.left: parent.left
                    anchors.right: anew.left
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
                SetButton {
                    id: anew

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.chosen !== "" && root.detail !== null
                    text: "Recalibrate this port"
                    onClicked: {
                        const id = root.chosen;
                        root.chosen = "";
                        Ports.wizard.only(id);
                    }
                }
            }

            // ---- those with no place ----
            Txt {
                visible: root.nowhere.length > 0
                text: root.map.laptop ? "Position unknown" : "Ports"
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
                    note: modelData.possible ? "Possible port: the firmware doesn't say whether it is a real one." : modelData.hint && root.map.laptop ? `The sound card's setup says ${modelData.hint}.` : ""

                    SetButton {
                        visible: root.map.laptop
                        text: "Place it"
                        onClicked: Ports.wizard.only(row.modelData.id)
                    }
                    SetToolButton {
                        glyph: "visibility_off"
                        tip: "Not a real port: hide it"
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
