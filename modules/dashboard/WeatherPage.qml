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
    // inside a Panel's padding
    readonly property real inner: width - Tokens.s(14) * 2

    implicitHeight: col.implicitHeight

    onLiveChanged: if (live)
        Weather.touch()

    function hhmm(d: var): string {
        return d ? Qt.formatTime(d, Time.twentyFour ? "HH:mm" : "h:mm AP") : "--:--";
    }

    Column {
        id: col

        width: root.width
        spacing: Tokens.s(12)

        Panel {
            id: env

            width: root.width
            title: "Environmental Monitoring"
            tag: (Weather.place ? Weather.place.toUpperCase() : "—") + (Weather.updated.getTime() > 0 ? "  //  " + root.hhmm(Weather.updated) : "")
            accent: Colours.ion

            Item {
                width: root.inner
                height: Tokens.s(150)

                // ---- no data --------------------------------------------
                Column {
                    visible: !root.now
                    anchors.centerIn: parent
                    spacing: Tokens.s(12)

                    Txt {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Weather.loading ? "ACQUIRING SENSOR LINK…" : Weather.error ? "SENSOR FAULT · " + Weather.error.toUpperCase() : "NO DATA"
                        label: true
                        color: Weather.error ? Colours.hazard : Colours.engraving
                    }
                    Key {
                        visible: !Weather.loading
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Tokens.s(120)
                        height: Tokens.s(34)
                        text: "RETRY"
                        icon: "refresh"
                        onClicked: Weather.refresh()
                    }
                }

                // ---- current reading -------------------------------------
                Row {
                    visible: !!root.now
                    height: parent.height
                    spacing: Tokens.s(26)

                    Item {
                        id: reading

                        // what the legends beside the icon may take: they
                        // run on into the gap before the divider
                        readonly property real room: width - bigIcon.width

                        width: Tokens.s(300)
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
                            anchors.leftMargin: Tokens.s(16)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.s(6)

                            Display {
                                padX: Tokens.s(10)
                                padY: Tokens.s(8)

                                SevenSegment {
                                    height: Tokens.s(56)
                                    width: implicitWidth
                                    text: root.now ? Math.round(root.now.temp) + "°" : ""
                                    color: Colours.displayHazard
                                    glow: Tokens.s(10)
                                }
                            }
                            FitTxt {
                                room: reading.room
                                text: (root.desc?.text ?? "") + (root.now?.outlook ? " · " + root.now.outlook : "")
                                label: true
                                color: Colours.text
                                px: Tokens.font.small
                            }
                            FitTxt {
                                room: reading.room
                                text: root.now ? "FEELS " + Math.round(root.now.feels) + Weather.unit + (root.today ? "   H " + Math.round(root.today.max) + "°  L " + Math.round(root.today.min) + "°" : "") : ""
                                label: true
                                px: Tokens.font.tiny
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
                        // the bezel's centre: above the legend
                        readonly property real cx: width / 2
                        readonly property real cy: height / 2 - Tokens.s(8)

                        width: Tokens.s(150)
                        height: parent.height

                        Shape {
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer

                            ShapePath {
                                strokeColor: Colours.edgeStrong
                                strokeWidth: 1
                                fillColor: Colours.mantle
                                PathPolyline {
                                    path: Geom.hex(vane.cx, vane.cy, Tokens.sf(62))
                                }
                            }
                            ShapePath {
                                strokeColor: Colours.edge
                                strokeWidth: 1
                                fillColor: "transparent"
                                PathPolyline {
                                    path: Geom.hex(vane.cx, vane.cy, Tokens.sf(54))
                                }
                            }
                        }

                        Repeater {
                            model: 16

                            Rectangle {
                                required property int index
                                x: vane.width / 2 - width / 2
                                y: vane.cy - Tokens.s(50)
                                width: index % 4 ? 1 : 2
                                height: index % 4 ? Tokens.s(4) : Tokens.s(8)
                                color: index % 4 ? Colours.engraving : Colours.label
                                transform: Rotation {
                                    origin.x: 1
                                    origin.y: Tokens.s(50)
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
                                x: vane.cx + Math.sin(a) * Tokens.sf(36) - width / 2
                                y: vane.cy - Math.cos(a) * Tokens.sf(36) - height / 2
                                text: modelData
                                label: true
                                color: index === 0 ? Colours.accent : Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                            }
                        }

                        // needle points where the wind comes FROM
                        Shape {
                            id: needle

                            // (its pivot is its middle)
                            readonly property real mx: width / 2
                            readonly property real my: height / 2

                            x: vane.cx - Tokens.s(6)
                            y: vane.cy - Tokens.s(46)
                            width: Tokens.s(6) * 2
                            height: Tokens.s(46) * 2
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
                                    path: [Qt.point(needle.mx, 0), Qt.point(needle.mx + Tokens.sf(5), needle.my - Tokens.sf(6)), Qt.point(needle.mx, needle.my), Qt.point(needle.mx - Tokens.sf(5), needle.my - Tokens.sf(6)), Qt.point(needle.mx, 0)]
                                }
                            }
                            ShapePath {
                                strokeWidth: 0
                                strokeColor: "transparent"
                                fillColor: Colours.surface2
                                PathPolyline {
                                    path: [Qt.point(needle.mx, needle.my), Qt.point(needle.mx + Tokens.sf(4), needle.my + Tokens.sf(6)), Qt.point(needle.mx + Tokens.sf(2), needle.height), Qt.point(needle.mx - Tokens.sf(2), needle.height), Qt.point(needle.mx - Tokens.sf(4), needle.my + Tokens.sf(6)), Qt.point(needle.mx, needle.my)]
                                }
                            }
                        }

                        Rectangle {
                            x: vane.cx - Tokens.s(5)
                            y: vane.cy - Tokens.s(5)
                            width: Tokens.s(5) * 2
                            height: Tokens.s(5) * 2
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
                        width: root.inner - Tokens.s(300) - Tokens.s(150) - Tokens.s(26) * 4 - 2
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.s(12)

                        Column {
                            width: parent.width
                            spacing: Tokens.s(4)

                            Item {
                                width: parent.width
                                height: Tokens.s(12)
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
                                height: Tokens.s(8)
                                cells: 32
                                value: (root.now?.humidity ?? 0) / 100
                                colour: Colours.coolant
                            }
                        }

                        Column {
                            width: parent.width
                            spacing: Tokens.s(4)

                            Item {
                                width: parent.width
                                height: Tokens.s(12)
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
                                height: Tokens.s(8)

                                RodBar {
                                    anchors.fill: parent
                                    cells: 32
                                    value: Math.max(0, Math.min(1, ((root.now?.pressure ?? 950) - 950) / 100))
                                    colour: Colours.ion
                                }
                                Rectangle {
                                    x: parent.width * 0.63 - 1
                                    y: -Tokens.s(3)
                                    width: 2
                                    height: parent.height + Tokens.s(6)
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
                            spacing: Tokens.s(4)

                            Item {
                                width: parent.width
                                height: Tokens.s(12)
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
                                height: Tokens.s(10)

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
                                        height: index % 4 ? Tokens.s(4) : Tokens.s(8)
                                        color: Colours.engraving
                                    }
                                }
                                Rectangle {
                                    visible: day.t >= 0 && day.t <= 1
                                    x: parent.width * day.t - width / 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Tokens.s(10)
                                    height: Tokens.s(10)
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
                // the plot's height; the hour legends go under it
                readonly property real plot: Tokens.s(88)

                width: root.inner
                height: Tokens.s(108)

                // the plot sits behind glass; the hour legends stay
                // engraved on the plate below it
                Display {
                    x: -Tokens.s(4)
                    y: -Tokens.s(4)
                    width: parent.width + Tokens.s(4) * 2
                    height: rec.plot + Tokens.s(5)
                }

                Repeater {
                    model: Weather.hourly

                    Rectangle {
                        required property var modelData
                        required property int index
                        x: index * rec.slot + 2
                        y: rec.plot - height
                        width: rec.slot - 4
                        height: Math.max(1, Tokens.sf(30) * modelData.rain / 100)
                        color: Colours.alpha(Colours.displayIon, modelData.rain > 50 ? 0.7 : 0.35)
                    }
                }

                StripChart {
                    x: rec.slot / 2
                    width: parent.width - rec.slot
                    height: rec.plot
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
                    y: Tokens.s(76)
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
                        y: Tokens.s(94)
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
                    y: rec.plot
                    color: Colours.displayEdge
                }
            }
        }

        // ---- five day tiles --------------------------------------------------
        Row {
            id: tiles

            readonly property real room: root.width - spacing * 4
            readonly property int base: Math.floor(room / 5)
            readonly property int over: room - base * 5

            spacing: Tokens.s(10)

            Repeater {
                model: Weather.daily.slice(1, 6)

                Item {
                    id: tile

                    required property var modelData
                    required property int index
                    readonly property var d: Weather.describe(modelData.code, true)

                    // (whole px: the odd ones over go to the first tiles)
                    width: tiles.base + (index < tiles.over ? 1 : 0)
                    height: Tokens.s(96)

                    CutBox {
                        metal: "plate"
                        anchors.fill: parent
                        tr: Tokens.s(12)
                        bl: Tokens.s(12)
                        color: Colours.plate
                        borderColor: Colours.edge
                    }
                    Rectangle {
                        x: 0
                        y: Tokens.s(10)
                        width: Tokens.s(3)
                        height: Tokens.s(20)
                        color: tile.modelData.rain > 50 ? Colours.ion : Colours.hazard
                    }

                    Txt {
                        x: Tokens.s(12)
                        y: Tokens.s(10)
                        text: Qt.formatDate(tile.modelData.date, "ddd").toUpperCase()
                        label: true
                        color: Colours.text
                        font.weight: Font.Bold
                    }
                    Txt {
                        x: Tokens.s(12)
                        y: Tokens.s(24)
                        text: Qt.formatDate(tile.modelData.date, "dd MMM").toUpperCase()
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    Icon {
                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.s(16)
                        y: Tokens.s(10)
                        text: tile.d.icon
                        size: 30
                        color: Colours.hazard
                    }
                    Row {
                        x: Tokens.s(12)
                        y: Tokens.s(52)
                        spacing: Tokens.s(8)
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
                        x: Tokens.s(12)
                        y: Tokens.s(76)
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
