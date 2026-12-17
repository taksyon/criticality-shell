pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.services
import qs.components

// Launch control: a plate driven up out of the bottom of the frame with a
// search line and the installed applications. Type to search; arrows, Tab
// or Ctrl+J/K pick; Enter launches; Escape (or a click elsewhere) puts it
// away. The apps launched most come first. Opened with the global shortcut
// criticality:launcher, `ipc call launcher toggle`, or from the lit slot in
// the bottom frame below it: click it, or take hold and drag the plate up.
// With launcher.showOnHover the pointer on the edge there brings it up too;
// it goes when the pointer leaves, unless a key or a click on the slot
// pinned it. Two-finger scrolling on the list coasts on after the lift.
//
// The lock key in the header keeps it up: launching leaves it there with a
// fresh line, for the next one; Escape and a click elsewhere only take the
// keyboard away, and a click on the plate brings it back. Its own shortcut,
// the slot and the compositor's close key still put it away (and unlock it).
//
// With launcher.vimKeys, Escape leaves the line for normal mode instead of
// closing (Escape again closes). There j goes down into the results, from
// the line onto the first; k comes back up, and past the first onto the
// line again; gg and G the first and last, Ctrl+D/U half a list. On the
// line h l w b e 0 ^ $ move, x X D C s S dd cc edit and u undoes (counts
// work: 3j, 2x). i a I A type again, from wherever the cursor is; / starts
// a new search and : a command. Enter launches in either mode.
Item {
    id: root

    required property real leftEdge
    required property real thickness

    property bool isOpen: false
    // opened to stay (shortcut, IPC, a click on the slot, a drag, or typed
    // in), not just brought up by the pointer on the edge
    property bool pinned: false
    // held up by the lock key
    property bool locked: false
    // it has the keyboard: always while unlocked, and while locked until
    // Escape or a click elsewhere lets go of it
    property bool engaged: true
    readonly property bool wantsKeyboard: isOpen && (!locked || engaged)
    readonly property alias hitbox: clipper
    readonly property alias handle: handle
    readonly property alias trigger: trigger
    // the pointer on the bottom edge under it (launcher.showOnHover)
    readonly property bool edgeHovered: Config.launcher.showOnHover && (triggerHover.hovered || grip.containsMouse)
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    readonly property real frameEdge: height - thickness
    // centred on the screen, not on the room right of the bar; kept clear
    // of the bar should the screen be too narrow for that
    readonly property real centreX: Math.round(Math.max(width / 2, leftEdge + bodyWidth / 2 + gusset + 2))

    // 0 in the frame .. 1 out; driven by `drive`, never bound
    property real reveal: 0
    // the servo carries it a hair past its stop: the plate is that much
    // taller for the moment, so it stays joined to the frame while its top
    // (and what's on it) overshoots and settles
    readonly property real past: Math.max(0, reveal - 1) * bodyHeight
    readonly property real bodyWidth: console_.width + gap * 2
    readonly property real bodyHeight: console_.height + gap * 2

    readonly property int rowHeight: Tokens.s(46)
    readonly property int shown: Math.max(3, Config.launcher.shown)

    property var results: []
    // a line starting with ":" is a command (CommandDeck)
    readonly property bool commanding: search.text.startsWith(":")

    function open(): void {
        if (!Config.launcher.enabled)
            return;
        closeTimer.stop();
        pinned = true;
        prepare();
        isOpen = true;
        engage();
        strike.restart();
    }

    function engage(): void {
        engaged = true;
        search.forceActiveFocus();
    }

    // open on a given command line (`ipc call launcher command wallpaper`)
    function openWith(text: string): void {
        if (!isOpen)
            open();
        search.text = text;
        search.cursorPosition = text.length;
    }

    // a fresh search, ready to come out
    function prepare(): void {
        coast.stop();
        coast.fingers = false;
        vimReset();
        search.text = "";
        refresh();
        pointerAt = null;
    }

    // Where the pointer was last seen over the list, on screen. Qt sends
    // hover moves when the plate slides under a pointer that's standing
    // still; only a real move should pick a row.
    property var pointerAt: null

    function pointerMoved(p: point): bool {
        const was = pointerAt;
        pointerAt = p;
        return was !== null && (Math.abs(p.x - was.x) >= 1 || Math.abs(p.y - was.y) >= 1);
    }

    // Dragged by hand from the slot: the plate follows the pointer, and on
    // letting go it drives the rest of the way out, or back in, whichever is
    // nearer (or wherever it was flung).
    property bool dragging: false

    function beginDrag(): void {
        if (!Config.launcher.enabled)
            return;
        if (!isOpen && reveal < 0.01)
            prepare();
        driver.halt();
        dragging = true;
    }

    function dragTo(r: real): void {
        if (dragging)
            reveal = Math.max(0, Math.min(1, r));
    }

    function endDrag(velocity: real): void {
        if (!dragging)
            return;
        dragging = false;
        // velocity in reveal per second, upwards positive
        const out = Math.abs(velocity) > 1.2 ? velocity > 0 : reveal > 0.3;
        isOpen = out;
        pinned = out;
        driver.drive();
        if (out)
            search.forceActiveFocus();
    }

    // brought up by the pointer on the edge: ready to type in, but it goes
    // again when the pointer leaves, until something pins it
    function peek(): void {
        if (isOpen || dragging)
            return;
        open();
        pinned = false;
    }

    // `force`: close even when locked (its own shortcut, the slot, IPC,
    // fullscreen, a tool that needs the screen clear)
    function close(force = false): void {
        if (locked && !force) {
            engaged = false;
            return;
        }
        closeTimer.stop();
        locked = false;
        pinned = false;
        isOpen = false;
    }

    Timer {
        id: closeTimer

        interval: 300
        onTriggered: if (!root.pinned && !root.locked && !root.dragging && !root.edgeHovered && !plateHover.hovered)
            root.isOpen = false
    }

    onEdgeHoveredChanged: {
        if (edgeHovered) {
            closeTimer.stop();
            peek();
        } else if (!pinned) {
            closeTimer.restart();
        }
    }

    function toggle(): void {
        if (isOpen)
            close(true);
        else
            open();
    }

    function refresh(): void {
        if (commanding) {
            results = [];
            return;
        }
        results = Apps.query(search.text);
        list.currentIndex = results.length > 0 ? 0 : -1;
        list.positionViewAtBeginning();
    }

    function launch(index: int): void {
        if (commanding) {
            deck.activate(-1);
            return;
        }
        const e = results[index];
        if (!e)
            return;
        if (locked) {
            // stays up, ready for the next
            search.text = "";
            refresh();
        } else {
            close();
        }
        Apps.launch(e);
    }

    function move(by: int): void {
        if (commanding) {
            deck.move(0, by);
            return;
        }
        if (results.length === 0)
            return;
        coast.stop();
        list.currentIndex = Math.max(0, Math.min(results.length - 1, list.currentIndex + by));
    }

    // ---- Vim keys (launcher.vimKeys) ----------------------------------
    readonly property bool vimKeys: Config.launcher.vimKeys
    // normal mode (else insert, typing on the line as usual)
    property bool vimNormal: false
    // normal mode, down in the results rather than on the line
    property bool vimInList: false
    // the first key of gg, dd or cc, and a count typed before a key
    property string vimPending: ""
    property string vimCount: ""
    property var vimUndo: []

    function vimReset(): void {
        vimNormal = false;
        vimInList = false;
        vimPending = "";
        vimCount = "";
        vimUndo = [];
    }

    function row(): int {
        return commanding ? deck.currentIndex : list.currentIndex;
    }
    function rows(): int {
        return commanding ? deck.count : results.length;
    }
    function setRow(i: int): void {
        const r = Math.max(0, Math.min(rows() - 1, i));
        if (commanding)
            deck.move(0, r - deck.currentIndex);
        else
            list.currentIndex = r;
    }

    // in normal mode the cursor sits on a character, not after the last
    function vimClamp(p: int): int {
        return Math.max(0, Math.min(search.text.length - 1, p));
    }

    function vimNormalMode(): void {
        vimNormal = true;
        vimInList = false;
        vimPending = "";
        vimCount = "";
        search.cursorPosition = vimClamp(search.cursorPosition - 1);
    }

    function vimInsert(pos: int): void {
        vimNormal = false;
        vimInList = false;
        vimPending = "";
        vimCount = "";
        search.cursorPosition = Math.max(0, Math.min(search.text.length, pos));
    }

    // change the line, remembering the old one for u
    function vimEdit(text: string, pos: int): void {
        if (text === search.text)
            return;
        vimUndo = vimUndo.concat([{ text: search.text, pos: search.cursorPosition }]).slice(-50);
        search.text = text;
        search.cursorPosition = vimNormal ? vimClamp(pos) : Math.max(0, Math.min(text.length, pos));
    }

    function vimDown(n: int): void {
        if (rows() === 0)
            return;
        if (!vimInList) {
            // off the line, onto the first result
            vimInList = true;
            setRow(0);
            n--;
        }
        if (n > 0)
            move(n);
    }

    function vimUp(n: int): void {
        if (!vimInList)
            return;
        for (let i = 0; i < n; i++) {
            const was = row();
            move(-1);
            // already at the top: back onto the line
            if (row() === was) {
                vimInList = false;
                return;
            }
        }
    }

    // a character's kind, for word motions: space, word, punctuation
    function charKind(c: string): int {
        return /\s/.test(c) ? 0 : /\w/.test(c) ? 1 : 2;
    }

    // where w, b or e goes from p; w may land past the end (for dw)
    function wordMotion(key: string, p: int): int {
        const s = search.text, n = s.length;
        if (key === "w") {
            const k = charKind(s[p] ?? " ");
            while (p < n && k !== 0 && charKind(s[p]) === k)
                p++;
            while (p < n && charKind(s[p]) === 0)
                p++;
        } else if (key === "b") {
            p--;
            while (p > 0 && charKind(s[p]) === 0)
                p--;
            const k = charKind(s[p] ?? " ");
            while (p > 0 && charKind(s[p - 1]) === k)
                p--;
        } else {
            p++;
            while (p < n - 1 && charKind(s[p]) === 0)
                p++;
            const k = charKind(s[p] ?? " ");
            while (p < n - 1 && charKind(s[p + 1]) === k)
                p++;
        }
        return key === "w" ? p : Math.max(0, p);
    }

    // a key in normal mode; every key is taken, so nothing types
    function vimKey(event: var): void {
        const k = event.key;
        const ctrl = event.modifiers & Qt.ControlModifier;
        const half = Math.max(1, Math.floor(shown / 2));
        if (k === Qt.Key_Escape) {
            if (vimPending || vimCount) {
                vimPending = "";
                vimCount = "";
            } else {
                close();
            }
            return;
        }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            launch(list.currentIndex);
            return;
        }
        if (ctrl) {
            if (k === Qt.Key_D)
                vimDown(half);
            else if (k === Qt.Key_U)
                vimUp(half);
            else if (k === Qt.Key_J || k === Qt.Key_N)
                vimDown(1);
            else if (k === Qt.Key_K || k === Qt.Key_P)
                vimUp(1);
            return;
        }
        const t = k === Qt.Key_Down ? "j" : k === Qt.Key_Up ? "k" : k === Qt.Key_Left ? "h" : k === Qt.Key_Right ? "l" : k === Qt.Key_PageDown ? "pgdn" : k === Qt.Key_PageUp ? "pgup" : event.text;
        if (/^[1-9]$/.test(t) || (t === "0" && vimCount)) {
            vimCount += t;
            return;
        }
        const count = Math.max(1, parseInt(vimCount || "1"));
        const pending = vimPending;
        vimCount = "";
        vimPending = "";

        const s = search.text, p = search.cursorPosition, n = s.length;
        if (pending === "g") {
            if (t === "g" && rows() > 0) {
                vimInList = true;
                setRow(0);
            }
            return;
        }
        if (pending === "d" || pending === "c") {
            if (vimInList)
                return;
            // dd / cc the whole line, d$ / c$ to its end, dw to the next
            // word, de / ce / cw to the end of this one
            let from = p, to = n;
            if (t === pending)
                from = 0;
            else if (t === "w" && pending === "d")
                to = wordMotion("w", p);
            else if (t === "w" || t === "e")
                to = wordMotion("e", p) + 1;
            else if (t !== "$")
                return;
            vimEdit(s.slice(0, from) + s.slice(to), from);
            if (pending === "c")
                vimInsert(from);
            return;
        }

        switch (t) {
        case "j":
            vimDown(count);
            return;
        case "k":
            vimUp(count);
            return;
        case "pgdn":
            vimDown(shown);
            return;
        case "pgup":
            vimUp(shown);
            return;
        case "G":
            if (rows() > 0) {
                vimInList = true;
                setRow(rows() - 1);
            }
            return;
        case "g":
        case "d":
        case "c":
            vimPending = t;
            return;
        case "i":
            vimInsert(p);
            return;
        case "a":
            vimInsert(n === 0 ? 0 : p + 1);
            return;
        case "I":
            vimInsert(0);
            return;
        case "A":
            vimInsert(n);
            return;
        case "/":
            vimEdit("", 0);
            vimInsert(0);
            return;
        case ":":
            vimEdit(":", 1);
            vimInsert(1);
            return;
        case "u":
            if (vimUndo.length) {
                const last = vimUndo[vimUndo.length - 1];
                vimUndo = vimUndo.slice(0, -1);
                search.text = last.text;
                search.cursorPosition = vimClamp(last.pos);
                vimInList = false;
            }
            return;
        }
        // down in a command's results: h and l go sideways through the
        // wallpapers, which are laid out in a grid; in the lists there is
        // no sideways, so l chooses the row, as Return does
        if (vimInList && commanding && (t === "h" || t === "l")) {
            if (deck.view === "wallpaper")
                deck.move(t === "l" ? count : -count, 0);
            else if (k === Qt.Key_L)
                launch(list.currentIndex);
            return;
        }
        // the rest edit or move on the line
        if (vimInList)
            return;
        switch (t) {
        case "h":
            search.cursorPosition = vimClamp(p - count);
            break;
        case "l":
        case " ":
            search.cursorPosition = vimClamp(p + count);
            break;
        case "0":
            search.cursorPosition = 0;
            break;
        case "^":
            search.cursorPosition = vimClamp(Math.max(0, s.search(/\S/)));
            break;
        case "$":
            search.cursorPosition = vimClamp(n - 1);
            break;
        case "w":
        case "b":
        case "e": {
            let q = p;
            for (let i = 0; i < count; i++)
                q = vimClamp(wordMotion(t, q));
            search.cursorPosition = q;
            break;
        }
        case "x":
            if (n)
                vimEdit(s.slice(0, p) + s.slice(p + count), p);
            break;
        case "X":
            if (p > 0)
                vimEdit(s.slice(0, Math.max(0, p - count)) + s.slice(p), p - count);
            break;
        case "D":
            vimEdit(s.slice(0, p), p - 1);
            break;
        case "C":
            vimEdit(s.slice(0, p), p);
            vimInsert(p);
            break;
        case "s":
            vimEdit(s.slice(0, p) + s.slice(p + count), p);
            vimInsert(p);
            break;
        case "S":
            vimEdit("", 0);
            vimInsert(0);
            break;
        }
    }

    // the catalogue changes when apps are installed
    Connections {
        target: Apps

        function onEntriesChanged(): void {
            if (root.isOpen)
                root.refresh();
        }
    }

    Drive {
        id: driver

        target: root
        open: root.isOpen
        stroke: Tokens.anim.launcherStroke
        kick: kick
        axis: "y"
        outward: -1
    }

    // the strip of bottom frame that brings it up (launcher.showOnHover);
    // the slot, when there is one, sits on top of it and counts as well
    Item {
        id: trigger

        x: root.centreX - width / 2
        y: root.frameEdge
        // zero-sized when off, so the input mask lets the edge through
        width: visible ? Math.max(Tokens.s(240), root.bodyWidth * 0.6) : 0
        height: visible ? root.thickness : 0
        visible: Config.launcher.enabled && Config.launcher.showOnHover && root.thickness > 0

        HoverHandler {
            id: triggerHover
        }
    }

    // The slot's face: the glow along the frame, the slot machined into it,
    // the strip lit in it and its end stops.
    component SlotFace: Item {
        id: face

        property real glow: 0

        // the glow, spread along the frame either side of the slot: a
        // radial fade kept inside the frame, so it never lies over the
        // windows above (a see-through, blurred frame made it a halo there)
        Shape {
            id: glowShape

            x: -Tokens.s(50)
            y: 0
            width: face.width + Tokens.s(50) * 2
            height: face.height
            opacity: face.glow
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeWidth: -1
                fillGradient: RadialGradient {
                    centerX: glowShape.width / 2
                    centerY: glowShape.height / 2
                    centerRadius: glowShape.width / 2
                    focalX: centerX
                    focalY: centerY

                    GradientStop {
                        position: 0
                        color: Colours.alpha(Colours.accent, 0.55)
                    }
                    GradientStop {
                        position: 0.4
                        color: Colours.alpha(Colours.accent, 0.18)
                    }
                    GradientStop {
                        position: 1
                        color: "transparent"
                    }
                }

                PathRectangle {
                    x: 0
                    y: 0
                    width: glowShape.width
                    height: glowShape.height
                }
            }
        }

        // the slot machined into the frame, and the strip lit in it
        Rectangle {
                        anchors.centerIn: parent
            width: parent.width - Tokens.s(40)
            height: Math.min(Tokens.s(4), parent.height - 2)
            color: Colours.surface0
            border.color: Colours.edge
            border.width: 1

            // lit from the middle: hot there, falling off to the ends
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                opacity: 0.4 + 0.6 * face.glow
                gradient: Gradient {
                    orientation: Gradient.Horizontal

                    GradientStop {
                        position: 0
                        color: Colours.alpha(Colours.accent, 0.3)
                    }
                    GradientStop {
                        position: 0.5
                        color: Qt.lighter(Colours.accent, 1.45)
                    }
                    GradientStop {
                        position: 1
                        color: Colours.alpha(Colours.accent, 0.3)
                    }
                }
            }
        }
        // end stops either side of the slot
        Repeater {
            model: 2

            Rectangle {
                required property int index

                x: index === 0 ? Tokens.s(12) : face.width - Tokens.s(12) - width
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.s(4)
                height: Tokens.s(4)
                rotation: 45
                color: Colours.surface1
                border.color: Colours.overlay0
                border.width: 0.6
            }
        }
    }

    // The slot in the bottom frame: a strip lit from its middle, like a lamp
    // behind it, with a glow along the frame; steady at rest, brighter under
    // the pointer. Click to open or shut; press and drag up to pull the
    // plate out by hand.
    Item {
        id: handle

        readonly property bool on: Config.launcher.enabled && Config.launcher.handle && root.thickness > 0
        property real level: grip.pressed || root.dragging ? 1 : grip.containsMouse ? 0.85 : 0.55
        readonly property real glow: on ? level : 0

        Behavior on level {
            NumberAnimation { duration: 160 }
        }

        x: root.centreX - width / 2
        y: root.frameEdge
        // zero-sized when off, so the input mask lets the edge through
        width: on ? Tokens.s(240) : 0
        height: on ? root.thickness : 0

        SlotFace {
            anchors.fill: parent
            visible: handle.on
            glow: handle.glow
        }

        MouseArea {
            id: grip

            property real startY
            property real startReveal
            property bool moved: false
            property real lastY
            property real lastT
            property real velocity: 0

            anchors.fill: parent
            // a bit taller than the frame
            anchors.topMargin: -Tokens.s(4)
            enabled: handle.on
            hoverEnabled: true
            cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

            function screenY(m): real {
                return mapToItem(root, m.x, m.y).y;
            }

            onPressed: m => {
                startY = lastY = screenY(m);
                lastT = Date.now();
                startReveal = root.reveal;
                velocity = 0;
                moved = false;
            }
            onPositionChanged: m => {
                if (!pressed)
                    return;
                const y = screenY(m);
                if (!moved && Math.abs(startY - y) < 5)
                    return;
                if (!moved) {
                    moved = true;
                    root.beginDrag();
                }
                const now = Date.now();
                const dt = Math.max(1, now - lastT);
                // smoothed, in reveal per second (up is positive)
                velocity = velocity * 0.4 + 0.6 * ((lastY - y) / root.bodyHeight) / (dt / 1000);
                lastY = y;
                lastT = now;
                root.dragTo(startReveal + (startY - y) / root.bodyHeight);
            }
            onReleased: {
                if (moved)
                    root.endDrag(Date.now() - lastT > 120 ? 0 : velocity);
                else if (root.isOpen && !root.pinned)
                    // up on hover: a click keeps it up rather than shutting it
                    root.pinned = true;
                else
                    root.toggle();
                moved = false;
            }
        }
    }

    // the visible window of the drawer, just inside the bottom frame edge
    Item {
        id: clipper

        x: root.centreX - root.bodyWidth / 2 - root.gusset - 1
        y: root.frameEdge + 1 - height
        width: root.bodyWidth + root.gusset * 2 + 2
        height: (root.bodyHeight + 2) * root.reveal
        clip: true
        visible: root.reveal > 0

        // a click on the plate gives a locked launcher the keyboard back
        MouseArea {
            anchors.fill: parent
            onPressed: root.engage()
        }

        HoverHandler {
            id: plateHover

            onHoveredChanged: {
                if (hovered)
                    closeTimer.stop();
                else if (!root.pinned)
                    closeTimer.restart();
            }
        }

        Item {
            id: drawer

            x: 1
            // its frame side stays on the frame edge; the rest rises out
            y: root.frameEdge - root.bodyHeight * root.reveal - clipper.y
            width: root.bodyWidth + root.gusset * 2
            height: root.bodyHeight + root.past

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the plate joins it (an
            // opaque frame; a see-through one leaves a gap in the line
            // instead, where this strip would only darken the frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                y: root.bodyHeight + root.past - 0.25
                width: parent.width
                height: 1.5
                color: Colours.frame
            }
            // and keeps the frame's own row the frame's colour while the
            // plate moves: its knock at the end stop would otherwise push
            // the plate's edge into the frame for an instant (a grey strip)
            // (only over an opaque frame: on a see-through one it would
            // darken that row for good)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                y: root.frameEdge - clipper.y - drawer.y - kick.y
                width: parent.width
                height: 1
                color: Colours.frame
            }

            MachinedPlate {
                edge: "bottom"
                along: root.bodyWidth
                out: root.bodyHeight + root.past
                gusset: root.gusset
                cutStart: Tokens.s(26)
                cutEnd: Tokens.s(12)
                notchAt: 0.78
                accent: Colours.accent
            }

            Item {
                id: console_

                x: root.gusset + root.gap
                y: root.gap
                width: Tokens.s(Math.max(420, Config.launcher.width))
                height: header.height + field.height + listBox.height + footer.height + Tokens.s(10) * 3

                PowerOn {
                    id: strike

                    target: console_
                }

                // LAUNCH CONTROL ......................... 142 PROGRAMS
                Item {
                    id: header

                    width: parent.width
                    height: Tokens.s(20)

                    Rectangle {
                        width: Tokens.s(3)
                        height: parent.height
                        color: root.commanding ? Colours.hazard : Colours.accent
                    }
                    Txt {
                        x: Tokens.s(12)
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.commanding ? deck.title : "LAUNCH CONTROL"
                        color: Colours.text
                        font.pixelSize: Tokens.font.body
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    // the lock: a latching key that keeps the plate up
                    Key {
                        id: lockKey

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: Tokens.s(24)
                        height: Tokens.s(22)
                        cut: Tokens.s(4)
                        latch: true
                        lit: root.locked
                        icon: root.locked ? "lock" : "lock_open"
                        iconSize: 12
                        onClicked: {
                            root.locked = !root.locked;
                            if (root.locked)
                                root.pinned = true;
                            root.engage();
                        }
                    }
                    Txt {
                        anchors.right: lockKey.left
                        anchors.rightMargin: Tokens.s(10)
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.commanding ? deck.tally : Apps.entries.length + " PROGRAMS"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                // the command line
                Item {
                    id: field

                    y: header.height + Tokens.s(10)
                    width: parent.width
                    height: Tokens.s(38)

                    CutBox {
                        anchors.fill: parent
                        tl: Tokens.s(8)
                        br: Tokens.s(8)
                        color: Colours.frame
                        borderColor: search.activeFocus && !root.vimInList ? Colours.alpha(root.vimNormal ? Colours.coolant : root.commanding ? Colours.hazard : Colours.accent, 0.6) : Colours.edgeStrong
                    }

                    Txt {
                        id: prompt

                        x: Tokens.s(14)
                        anchors.verticalCenter: parent.verticalCenter
                        text: ">"
                        color: root.vimNormal ? Colours.coolant : root.commanding ? Colours.hazard : Colours.accent
                        font.pixelSize: Tokens.font.large
                        font.weight: Font.Bold
                    }

                    TextInput {
                        id: search

                        anchors.left: prompt.right
                        anchors.leftMargin: Tokens.s(10)
                        anchors.right: count.left
                        anchors.rightMargin: Tokens.s(10)
                        anchors.verticalCenter: parent.verticalCenter
                        color: Colours.bright
                        selectionColor: Colours.alpha(Colours.accent, 0.4)
                        selectedTextColor: Colours.bright
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.large
                        clip: true
                        // normal mode doesn't type (the keys are taken first,
                        // and this stops an input method too)
                        readOnly: root.vimNormal
                        // a block cursor that blinks like a terminal's
                        cursorDelegate: Rectangle {
                            width: Tokens.s(9)
                            color: Colours.accent
                            opacity: blink.on && !root.vimNormal ? 0.85 : 0

                            Timer {
                                id: blink

                                property bool on: true

                                running: search.activeFocus
                                interval: 530
                                repeat: true
                                onRunningChanged: on = true
                                onTriggered: on = !on
                            }
                        }

                        onTextChanged: root.refresh()

                        Keys.onPressed: event => {
                            // a key in it keeps it up after the pointer leaves
                            root.pinned = true;
                            coast.stop();
                            const ctrl = event.modifiers & Qt.ControlModifier;
                            // the colour selector's own: the arrows work
                            // it, and Escape goes back to the plates
                            if (root.commanding && deck.pickKey(event.key, event.modifiers, root.vimNormal)) {
                                event.accepted = true;
                                return;
                            }
                            if (root.vimNormal) {
                                root.vimKey(event);
                                event.accepted = true;
                                return;
                            }
                            if (event.key === Qt.Key_Escape && root.vimKeys)
                                root.vimNormalMode();
                            else if (event.key === Qt.Key_Escape)
                                root.close();
                            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                root.launch(list.currentIndex);
                            else if (root.commanding && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab))
                                deck.move(event.key === Qt.Key_Tab ? 1 : -1, 0);
                            else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab || (ctrl && (event.key === Qt.Key_J || event.key === Qt.Key_N)))
                                root.move(1);
                            else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (ctrl && (event.key === Qt.Key_K || event.key === Qt.Key_P)))
                                root.move(-1);
                            else if (event.key === Qt.Key_PageDown)
                                root.move(root.shown);
                            else if (event.key === Qt.Key_PageUp)
                                root.move(-root.shown);
                            else
                                return;
                            event.accepted = true;
                        }

                        // normal mode: a steady block on the character
                        Rectangle {
                            readonly property rect at: {
                                search.text;
                                return search.positionToRectangle(search.cursorPosition);
                            }
                            readonly property real next: search.cursorPosition < search.text.length ? search.positionToRectangle(search.cursorPosition + 1).x : at.x + Tokens.s(9)

                            visible: root.vimNormal && !root.vimInList && search.activeFocus
                            x: at.x
                            y: at.y
                            width: Math.max(2, next - at.x)
                            height: at.height
                            color: Colours.alpha(Colours.coolant, 0.55)
                        }

                        Txt {
                            visible: search.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: "ENTER PROGRAM DESIGNATION"
                            label: true
                            font.pixelSize: Tokens.font.small
                            color: Colours.engraving
                        }
                    }

                    Txt {
                        id: count

                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.s(14)
                        anchors.verticalCenter: parent.verticalCenter
                        // empty, it says how to reach the commands
                        text: search.text.length === 0 ? "TYPE : FOR COMMANDS" : root.commanding ? "" : root.results.length === 0 ? "NO MATCH" : root.results.length + " FOUND"
                        label: true
                        color: search.text.length === 0 ? Colours.alpha(Colours.engraving, 0.75) : root.results.length === 0 ? Colours.accent : Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                Item {
                    id: listBox

                    y: field.y + field.height + Tokens.s(10)
                    width: parent.width
                    height: root.rowHeight * root.shown

                    CommandDeck {
                        id: deck

                        anchors.fill: parent
                        visible: root.commanding
                        query: root.commanding ? search.text : ""
                        active: root.isOpen
                        rowHeight: root.rowHeight
                        onComplete: t => {
                            search.text = t;
                            search.cursorPosition = t.length;
                        }
                        // once the launcher is back in the frame: the
                        // shutter and the colour pick look at the screen
                        onTool: key => {
                            root.close(true);
                            ShellState.toolRunRequested(key, Tokens.anim.retract + 120);
                        }
                    }

                    ListView {
                        id: list

                        anchors.fill: parent
                        visible: !root.commanding
                        clip: true
                        model: root.results
                        boundsBehavior: Flickable.StopAtBounds
                        // keyboard moves keep the current row on screen
                        onCurrentIndexChanged: if (currentIndex >= 0)
                            positionViewAtIndex(currentIndex, ListView.Contain)

                        delegate: Row_ {}
                    }

                    // Two-finger scrolling on the touchpad, which coasts on
                    // when the fingers lift, as fast as they were going and
                    // slowing to a stop; fingers back on the pad catch it.
                    // The momentum is ours: the compositor only marks where
                    // the fingers' scroll begins and ends. A mouse wheel goes
                    // on to the list as before.
                    //
                    // Qt sends a finger scroll as an empty event (ScrollBegin),
                    // the moves, then another empty one (ScrollEnd), always in
                    // turn; a wheel never sends empty ones. So everything
                    // between the two is the fingers', even a move too small
                    // to come to a whole pixel (pixelDelta 0, a small
                    // angleDelta). Handed on to the ListView, one of those
                    // read as a wheel turned up and flung the list to the top.
                    MouseArea {
                        id: coast

                        // fingers on the pad, between ScrollBegin and ScrollEnd
                        property bool fingers: false
                        // when the last of those came (ms)
                        property real lastMark: 0
                        // recent finger movement: {t, d}, d in px of contentY
                        property var samples: []
                        // px/s of contentY while coasting; 0 at rest
                        property real velocity: 0

                        anchors.fill: list
                        visible: list.visible
                        acceptedButtons: Qt.NoButton

                        function stop(): void {
                            velocity = 0;
                            samples = [];
                        }

                        // contentY within the list's ends; false at an end
                        function scrollBy(d: real): bool {
                            const top = list.originY;
                            const bottom = top + Math.max(0, list.contentHeight - list.height);
                            const y = list.contentY + d;
                            list.contentY = Math.max(top, Math.min(bottom, y));
                            return y > top && y < bottom;
                        }

                        onWheel: w => {
                            const px = w.pixelDelta.y;
                            const angle = w.angleDelta.y;
                            const now = Date.now();
                            if (px === 0 && angle === 0 && w.pixelDelta.x === 0 && w.angleDelta.x === 0) {
                                // each marker reaches us twice, back to back
                                if (now - lastMark < 4)
                                    return;
                                lastMark = now;
                                if (!fingers) {
                                    // fingers down and moving: they take over
                                    velocity = 0;
                                    samples = [];
                                    fingers = true;
                                    return;
                                }
                                // fingers lifted: carry on at the speed of
                                // the last tenth of a second
                                fingers = false;
                                const recent = samples.filter(s => now - s.t <= 100);
                                if (recent.length >= 2) {
                                    const d = recent.reduce((a, s) => a + s.d, 0);
                                    const v = d / Math.max(0.03, (now - recent[0].t) / 1000);
                                    velocity = Math.abs(v) < 60 ? 0 : Math.max(-5000, Math.min(5000, v));
                                }
                                samples = [];
                                return;
                            }
                            if (!fingers) {
                                // a mouse wheel: the list's own scrolling
                                velocity = 0;
                                samples = [];
                                w.accepted = false;
                                return;
                            }
                            velocity = 0;
                            samples = samples.filter(s => now - s.t <= 100).concat([{
                                        t: now,
                                        d: -px
                                    }]);
                            if (px !== 0)
                                scrollBy(-px);
                        }

                        FrameAnimation {
                            running: coast.velocity !== 0 && list.visible
                            onTriggered: {
                                const dt = Math.min(frameTime, 0.05);
                                const moving = coast.scrollBy(coast.velocity * dt);
                                // eases off like a flicked list: about a third
                                // of the speed gone every tenth of a second
                                coast.velocity *= Math.exp(-dt * 4);
                                if (!moving || Math.abs(coast.velocity) < 20)
                                    coast.velocity = 0;
                            }
                        }
                    }

                    // a rod at the right edge: how far down the list you are
                    Rectangle {
                        visible: !root.commanding && list.contentHeight > list.height
                        x: parent.width - 2
                        y: list.visibleArea.yPosition * parent.height
                        width: 2
                        height: Math.max(Tokens.s(12), list.visibleArea.heightRatio * parent.height)
                        color: Colours.alpha(Colours.accent, 0.6)
                    }

                    Txt {
                        anchors.centerIn: parent
                        visible: !root.commanding && root.results.length === 0
                        text: "NO PROGRAM ON FILE"
                        label: true
                        font.pixelSize: Tokens.font.small
                        color: Colours.engraving
                    }
                }

                Item {
                    id: footer

                    y: listBox.y + listBox.height + Tokens.s(10)
                    width: parent.width
                    height: Tokens.s(14)

                    Rectangle {
                        y: -Tokens.s(5)
                        width: parent.width
                        height: 1
                        color: Colours.edge
                    }
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.s(10)

                        // the mode, where Vim shows it
                        Txt {
                            visible: root.vimKeys
                            text: (root.vimNormal ? "NORMAL" : "INSERT") + (root.vimCount + root.vimPending ? "  " + root.vimCount + root.vimPending : "")
                            label: true
                            color: root.vimNormal ? Colours.coolant : Colours.accent
                            font.pixelSize: Tokens.font.tiny
                            font.weight: Font.Bold
                        }
                        Txt {
                            text: root.commanding && deck.picking ? (root.vimNormal ? "H L HUE   J K SAT   ⇧J K LEVEL   ↵ SET   ESC BACK" : deck.keys) : root.vimNormal ? (root.commanding && deck.view === "wallpaper" ? "H J K L SELECT   I A EDIT   ↵ APPLY" : root.commanding ? "J K SELECT   I A EDIT   L ↵ RUN" : "J K SELECT   I A EDIT   ↵ LAUNCH") + "   ESC ABORT" : root.commanding ? (root.vimKeys ? deck.keys.replace("ESC ABORT", "ESC NORMAL") : deck.keys) : root.vimKeys ? "↑↓ SELECT   ↵ LAUNCH   ESC NORMAL" : "↑↓ SELECT   ↵ LAUNCH   ESC ABORT"
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    Txt {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        readonly property int at: root.commanding ? (deck.count > 0 ? deck.currentIndex : -1) : list.currentIndex
                        text: (root.commanding ? "SLOT " : "ROUTE ") + (at + 1).toString().padStart(2, "0")
                        visible: at >= 0
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }
        }
    }

    component Row_: Item {
        id: row

        required property DesktopEntry modelData
        required property int index
        readonly property bool current: ListView.isCurrentItem
        readonly property string iconPath: Quickshell.iconPath(modelData?.icon ?? "", true)

        width: ListView.view.width
        height: root.rowHeight

        Rectangle {
            anchors.fill: parent
            anchors.rightMargin: Tokens.s(6)
            color: row.current ? Colours.alpha(Colours.accent, 0.1) : "transparent"
            border.color: row.current ? Colours.alpha(Colours.accent, 0.45) : "transparent"
            border.width: 1
        }
        Rectangle {
            visible: row.current
            width: 2
            height: parent.height
            color: Colours.accent
        }

        Txt {
            id: number

            x: Tokens.s(12)
            anchors.verticalCenter: parent.verticalCenter
            text: (row.index + 1).toString().padStart(2, "0")
            color: row.current ? Colours.accent : Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }

        Item {
            id: iconBox

            x: Tokens.s(38)
            anchors.verticalCenter: parent.verticalCenter
            width: Tokens.s(28)
            height: Tokens.s(28)

            IconImage {
                anchors.fill: parent
                visible: row.iconPath.length > 0
                source: row.iconPath
                asynchronous: true
            }
            Icon {
                anchors.centerIn: parent
                visible: row.iconPath.length === 0
                text: "apps"
                size: 22
                color: Colours.label
            }
        }

        Column {
            anchors.left: iconBox.right
            anchors.leftMargin: Tokens.s(12)
            anchors.right: tags.left
            anchors.rightMargin: Tokens.s(12)
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Txt {
                width: parent.width
                text: row.modelData?.name ?? ""
                elide: Text.ElideRight
                font.family: Tokens.font.sans
                font.weight: Font.Normal
                font.pixelSize: Tokens.font.px(15)
                color: row.current ? Colours.bright : Colours.text
            }
            Txt {
                width: parent.width
                visible: text.length > 0
                text: row.modelData?.genericName || row.modelData?.comment || ""
                elide: Text.ElideRight
                label: true
                font.pixelSize: Tokens.font.tiny
                color: row.current ? Colours.alpha(Colours.accent, 0.9) : Colours.engraving
            }
        }

        Row {
            id: tags

            anchors.right: parent.right
            anchors.rightMargin: Tokens.s(16)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.s(8)

            Txt {
                visible: row.modelData?.runInTerminal ?? false
                text: "TERM"
                label: true
                font.pixelSize: Tokens.font.tiny
                color: Colours.coolant
            }
            Txt {
                visible: row.current
                text: "EXEC ↵"
                label: true
                font.pixelSize: Tokens.font.tiny
                color: Colours.accent
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            // only a real move picks the row, so the pointer resting on
            // the list doesn't fight the arrow keys
            onPositionChanged: m => {
                if (root.pointerMoved(mapToItem(root, m.x, m.y)))
                    list.currentIndex = row.index;
            }
            onClicked: root.launch(row.index)
        }
    }
}
