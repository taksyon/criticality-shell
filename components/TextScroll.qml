// components/TextScroll.qml
import QtQuick
import Quickshell
import qs.services

// Wheel and touchpad scrolling for a single-line text field: put one inside
// a TextInput or TextField. A text field only scrolls to follow its cursor,
// so this walks the cursor past the edge it is scrolled towards. Sideways
// wheel or touchpad always scrolls an overflowing field; an up/down wheel
// does only while the field has focus, otherwise it is left to whatever
// page the field sits in. Takes no clicks.
MouseArea {
    id: root

    property Item field: parent

    readonly property real padL: field.leftPadding ?? 0
    readonly property real padR: field.rightPadding ?? 0
    readonly property bool overflows: field.contentWidth > field.width - padL - padR + 1

    anchors.fill: field
    acceptedButtons: Qt.NoButton
    cursorShape: Qt.IBeamCursor

    // a touchpad's scroll is scaled as a list's is (components/Coast.qml)
    readonly property bool inWindow: {
        const w = QsWindow.window;
        return !!w && w.exclusiveZone === undefined;
    }

    // left over between touchpad events smaller than a character
    property real carry: 0

    onWheel: wheel => {
        let d = wheel.pixelDelta.x !== 0 ? wheel.pixelDelta.x : wheel.angleDelta.x / 4;
        if (d === 0 && root.field.activeFocus)
            d = wheel.pixelDelta.y !== 0 ? wheel.pixelDelta.y : wheel.angleDelta.y / 4;
        if (wheel.phase !== Qt.NoScrollPhase)
            d *= Scroll.gain(root.inWindow);
        if (d === 0 || !root.overflows) {
            wheel.accepted = false;
            return;
        }
        wheel.accepted = true;
        const f = root.field;
        // positive d scrolls back towards the start
        root.carry -= d;
        const r = f.cursorRectangle;
        const y = r.y + r.height / 2;
        let pos;
        if (root.carry > 0) {
            const x = Math.max(r.x, f.width - root.padR) + root.carry;
            pos = f.positionAt(x, y);
            if (pos <= f.cursorPosition && pos < f.length)
                return;
        } else {
            const x = Math.min(r.x, root.padL) + root.carry;
            pos = f.positionAt(x, y);
            if (pos >= f.cursorPosition && pos > 0)
                return;
        }
        root.carry = 0;
        if (f.selectionStart === f.selectionEnd)
            f.cursorPosition = pos;
    }
}
