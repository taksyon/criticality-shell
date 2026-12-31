// modules/drawers/PlateGrips.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// The grips along a plate's free edges, for a plate whose entry in
// services/ShellPlates.qml gives `sizing`: the pointer over one shows a
// resize cursor and lights the edge, a drag sizes the plate (kept in
// PlateSizes), and a double click gives that edge's length back to the
// plate's default. The frame makes one per such plate and hangs it on the
// plate's item, so it is mirrored with the plate and inside its plate's
// hitbox (already in the input mask). A plate needs no code of its own
// for it but reading its size from PlateSizes.
// A plate that stays centred, or level with its slot, moves both its edges
// at once. One the operator put somewhere along the frame (its `placing`,
// PlateMover) keeps its other edge where it is instead, as a window does.
Item {
    id: root

    required property ShellPlate entry
    required property Item plate
    // what the entry says now: null while the plate can't be sized (away)
    readonly property var spec: plate && entry.sizing ? entry.sizing(plate) : null
    readonly property Item box: spec?.box ?? null
    // how far the drawn plate's body sits inside its box on each side (the
    // gussets where it meets the frame), so the grips and the lit edge
    // stay on the plate itself: `inset` for top and bottom alike, or
    // `margins` {left, top, right, bottom}
    readonly property real inset: spec?.inset ?? 0
    readonly property var margins: spec?.margins ?? ({})
    readonly property real marginLeft: margins.left ?? 0
    readonly property real marginTop: margins.top ?? inset
    readonly property real marginRight: margins.right ?? 0
    readonly property real marginBottom: margins.bottom ?? inset
    // how far into the plate a grip reaches
    readonly property real reach: Tokens.s(7)

    parent: plate
    z: 1001
    x: (box?.x ?? 0) + marginLeft
    y: (box?.y ?? 0) + marginTop
    width: Math.max(0, (box?.width ?? 0) - marginLeft - marginRight)
    height: Math.max(0, (box?.height ?? 0) - marginTop - marginBottom)
    visible: spec !== null && width > 0 && height > 0

    // the free edges by name, as a string: `spec` is a new object at every
    // step of a drag, and a new list for a model would make the grips
    // again under the pointer that holds one
    readonly property string edgeNames: spec ? Object.keys(spec.edges).join(" ") : ""

    // how many of its grips the pointer is on (two where they meet in a
    // corner): told to PlateSizes, for a plate the pointer brought out
    property int over: 0
    onOverChanged: {
        if (over > 0)
            PlateSizes.gripped = entry.key;
        else if (PlateSizes.gripped === entry.key)
            PlateSizes.gripped = "";
    }
    Component.onDestruction: if (PlateSizes.gripped === entry.key)
        PlateSizes.gripped = ""

    Repeater {
        model: root.edgeNames ? root.edgeNames.split(" ") : []

        MouseArea {
            id: grip

            required property string modelData
            readonly property bool across: modelData === "left" || modelData === "right"
            readonly property string axis: across ? "w" : "h"
            // a pull outward grows the plate: by `gain` for each px (2 for a
            // plate centred on that axis, so the edge keeps under the pointer)
            readonly property real gain: root.spec?.edges[modelData] ?? 1
            readonly property real outward: modelData === "left" || modelData === "top" ? -1 : 1
            property real from: 0
            property real start: 0
            // the edge across from it, where the plate was put along this
            // axis (null: it wasn't), and the most it can then grow to
            property var anchor: null
            property real room: 0

            // where the plate stands along this grip's axis, if that is
            // one it can be put along and was
            function standing(): var {
                const put = root.entry.placing ? root.entry.placing(root.plate) : null;
                return put && (put.axis === "x") === across && PlateSizes.placed(root.entry.key, put.axis) ? put : null;
            }
            function extent(): real {
                return across ? root.box.width : root.box.height;
            }

            x: modelData === "right" ? parent.width - width : 0
            y: modelData === "bottom" ? parent.height - height : 0
            width: across ? root.reach : parent.width
            height: across ? parent.height : root.reach
            hoverEnabled: true
            cursorShape: across ? Qt.SizeHorCursor : Qt.SizeVerCursor
            preventStealing: true

            function along(mouse: var): real {
                const p = mapToItem(root.plate, mouse.x, mouse.y);
                return across ? p.x : p.y;
            }

            onPressed: mouse => {
                Sounds.play("tick");
                from = along(mouse);
                start = across ? root.spec.width : root.spec.height;
                const put = standing();
                anchor = !put ? null : outward < 0 ? put.at + extent() : put.at;
                room = !put ? 0 : outward < 0 ? put.at - put.from : put.to - put.at;
                PlateSizes.held = root.entry.key;
                Stacking.raise(root.entry.key);
            }
            onReleased: PlateSizes.held = ""
            onCanceled: PlateSizes.held = ""
            // (a grip that goes with the pointer on it never says it left)
            property bool counted: false
            function count(on: bool): void {
                if (on === counted)
                    return;
                counted = on;
                root.over += on ? 1 : -1;
            }
            onContainsMouseChanged: count(containsMouse)
            onVisibleChanged: if (!visible)
                count(false)
            // (put away under the pointer: a plate going in with an edge held)
            Component.onDestruction: {
                count(false);
                if (pressed && PlateSizes.held === root.entry.key)
                    PlateSizes.held = "";
            }
            onPositionChanged: mouse => {
                if (!pressed || !root.spec)
                    return;
                const i = across ? 0 : 1;
                const want = start + (along(mouse) - from) * outward * (anchor === null ? gain : 1);
                const most = anchor === null ? root.spec.most[i] : Math.min(root.spec.most[i], start + room);
                PlateSizes.set(root.entry.key, axis, Math.max(root.spec.least[i], Math.min(most, want)));
                // (put again for its new length: its place is a part of
                // the run that length leaves)
                const put = anchor === null ? null : standing();
                if (put && put.to - put.from >= 1)
                    PlateSizes.put(root.entry.key, put.axis, ((outward < 0 ? anchor - extent() : anchor) - put.from) / (put.to - put.from));
            }
            onDoubleClicked: PlateSizes.reset(root.entry.key, axis)

            // the lit edge: a hairline on the plate's rim while the pointer
            // is on the grip, brighter while it drags
            Rectangle {
                x: grip.modelData === "right" ? parent.width - width : 0
                y: grip.modelData === "bottom" ? parent.height - height : 0
                width: grip.across ? Tokens.s(2) : parent.width
                height: grip.across ? parent.height : Tokens.s(2)
                color: Colours.secondary
                opacity: grip.pressed ? 0.9 : grip.containsMouse ? 0.55 : 0
            }

            // its length while it drags, in plate units, the right way
            // round on a mirrored plate
            Rectangle {
                visible: grip.pressed
                anchors.centerIn: parent
                width: readout.implicitWidth + Tokens.s(12)
                height: readout.implicitHeight + Tokens.s(6)
                color: Colours.surfaceContainerHigh
                border.width: 1
                border.color: Colours.secondary
                transform: Scale {
                    origin.x: readout.parent.width / 2
                    xScale: root.plate.mirrored === true ? -1 : 1
                }

                Txt {
                    id: readout

                    anchors.centerIn: parent
                    label: true
                    color: Colours.secondary
                    text: (grip.across ? "W " : "H ") + Math.round((grip.across ? root.spec?.width ?? 0 : root.spec?.height ?? 0) / Tokens.sf(1))
                }
            }
        }
    }
}
