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
Item {
    id: root

    required property ShellPlate entry
    required property Item plate
    // what the entry says now: null while the plate can't be sized (away)
    readonly property var spec: plate && entry.sizing ? entry.sizing(plate) : null
    readonly property Item box: spec?.box ?? null
    // how far the drawn plate sits inside its box at the top and bottom
    // (the gussets where it meets the frame), so the grips and the lit
    // edge stay on the plate itself
    readonly property real inset: spec?.inset ?? 0
    // how far into the plate a grip reaches
    readonly property real reach: Tokens.s(7)

    parent: plate
    z: 1001
    x: box?.x ?? 0
    y: (box?.y ?? 0) + inset
    width: box?.width ?? 0
    height: Math.max(0, (box?.height ?? 0) - inset * 2)
    visible: spec !== null && width > 0 && height > 0

    Repeater {
        model: root.spec ? Object.keys(root.spec.edges) : []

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
                from = along(mouse);
                start = across ? root.spec.width : root.spec.height;
                Stacking.raise(root.entry.key);
            }
            onPositionChanged: mouse => {
                if (!pressed || !root.spec)
                    return;
                const i = across ? 0 : 1;
                const want = start + (along(mouse) - from) * outward * gain;
                PlateSizes.set(root.entry.key, axis, Math.max(root.spec.least[i], Math.min(root.spec.most[i], want)));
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
