// modules/popouts/BarEdit.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components

// EDIT BAR, the second page of the bar's menu (BarMenu.qml): the bar's
// size across its edge, the edge it stands on, its two switches, what
// stands on it and in what order, and the clock's options. Each change
// shows on the bar at once and is written to shell.json (ShellJson); the
// settings window's Bar tab has the rest.
ColumnLayout {
    id: root

    // the bar went to another edge: the menu's place on it means nothing
    // there, so the plate shuts
    signal moved

    readonly property bool upright: Config.bar.side !== "top" && Config.bar.side !== "bottom"
    // the size across the edge: `width` up a side, `height` lying
    readonly property string dim: upright ? "width" : "height"
    readonly property int least: 40
    readonly property int most: upright ? 160 : 120
    // The size asked for and not yet taken, or -1. The bar takes it once
    // the hand is off the track, or a moment after the last press or
    // wheel step: the plate stands against the bar and moves with its
    // edge, so a bar that followed at once would pull the track out from
    // under the pointer.
    property int pending: -1
    readonly property int size: pending >= 0 ? pending : Config.bar[dim]

    // every entry there is, in the order one that is off is listed
    readonly property var names: ({
            logo: "CORE",
            workspaces: "WORKSPACES",
            activeWindow: "WINDOW NAME",
            spacer: "POCKET",
            tray: "TRAY",
            status: "STATUS LAMPS",
            output: "WATTMETER",
            clock: "CLOCK",
            power: "SCRAM"
        })
    // the list as written, less the two names kept from older files
    // ("launcher", "dashboard": Bar.qml), then those that are off
    readonly property var rows: {
        const on = Config.bar.entries.filter(e => names[e] !== undefined);
        return on.concat(Object.keys(names).filter(e => !on.includes(e)));
    }

    // one key under `bar`, on the bar at once and into the file
    function put(key: string, value: var): void {
        const path = key.split(".");
        let at = Config.bar;
        for (const part of path.slice(0, -1))
            at = at[part];
        at[path[path.length - 1]] = value;
        // (a write that fails is said by ShellJson, in a toast of its own)
        ShellJson.put("bar." + key, value);
    }

    function ask(to: int): void {
        pending = Math.max(least, Math.min(most, to));
    }
    function take(): void {
        takeSoon.stop();
        const to = pending;
        pending = -1;
        if (to >= 0 && to !== Config.bar[dim])
            put(dim, to);
    }
    function nudge(by: int): void {
        ask(size + by);
        takeSoon.restart();
    }

    function setSide(side: string): void {
        if (side === Config.bar.side)
            return;
        take();
        put("side", side);
        moved();
    }

    // an entry put on the bar (at the end) or taken off it
    function toggle(name: string): void {
        const list = Array.from(Config.bar.entries);
        const at = list.indexOf(name);
        if (at >= 0)
            list.splice(at, 1);
        else
            list.push(name);
        put("entries", list);
    }
    // an entry a place towards the start (-1) or the end (1), past the
    // names the page does not show
    function shift(name: string, by: int): void {
        const list = Array.from(Config.bar.entries);
        const at = list.indexOf(name);
        let to = at + by;
        while (to >= 0 && to < list.length && names[list[to]] === undefined)
            to += by;
        if (at < 0 || to < 0 || to >= list.length)
            return;
        list[at] = list[to];
        list[to] = name;
        put("entries", list);
    }

    objectName: "barEdit-page"
    width: Tokens.s(280)
    spacing: Tokens.s(8)

    Timer {
        id: takeSoon

        interval: 400
        onTriggered: root.take()
    }
    // (the page put away within that moment: the size is still taken)
    Component.onDestruction: take()

    // ---- the size ----
    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.s(8)

        Txt {
            text: root.upright ? "WIDTH" : "HEIGHT"
            label: true
            color: Colours.label
        }
        Item {
            Layout.fillWidth: true
        }
        Txt {
            objectName: "barEdit-size"
            text: root.size + " PX"
            // amber while the bar has not taken it yet
            color: root.pending >= 0 ? Colours.hazard : Colours.text
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.s(6)

        ChipKey {
            objectName: "barEdit-less"
            text: "−"
            onClicked: root.nudge(-1)
        }
        RodBar {
            id: track

            objectName: "barEdit-track"
            Layout.fillWidth: true
            // (as long as the row leaves it: its own length is not asked for)
            implicitWidth: 1
            implicitHeight: Tokens.s(14)
            cells: 24
            marker: true
            colour: Colours.hazard
            value: (root.size - root.least) / (root.most - root.least)

            // the bar's own, not RodBar's: it has to know when the hand
            // lets go
            MouseArea {
                id: hand

                property real owed: 0

                function sizeAt(m): int {
                    const f = Math.max(0, Math.min(1, m.x / track.width));
                    return Math.round(root.least + f * (root.most - root.least));
                }

                anchors.fill: parent
                anchors.topMargin: -Tokens.s(6)
                anchors.bottomMargin: -Tokens.s(6)
                cursorShape: Qt.PointingHandCursor
                onPressed: m => {
                    takeSoon.stop();
                    root.ask(sizeAt(m));
                }
                onPositionChanged: m => {
                    if (pressed) {
                        const was = root.size;
                        root.ask(sizeAt(m));
                        if (Math.round(was / 6) !== Math.round(root.size / 6))
                            Sounds.play("tick");
                    }
                }
                onReleased: root.take()
                onCanceled: root.take()
                onWheel: w => {
                    const n = Scroll.notches(hand, w, false);
                    if (n !== 0)
                        root.nudge(n * 2);
                }
            }
        }
        ChipKey {
            objectName: "barEdit-more"
            text: "+"
            onClicked: root.nudge(1)
        }
    }

    // ---- the edge ----
    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.s(4)

        Txt {
            Layout.fillWidth: true
            text: "SIDE"
            label: true
            color: Colours.label
        }
        Repeater {
            model: ["left", "top", "bottom", "right"]

            ChipKey {
                required property string modelData

                objectName: "barEdit-side-" + modelData
                text: modelData.toUpperCase()
                on: Config.bar.side === modelData
                word.font.pixelSize: Tokens.font.tiny
                onClicked: root.setSide(modelData)
            }
        }
    }

    Divider {
        Layout.fillWidth: true
    }

    // ---- the switches ----
    Repeater {
        model: [
            {
                key: "persistent",
                text: "ALWAYS SHOWN"
            },
            {
                key: "clickToOpen",
                text: "CLICK TO OPEN"
            }
        ]

        RowLayout {
            id: flag

            required property var modelData

            Layout.fillWidth: true
            spacing: Tokens.s(8)

            Txt {
                Layout.fillWidth: true
                text: flag.modelData.text
                label: true
                elide: Text.ElideRight
                color: Colours.label
            }
            KeySwitch {
                objectName: "barEdit-" + flag.modelData.key
                checked: Config.bar[flag.modelData.key]
                colour: Colours.hazard
                onToggled: c => root.put(flag.modelData.key, c)
            }
        }
    }

    Divider {
        Layout.fillWidth: true
    }

    // ---- what stands on it ----
    Txt {
        text: root.upright ? "ENTRIES, TOP TO BOTTOM" : "ENTRIES, LEFT TO RIGHT"
        label: true
        color: Colours.engraving
        font.pixelSize: Tokens.font.tiny
    }
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 1

        Repeater {
            model: root.rows

            Item {
                id: entry

                required property string modelData
                required property int index
                readonly property bool on: Config.bar.entries.includes(modelData)
                readonly property int count: root.rows.filter(e => Config.bar.entries.includes(e)).length

                objectName: "barEdit-entry-" + modelData
                Layout.fillWidth: true
                implicitHeight: Tokens.s(26)

                Rectangle {
                    anchors.fill: parent
                    color: pick.containsMouse ? Colours.plateRaised : "transparent"
                    border.color: pick.containsMouse ? Colours.edgeStrong : "transparent"
                }
                MouseArea {
                    id: pick

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Sounds.play("tick");
                        root.toggle(entry.modelData);
                    }
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Tokens.s(8)
                    anchors.rightMargin: Tokens.s(4)
                    spacing: Tokens.s(8)

                    // a lamp: lit while the entry is on the bar
                    Rectangle {
                        Layout.preferredWidth: Tokens.s(8)
                        Layout.preferredHeight: Tokens.s(8)
                        color: entry.on ? Colours.hazard : Colours.crust
                        border.width: 1
                        border.color: entry.on ? Colours.hazard : Colours.edgeStrong
                    }
                    Txt {
                        Layout.fillWidth: true
                        text: root.names[entry.modelData]
                        elide: Text.ElideRight
                        color: entry.on ? Colours.text : Colours.engraving
                    }
                    Repeater {
                        model: [-1, 1]

                        Item {
                            id: arrow

                            required property int modelData
                            readonly property bool can: entry.on && (modelData < 0 ? entry.index > 0 : entry.index < entry.count - 1)

                            objectName: "barEdit-" + (modelData < 0 ? "up-" : "down-") + entry.modelData
                            visible: entry.on
                            Layout.preferredWidth: Tokens.s(22)
                            Layout.fillHeight: true

                            Icon {
                                anchors.centerIn: parent
                                text: arrow.modelData < 0 ? "keyboard_arrow_up" : "keyboard_arrow_down"
                                size: 18
                                color: !arrow.can ? Colours.edgeStrong : step.containsMouse ? Colours.bright : Colours.label
                            }
                            MouseArea {
                                id: step

                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: arrow.can
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play("tick");
                                    root.shift(entry.modelData, arrow.modelData);
                                }
                            }
                            SetTip {
                                want: step.containsMouse && !step.pressed
                                text: arrow.modelData < 0 ? "A place towards the start of the bar" : "A place towards the end of the bar"
                            }
                        }
                    }
                }
            }
        }
    }

    Divider {
        Layout.fillWidth: true
    }

    // ---- the clock ----
    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.s(4)

        Txt {
            Layout.fillWidth: true
            text: "CLOCK"
            label: true
            color: Colours.label
        }
        Repeater {
            model: [
                {
                    key: "twentyFourHour",
                    text: "24 H"
                },
                {
                    key: "showSeconds",
                    text: "SECONDS"
                },
                {
                    key: "showDate",
                    text: "DATE"
                }
            ]

            ChipKey {
                required property var modelData

                objectName: "barEdit-clock-" + modelData.key
                text: modelData.text
                on: Config.bar.clock[modelData.key]
                word.font.pixelSize: Tokens.font.tiny
                onClicked: root.put("clock." + modelData.key, !Config.bar.clock[modelData.key])
            }
        }
    }
}
