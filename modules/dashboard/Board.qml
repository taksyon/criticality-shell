pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// The dashboard's face: a selector along the top (a hex-nut rotary switch,
// latching keys, and a carriage that runs along a rail to the chosen one),
// then the pages behind a shutter. Pages stand side by side and the strip is
// driven across, so changing page is a stroke, not a fade.
Item {
    id: root

    property int tab: 0
    // the plate is out: pages may poll
    property bool active: false
    readonly property var pages: [
        { name: "Dashboard", icon: "dashboard" },
        { name: "Media", icon: "queue_music" },
        { name: "Performance", icon: "speed" },
        { name: "Weather", icon: "cloud" }
    ]
    readonly property int pageWidth: 900
    readonly property int pageGap: 40
    readonly property Item currentPage: strip.children[tab] ?? null

    signal tabRequested(int tab)

    implicitWidth: pageWidth
    implicitHeight: header.height + 14 + viewport.height

    // ---- selector ------------------------------------------------------
    Item {
        id: header

        width: parent.width
        height: 58

        // the rotary switch: a hex nut whose pointer swings to the page
        Item {
            id: knob

            width: 46
            height: 46
            anchors.verticalCenter: keyRow.verticalCenter

            readonly property real angleFor: -60 + root.tab * 40
            property real angle: angleFor

            Behavior on angle {
                Actuate { duration: Tokens.anim.normal * 1.4 }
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
                        angle: -60 + index * 40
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

                    width: 150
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
                        anchors.leftMargin: 36
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: 3 + key.travel
                        text: key.modelData.name
                        label: true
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

            readonly property real target: keyRow.x + root.tab * 158 + 12
            x: target
            y: rail.y - 1
            width: 126
            height: 4
            color: Colours.accent

            Behavior on x {
                Actuate { duration: Tokens.anim.normal * 1.4 }
            }
        }

        Column {
            anchors.right: parent.right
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
                text: Config.plant.unitName + "  //  " + (root.tab + 1) + " OF " + root.pages.length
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
            Anim {}
        }

        Item {
            id: strip

            x: -root.tab * (root.pageWidth + root.pageGap)

            Behavior on x {
                Actuate {}
            }

            OverviewPage {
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
        }
    }
}
