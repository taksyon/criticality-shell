pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components

// FUEL CHANNELS: the processes carrying the load (services/Channels.qml),
// heaviest first, each with its power (CPU, 100% a whole core, as top
// counts it) and its mass (resident memory). Hold one of your own to put
// its rod in (SIGTERM); hold it again if it stays up, to scram it
// (SIGKILL). While the pointer is on the list the order holds still, so a
// row can't move out from under it.
Panel {
    id: root

    // back to the core monitor
    signal go(string name)

    title: "Fuel Channels"
    tag: Channels.total + " LOADED"
    accent: Colours.coolant

    Component.onCompleted: Channels.listeners++
    Component.onDestruction: Channels.listeners--

    // the list as it was when the pointer came onto it
    property var frozen: null
    readonly property var rows: {
        const live = Channels.list;
        if (!frozen)
            return live;
        const by = {};
        for (const c of live)
            by[c.pid] = c;
        return frozen.map(f => by[f.pid] ?? Object.assign({}, f, {
                cpu: 0,
                out: true
            }));
    }

    ColumnLayout {
        width: 420
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Txt {
                text: "CHANNEL"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
            Item {
                Layout.fillWidth: true
            }
            Txt {
                text: "SORT"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
            Key {
                implicitWidth: 64
                implicitHeight: 26
                text: "POWER"
                fontSize: Tokens.font.tiny
                latch: true
                lit: Channels.sortBy === "cpu"
                lamp: Colours.coolant
                onClicked: {
                    root.frozen = null;
                    Channels.sortBy = "cpu";
                }
            }
            Key {
                implicitWidth: 64
                implicitHeight: 26
                text: "MASS"
                fontSize: Tokens.font.tiny
                latch: true
                lit: Channels.sortBy === "mem"
                lamp: Colours.ion
                onClicked: {
                    root.frozen = null;
                    Channels.sortBy = "mem";
                }
            }
        }

        Column {
            id: list

            Layout.fillWidth: true
            spacing: 3

            HoverHandler {
                onHoveredChanged: root.frozen = hovered ? Channels.list.slice() : null
            }

            Repeater {
                // a fixed set of rows: a hold isn't cut short by a refresh
                model: Math.max(3, Math.min(16, Config.plant.channels))

                Item {
                    id: row

                    required property int index
                    readonly property var channel: root.rows[index] ?? null
                    readonly property bool rodded: !!channel && !!Channels.rodded[channel.pid]
                    readonly property bool mine: !!channel?.own && !channel?.out
                    readonly property color tone: rodded ? Colours.accent : Colours.hazard
                    property real progress: 0

                    width: list.width
                    height: 30
                    opacity: channel ? 1 : 0.3

                    NumberAnimation {
                        id: fill

                        target: row
                        property: "progress"
                        to: 1
                        duration: Config.session.holdMs * (1 - row.progress)
                        onFinished: {
                            if (row.progress >= 1)
                                Channels.insertRod(row.channel);
                            drain.start();
                        }
                    }
                    NumberAnimation {
                        id: drain

                        target: row
                        property: "progress"
                        to: 0
                        duration: 260
                        easing.type: Easing.OutCubic
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: Colours.alpha(Colours.crust, 0.6)
                        border.color: row.progress > 0 || (hold.containsMouse && row.mine) ? row.tone : Colours.edge
                        border.width: 1
                    }
                    Rectangle {
                        x: 1
                        y: 1
                        height: parent.height - 2
                        width: (parent.width - 2) * row.progress
                        color: Colours.alpha(row.tone, 0.3)
                    }
                    Rectangle {
                        width: 3
                        height: parent.height
                        color: !row.channel ? Colours.edge : row.rodded ? Colours.accent : row.channel.cpu >= 0.9 ? Colours.hazard : Colours.coolant
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 8

                        Txt {
                            Layout.preferredWidth: 52
                            text: row.channel?.pid ?? "—"
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                            font.letterSpacing: 0.5
                        }
                        Txt {
                            Layout.fillWidth: true
                            text: {
                                if (!row.channel)
                                    return "";
                                if (row.progress > 0 && row.progress < 1)
                                    return row.rodded ? "SCRAM…  SIGKILL" : "ROD IN…  SIGTERM";
                                return row.channel.name;
                            }
                            color: row.progress > 0 ? row.tone : row.channel?.out ? Colours.engraving : Colours.text
                            font.pixelSize: Tokens.font.small
                            font.weight: row.progress > 0 ? Font.Bold : Font.Medium
                            elide: Text.ElideRight
                        }
                        Txt {
                            visible: row.rodded && row.progress === 0
                            text: "ROD IN"
                            label: true
                            color: Colours.accent
                            font.pixelSize: Tokens.font.tiny - 1
                            font.letterSpacing: 1
                        }
                        Icon {
                            visible: !!row.channel && !row.channel.own
                            text: "lock"
                            size: 12
                            color: Colours.engraving
                        }
                        RodBar {
                            Layout.preferredWidth: 84
                            Layout.preferredHeight: 8
                            cells: 14
                            value: Math.min(1, row.channel?.cpu ?? 0)
                            colour: (row.channel?.cpu ?? 0) >= 0.9 ? Colours.hazard : Colours.coolant
                        }
                        Txt {
                            Layout.preferredWidth: 40
                            horizontalAlignment: Text.AlignRight
                            text: !row.channel || row.channel.out ? "—" : Math.round(row.channel.cpu * 100) + "%"
                            color: Colours.coolant
                            font.pixelSize: Tokens.font.small
                            font.weight: Font.Bold
                        }
                        Txt {
                            Layout.preferredWidth: 42
                            horizontalAlignment: Text.AlignRight
                            text: row.channel ? Channels.bytes(row.channel.mem) : ""
                            color: Colours.ion
                            font.pixelSize: Tokens.font.small
                        }
                    }

                    MouseArea {
                        id: hold

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: row.mine ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onPressed: if (row.mine) {
                            drain.stop();
                            fill.restart();
                        }
                        onReleased: if (row.progress < 1) {
                            fill.stop();
                            drain.start();
                        }
                        onCanceled: {
                            fill.stop();
                            drain.start();
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Key {
                implicitWidth: 34
                implicitHeight: 28
                icon: "arrow_back"
                iconSize: 16
                onClicked: root.go("core")
            }
            Txt {
                Layout.fillWidth: true
                text: "HOLD: ROD IN · AGAIN: SCRAM"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny - 1
                font.letterSpacing: 1
                elide: Text.ElideRight
            }
            Txt {
                text: "CPU · RSS"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny - 1
                font.letterSpacing: 1
            }
        }
    }
}
