// modules/dashboard/Board.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// The dashboard's face: a selector along the top (a hex-nut rotary switch,
// latching keys, and a carriage that runs along a rail to the chosen one),
// then the pages behind a shutter. Pages stand side by side and the strip
// glides across, smooth and without a knock, so it can follow a swipe.
Item {
    id: root

    property int tab: 0
    // held down by the lock key
    property bool locked: false
    // the plate is out: pages may poll
    property bool active: false
    // and somebody can see it
    readonly property bool seen: active && Idle.watched
    // out and staying out: not stowed, and not on its way back up
    property bool down: false
    // the terminal tray's key, and whether the tray is out
    property bool terminal: false
    property bool termOpen: false
    // the fuel channels' tray, off the performance page
    property bool channelsOpen: false
    signal channelsRequested
    // where the pages start, down the board
    readonly property real pagesY: viewport.y
    readonly property var pages: [
        {
            name: "Dashboard",
            icon: "dashboard"
        },
        {
            name: "Media",
            icon: "queue_music"
        },
        {
            name: "Performance",
            icon: "speed"
        },
        {
            name: "Weather",
            icon: "cloud"
        },
        {
            name: "Operator",
            icon: "badge"
        },
        {
            name: "Sim",
            icon: "science"
        }
    ]
    readonly property int pageWidth: Tokens.s(900)
    readonly property int keyGap: Tokens.s(8)
    // the console legend's place on the right of the selector, the
    // terminal's key included
    readonly property int legendWidth: Tokens.s(172)
    // the selector keys share what's left between the knob and that legend
    readonly property int keyWidth: Math.min(Tokens.s(140), Math.floor((pageWidth - Tokens.s(110) - legendWidth - (pages.length - 1) * keyGap) / pages.length))
    // each key's width. Evenly, where every legend fits; a key whose legend
    // is too long for that (a larger font) takes what it needs and the
    // others share the rest. All of them too long, and they give way in
    // proportion (the legends then close up, and elide)
    readonly property var keyWidths: {
        const n = keys.count;
        const needs = [];
        for (let i = 0; i < n; i++)
            needs.push(Math.ceil(keys.itemAt(i)?.need ?? 0));
        const room = keyWidth * n;
        let share = keyWidth;
        for (let pass = 0; pass < n; pass++) {
            let taken = 0, sharing = 0;
            for (const w of needs) {
                if (w > share)
                    taken += w;
                else
                    sharing++;
            }
            const next = sharing > 0 ? Math.floor((room - taken) / sharing) : 0;
            if (next >= share)
                break;
            share = Math.max(0, next);
        }
        const out = needs.map(w => Math.max(w, share));
        const sum = out.reduce((a, w) => a + w, 0);
        return sum > room ? out.map(w => Math.floor(w * room / sum)) : out;
    }
    // where each key starts along the row
    readonly property var keyStarts: {
        const out = [];
        let x = 0;
        for (const w of keyWidths) {
            out.push(x);
            x += w + keyGap;
        }
        return out;
    }
    readonly property int pageGap: Tokens.s(40)
    readonly property Item currentPage: strip.children[tab] ?? null

    signal tabRequested(int tab)
    // the key of the page already up was clicked again: put the plate away
    signal closeRequested
    signal lockRequested(bool on)
    signal termRequested

    implicitWidth: pageWidth
    implicitHeight: header.height + Tokens.s(14) + viewport.height

    // ---- selector ------------------------------------------------------
    Item {
        id: header

        width: parent.width
        height: Tokens.s(58)

        // the lock: a latching key that keeps the plate down
        Key {
            id: lockKey

            anchors.verticalCenter: keyRow.verticalCenter
            width: Tokens.s(34)
            height: Tokens.s(44)
            latch: true
            led: true
            lit: root.locked
            icon: root.locked ? "lock" : "lock_open"
            tip: root.locked ? "Let it go away again" : "Keep it out"
            iconSize: 18
            onClicked: root.lockRequested(!root.locked)
        }

        // the rotary switch: a hex nut whose pointer swings to the page
        Item {
            id: knob

            x: lockKey.width + Tokens.s(12)
            width: Tokens.s(46)
            height: Tokens.s(46)
            anchors.verticalCenter: keyRow.verticalCenter

            readonly property real angleFor: -60 + root.tab * detent
            readonly property real detent: 160 / Math.max(1, root.pages.length - 1)
            property real angle: angleFor

            Behavior on angle {
                Glide {}
            }

            // detent marks, one per page
            Repeater {
                model: root.pages.length

                Rectangle {
                    required property int index

                    x: knob.width / 2 - 1
                    y: -Tokens.s(3)
                    width: 2
                    height: Tokens.s(5)
                    color: index === root.tab ? Colours.hazard : Colours.overlay0
                    transform: Rotation {
                        origin.x: 1
                        origin.y: knob.height / 2 + Tokens.s(3)
                        angle: -60 + index * knob.detent
                    }
                }
            }

            Shape {
                anchors.fill: parent
                rotation: knob.angle
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    fillColor: Colours.plateRaised
                    strokeColor: Colours.edgeStrong
                    strokeWidth: 1.2
                    PathPolyline {
                        path: Geom.hex(knob.width / 2, knob.height / 2, Tokens.sf(19))
                    }
                }
                ShapePath {
                    fillColor: Colours.crust
                    strokeColor: Colours.edge
                    strokeWidth: 1
                    PathPolyline {
                        path: Geom.hex(knob.width / 2, knob.height / 2, Tokens.sf(11))
                    }
                }
                // the pointer
                ShapePath {
                    strokeColor: Colours.hazard
                    strokeWidth: Tokens.s(3)
                    capStyle: ShapePath.FlatCap
                    fillColor: "transparent"
                    PathPolyline {
                        path: [Qt.point(knob.width / 2, Tokens.sf(5)), Qt.point(knob.width / 2, Tokens.sf(16))]
                    }
                }
            }

            WheelHandler {
                id: tabWheel

                property real owed: 0

                onWheel: event => {
                    const n = Scroll.notches(tabWheel, event, false);
                    if (n !== 0)
                        root.tabRequested(Math.max(0, Math.min(root.pages.length - 1, root.tab - n)));
                }
            }
        }

        Row {
            id: keyRow

            anchors.left: knob.right
            anchors.leftMargin: Tokens.s(18)
            y: 2
            spacing: root.keyGap

            Repeater {
                id: keys

                model: root.pages

                Key {
                    id: key

                    required property var modelData
                    required property int index
                    // what its number and legend take
                    // the legend's room, a margin each side
                    readonly property real need: Tokens.s(12) * 2 + Math.ceil(legend.natural) + 1

                    objectName: "dashTab-" + modelData.name.toLowerCase()
                    width: root.keyWidths[index] ?? root.keyWidth
                    height: Tokens.s(44)
                    latch: true
                    led: true
                    lit: index === root.tab
                    // A second click on the lit key dismisses the plate. Only
                    // this row's keys do: a page opened over IPC, the bar or
                    // the overview's links never counts as the first click.
                    onClicked: {
                        if (index === root.tab)
                            root.closeRequested();
                        else
                            root.tabRequested(index);
                    }

                    // the page's name alone, in the middle of its key
                    FitTxt {
                        id: legend

                        x: Math.max(Tokens.s(12), (key.width - Math.ceil(natural)) / 2)
                        room: key.width - Tokens.s(12) * 2
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: Tokens.s(3) + key.travel
                        text: key.modelData.name
                        label: true
                        tracking: 0.6
                        least: 0
                        color: key.lit ? Colours.bright : key.hovered ? Colours.text : Colours.label
                        px: Tokens.font.small
                    }
                }
            }
        }

        // the rail under the keys, and the carriage that runs along it
        Rectangle {
            id: rail

            x: keyRow.x
            y: keyRow.y + Tokens.s(50)
            width: keyRow.width
            height: 2
            color: Colours.surface1
        }
        Rectangle {
            id: carriage

            readonly property real target: keyRow.x + (root.keyStarts[root.tab] ?? 0) + Tokens.s(12)
            x: target
            y: rail.y - 1
            width: (root.keyWidths[root.tab] ?? root.keyWidth) - Tokens.s(12) * 2
            height: Tokens.s(4)
            color: Colours.accent

            Behavior on x {
                Glide {}
            }
            Behavior on width {
                Glide {}
            }
        }

        // the terminal tray: a latching key that ejects it from under
        // the plate
        Key {
            id: termKey

            anchors.right: parent.right
            anchors.verticalCenter: keyRow.verticalCenter
            visible: root.terminal
            width: Tokens.s(34)
            height: Tokens.s(44)
            latch: true
            led: true
            lamp: Colours.coolant
            lit: root.termOpen
            icon: "terminal"
            tip: root.termOpen ? "Put the terminal away" : "A terminal under the panel"
            iconSize: 18
            onClicked: root.termRequested()
        }

        Column {
            id: station

            // what the legend may take: its place, less the key and a
            // gap from the selector
            readonly property real room: root.legendWidth - (termKey.visible ? termKey.width + anchors.rightMargin : 0) - Tokens.s(8)

            anchors.right: termKey.visible ? termKey.left : parent.right
            anchors.rightMargin: termKey.visible ? Tokens.s(12) : 0
            anchors.verticalCenter: keyRow.verticalCenter
            spacing: Tokens.s(3)

            FitTxt {
                anchors.right: parent.right
                room: station.room
                text: "AUX CONSOLE"
                label: true
                color: Colours.text
                tracking: Tokens.font.trackingWide
            }
            FitTxt {
                anchors.right: parent.right
                room: station.room
                // (the unit's name gives way to the terminal's key)
                text: (termKey.visible ? "" : Config.plant.unitName + "  //  ") + (root.tab + 1) + " OF " + root.pages.length
                label: true
                color: Colours.engraving
                px: Tokens.font.tiny
            }
        }
    }

    // ---- pages -----------------------------------------------------------
    Item {
        id: viewport

        y: header.height + Tokens.s(14)
        width: root.pageWidth
        height: root.currentPage?.implicitHeight ?? Tokens.s(300)
        clip: true

        Behavior on height {
            Glide {}
        }

        Item {
            id: strip

            x: -root.tab * (root.pageWidth + root.pageGap)

            Behavior on x {
                Glide {}
            }

            OverviewPage {
                id: overview

                x: 0
                width: root.pageWidth
                live: root.seen && root.tab === 0
                onScreen: root.down && Idle.watched && root.tab === 0
                onOpenPage: t => root.tabRequested(t)
            }
            MediaPage {
                x: (root.pageWidth + root.pageGap)
                width: root.pageWidth
                live: root.seen && root.tab === 1
            }
            PerformancePage {
                x: (root.pageWidth + root.pageGap) * 2
                width: root.pageWidth
                live: root.seen && root.tab === 2
                channelsOpen: root.channelsOpen
                onChannelsRequested: root.channelsRequested()
            }
            WeatherPage {
                x: (root.pageWidth + root.pageGap) * 3
                width: root.pageWidth
                live: root.seen && root.tab === 3
            }
            OperatorPage {
                x: (root.pageWidth + root.pageGap) * 4
                width: root.pageWidth
                live: root.seen && root.tab === 4
            }
            SimulatorPage {
                x: (root.pageWidth + root.pageGap) * 5
                width: root.pageWidth
                live: root.seen && root.tab === 5
            }
        }
    }
}
