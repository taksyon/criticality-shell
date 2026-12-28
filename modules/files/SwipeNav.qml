// modules/files/SwipeNav.qml
import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components

// Two fingers across the touchpad, over a directory (FilePane.qml): to the
// right goes back, to the left forward, one step a swipe however long it
// runs. It goes as the fingers lift, and only once they have come far
// enough: until then a sign at the side they pull from says where it leads,
// lit when letting go will do it, so a swipe can be taken back by going
// back. What the fingers do first decides: a scroll up or down is the
// list's to its end, however it wanders, and so is one along a view that
// can scroll sideways. A mouse wheel, and whatever comes after the fingers
// have lifted, is never a swipe.
//
// Coast lies over the view itself, so this lies over them both, and passes
// on all but a swipe.
MouseArea {
    id: root

    required property var pane
    // the view under it, asked whether it goes sideways itself
    required property Flickable view
    property bool on: true

    // how far the fingers have to come, in px of the touchpad's own (some
    // two centimetres)
    readonly property real enough: 90
    // their way so far: right and down are more than 0
    property real across: 0
    property real along: 0
    // 0 not yet known, 1 a swipe, 2 a swipe given up (swallowed), -1 not ours
    property int owns: -1

    readonly property bool shown: owns === 1
    readonly property bool goesBack: across > 0
    // where it leads ("" for nowhere)
    readonly property string to: (goesBack ? pane.back[pane.back.length - 1] : pane.forward[0]) ?? ""
    readonly property real pulled: shown ? Math.min(1, Math.abs(across) / enough) : 0
    readonly property bool ready: pulled >= 1 && to !== ""
    // what of the directory is seen: a part of it while a pinch magnifies
    // the window (components/PinchLens.qml), and the sign stands in that
    readonly property rect seen: {
        const lens = shown ? QsWindow.window?.lens : null;
        if (!lens?.on)
            return Qt.rect(0, 0, width, height);
        // (mapped anew as the picture moves)
        lens.shiftX;
        lens.shiftY;
        const r = mapFromItem(lens, lens.port.x, lens.port.y, lens.port.width, lens.port.height);
        const x = Math.max(0, r.x), y = Math.max(0, r.y);
        return Qt.rect(x, y, Math.min(width, r.x + r.width) - x, Math.min(height, r.y + r.height) - y);
    }

    function rest(): void {
        owns = -1;
        quiet.stop();
    }
    function moved(x: real, y: real): void {
        // the fingers' way, whichever way the scrolling is set to go, and
        // with Hyprland's factor and scroll.speed taken back out
        const k = Scroll.gain(true) / Math.max(0.1, Config.scroll.speed) / 12;
        const turn = Scroll.natural ? k : -k;
        across += x * turn;
        along += y * turn;
        const ax = Math.abs(across), ay = Math.abs(along);
        if (owns === 0) {
            if (ay > 8 && ay * 2 > ax)
                owns = -1;
            else if (ax > 14)
                owns = view.contentWidth > view.width + 1 ? -1 : 1;
        } else if (owns === 1 && ay > 40 && ay > ax)
            // (it turned into something else on the way)
            owns = 2;
    }

    acceptedButtons: Qt.NoButton
    cursorShape: undefined
    visible: on
    onOnChanged: rest()
    onWheel: w => {
        w.accepted = false;
        if (w.phase === Qt.ScrollBegin) {
            across = 0;
            along = 0;
            owns = 0;
            quiet.restart();
        } else if (w.phase === Qt.ScrollUpdate && owns >= 0 && !(w.modifiers & Qt.ControlModifier)) {
            quiet.restart();
            moved(w.angleDelta.x, w.angleDelta.y);
            w.accepted = owns > 0;
        } else if (w.phase === Qt.ScrollEnd && owns >= 0) {
            w.accepted = owns > 0;
            const go = ready, back = goesBack;
            rest();
            if (!go)
                return;
            Sounds.play("tick");
            pane.activated();
            if (back)
                pane.goBack();
            else
                pane.goForward();
            pane.focusView();
        }
    }
    // the fingers' lifting never heard of (the pointer went off the window)
    Timer {
        id: quiet

        interval: 2000
        onTriggered: root.rest()
    }

    // the sign: out of the side the fingers pull from
    CutBox {
        id: sign

        objectName: "filesSwipe"
        visible: root.shown
        width: Math.min(root.seen.width * 0.6, words.x + words.implicitWidth + Tokens.t(16))
        height: Tokens.t(44)
        x: root.seen.x + (root.goesBack ? -width + (width + Tokens.t(10)) * root.pulled : root.seen.width - (width + Tokens.t(10)) * root.pulled)
        y: Math.round(root.seen.y + (root.seen.height - height) / 2)
        tl: Tokens.t(8)
        br: Tokens.t(8)
        color: root.ready ? Colours.coolant : Colours.alpha(Colours.crust, 0.94)
        borderColor: root.ready ? Colours.coolant : Colours.edgeStrong

        Icon {
            id: arrow

            x: Tokens.t(12)
            anchors.verticalCenter: parent.verticalCenter
            text: root.goesBack ? "arrow_back" : "arrow_forward"
            size: Tokens.ti(20)
            color: root.ready ? Colours.crust : root.to === "" ? Colours.label : Colours.coolant
        }
        Txt {
            id: words

            x: arrow.x + arrow.width + Tokens.t(10)
            width: parent.width - x - Tokens.t(12)
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideMiddle
            font.pixelSize: Tokens.font.small
            color: root.ready ? Colours.crust : root.to === "" ? Colours.label : Colours.text
            text: root.to === "" ? (root.goesBack ? "Nowhere to go back to" : "Nowhere to go on to") : root.to === "trash:" ? "Spent fuel" : root.pane.shortDir(root.to)
        }
    }
}
