// modules/tools/TrimCrop.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services

// The crop over TRIM VIDEO's picture (TrimDeck.qml lays it on the whole of
// it): what stays is clear and what goes is dimmed. Drag its sides or its
// corners, or the middle to move it; with a shape chosen it keeps that. It
// keeps nothing itself: it shows `part` and says where it is wanted.
Item {
    id: root

    // 0 to 1 of the picture either way
    property rect part: Qt.rect(0, 0, 1, 1)
    // the shape to keep, how much wider than high ("free": 0), and the
    // picture's own
    property real shape: 0
    property real pictureShape: 16 / 9
    readonly property real least: 0.05
    readonly property real grip: Tokens.s(14)

    signal held
    signal picked(rect part)
    signal letGo

    // the side a shape gives: how high a crop that wide is, both 0 to 1
    function highFor(wide: real): real {
        return wide * pictureShape / shape;
    }
    // the largest of a shape round the middle of the one there is
    function largest(ratio: real): rect {
        const h = Math.min(1, pictureShape / ratio), w = Math.min(1, ratio / pictureShape);
        const x = part.x + part.width / 2 - w / 2, y = part.y + part.height / 2 - h / 2;
        return Qt.rect(Math.max(0, Math.min(1 - w, x)), Math.max(0, Math.min(1 - h, y)), w, h);
    }

    // `from` with the hand moved by (dx, dy) on `where`: any of the sides
    // "l" "r" "t" "b" together, or "" for the whole of it
    function dragged(from: rect, where: string, dx: real, dy: real): rect {
        let l = from.x, t = from.y, r = from.x + from.width, b = from.y + from.height;
        if (where === "") {
            const x = Math.max(0, Math.min(1 - from.width, l + dx)), y = Math.max(0, Math.min(1 - from.height, t + dy));
            return Qt.rect(x, y, from.width, from.height);
        }
        if (where.includes("l"))
            l = Math.max(0, Math.min(r - least, l + dx));
        if (where.includes("r"))
            r = Math.min(1, Math.max(l + least, r + dx));
        if (where.includes("t"))
            t = Math.max(0, Math.min(b - least, t + dy));
        if (where.includes("b"))
            b = Math.min(1, Math.max(t + least, b + dy));
        if (shape <= 0)
            return Qt.rect(l, t, r - l, b - t);
        // held to the shape from the side or corner across, or about the
        // middle of a side; as much of it as there is room for
        const flat = where.includes("l") || where.includes("r");
        const cy = from.y + from.height / 2, cx = from.x + from.width / 2;
        const mostHigh = where.includes("t") ? b : where.includes("b") ? 1 - t : 2 * Math.min(cy, 1 - cy);
        const mostWide = where.includes("l") ? r : where.includes("r") ? 1 - l : 2 * Math.min(cx, 1 - cx);
        let w = flat ? r - l : (b - t) * shape / pictureShape;
        w = Math.min(w, mostWide, mostHigh * shape / pictureShape);
        const h = highFor(w);
        const x = where.includes("l") ? r - w : where.includes("r") ? l : cx - w / 2;
        const y = where.includes("t") ? b - h : where.includes("b") ? t : cy - h / 2;
        return Qt.rect(x, y, w, h);
    }

    // what goes
    Repeater {
        model: [[0, 0, 1, root.part.y], [0, root.part.y + root.part.height, 1, 1 - root.part.y - root.part.height], [0, root.part.y, root.part.x, root.part.height], [root.part.x + root.part.width, root.part.y, 1 - root.part.x - root.part.width, root.part.height]]

        Rectangle {
            required property var modelData

            x: modelData[0] * root.width
            y: modelData[1] * root.height
            width: modelData[2] * root.width
            height: modelData[3] * root.height
            color: Colours.alpha(Colours.crust, 0.7)
        }
    }
    Item {
        id: box

        objectName: "trimCropBox"
        x: root.part.x * root.width
        y: root.part.y * root.height
        width: root.part.width * root.width
        height: root.part.height * root.height

        // (dark under light, to be seen on any picture)
        Rectangle {
            anchors.fill: parent
            anchors.margins: -1
            color: "transparent"
            border.width: 4
            border.color: Colours.alpha(Colours.crust, 0.6)
        }
        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.width: 2
            border.color: Colours.uranium
        }
        // the corners
        Repeater {
            model: 4

            Rectangle {
                required property int index

                x: index % 2 ? box.width - width : 0
                y: index > 1 ? box.height - height : 0
                width: Tokens.s(9)
                height: Tokens.s(9)
                color: Colours.uranium
            }
        }
        // thirds
        Repeater {
            model: 4

            Rectangle {
                required property int index
                readonly property bool level: index > 1

                x: level ? 0 : Math.round(box.width * (index + 1) / 3)
                y: level ? Math.round(box.height * (index - 1) / 3) : 0
                width: level ? box.width : 1
                height: level ? 1 : box.height
                color: Colours.alpha(Colours.uranium, 0.35)
            }
        }
    }
    MouseArea {
        id: hand

        property string where: ""
        property bool holds: false
        property real pressX: 0
        property real pressY: 0
        property rect from

        // the sides under a place, "-" for outside the crop
        function under(mx: real, my: real): string {
            const l = box.x, t = box.y, r = box.x + box.width, b = box.y + box.height, g = root.grip;
            if (mx < l - g || mx > r + g || my < t - g || my > b + g)
                return "-";
            // (in one hardly larger than its grips the middle is a third)
            const gx = Math.min(g, box.width / 3), gy = Math.min(g, box.height / 3);
            return (mx < l + gx ? "l" : mx > r - gx ? "r" : "") + (my < t + gy ? "t" : my > b - gy ? "b" : "");
        }

        anchors.fill: parent
        anchors.margins: -root.grip
        hoverEnabled: true
        cursorShape: {
            const w = holds ? where : under(mouseX - root.grip, mouseY - root.grip);
            return w === "-" ? Qt.ArrowCursor : w === "" ? Qt.SizeAllCursor : w === "l" || w === "r" ? Qt.SizeHorCursor : w === "t" || w === "b" ? Qt.SizeVerCursor : w === "lt" || w === "rb" ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor;
        }
        onPressed: mouse => {
            where = under(mouse.x - root.grip, mouse.y - root.grip);
            if (where === "-")
                return;
            Sounds.play("tick");
            pressX = mouse.x;
            pressY = mouse.y;
            from = root.part;
            holds = true;
            root.held();
        }
        onPositionChanged: mouse => {
            if (holds)
                root.picked(root.dragged(from, where, (mouse.x - pressX) / root.width, (mouse.y - pressY) / root.height));
        }
        onReleased: end()
        onCanceled: end()
        function end(): void {
            if (!holds)
                return;
            holds = false;
            root.letGo();
        }
    }
}
