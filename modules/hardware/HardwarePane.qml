// modules/hardware/HardwarePane.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// THE PENETRATIONS: each port and adapter of the machine, as the lines
// through a containment wall are listed, and what it can do
// (services/Hardware).
//   - PORT MAP first: a drawing of the laptop with a line to each of its
//     sockets and what is in it (PortMap, services/Ports).
//   - The buses on the left: USB, USB-C, displays, audio, storage,
//     cameras, network, power, PCI and the board, each with how many of
//     its cards are live (something on it, or working) and a lamp lit
//     amber when one wants a look (an overcurrent, a worn battery, a bus
//     that could not be read). Pick one, or Up and Down.
//   - Its cards on the right: a card a port or device, with a line on what
//     it is capable of and the details below it.
//   - REFRESH (or F5) reads it all again; a device plugged in or out
//     while the window is open is read by itself.
//   crit-shell ipc call hardware toggle | open | close
Item {
    id: pane

    Component.onCompleted: Hardware.pane = pane
    Component.onDestruction: {
        if (Hardware.pane === pane)
            Hardware.pane = null;
    }

    // the page picked: "map", the port map, or a bus by its key ("usb",
    // "typec", ...)
    property string picked: "map"
    readonly property bool mapped: picked === "map"
    readonly property var group: mapped ? null : Hardware.groups.find(g => g.key === picked) ?? Hardware.groups[0] ?? null

    // what comes back with the window after a restart (AppWindow.shows)
    function leaves(): var {
        return {
            picked: picked
        };
    }
    function takes(c: var): void {
        picked = String(c.picked || "map");
    }

    function stateColour(s: string): color {
        return s === "warn" ? Colours.hazard : s === "live" ? Colours.coolant : Colours.label;
    }
    function step(by: int): void {
        const keys = ["map"].concat(Hardware.groups.map(g => g.key));
        const i = Math.max(0, keys.indexOf(pane.picked));
        pane.picked = keys[(i + by + keys.length) % keys.length];
        cards.contentY = 0;
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: e => {
            if (e.key === Qt.Key_F5) {
                Hardware.refresh();
                e.accepted = true;
            } else if (e.key === Qt.Key_Down) {
                pane.step(1);
                e.accepted = true;
            } else if (e.key === Qt.Key_Up) {
                pane.step(-1);
                e.accepted = true;
            }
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
                color: Hardware.surveying ? Colours.hazard : Colours.ion
            }
            Column {
                x: Tokens.t(14)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(3)

                Txt {
                    text: "PENETRATIONS"
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    text: Hardware.error || (Hardware.groups.length === 0 ? "SURVEYING…" : [Hardware.groups.reduce((n, g) => n + g.cards.length, 0) + " PORTS AND DEVICES", Hardware.groups.reduce((n, g) => n + g.cards.filter(c => c.state === "live").length, 0) + " LIVE", "READ " + Hardware.readAt].join("  ·  "))
                    label: true
                    color: Hardware.error ? Colours.hazard : Colours.ion
                    font.pixelSize: Tokens.font.tiny
                }
            }
            Key {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.t(96)
                height: Tokens.t(36)
                text: "REFRESH"
                led: true
                lit: Hardware.surveying
                lamp: Colours.ion
                onClicked: {
                    Sounds.play("tab");
                    Hardware.refresh();
                }
            }
        }

        // ---- the buses ---------------------------------------------------
        // (a list of its own that scrolls: in a short window the buses
        // run past the foot, and the window keeps no height for them)
        Flickable {
            id: busList

            objectName: "busList"
            x: Tokens.t(20)
            anchors.top: header.bottom
            anchors.topMargin: Tokens.t(16)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Tokens.t(14)
            width: Tokens.t(200)
            clip: true
            contentHeight: buses.height
            boundsBehavior: Flickable.StopAtBounds

            Coast {
                target: busList
            }

            Column {
                id: buses

                width: busList.width
                spacing: Tokens.t(5)

                Item {
                    readonly property bool chosen: pane.mapped

                    objectName: "mapRow"
                    width: buses.width
                    height: Tokens.t(34)

                    CutBox {
                        anchors.fill: parent
                        tr: Tokens.t(8)
                        color: pane.mapped ? Colours.plate : "transparent"
                        borderColor: pane.mapped ? Colours.ion : mapMouse.containsMouse ? Colours.label : Colours.plate
                    }
                    // amber until the ports' places are confirmed
                    Rectangle {
                        x: Tokens.t(10)
                        anchors.verticalCenter: parent.verticalCenter
                        width: Tokens.t(8)
                        height: width
                        radius: width / 2
                        color: Ports.map.reads === 0 ? Colours.base : Ports.map.laptop && !Ports.map.calibrated ? Colours.hazard : Colours.coolant
                        border.width: 1
                        border.color: Colours.edgeStrong
                    }
                    Txt {
                        x: Tokens.t(26)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "PORT MAP"
                        color: pane.mapped ? Colours.ion : Colours.bright
                        font.pixelSize: Tokens.font.small
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    MouseArea {
                        id: mapMouse

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Sounds.play("tab");
                            pane.picked = "map";
                        }
                    }
                }
                Txt {
                    text: "BUSES"
                    label: true
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                }
                Repeater {
                    model: Hardware.groups

                    Item {
                        id: bus

                        required property var modelData
                        // (by key: the model hands each delegate a copy of
                        // its group, never the object pane.group is)
                        readonly property bool chosen: pane.group !== null && pane.group.key === modelData.key
                        readonly property int live: modelData.cards.filter(c => c.state === "live").length
                        readonly property bool wants: modelData.cards.some(c => c.state === "warn")

                        width: buses.width
                        height: Tokens.t(34)

                        CutBox {
                            anchors.fill: parent
                            tr: Tokens.t(8)
                            color: bus.chosen ? Colours.plate : "transparent"
                            borderColor: bus.chosen ? Colours.ion : busMouse.containsMouse ? Colours.label : Colours.plate
                        }
                        // its lamp: amber when a card wants a look
                        Rectangle {
                            x: Tokens.t(10)
                            anchors.verticalCenter: parent.verticalCenter
                            width: Tokens.t(8)
                            height: width
                            radius: width / 2
                            color: bus.wants ? Colours.hazard : bus.live > 0 ? Colours.coolant : Colours.base
                            border.width: 1
                            border.color: Colours.edgeStrong
                        }
                        Txt {
                            x: Tokens.t(26)
                            anchors.verticalCenter: parent.verticalCenter
                            text: bus.modelData.title
                            color: bus.chosen ? Colours.ion : Colours.bright
                            font.pixelSize: Tokens.font.small
                            font.letterSpacing: Tokens.font.trackingWide
                        }
                        Txt {
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.t(10)
                            anchors.verticalCenter: parent.verticalCenter
                            text: bus.live + "/" + bus.modelData.cards.length
                            label: true
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                        MouseArea {
                            id: busMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Sounds.play("tab");
                                pane.picked = bus.modelData.key;
                                cards.contentY = 0;
                            }
                        }
                    }
                }
            }
        }

        // ---- the port map ------------------------------------------------
        Loader {
            anchors.fill: cards
            active: pane.mapped
            sourceComponent: PortMap {}
        }

        // ---- the cards ---------------------------------------------------
        Flickable {
            id: cards

            visible: !pane.mapped

            readonly property int columns: Math.max(1, Math.floor((width + Tokens.t(12)) / Tokens.t(380)))
            readonly property real cardWidth: (width - Tokens.t(12) * (columns - 1)) / columns

            anchors.left: busList.right
            anchors.leftMargin: Tokens.t(20)
            anchors.right: parent.right
            anchors.rightMargin: Tokens.t(20)
            anchors.top: header.bottom
            anchors.topMargin: Tokens.t(16)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Tokens.t(14)
            clip: true
            contentHeight: flow.height
            boundsBehavior: Flickable.StopAtBounds

            Coast {
                target: cards
            }

            // A stack of cards to each column, dealt in turn: cards are of
            // many heights, and a grid in rows would leave a hole under
            // every short one.
            Row {
                id: flow

                width: cards.width
                spacing: Tokens.t(12)

                Repeater {
                    model: cards.columns

                    Column {
                        id: stack

                        required property int index

                        width: cards.cardWidth
                        spacing: Tokens.t(12)

                        Repeater {
                            model: (pane.group ? pane.group.cards : []).filter((c, i) => i % cards.columns === stack.index)

                            Item {
                                id: plate

                                required property var modelData
                                readonly property color tone: pane.stateColour(modelData.state)

                                width: stack.width
                                height: body.height + Tokens.t(24)

                                CutBox {
                                    anchors.fill: parent
                                    tr: Tokens.t(14)
                                    bl: Tokens.t(6)
                                    color: Colours.plate
                                    borderColor: plate.modelData.state === "warn" ? Colours.hazard : Colours.edge
                                }
                                // the state, down the left edge
                                Rectangle {
                                    x: Tokens.t(1)
                                    y: Tokens.t(10)
                                    width: Tokens.t(3)
                                    height: parent.height - Tokens.t(20)
                                    color: plate.tone
                                }
                                Column {
                                    id: body

                                    x: Tokens.t(16)
                                    y: Tokens.t(12)
                                    width: parent.width - Tokens.t(32)
                                    spacing: Tokens.t(6)

                                    Item {
                                        width: parent.width
                                        height: Math.max(name.height, tag.height)

                                        Txt {
                                            id: name

                                            width: parent.width - tag.width - Tokens.t(10)
                                            text: plate.modelData.title
                                            wrapMode: Text.Wrap
                                            maximumLineCount: 2
                                            elide: Text.ElideRight
                                            color: Colours.bright
                                            font.pixelSize: Tokens.font.small
                                            font.weight: Font.Bold
                                        }
                                        Txt {
                                            id: tag

                                            anchors.right: parent.right
                                            text: plate.modelData.tag
                                            label: true
                                            color: plate.tone
                                            font.pixelSize: Tokens.font.tiny
                                            font.letterSpacing: Tokens.font.trackingWide
                                        }
                                    }
                                    Txt {
                                        width: parent.width
                                        text: plate.modelData.line
                                        wrapMode: Text.Wrap
                                        color: Colours.text
                                        font.pixelSize: Tokens.font.small
                                    }
                                    Rectangle {
                                        width: parent.width
                                        height: 1
                                        visible: plate.modelData.rows.length > 0
                                        color: Colours.edge
                                    }
                                    Repeater {
                                        model: plate.modelData.rows

                                        Item {
                                            id: row

                                            required property var modelData

                                            width: body.width
                                            height: value.height

                                            // (the longest labels, FIRMWARE
                                            // DATE and PARTNER MODES, with
                                            // air before the value)
                                            Txt {
                                                width: Tokens.t(124)
                                                text: row.modelData[0]
                                                label: true
                                                elide: Text.ElideRight
                                                color: Colours.label
                                                font.pixelSize: Tokens.font.tiny
                                                anchors.baseline: value.baseline
                                            }
                                            Txt {
                                                id: value

                                                x: Tokens.t(134)
                                                width: parent.width - x
                                                text: row.modelData[1]
                                                wrapMode: Text.WrapAnywhere
                                                color: Colours.text
                                                font.pixelSize: Tokens.font.tiny
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        Txt {
            anchors.centerIn: cards
            visible: !pane.mapped && (!pane.group || pane.group.cards.length === 0)
            text: Hardware.surveying || Hardware.groups.length === 0 ? "SURVEYING…" : "NOTHING ON THIS BUS"
            label: true
            color: Colours.label
        }
    }
}
