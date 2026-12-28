// modules/drawers/PlateMover.qml
import QtQuick
import qs.config
import qs.services

// What a plate is taken hold of by to be dragged along the edge of the
// frame it comes out of, for a plate whose entry in
// services/ShellPlates.qml gives `placing`: the gussets that brace it into
// the frame, and the bare strip of its body between them. The pointer
// there shows which way it goes and lights the join; a drag slides the
// plate along (kept in PlateSizes, as a part of the free run), a click
// does nothing, and a double click gives it back the place it takes by
// itself, which it also drops into when dragged near it.
//
// The frame makes one per such plate and hangs it inside the plate's
// hitbox, so it is in the input mask, mirrored with the plate, and the
// pointer on it is still on the plate (one the pointer brought out stays
// out). It lies over all that is on the plate, and under the grips that
// size it (PlateGrips, on the plate's item).
MouseArea {
    id: root

    required property ShellPlate entry
    required property Item plate
    // what the entry says now: null while the plate is away
    readonly property var spec: plate && entry.placing ? entry.placing(plate) : null
    readonly property string axis: spec?.axis ?? "x"
    readonly property bool across: axis === "x"
    readonly property bool cornered: spec?.corner === true
    // how deep the gussets are, and the strip between them: short of what
    // stands on the plate (its margin is 14 units at the least)
    readonly property real gusset: plate?.gusset ?? 0
    readonly property real strip: Math.min(gusset, Tokens.s(10))
    // how far the pointer goes before the plate comes along (a click with
    // an unsteady hand moves nothing), and how near its own place it drops
    // into that
    readonly property real slack: Tokens.s(6)
    readonly property real near: Tokens.s(12)

    // where the pointer and the plate were as it was taken hold of
    property real from: 0
    property real start: 0
    property bool moving: false

    parent: plate?.hitbox ?? null
    z: 1000
    x: across || !parent ? 0 : parent.width - width
    y: spec?.edge === "bottom" && parent ? parent.height - height : 0
    width: across ? parent?.width ?? 0 : gusset
    height: across ? gusset : parent?.height ?? 0
    visible: spec !== null
    // (with no room to go anywhere, it is not taken hold of)
    enabled: spec !== null && spec.to - spec.from >= 1
    hoverEnabled: true
    cursorShape: across ? Qt.SizeHorCursor : Qt.SizeVerCursor
    preventStealing: true

    // the gussets' whole depth at the two ends, only the strip between
    containmentMask: QtObject {
        function contains(p: point): bool {
            const length = root.across ? root.width : root.height;
            const along = root.across ? p.x : p.y;
            const depth = !root.across ? root.width - p.x : root.spec?.edge === "bottom" ? root.height - p.y : p.y;
            if (along < 0 || along > length || depth < 0 || depth > root.gusset)
                return false;
            return depth <= root.strip || along > length - root.gusset || (!root.cornered && along < root.gusset);
        }
    }

    // along the frame, in the plate's item: that fills the frame and does
    // not move with what is dragged
    function along(mouse: var): real {
        const p = mapToItem(plate, mouse.x, mouse.y);
        return across ? p.x : p.y;
    }

    function letGo(): void {
        moving = false;
        if (PlateSizes.held === entry.key)
            PlateSizes.held = "";
    }

    onPressed: mouse => {
        spec.press?.();
        from = along(mouse);
        start = spec.at;
        moving = false;
        PlateSizes.held = entry.key;
        Stacking.raise(entry.key);
    }
    onReleased: letGo()
    onCanceled: letGo()
    Component.onDestruction: if (pressed)
        letGo()
    onPositionChanged: mouse => {
        if (!pressed || !spec)
            return;
        const by = along(mouse) - from;
        if (!moving) {
            if (Math.abs(by) < slack)
                return;
            moving = true;
            Sounds.play("tick");
        }
        const to = spec.to;
        const want = Math.max(spec.from, Math.min(spec.most ?? to, start + by));
        const home = Math.max(spec.from, Math.min(to, spec.home));
        if (Math.abs(want - home) <= near)
            PlateSizes.reset(entry.key, axis);
        else
            PlateSizes.put(entry.key, axis, (want - spec.from) / (to - spec.from));
    }
    onDoubleClicked: mouse => {
        // (held on to, it goes on from there; the pointer is read before
        // the plate goes from under it)
        from = along(mouse);
        PlateSizes.reset(entry.key, axis);
        start = spec?.at ?? 0;
    }

    // the lit join: a hairline where the plate meets the frame, as the
    // size grips light the edge they move
    Rectangle {
        x: root.across ? 0 : parent.width - width
        y: root.spec?.edge === "bottom" ? parent.height - height : 0
        width: root.across ? parent.width : Tokens.s(2)
        height: root.across ? Tokens.s(2) : parent.height
        color: Colours.secondary
        opacity: root.pressed ? 0.9 : root.containsMouse ? 0.55 : 0
    }
}
