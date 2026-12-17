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
    // the terminal tray's key, and whether the tray is out
    property bool terminal: false
    property bool termOpen: false
    readonly property var pages: [
        { name: "Dashboard", icon: "dashboard" },
        { name: "Media", icon: "queue_music" },
        { name: "Performance", icon: "speed" },
        { name: "Weather", icon: "cloud" },
        { name: "Operator", icon: "badge" }
    ]
    readonly property int pageWidth: 900
    // the selector keys share what's left between the knob and the
    // console legend on the right
    readonly property int keyWidth: Math.min(140, Math.floor((pageWidth - 110 - 172 - (pages.length - 1) * 8) / pages.length))
    readonly property int pageGap: 40
    readonly property Item currentPage: strip.children[tab] ?? null
    // the month on the first page: the full calendar grows out of it
    readonly property Item calendarPanel: overview.calendarPanel

    signal tabRequested(int tab)
    signal lockRequested(bool on)
    signal termRequested

    implicitWidth: pageWidth
    implicitHeight: header.height + 14 + viewport.height

    // ---- selector ------------------------------------------------------
    Item {
        id: header

        width: parent.width
        height: 58

        // the lock: a latching key that keeps the plate down
        Key {
            id: lockKey

            anchors.verticalCenter: keyRow.verticalCenter
            width: 34
            height: 44
            latch: true
            led: true
            lit: root.locked
            icon: root.locked ? "lock" : "lock_open"
            iconSize: 18
            onClicked: root.lockRequested(!root.locked)
        }

        // the rotary switch: a hex nut whose pointer swings to the page
        Item {
            id: knob

            x: lockKey.width + 12
            width: 46
            height: 46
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
                    y: -3
                    width: 2
                    height: 5
                    color: index === root.tab ? Colours.hazard : Colours.overlay0
                    transform: Rotation {
                        origin.x: 1
                        origin.y: knob.height / 2 + 3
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
                        path: Geom.hex(23, 23, 19)
                    }
                }
                ShapePath {
                    fillColor: Colours.crust
                    strokeColor: Colours.edge
                    strokeWidth: 1
                    PathPolyline {
                        path: Geom.hex(23, 23, 11)
                    }
                }
                // the pointer
                ShapePath {
                    strokeColor: Colours.hazard
                    strokeWidth: 3
                    capStyle: ShapePath.FlatCap
                    fillColor: "transparent"
                    PathPolyline {
                        path: [Qt.point(23, 5), Qt.point(23, 16)]
                    }
                }
            }

            WheelHandler {
                onWheel: event => root.tabRequested(Math.max(0, Math.min(root.pages.length - 1, root.tab + (event.angleDelta.y < 0 ? 1 : -1))))
            }
        }

        Row {
            id: keyRow

            anchors.left: knob.right
            anchors.leftMargin: 18
            y: 2
            spacing: 8

            Repeater {
                model: root.pages

                Key {
                    id: key

                    required property var modelData
                    required property int index

                    width: root.keyWidth
                    height: 44
                    latch: true
                    led: true
                    lit: index === root.tab
                    onClicked: root.tabRequested(index)

                    Txt {
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: 3 + key.travel
                        text: "0" + (key.index + 1)
                        color: key.lit ? Colours.hazard : Colours.engraving
                        font.pixelSize: Tokens.font.small
                        font.weight: Font.Bold
                    }
                    Txt {
                        anchors.left: parent.left
                        anchors.leftMargin: 30
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: 3 + key.travel
                        text: key.modelData.name
                        label: true
                        font.letterSpacing: 0.6
                        color: key.lit ? Colours.bright : key.hovered ? Colours.text : Colours.label
                        font.pixelSize: Tokens.font.small
                    }
                }
            }
        }

        // the rail under the keys, and the carriage that runs along it
        Rectangle {
            id: rail

            x: keyRow.x
            y: keyRow.y + 50
            width: keyRow.width
            height: 2
            color: Colours.surface1
        }
        Rectangle {
            id: carriage

            readonly property real target: keyRow.x + root.tab * (root.keyWidth + 8) + 12
            x: target
            y: rail.y - 1
            width: root.keyWidth - 24
            height: 4
            color: Colours.accent

            Behavior on x {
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
            width: 34
            height: 44
            latch: true
            led: true
            lamp: Colours.coolant
            lit: root.termOpen
            icon: "terminal"
            iconSize: 18
            onClicked: root.termRequested()
        }

        Column {
            anchors.right: termKey.visible ? termKey.left : parent.right
            anchors.rightMargin: termKey.visible ? 12 : 0
            anchors.verticalCenter: keyRow.verticalCenter
            spacing: 3

            Txt {
                anchors.right: parent.right
                text: "AUX CONSOLE"
                label: true
                color: Colours.text
                font.letterSpacing: Tokens.font.trackingWide
            }
            Txt {
                anchors.right: parent.right
                // (the unit's name gives way to the terminal's key)
                text: (termKey.visible ? "" : Config.plant.unitName + "  //  ") + (root.tab + 1) + " OF " + root.pages.length
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
        }
    }

    // ---- pages -----------------------------------------------------------
    Item {
        id: viewport

        y: header.height + 14
        width: root.pageWidth
        height: root.currentPage?.implicitHeight ?? 300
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
                live: root.active && root.tab === 0
                onOpenPage: t => root.tabRequested(t)
            }
            MediaPage {
                x: (root.pageWidth + root.pageGap)
                width: root.pageWidth
                live: root.active && root.tab === 1
            }
            PerformancePage {
                x: (root.pageWidth + root.pageGap) * 2
                width: root.pageWidth
                live: root.active && root.tab === 2
            }
            WeatherPage {
                x: (root.pageWidth + root.pageGap) * 3
                width: root.pageWidth
                live: root.active && root.tab === 3
            }
            OperatorPage {
                x: (root.pageWidth + root.pageGap) * 4
                width: root.pageWidth
                live: root.active && root.tab === 4
            }
        }
    }
}
