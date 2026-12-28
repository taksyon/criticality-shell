// modules/apps/RackKeys.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The apparatus keys (an AppRack's), `columns` to a row, as the rack's plate
// and the launcher's APPARATUS tab show them: a big key each, the picked
// one lit in its lamp colour. Taller than the room it is given, it scrolls
// (and keeps the picked key in view). A click says `launched`; the keyboard
// is its holder's, which moves `current` with move().
Item {
    id: root

    required property AppRack rack
    readonly property var shown: rack.shown
    property int columns: 5
    // rows instead of keys: one to a line, its icon and its name, and on
    // hover a line saying what it is, beside it (`tipsLeft`: which side)
    property bool list: false
    property bool tipsLeft: false
    // a list no narrower than this (its holder's title line), else as wide
    // as its longest name needs
    property real least: 0
    // the row the pointer is on
    property Item over: null
    // how many stand across
    readonly property int across: list ? 1 : columns
    readonly property real gapY: list ? Tokens.s(4) : Tokens.s(8)
    // a row: as tall as its legend needs
    readonly property real rowHeight: Math.max(Tokens.s(30), Math.ceil(widest.implicitHeight) + Tokens.s(14)) + Tokens.s(3)
    readonly property real cellWidth: list ? gridWidth : tileWidth
    readonly property real cellHeight: list ? rowHeight : tileHeight
    readonly property bool atStart: scroller.atYBeginning
    readonly property bool atEnd: scroller.atYEnd
    // the key picked by the keyboard, in `shown`
    property int current: 0
    // the picked key is lit (while the keyboard is here)
    property bool showPick: true

    // a key fits the longest legend at any font scale (one of more than 12
    // letters stands on two lines, so that a single long name doesn't make
    // every key wider)
    readonly property real tileWidth: Math.max(Tokens.s(88), Math.ceil(widest.implicitWidth) + Tokens.s(16))
    readonly property real tileHeight: Tokens.s(24) + Tokens.s(8) + Math.ceil(widest.implicitHeight) + Tokens.s(12) * 2 + Tokens.s(3)
    // a row of the list: the lamp strip, its icon and the longest name
    readonly property real listWidth: Math.max(least, Tokens.s(16) + rowIcon.implicitWidth + Tokens.s(12) + Math.ceil(longest.implicitWidth) + Tokens.s(14))
    // the full row across, however few are found
    readonly property real gridWidth: list ? listWidth : tileWidth * columns + Tokens.s(8) * (columns - 1)
    readonly property real gridHeight: grid.height

    signal launched(string key)

    // the height of every key that can stand, however few a search finds:
    // the rack's plate keeps it, so the search line doesn't move under the
    // eye at each letter typed (the keys found stand at the top)
    // (a list keeps the grid's height, so the plate is one size either
    // way, and scrolls in it)
    readonly property int fullRows: Math.ceil(rack.available.length / columns)
    readonly property real fullHeight: fullRows > 0 ? tileHeight * fullRows + Tokens.s(8) * (fullRows - 1) : none.implicitHeight

    implicitWidth: gridWidth
    implicitHeight: Math.max(fullHeight, none.implicitHeight)

    // the height for so many rows of the grid at the most: what a plate
    // that scrolls the rest keeps
    function keptHeight(rows: int): real {
        const n = Math.min(rows, fullRows);
        return Math.max(n > 0 ? tileHeight * n + Tokens.s(8) * (n - 1) : 0, none.implicitHeight);
    }

    onListChanged: scroller.contentY = 0

    onShownChanged: current = Math.max(0, Math.min(current, shown.length - 1))

    // the most keys that fit across `room`
    function fit(room: real): int {
        return Math.max(1, Math.floor((room + Tokens.s(8)) / (tileWidth + Tokens.s(8))));
    }

    function move(dx: int, dy: int): void {
        const n = shown.length;
        if (n === 0)
            return;
        if (dy !== 0) {
            const columns = across;
            const next = current + dy * columns;
            // up off the top row, down off the bottom: stay put
            if (next >= 0 && next < n)
                current = next;
            else if (dy > 0 && Math.floor(current / columns) < Math.floor((n - 1) / columns))
                current = n - 1; // into a short last row
        } else {
            current = (current + dx + n) % n;
        }
    }

    // the one picked, to start with Enter
    function picked(): var {
        return shown[current] ?? null;
    }

    // the widest line of a legend, for the keys' width
    Txt {
        id: widest

        visible: false
        text: root.rack.apps.reduce((a, b) => (b.name.length > 12 ? b.name.split(" ") : [b.name]).reduce((x, y) => y.length > x.length ? y : x, a), "")
        label: true
        font.pixelSize: Tokens.font.tiny
        font.weight: Font.Bold
    }

    // the longest name, for the list's column of them (on one line there)
    Txt {
        id: longest

        visible: false
        text: root.rack.apps.reduce((a, b) => b.name.length > a.length ? b.name : a, "")
        label: true
        font.pixelSize: Tokens.font.tiny
        font.weight: Font.Bold
    }

    // a row's icon, for its width
    Icon {
        id: rowIcon

        visible: false
        text: "apps"
        size: 18
    }

    // what the row under the pointer is, beside the plate
    SetTip {
        parent: root.over ?? root
        want: root.list && root.over !== null
        x: root.tipsLeft ? -implicitWidth - Tokens.s(20) : root.gridWidth + Tokens.s(20)
        y: ((parent?.height ?? 0) - implicitHeight) / 2
        text: root.over?.modelData?.about ?? ""
    }

    // taller than the screen (a large font scale on a short
    // screen): the plate stops at the top and its keys scroll
    Flickable {
        id: scroller

        Coast {
            target: scroller
        }

        width: grid.width
        height: parent.height
        contentWidth: grid.width
        contentHeight: grid.height
        clip: contentHeight > height
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        Grid {
            id: grid

            columns: root.across
            columnSpacing: Tokens.s(8)
            rowSpacing: root.gapY
            // the full row across, however few are found
            width: root.gridWidth

            Repeater {
                model: root.shown

                Item {
                    id: tile

                    required property var modelData
                    required property int index
                    readonly property bool picked: root.showPick && index === root.current
                    // the pointer over it: a neutral lift (the lamp is the
                    // pick's alone, the one Enter starts)
                    readonly property bool hovered: mouse.containsMouse && !picked
                    // the picked key's face, and the ink that reads on it
                    // (worked out for the pick alone; pressed, it darkens a
                    // little and its ink follows)
                    readonly property color lit: picked ? Colours.lampLit(modelData.lamp) : Colours.plateRaised
                    readonly property color face: picked && mouse.pressed ? Colours.mix(lit, Colours.crust, 0.2) : lit
                    readonly property color ink: picked ? Colours.inkOn(face) : Colours.text
                    readonly property real skirt: Tokens.s(3)
                    readonly property real cut: Tokens.s(8)

                    width: root.cellWidth
                    height: root.cellHeight

                    // the picked key keeps in view in a
                    // scrolling plate
                    onPickedChanged: if (picked && scroller.interactive) {
                        if (y < scroller.contentY)
                            scroller.contentY = y;
                        else if (y + height > scroller.contentY + scroller.height)
                            scroller.contentY = y + height - scroller.height;
                    }

                    CutBox {
                        y: tile.skirt
                        width: parent.width
                        height: parent.height - tile.skirt
                        tl: tile.cut
                        br: tile.cut
                        color: Colours.crust
                        borderColor: Colours.edge
                    }

                    Item {
                        width: parent.width
                        height: parent.height - tile.skirt
                        y: mouse.pressed ? tile.skirt : 0

                        Behavior on y {
                            Anim {
                                duration: Tokens.anim.fast
                            }
                        }

                        CutBox {
                            anchors.fill: parent
                            tl: tile.cut
                            br: tile.cut
                            // the pick lit by its lamp, standing out from
                            // every other key; the pointer only lifts a key
                            // a little (as see-through as the rest)
                            color: tile.picked ? tile.face : mouse.pressed ? Colours.surface0 : tile.hovered ? Colours.alpha(Colours.mix(Colours.surfaceContainer, Colours.text, 0.08), Colours.plateRaised.a) : Colours.plateRaised
                            borderColor: tile.picked ? tile.modelData.lamp : tile.hovered ? Colours.edgeStrong : Colours.edge
                        }

                        // the lamp strip over the legend (down a row's
                        // near end in a list)
                        Rectangle {
                            x: root.list ? Tokens.s(5) : tile.cut + Tokens.s(4)
                            y: root.list ? tile.cut + Tokens.s(2) : Tokens.s(5)
                            width: root.list ? 2 : parent.width - tile.cut * 2 - Tokens.s(8)
                            height: root.list ? parent.height - tile.cut - Tokens.s(6) : 2
                            // lit for the pick only; dark otherwise
                            color: tile.picked ? tile.ink : Colours.alpha(Colours.edge, 0.35)
                        }

                        // a row of the list: icon and name
                        Row {
                            visible: root.list
                            x: Tokens.s(16)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.s(12)

                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: tile.modelData.icon
                                size: 18
                                fill: tile.picked ? 1 : 0
                                color: tile.picked ? tile.ink : tile.hovered ? Colours.bright : Colours.text
                            }
                            Txt {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.ceil(longest.implicitWidth)
                                text: tile.modelData.name
                                label: true
                                font.pixelSize: Tokens.font.tiny
                                font.weight: Font.Bold
                                color: tile.picked ? tile.ink : tile.hovered ? Colours.bright : Colours.label
                            }
                        }

                        Column {
                            visible: !root.list
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: Tokens.s(2)
                            // (closer over a legend of two lines, which
                            // then fits the same key)
                            spacing: legend.lineCount > 1 ? 0 : Tokens.s(6)

                            Icon {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: tile.modelData.icon
                                size: 24
                                fill: tile.picked ? 1 : 0
                                color: tile.picked ? tile.ink : tile.hovered ? Colours.bright : Colours.text
                            }
                            Txt {
                                id: legend

                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.min(implicitWidth, root.tileWidth - Tokens.s(8))
                                wrapMode: Text.WordWrap
                                maximumLineCount: 2
                                lineHeight: 0.9
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignHCenter
                                text: tile.modelData.name
                                label: true
                                font.pixelSize: Tokens.font.tiny
                                font.weight: Font.Bold
                                color: tile.picked ? tile.ink : tile.hovered ? Colours.bright : Colours.label
                            }
                        }
                    }

                    MouseArea {
                        id: mouse

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: {
                            if (containsMouse)
                                root.over = tile;
                            else if (root.over === tile)
                                root.over = null;
                        }
                        onPressed: Sounds.play("key-down")
                        onReleased: Sounds.play("key-up")
                        onClicked: root.launched(tile.modelData.key)
                    }
                }
            }
        }
    }

    // where the rows stand, where there are more than fit
    Rectangle {
        objectName: "rackScroll"
        visible: scroller.contentHeight > scroller.height + 1
        x: root.width + Tokens.s(5)
        y: scroller.visibleArea.yPosition * scroller.height
        width: 2
        height: Math.max(Tokens.s(12), scroller.visibleArea.heightRatio * scroller.height)
        color: Colours.alpha(Colours.hazard, 0.6)
    }

    // nothing found
    Txt {
        id: none

        visible: root.shown.length === 0
        text: "NO SUCH APPARATUS"
        label: true
        color: Colours.engraving
    }
}
