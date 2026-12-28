// modules/maps/MapsPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// SITE SURVEY: the map (MapGlass.qml) beside the search and the saved places
// (PlacesList.qml), under a header with how it stands and its keys. The keys
// are for the mark, where there is one, and else for the middle of the map.
// Escape takes the mark off and does nothing else: the window shuts by its
// own close or IPC.
Item {
    id: root

    property bool seen: false
    readonly property alias map: glass.map
    // for the rig's probe
    readonly property alias glass: glass
    readonly property alias side: side

    // what the keys are for: the mark, or the middle
    readonly property var spot: Maps.mark ?? ({
            lat: map.latitude,
            lon: map.longitude,
            name: ""
        })
    readonly property string which: Maps.mark ? "the mark" : "the middle of the map"

    function takeKeys(): void {
        desk.forceActiveFocus();
    }
    function save(lat: real, lon: real, name: string): void {
        const at = Maps.add(name, lat, lon, map.zoom);
        if (at >= 0)
            side.nameNow(at);
    }

    // ---- where it was left ---------------------------------------------
    property bool begun: false

    function begin(): void {
        if (begun || !Maps.loaded || map.width <= 0 || map.height <= 0)
            return;
        begun = true;
        const v = Maps.view;
        const h = Maps.home;
        if (v)
            map.show(v.lat, v.lon, v.zoom ?? 12);
        else if (h)
            map.show(h.lat, h.lon, 12);
        else
            map.show(30, 0, 2.5);
    }
    // (once it has come to rest, and as the window or the shell goes)
    function keep(): void {
        if (begun)
            Maps.keepView(map.latitude, map.longitude, map.zoom);
    }
    Timer {
        id: rested

        interval: 1000
        onTriggered: root.keep()
    }
    Connections {
        target: root.map

        function onMoved(): void {
            if (root.begun)
                rested.restart();
        }
        function onWidthChanged(): void {
            Qt.callLater(root.begin);
        }
        function onHeightChanged(): void {
            Qt.callLater(root.begin);
        }
    }
    Connections {
        target: Maps

        function onLoadedChanged(): void {
            root.begin();
        }
        function onWent(lat: real, lon: real, zoom: real): void {
            root.begin();
            glass.still();
            root.map.show(lat, lon, zoom);
        }
    }
    Connections {
        target: LastCall

        function onCalled(): void {
            root.keep();
            Maps.flush();
        }
    }
    Component.onCompleted: {
        Maps.pane = root;
        begin();
        takeKeys();
    }
    Component.onDestruction: {
        if (rested.running && map)
            keep();
        if (Maps.pane === root)
            Maps.pane = null;
    }

    // ---- keys ----------------------------------------------------------
    // (here and not on the map: what the lists have no use for comes up to
    // it, so a hit gone to by Enter can be saved by S)
    Keys.onPressed: event => keyed(event)

    function keyed(event: var): void {
        const k = event.key, far = Tokens.t(110);
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) {
            if (k !== Qt.Key_F || !(event.modifiers & Qt.ControlModifier))
                return;
            side.search();
        } else if (k === Qt.Key_Left || k === Qt.Key_H)
            glass.push(far, 0);
        else if (k === Qt.Key_Right || k === Qt.Key_L)
            glass.push(-far, 0);
        else if (k === Qt.Key_Up || k === Qt.Key_K)
            glass.push(0, far);
        else if (k === Qt.Key_Down || k === Qt.Key_J)
            glass.push(0, -far);
        else if (k === Qt.Key_Plus || k === Qt.Key_Equal)
            glass.step(1, glass.aim);
        else if (k === Qt.Key_Minus || k === Qt.Key_Underscore)
            glass.step(-1, glass.aim);
        else if (k === Qt.Key_Home)
            Maps.goHome();
        else if (k === Qt.Key_Slash)
            side.search();
        else if (k === Qt.Key_M)
            Maps.setMark(map.latitude, map.longitude, "");
        else if (k === Qt.Key_S)
            save(spot.lat, spot.lon, spot.name);
        else if (k === Qt.Key_Y)
            Maps.copy(spot.lat, spot.lon);
        else if (k === Qt.Key_O)
            Maps.browse(spot.lat, spot.lon, map.zoom);
        else if (k === Qt.Key_C)
            Maps.setPlain(!Maps.plain);
        else if (k === Qt.Key_Escape && Maps.mark)
            Maps.mark = null;
        else
            return;
        event.accepted = true;
    }

    // ---- header --------------------------------------------------------
    readonly property color lamp: map.trouble !== "" ? Colours.hazard : Colours.coolant

    Item {
        id: header

        x: Tokens.t(20)
        y: Tokens.t(16)
        width: parent.width - Tokens.t(40)
        height: Tokens.t(44)

        Rectangle {
            width: Tokens.t(4)
            height: parent.height
            color: root.lamp
        }
        Column {
            x: Tokens.t(14)
            width: Math.max(0, keys.x - x - Tokens.t(12))
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.t(3)

            Txt {
                width: parent.width
                elide: Text.ElideRight
                text: "SITE SURVEY"
                color: Colours.bright
                font.pixelSize: Tokens.font.large
                font.weight: Font.Bold
                font.letterSpacing: Tokens.font.trackingWide
            }
            Txt {
                objectName: "mapsStatus"
                width: parent.width
                elide: Text.ElideRight
                text: ["Zoom " + (Math.round(root.map.zoom * 10) / 10), root.map.trouble === "offline" ? "Offline" : root.map.trouble !== "" ? "No tiles" : root.map.missing > 0 ? "Fetching" : "On station"].join("  ·  ")
                label: true
                color: root.lamp
                font.pixelSize: Tokens.font.tiny
            }
        }
        Row {
            id: keys

            // (their icons say it where there is no room for the words)
            readonly property bool narrow: header.width < Tokens.t(720)

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.t(6)

            SetToolButton {
                objectName: "mapsPlain"
                glyph: "palette"
                checkable: true
                checked: Maps.plain
                tone: Colours.hazard
                tip: Maps.plain ? "In the scheme's colours  C" : "In the map's own colours  C"
                // (a control's own toggle unbinds `checked`)
                onClicked: {
                    Maps.setPlain(!Maps.plain);
                    checked = Qt.binding(() => Maps.plain);
                }
            }
            SetToolButton {
                objectName: "mapsCopy"
                glyph: "content_copy"
                tip: "Copy the coordinates of " + root.which + "  Y"
                onClicked: Maps.copy(root.spot.lat, root.spot.lon)
            }
            SetToolButton {
                objectName: "mapsBrowse"
                glyph: "open_in_new"
                tip: "Open " + root.which + " on openstreetmap.org  O"
                onClicked: Maps.browse(root.spot.lat, root.spot.lon, root.map.zoom)
            }
            SetButton {
                objectName: "mapsSave"
                glyph: "bookmark_add"
                text: keys.narrow ? "" : "SAVE PLACE"
                tip: "Keep " + root.which + " among the saved places  S"
                onClicked: root.save(root.spot.lat, root.spot.lon, root.spot.name)
            }
        }
    }

    // ---- the places, and the map ---------------------------------------
    Item {
        id: shelf

        x: header.x
        y: header.y + header.height + Tokens.t(12)
        width: Math.min(Tokens.t(280), header.width * 0.4)
        height: parent.height - y - Tokens.t(16)

        HoverFocus {
            onEntered: side.takeKeys()
        }
        PlacesList {
            id: side

            anchors.fill: parent
            anchors.margins: Tokens.t(6)
            onDone: root.takeKeys()
        }
        FocusEdge {
            on: side.hasKeys
        }
    }
    FocusScope {
        id: desk

        objectName: "mapsDesk"
        x: shelf.x + shelf.width + Tokens.t(10)
        y: shelf.y
        width: header.x + header.width - x
        height: shelf.height
        focus: true

        HoverFocus {
            when: !side.typing && !menu.visible
            onEntered: root.takeKeys()
        }
        MapGlass {
            id: glass

            anchors.fill: parent
            seen: root.seen
            hasKeys: desk.activeFocus || menu.visible
            onMenuAsked: (x, y) => {
                menu.place = map.placeAt(x, y);
                menu.popup(map, x, y);
            }
        }
    }
    MapMenu {
        id: menu

        pane: root
    }
}
