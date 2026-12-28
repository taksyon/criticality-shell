// modules/maps/MapGlass.qml
pragma ComponentBehavior: Bound

import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The map on the display glass, and the hand on it: a drag moves it and
// lets it coast, two fingers on the touchpad do too, a mouse wheel, a pinch
// and a double click zoom about the pointer. Over it are the mark, the
// scale, the coordinates under the pointer, the zoom keys, whose map it is
// (which has to be on show) and, when tiles don't come, why.
Rectangle {
    id: root

    // somebody can see it: tiles may be asked for
    property bool seen: false
    property bool hasKeys: false
    readonly property alias map: view
    // for the rig's probe, which has no touchpad
    readonly property PinchHandler pinch: pincher
    // the pointer on it, or the middle
    readonly property bool pointing: hand.containsMouse
    readonly property point aim: pointing ? Qt.point(hand.mouseX, hand.mouseY) : Qt.point(view.width / 2, view.height / 2)

    // a right click there
    signal menuAsked(real x, real y)

    color: Colours.display
    border.width: 1
    border.color: Colours.displayEdge

    // ---- moving --------------------------------------------------------
    // The speed it goes on at, px/s, let go of or pushed by a key; and the
    // last tenth of a second's moves ({ t, x, y }), which give it.
    property real vx: 0
    property real vy: 0
    property var recent: []

    function still(): void {
        stroke.stop();
        vx = vy = 0;
        recent = [];
    }
    function drag(dx: real, dy: real): void {
        const now = Date.now();
        view.pan(dx, dy);
        recent = recent.filter(s => now - s.t <= 100).concat([
            {
                t: now,
                x: dx,
                y: dy
            }
        ]);
    }
    function letGo(): void {
        const now = Date.now(), last = recent.filter(s => now - s.t <= 100);
        recent = [];
        if (!Config.scroll.coast || last.length < 2)
            return;
        const span = Math.max(0.03, (now - last[0].t) / 1000);
        const held = v => Math.max(-5000, Math.min(5000, v));
        vx = held(last.reduce((a, s) => a + s.x, 0) / span);
        vy = held(last.reduce((a, s) => a + s.y, 0) / span);
    }
    // so many px on, by a key: it slides there and comes to rest
    function push(dx: real, dy: real): void {
        if (!Config.scroll.coast || Tokens.anim.speed <= 0)
            return view.pan(dx, dy);
        stroke.stop();
        const held = (v, d) => Math.max(-1200, Math.min(1200, v + d * 4));
        vx = held(vx, dx);
        vy = held(vy, dy);
    }
    FrameAnimation {
        running: (root.vx !== 0 || root.vy !== 0) && root.seen
        onTriggered: {
            const dt = Math.min(frameTime, 0.05), k = Math.exp(-dt * 4);
            view.pan(root.vx * dt, root.vy * dt);
            root.vx *= k;
            root.vy *= k;
            if (Math.abs(root.vx) + Math.abs(root.vy) < 20)
                root.vx = root.vy = 0;
        }
    }

    // ---- zooming -------------------------------------------------------
    property real owed: 0
    property point about: Qt.point(0, 0)
    // (moved by `stroke` alone)
    property real near: 0
    onNearChanged: view.zoomTo(near, about.x, about.y)

    // to the next whole level (where the tiles are at their own size), or
    // the one after for each more
    function step(n: int, at: point): void {
        if (n === 0)
            return;
        const from = stroke.running ? stroke.to : view.zoom;
        const to = Math.max(view.least, Math.min(view.most, n > 0 ? Math.floor(from + 0.001) + n : Math.ceil(from - 0.001) + n));
        still();
        about = at;
        stroke.from = view.zoom;
        stroke.to = to;
        stroke.start();
    }
    NumberAnimation {
        id: stroke

        target: root
        property: "near"
        duration: Tokens.anim.normal
        easing.type: Easing.OutCubic
        onFinished: view.zoomTo(to, root.about.x, root.about.y)
    }

    MapView {
        id: view

        objectName: "mapsView"
        anchors.fill: parent
        anchors.margins: 1
        clip: true
        source: Config.maps.tiles
        live: root.seen
        plain: Maps.plain
        paper: Colours.display
        ink: Colours.displayText
        line: Colours.displayGrid

        MouseArea {
            id: hand

            property point from: Qt.point(0, 0)

            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: pressedButtons & Qt.LeftButton ? Qt.ClosedHandCursor : Qt.CrossCursor
            onPressed: mouse => {
                root.still();
                from = Qt.point(mouse.x, mouse.y);
                if (mouse.button === Qt.RightButton)
                    root.menuAsked(mouse.x, mouse.y);
            }
            onPositionChanged: mouse => {
                if (!(pressedButtons & Qt.LeftButton))
                    return;
                root.drag(mouse.x - from.x, mouse.y - from.y);
                from = Qt.point(mouse.x, mouse.y);
            }
            onReleased: mouse => {
                if (mouse.button === Qt.LeftButton)
                    root.letGo();
            }
            onDoubleClicked: mouse => {
                if (mouse.button === Qt.LeftButton)
                    root.step(1, Qt.point(mouse.x, mouse.y));
            }
            onWheel: w => {
                // a mouse wheel zooms, a level a notch
                if (w.phase === Qt.NoScrollPhase)
                    return root.step(Scroll.notches(root, w, true), Qt.point(w.x, w.y));
                // two fingers move it, as far as they go
                if (w.phase === Qt.ScrollBegin) {
                    if (!Scroll.windowKnown)
                        Scroll.probeWindow();
                    root.still();
                } else if (w.phase === Qt.ScrollEnd) {
                    if (root.recent.length > 0)
                        root.letGo();
                } else {
                    root.vx = root.vy = 0;
                    const k = Scroll.gain(true) / 12;
                    root.drag(w.angleDelta.x * k, w.angleDelta.y * k);
                }
            }
        }
        // (taken here, the pinch never gets to the window's own, which
        // would magnify the lot)
        PinchHandler {
            id: pincher

            target: null
            onActiveChanged: root.still()
            onScaleChanged: delta => {
                if (delta > 0)
                    view.zoomTo(view.zoom + Math.log2(delta), centroid.position.x, centroid.position.y);
            }
        }

        // ---- the mark ------------------------------------------------
        Item {
            id: pin

            readonly property var at: Maps.mark
            readonly property point spot: at && view.step >= 0 ? view.pointOf(at.lat, at.lon) : Qt.point(-1000, -1000)

            objectName: "mapsMark"
            visible: at !== null && spot.x > -Tokens.t(300) && spot.x < view.width + Tokens.t(40) && spot.y > -Tokens.t(10) && spot.y < view.height + Tokens.t(60)
            x: Math.round(spot.x)
            y: Math.round(spot.y)

            // (the glyph's point is at its foot, a twelfth of it up)
            Icon {
                id: needle

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: -Math.round(height / 12)
                text: "location_on"
                size: Tokens.ti(36)
                fill: 1
                color: Colours.displayAccent
                style: Text.Outline
                styleColor: Colours.display
            }
            Rectangle {
                visible: title.text !== ""
                x: Tokens.t(16)
                y: -Tokens.t(34)
                width: title.width + Tokens.t(14)
                height: title.implicitHeight + Tokens.t(8)
                color: Colours.alpha(Colours.display, 0.88)
                border.width: 1
                border.color: Colours.displayEdge

                Txt {
                    id: title

                    x: Tokens.t(7)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Tokens.t(240))
                    elide: Text.ElideRight
                    text: pin.at?.name ?? ""
                    color: Colours.displayText
                    font.pixelSize: Tokens.font.small
                }
            }
        }

        // the scale, and where the pointer is
        Legend {
            anchors.left: parent.left
            anchors.bottom: parent.bottom

            Item {
                id: ruler

                // the longest round length that has room
                readonly property real metres: {
                    const most = Tokens.t(120) * view.metresPerPixel;
                    const ten = Math.pow(10, Math.floor(Math.log10(most)));
                    return (most >= 5 * ten ? 5 : most >= 2 * ten ? 2 : 1) * ten;
                }
                readonly property string said: {
                    const miles = metres / 1609.344, feet = metres / 0.3048;
                    const short_ = n => String(Number(n.toPrecision(2)));
                    return (metres >= 1000 ? metres / 1000 + " km" : metres + " m") + " · " + (miles >= 0.2 ? short_(miles) + " mi" : short_(feet) + " ft");
                }

                objectName: "mapsScale"
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(bar.width, scaleText.implicitWidth)
                height: scaleText.implicitHeight + Tokens.t(6)

                Txt {
                    id: scaleText

                    text: ruler.said
                    color: Colours.displayText
                    font.pixelSize: Tokens.font.tiny
                }
                Rectangle {
                    id: bar

                    objectName: "mapsScaleBar"
                    y: parent.height - height
                    width: ruler.metres / view.metresPerPixel
                    height: Tokens.t(2)
                    color: Colours.displayText
                }
                Repeater {
                    model: 2

                    Rectangle {
                        required property int index

                        x: index * (bar.width - width)
                        y: bar.y - Tokens.t(3)
                        width: bar.height
                        height: Tokens.t(5)
                        color: Colours.displayText
                    }
                }
            }
            Txt {
                readonly property point place: view.step >= 0 ? view.placeAt(root.aim.x, root.aim.y) : Qt.point(0, 0)

                objectName: "mapsPointer"
                anchors.verticalCenter: parent.verticalCenter
                text: Maps.written(place.y, place.x)
                color: root.pointing ? Colours.displayCoolant : Colours.displayLabel
                fades: false
                font.family: Tokens.font.fixed
                font.pixelSize: Tokens.font.small
            }
        }

        // whose map it is: its licence and the tile server's rules want
        // this in sight
        Legend {
            anchors.right: parent.right
            anchors.bottom: parent.bottom

            Txt {
                objectName: "mapsCredit"
                text: "© OpenStreetMap contributors"
                color: credit.containsMouse ? Colours.displayCoolant : Colours.displayText
                font.pixelSize: Tokens.font.tiny

                MouseArea {
                    id: credit

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Maps.visit("https://www.openstreetmap.org/copyright")
                }
            }
        }

        // why there are no tiles
        Legend {
            objectName: "mapsTrouble"
            visible: view.trouble !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            y: Tokens.t(10)
            border.width: 1
            border.color: Colours.displayHazard

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: "cloud_off"
                size: Tokens.ti(16)
                color: Colours.displayHazard
            }
            Txt {
                objectName: "mapsTroubleText"
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, view.width - Tokens.t(160))
                wrapMode: Text.Wrap
                text: view.trouble === "offline" ? "Offline: only tiles kept from before are shown" : view.trouble === "address" ? "maps.tiles is no tile server's address: it needs {z}, {x} and {y}" : "The tile server refuses (HTTP " + view.trouble + "): asked again later"
                color: Colours.displayText
                font.pixelSize: Tokens.font.small
            }
        }

        // ---- the keys on it ------------------------------------------
        Rectangle {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.t(10)
            width: rail.width + Tokens.t(6)
            height: rail.height + Tokens.t(6)
            color: Colours.alpha(Colours.base, 0.92)
            border.width: 1
            border.color: Colours.edge

            // (between the keys the pointer is not on the map)
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onWheel: w => w.accepted = true
            }
            Column {
                id: rail

                x: Tokens.t(3)
                y: Tokens.t(3)
                spacing: Tokens.t(3)

                SetToolButton {
                    objectName: "mapsIn"
                    enabled: view.zoom < view.most
                    focusPolicy: Qt.NoFocus
                    glyph: "add"
                    tip: "Nearer  +"
                    onClicked: root.step(1, Qt.point(view.width / 2, view.height / 2))
                }
                SetToolButton {
                    objectName: "mapsOut"
                    enabled: view.zoom > view.least
                    focusPolicy: Qt.NoFocus
                    glyph: "remove"
                    tip: "Farther  -"
                    onClicked: root.step(-1, Qt.point(view.width / 2, view.height / 2))
                }
                SetToolButton {
                    objectName: "mapsHome"
                    enabled: Maps.homeKnown
                    focusPolicy: Qt.NoFocus
                    glyph: "home"
                    tip: "Where the weather is for  Home"
                    onClicked: Maps.goHome()
                }
            }
        }
    }

    // ---- over the map --------------------------------------------
    // a small dark plate a legend stands on
    component Legend: Rectangle {
        default property alias face: inside.data

        width: inside.width + Tokens.t(14)
        height: inside.height + Tokens.t(8)
        color: Colours.alpha(Colours.display, 0.85)

        Row {
            id: inside

            x: Tokens.t(7)
            y: Tokens.t(4)
            spacing: Tokens.t(10)
        }
    }

    FocusEdge {
        on: root.hasKeys
        tone: Colours.displayCoolant
    }
}
