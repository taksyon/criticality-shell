// components/PlateMenu.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services

// A menu drawn as a plate that rises from the key it belongs to: cut
// corners, a lit rim, the row under the pointer or the keys lit, the
// chosen row marked with a lamp. Put it over the whole of what it may be
// drawn in (it fills its parent, and a press outside the plate puts it
// away); it opens upward from `anchor`, is kept inside its parent and
// scrolls when it is taller than the room over the key.
//
// items: [{label, detail, head, lit, enabled}] (`head`: a heading, not a
// choice; `lit`: the one chosen now, where the keys begin, unless it is
// marked `aside`: a choice of another kind over the menu's own). Keys reach it from whatever has the
// keyboard: hand them to `keyPressed(event)`, which takes Up, Down, Home,
// End, Enter and Escape and says whether it did. Escape only puts the
// menu away (`dismissed`): what holds the menu decides nothing else.
Item {
    id: root

    property Item anchor: null
    property var items: []
    property string title
    property color accent: Colours.peach
    property real rowHeight: Tokens.s(28)
    property real margin: Tokens.s(4)
    property real gap: Tokens.s(6)
    property int current: -1
    signal picked(int index)
    signal dismissed

    // where the key is, in the menu's own space (read again whenever the
    // menu opens or what it is drawn in changes size)
    readonly property point at: {
        visible;
        width;
        height;
        return anchor ? anchor.mapToItem(root, 0, 0) : Qt.point(0, height);
    }

    function pickable(i: int): bool {
        const it = items[i];
        return !!it && !it.head && it.enabled !== false;
    }
    function step(by: int): void {
        let i = current;
        for (let n = 0; n < items.length; n++) {
            i = (i + by + items.length) % items.length;
            if (pickable(i)) {
                current = i;
                show(i);
                return;
            }
        }
    }
    function home(): void {
        current = items.findIndex(it => it.lit && !it.head && !it.aside);
        if (!pickable(current))
            step(1);
        show(current);
    }
    // keeps a row the keys went to in sight
    function show(i: int): void {
        const r = rows.itemAt(i);
        if (!r)
            return;
        if (r.y < view.contentY)
            view.contentY = r.y;
        else if (r.y + r.height > view.contentY + view.height)
            view.contentY = r.y + r.height - view.height;
    }
    // a row taken, by the pointer or the keys: it clicks as a menu's does
    function take(i: int): void {
        Sounds.play("key-down", 0.7);
        picked(i);
    }
    function keyPressed(event: var): bool {
        if (!visible)
            return false;
        switch (event.key) {
        case Qt.Key_Up:
            step(-1);
            break;
        case Qt.Key_Down:
        case Qt.Key_Tab:
            step(1);
            break;
        case Qt.Key_Home:
            current = -1;
            step(1);
            break;
        case Qt.Key_End:
            current = 0;
            step(-1);
            break;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (pickable(current))
                take(current);
            break;
        case Qt.Key_Escape:
            dismissed();
            break;
        default:
            return false;
        }
        return true;
    }

    anchors.fill: parent
    onVisibleChanged: if (visible)
        Qt.callLater(home)
    onItemsChanged: if (visible && !pickable(current))
        home()

    // a press anywhere but on the plate puts it away
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: root.dismissed()
        onWheel: wheel => wheel.accepted = true
    }

    Item {
        id: plate

        objectName: "plateMenu"
        readonly property real pad: Tokens.s(6)
        readonly property real head: root.title !== "" ? Tokens.s(22) : 0

        width: Math.min(root.width - root.margin * 2, Math.max(root.anchor?.width ?? 0, Tokens.s(150), measure.implicitWidth + Tokens.s(52)))
        height: Math.min(Math.max(Tokens.s(40), root.at.y - root.gap - root.margin), list.height + head + pad * 2)
        x: Math.max(root.margin, Math.min(root.width - width - root.margin, root.at.x))
        y: Math.max(root.margin, root.at.y - root.gap - height)

        // (the plate's own presses stop here)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }
        CutBox {
            anchors.fill: parent
            tl: Tokens.s(8)
            br: Tokens.s(8)
            color: Colours.plateRaised
            borderColor: Colours.alpha(root.accent, 0.55)
        }
        // the lit strip along the top, cut short before the corner
        Rectangle {
            x: Tokens.s(10)
            y: 1
            width: parent.width - Tokens.s(20)
            height: Tokens.s(2)
            color: root.accent
        }
        // and a short tick at the foot, over the key it came from
        Rectangle {
            x: Math.max(Tokens.s(4), Math.min(parent.width - width - Tokens.s(10), root.at.x - plate.x + (root.anchor?.width ?? 0) / 2 - width / 2))
            y: parent.height - height - 1
            width: Tokens.s(18)
            height: Tokens.s(2)
            color: Colours.alpha(root.accent, 0.7)
        }
        Txt {
            visible: root.title !== ""
            x: Tokens.s(12)
            y: Tokens.s(6)
            width: parent.width - Tokens.s(24)
            text: root.title
            label: true
            elide: Text.ElideRight
            color: root.accent
            font.pixelSize: Tokens.font.tiny
        }

        Flickable {
            id: view

            x: plate.pad
            y: plate.pad + plate.head
            width: parent.width - plate.pad * 2
            height: parent.height - plate.pad * 2 - plate.head
            clip: true
            contentWidth: width
            contentHeight: list.height
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: list

                width: view.width

                Repeater {
                    id: rows

                    model: root.items

                    Item {
                        id: row

                        required property var modelData
                        required property int index
                        readonly property bool head: !!modelData.head
                        readonly property bool on: root.current === index && !head
                        readonly property bool ok: root.pickable(index)

                        objectName: head ? "plateMenuHead" : "plateMenuRow"
                        width: list.width
                        height: head ? Tokens.s(20) : root.rowHeight

                        Rectangle {
                            visible: row.on
                            anchors.fill: parent
                            color: Colours.alpha(root.accent, 0.14)
                            border.color: Colours.alpha(root.accent, 0.6)
                            border.width: 1
                        }
                        Rectangle {
                            visible: row.on
                            width: Tokens.s(2)
                            height: parent.height
                            color: root.accent
                        }
                        // the lamp of the one chosen now
                        Rectangle {
                            visible: !row.head
                            x: Tokens.s(8)
                            anchors.verticalCenter: parent.verticalCenter
                            width: Tokens.s(6)
                            height: Tokens.s(6)
                            color: row.modelData.lit ? root.accent : "transparent"
                            border.color: row.modelData.lit ? root.accent : Colours.edge
                            border.width: 1
                        }
                        Txt {
                            id: rowLabel

                            x: row.head ? Tokens.s(6) : Tokens.s(22)
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, parent.width - x - Tokens.s(8))
                            text: row.modelData.label
                            label: true
                            elide: Text.ElideRight
                            font.pixelSize: Tokens.font.tiny
                            font.weight: row.head ? Font.Normal : Font.Bold
                            color: row.head ? Colours.alpha(root.accent, 0.8) : !row.ok ? Colours.engraving : row.on || row.modelData.lit ? Colours.bright : Colours.text
                        }
                        Txt {
                            visible: !row.head && text !== ""
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.s(8)
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, parent.width - rowLabel.x - rowLabel.width - Tokens.s(20))
                            horizontalAlignment: Text.AlignRight
                            text: row.modelData.detail ?? ""
                            label: true
                            elide: Text.ElideRight
                            font.pixelSize: Tokens.font.tiny
                            color: Colours.engraving
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: row.ok
                            hoverEnabled: true
                            onEntered: root.current = row.index
                            onClicked: root.take(row.index)
                        }
                    }
                }
            }

            Coast {
                target: view
            }
        }
    }
    // as wide as the widest row wants, and no narrower than its key
    Column {
        id: measure

        visible: false

        Repeater {
            model: root.items

            Txt {
                required property var modelData

                text: modelData.label + (modelData.detail ? "      " + modelData.detail : "")
                label: true
                font.pixelSize: Tokens.font.tiny
                font.weight: Font.Bold
            }
        }
        Txt {
            text: root.title
            label: true
            font.pixelSize: Tokens.font.tiny
        }
    }
}
