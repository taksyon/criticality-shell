pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Criticality
import qs.config
import qs.services
import qs.components

// WEATHER: environmental monitoring outside the containment building.
// Current reading and a wind vane; humidity, barometer and a daylight track;
// a 24 hour recorder with precipitation bars; then five day tiles.
// Data: Open-Meteo, located by Config.dashboard.weather.location or the
// public IP (see services/Weather.qml).
Item {
    id: root

    property bool live: false
    readonly property var now: Weather.current
    readonly property var desc: now ? Weather.describe(now.code, now.isDay) : null
    readonly property var today: Weather.daily[0] ?? null
    readonly property real inner: width - 28

    implicitHeight: col.implicitHeight

    onLiveChanged: if (live)
        Weather.touch()

    function hhmm(d: var): string {
        return d ? Qt.formatTime(d, Time.twentyFour ? "HH:mm" : "h:mm AP") : "--:--";
    }

    Column {
        id: col

        width: root.width
        spacing: 12

        Panel {
            id: env

            width: root.width
            title: "Environmental Monitoring"
            tag: (Weather.place ? Weather.place.toUpperCase() : "—") + (Weather.updated.getTime() > 0 ? "  //  " + root.hhmm(Weather.updated) : "")
            accent: Colours.ion

            Item {
                width: root.inner
                height: 150

                // ---- no data --------------------------------------------
                Column {
                    visible: !root.now
                    anchors.centerIn: parent
                    spacing: 12

                    Txt {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Weather.loading ? "ACQUIRING SENSOR LINK…" : Weather.error ? "SENSOR FAULT · " + Weather.error.toUpperCase() : "NO DATA"
                        label: true
                        color: Weather.error ? Colours.hazard : Colours.engraving
                    }
                    Key {
                        visible: !Weather.loading
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 120
                        height: 34
                        text: "RETRY"
                        icon: "refresh"
                        onClicked: Weather.refresh()
                    }
                }

                // ---- current reading -------------------------------------
                Row {
                    visible: !!root.now
                    height: parent.height
                    spacing: 26

                    Item {
                        width: 300
                        height: parent.height

                        Icon {
                            id: bigIcon

                            anchors.verticalCenter: parent.verticalCenter
                            text: root.desc?.icon ?? ""
                            size: 72
                            color: Colours.hazard
                        }
                        Column {
                            anchors.left: bigIcon.right
                            anchors.leftMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6

                            Display {
                                padX: 10
                                padY: 8

                                SevenSegment {
                                    height: 56
                                    width: implicitWidth
                                    text: root.now ? Math.round(root.now.temp) + "°" : ""
                                    color: Colours.displayHazard
                                    glow: 10
                                }
                            }
                            Txt {
                                text: (root.desc?.text ?? "") + (root.now?.outlook ? " · " + root.now.outlook : "")
                                label: true
                                color: Colours.text
                                font.pixelSize: Tokens.font.small
                            }
                            Txt {
                                text: root.now ? "FEELS " + Math.round(root.now.feels) + Weather.unit + (root.today ? "   H " + Math.round(root.today.max) + "°  L " + Math.round(root.today.min) + "°" : "") : ""
                                label: true
                                font.pixelSize: Tokens.font.tiny
                            }
                        }
                    }

                    Divider {
                        vertical: true
                        height: parent.height
                    }

                    // wind vane: a hex bezel with a servo-driven needle
                    Item {
                        id: vane

                        readonly property real dir: root.now?.windDir ?? 0

                        width: 150
                        height: parent.height

                        Shape {
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer

                            ShapePath {
                                strokeColor: Colours.edgeStrong
                                strokeWidth: 1
                                fillColor: Colours.mantle
                                PathPolyline {
                                    path: Geom.hex(vane.width / 2, vane.height / 2 - 8, 62)
                                }
                            }
                            ShapePath {
                                strokeColor: Colours.edge
                                strokeWidth: 1
                                fillColor: "transparent"
                                PathPolyline {
                                    path: Geom.hex(vane.width / 2, vane.height / 2 - 8, 54)
                                }
                            }
                        }

                        Repeater {
                            model: 16

                            Rectangle {
                                required property int index
                                x: vane.width / 2 - width / 2
                                y: vane.height / 2 - 8 - 50
                                width: index % 4 ? 1 : 2
                                height: index % 4 ? 4 : 8
                                color: index % 4 ? Colours.engraving : Colours.label
                                transform: Rotation {
                                    origin.x: 1
                                    origin.y: 50
                                    angle: parent.index * 22.5
                                }
                            }
                        }

                        Repeater {
                            model: ["N", "E", "S", "W"]

                            Txt {
                                required property int index
                                required property string modelData
                                readonly property real a: index * Math.PI / 2
                                x: vane.width / 2 + Math.sin(a) * 36 - width / 2
                                y: vane.height / 2 - 8 - Math.cos(a) * 36 - height / 2
                                text: modelData
                                label: true
                                color: index === 0 ? Colours.accent : Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                            }
                        }

                        // needle points where the wind comes FROM
                        Shape {
                            id: needle

                            x: vane.width / 2 - 6
                            y: vane.height / 2 - 8 - 46
                            width: 12
                            height: 92
                            rotation: vane.dir
                            preferredRendererType: Shape.CurveRenderer

                            Behavior on rotation {
                                Anim {
                                    duration: 900 * Tokens.anim.speed
                                }
                            }

                            ShapePath {
                                strokeWidth: 0
                                strokeColor: "transparent"
                                fillColor: Colours.hazard
                                PathPolyline {
                                    path: [Qt.point(6, 0), Qt.point(11, 40), Qt.point(6, 46), Qt.point(1, 40), Qt.point(6, 0)]
                                }
                            }
                            ShapePath {
                                strokeWidth: 0
                                strokeColor: "transparent"
                                fillColor: Colours.surface2
                                PathPolyline {
                                    path: [Qt.point(6, 46), Qt.point(10, 52), Qt.point(8, 92), Qt.point(4, 92), Qt.point(2, 52), Qt.point(6, 46)]
                                }
                            }
                        }

                        Rectangle {
                            x: vane.width / 2 - 5
                            y: vane.height / 2 - 8 - 5
                            width: 10
                            height: 10
                            rotation: 45
                            color: Colours.crust
                            border.color: Colours.edgeStrong
                        }

                        Txt {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            text: root.now ? Weather.compass(root.now.windDir) + "  " + Math.round(root.now.wind) + " " + Weather.speedUnit : ""
                            label: true
                            color: Colours.text
                            font.pixelSize: Tokens.font.tiny
                        }
                    }

                    Divider {
                        vertical: true
                        height: parent.height
                    }

                    // gauges column
                    Column {
                        width: root.inner - 300 - 150 - 26 * 4 - 2
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 12

                        Column {
                            width: parent.width
                            spacing: 4

                            Item {
                                width: parent.width
                                height: 12
                                Txt {
                                    text: "HUMIDITY"
                                    label: true
                                    font.pixelSize: Tokens.font.tiny
                                }
                                Txt {
                                    anchors.right: parent.right
                                    text: root.now ? Math.round(root.now.humidity) + " %" : ""
                                    color: Colours.coolant
                                    font.pixelSize: Tokens.font.small
                                    font.weight: Font.Bold
                                }
                            }
                            RodBar {
                                width: parent.width
                                height: 8
                                cells: 32
                                value: (root.now?.humidity ?? 0) / 100
                                colour: Colours.coolant
                            }
                        }

                        Column {
                            width: parent.width
                            spacing: 4

                            Item {
                                width: parent.width
                                height: 12
                                Txt {
                                    text: "BAROMETER"
                                    label: true
                                    font.pixelSize: Tokens.font.tiny
                                }
                                Txt {
                                    anchors.right: parent.right
                                    text: root.now ? Math.round(root.now.pressure) + " hPa" : ""
                                    color: Colours.ion
                                    font.pixelSize: Tokens.font.small
                                    font.weight: Font.Bold
                                }
                            }
                            // 950..1050 hPa, with a nominal mark at 1013
                            Item {
                                width: parent.width
                                height: 8

                                RodBar {
                                    anchors.fill: parent
                                    cells: 32
                                    value: Math.max(0, Math.min(1, ((root.now?.pressure ?? 950) - 950) / 100))
                                    colour: Colours.ion
                                }
                                Rectangle {
                                    x: parent.width * 0.63 - 1
                                    y: -3
                                    width: 2
                                    height: parent.height + 6
                                    color: Colours.label
                                }
                            }
                        }

                        // daylight track: sunrise .. sunset, with the sun's carriage
                        Column {
                            id: day

                            readonly property real t: {
                                const d = root.today;
                                if (!d)
                                    return -1;
                                const n = Time.now.getTime();
                                return (n - d.sunrise.getTime()) / Math.max(1, d.sunset.getTime() - d.sunrise.getTime());
                            }

                            width: parent.width
                            spacing: 4

                            Item {
                                width: parent.width
                                height: 12
                                Txt {
                                    text: "▲ " + root.hhmm(root.today?.sunrise)
                                    label: true
                                    color: Colours.hazard
                                    font.pixelSize: Tokens.font.tiny
                                }
                                Txt {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "DAYLIGHT"
                                    label: true
                                    font.pixelSize: Tokens.font.tiny
                                }
                                Txt {
                                    anchors.right: parent.right
                                    text: root.hhmm(root.today?.sunset) + " ▼"
                                    label: true
                                    color: Colours.accentDim
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                            Item {
                                width: parent.width
                                height: 10

                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width
                                    height: 2
                                    color: Colours.surface1
                                }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width * Math.max(0, Math.min(1, day.t))
                                    height: 2
                                    color: Colours.hazard
                                }
                                Repeater {
                                    model: 9
                                    Rectangle {
                                        required property int index
                                        x: index * (parent.width - 1) / 8
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 1
                                        height: index % 4 ? 4 : 8
                                        color: Colours.engraving
                                    }
                                }
                                Rectangle {
                                    visible: day.t >= 0 && day.t <= 1
                                    x: parent.width * day.t - width / 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 10
                                    height: 10
                                    rotation: 45
                                    color: Colours.hazard
                                    border.color: Colours.crust
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---- 24 hour recorder ---------------------------------------------
        Panel {
            width: root.width
            title: "24H Recorder"
            tag: "TEMP " + Weather.unit + "  ·  PRECIP %"
            accent: Colours.hazard

            Item {
                id: rec

                readonly property var temps: Weather.hourly.map(h => h.temp)
                readonly property real lo: temps.length ? Math.min(...temps) - 2 : 0
                readonly property real hi: temps.length ? Math.max(...temps) + 2 : 1
                readonly property real slot: width / 24

                width: root.inner
                height: 108

                // the plot sits behind glass; the hour legends stay
                // engraved on the plate below it
                Display {
                    x: -4
                    y: -4
                    width: parent.width + 8
                    height: 88 + 5
                }

                Repeater {
                    model: Weather.hourly

                    Rectangle {
                        required property var modelData
                        required property int index
                        x: index * rec.slot + 2
                        y: 88 - height
                        width: rec.slot - 4
                        height: Math.max(1, 30 * modelData.rain / 100)
                        color: Colours.alpha(Colours.displayIon, modelData.rain > 50 ? 0.7 : 0.35)
                    }
                }

                StripChart {
                    x: rec.slot / 2
                    width: parent.width - rec.slot
                    height: 88
                    capacity: 24
                    lo: rec.lo
                    hi: rec.hi
                    samples: rec.temps
                    filled: false
                    lineWidth: 2
                    color: Colours.displayHazard
                    penColor: Colours.displayText
                    gridColor: Colours.displayGrid
                    backgroundColor: "transparent"
                    borderColor: "transparent"
                    gridColumns: 8
                    gridRows: 3
                }

                Txt {
                    y: 0
                    text: Math.round(rec.hi - 2) + "°"
                    label: true
                    color: Colours.displayLabel
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    y: 76
                    text: Math.round(rec.lo + 2) + "°"
                    label: true
                    color: Colours.displayLabel
                    font.pixelSize: Tokens.font.tiny
                }

                Repeater {
                    model: Weather.hourly

                    Txt {
                        required property var modelData
                        required property int index
                        visible: index % 3 === 0
                        x: index * rec.slot + rec.slot / 2 - width / 2
                        y: 94
                        text: Qt.formatTime(modelData.time, Time.twentyFour ? "HH" : "h AP")
                        label: true
                        color: index === 0 ? Colours.hazard : Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                        font.letterSpacing: 0.5
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    y: 88
                    color: Colours.displayEdge
                }
            }
        }

        // ---- five day tiles --------------------------------------------------
        Row {
            spacing: 10

            Repeater {
                model: Weather.daily.slice(1, 6)

                Item {
                    id: tile

                    required property var modelData
                    required property int index
                    readonly property var d: Weather.describe(modelData.code, true)

                    width: (root.width - 40) / 5
                    height: 96

                    CutBox {
                        anchors.fill: parent
                        tr: 12
                        bl: 12
                        color: Colours.plate
                        borderColor: Colours.edge
                    }
                    Rectangle {
                        x: 0
                        y: 10
                        width: 3
                        height: 20
                        color: tile.modelData.rain > 50 ? Colours.ion : Colours.hazard
                    }

                    Txt {
                        x: 12
                        y: 10
                        text: Qt.formatDate(tile.modelData.date, "ddd").toUpperCase()
                        label: true
                        color: Colours.text
                        font.weight: Font.Bold
                    }
                    Txt {
                        x: 12
                        y: 24
                        text: Qt.formatDate(tile.modelData.date, "dd MMM").toUpperCase()
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    Icon {
                        anchors.right: parent.right
                        anchors.rightMargin: 16
                        y: 10
                        text: tile.d.icon
                        size: 30
                        color: Colours.hazard
                    }
                    Row {
                        x: 12
                        y: 52
                        spacing: 8
                        Txt {
                            text: Math.round(tile.modelData.max) + "°"
                            color: Colours.text
                            font.pixelSize: Tokens.font.large
                            font.weight: Font.Bold
                        }
                        Txt {
                            anchors.baseline: parent.children[0].baseline
                            text: Math.round(tile.modelData.min) + "°"
                            color: Colours.label
                            font.pixelSize: Tokens.font.small
                        }
                    }
                    Txt {
                        x: 12
                        y: 76
                        text: "PRECIP " + tile.modelData.rain + "%"
                        label: true
                        color: tile.modelData.rain > 50 ? Colours.ion : Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }
        }
    }
}
