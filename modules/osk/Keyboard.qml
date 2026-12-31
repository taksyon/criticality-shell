// modules/osk/Keyboard.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Criticality
import qs.config
import qs.services
import qs.components
import "Swipe.js" as Swipe

// MANUAL INPUT: the on-screen keyboard, a key panel floating over the
// windows (nothing is pushed out of its way). It comes up on the focused
// screen; drag it by its header, with two fingers anywhere on it, or with
// two fingers on the touchpad while the pointer is over it. Keys type on
// release, so a second finger landing to move it types nothing; Backspace
// and the arrows repeat while held. Shift, Ctrl and Alt hold for the next
// key (amber); tapped twice they lock (teal). Under the pointer a key lights
// teal, and amber while it's pressed. services/Osk.qml says when it's up.
//
// Swipe typing (osk.swipe): a finger put down on a letter and drawn across
// the others without lifting spells a word (Swipe.js says which, from the
// word list in assets/words or osk.words). The word goes in when the finger
// lifts, with the runners-up in the header: a tap on one swaps it in. A
// space goes in ahead of the next word or letter, not after this one, so
// punctuation sits against it; one goes in ahead of a swiped word after a
// tapped letter too ("i", then a word). Backspace straight after takes the
// whole word back. Not in password fields, and only on the letters page.
Scope {
    id: root

    // the screen it comes up on: the focused one when it opens
    property ShellScreen target: Quickshell.screens[0] ?? null
    property real reveal: Osk.shown ? 1 : 0
    readonly property bool up: Osk.shown
    onUpChanged: {
        Sounds.move(up ? "glitch" : "drawer-in", up ? 0.7 : 0.8);
        if (up && Config.osk.swipe)
            wordsWanted = true;
    }

    function focusedScreen(): ShellScreen {
        const name = Hypr.focusedMonitor?.name;
        return Quickshell.screens.find(s => s.name === name) ?? Quickshell.screens[0] ?? null;
    }

    Behavior on reveal {
        Anim {
            duration: Tokens.anim.normal
        }
    }

    Connections {
        target: Osk

        function onShownChanged(): void {
            if (Osk.shown && root.reveal <= 0)
                root.target = root.focusedScreen();
        }
    }

    // the swipe word list: read the first time the keyboard comes up
    property bool wordsWanted: false
    property bool wordsReady: false
    readonly property string wordsPath: {
        const p = Config.osk.words;
        if (!p)
            return Quickshell.shellDir + "/assets/words/en.txt";
        return p.startsWith("~/") ? Quickshell.env("HOME") + p.slice(1) : p;
    }
    FileView {
        path: root.wordsWanted && Config.osk.swipe ? root.wordsPath : ""
        printErrors: false
        onLoaded: {
            const n = Swipe.load(text());
            root.wordsReady = n > 0;
            Logger.info("osk", `swipe: ${n} words from ${root.wordsPath}`);
        }
        onLoadFailed: {
            root.wordsReady = false;
            Logger.warn("osk", `swipe: no word list at ${root.wordsPath}`);
        }
    }

    PanelWindow {
        id: win

        screen: root.target
        visible: root.reveal > 0 && root.target !== null
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        anchors {
            left: true
            right: true
            top: true
            bottom: true
        }

        // the drawers' focus grab lets taps here through (typing into the
        // launcher or the emoji picker's search would close it otherwise)
        Component.onCompleted: Osk.window = win
        Component.onDestruction: if (Osk.window === win)
            Osk.window = null

        WlrLayershell.namespace: "criticality-osk"
        WlrLayershell.layer: WlrLayer.Overlay
        // it never takes the keyboard: the field being typed into keeps it
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        // the board's place, without the rise it comes in on: a Region
        // takes in an item's transform once and doesn't follow it. While
        // the touchpad moves it, the whole screen: the board leaves the
        // pointer behind, and the swipe has to keep reaching it.
        mask: Region {
            item: board.gliding ? everywhere : hitbox
        }

        Item {
            id: everywhere

            anchors.fill: parent
        }

        // the touchpad's two-finger swipe (wheel events only: presses and
        // hover go on to the keys). Over the whole window, which while
        // gliding is the whole screen.
        MouseArea {
            anchors.fill: parent
            z: 100
            acceptedButtons: Qt.NoButton
            cursorShape: undefined
            onWheel: w => board.glide(w)
        }

        Item {
            id: hitbox

            x: board.x
            y: board.y
            width: board.width
            height: board.height
        }

        Item {
            id: board

            // Shift, Ctrl, Alt: 0 off, 1 for the next key, 2 locked
            property int shift: 0
            property int ctrl: 0
            property int alt: 0
            property var lastTap: ({})
            // the key items on show, for finding the one under a finger
            property var keyItems: []
            // the key the preview shows, and the one under the pointer
            property Item bubbleKey: null
            property Item hoverKey: null
            // two fingers on the touchpad are moving it
            property bool gliding: false
            // moved by the header, two fingers on the keys or two on the
            // touchpad: it slides along its rail, and stops with the hand,
            // or as the keyboard is put away under it
            readonly property bool sliding: (grip.active || touch.moving || gliding) && root.up && win.visible
            onSlidingChanged: {
                if (sliding)
                    Sounds.carry("osk-drag", 0.6);
                else if (root.up)
                    Sounds.putDown("osk-drag");
                else
                    Sounds.stop("osk-drag");
            }
            Component.onDestruction: if (sliding)
                Sounds.stop("osk-drag")
            // swipe typing: the finger's path while it draws (in the key
            // area's coordinates; trailTick says it grew), the words the
            // last swipe could have been (the first is the one typed), what
            // it typed, and whether a space is owed ahead of what's next
            property var trail: []
            property int trailTick: 0
            property var cands: []
            property int candPick: 0
            property var swiped: null
            property bool spaceOwed: false
            // the last thing typed was a letter or a digit, tapped: a swiped
            // word is a word of its own, and gets its space after it (another
            // letter does not)
            property bool tapped: false

            readonly property bool numbers: Osk.page === "numbers"
            readonly property var rows: root.pages[Osk.page] ?? root.pages.letters
            readonly property real pad: Tokens.s(8)
            readonly property real gap: Tokens.s(4)
            readonly property real full: Math.max(480, Math.min(win.width - 16, win.width * Config.osk.width))
            // a standard key's width; a row is 13 of them
            readonly property real unit: (full - pad * 2 + gap) / 13
            readonly property real keyUnit: numbers ? unit * 1.75 : unit
            readonly property real keyHeight: Math.round(Math.max(34, Math.min(64, unit * 0.86)))
            readonly property int columns: numbers ? 4 : 13

            width: Math.round(keyUnit * columns - gap + pad * 2)
            height: header.height + keys.height + pad * 2
            x: Math.max(0, Math.min(win.width - width, Osk.centreX * win.width - width / 2))
            y: Math.max(0, Math.min(win.height - height, win.height * (1 - Osk.gapY) - height))
            opacity: root.reveal
            transform: Translate {
                y: (1 - root.reveal) * 28
            }

            function moveTo(nx: real, ny: real): void {
                const cx = Math.max(0, Math.min(win.width - width, nx)) + width / 2;
                const by = Math.max(0, Math.min(win.height - height, ny)) + height;
                Osk.place(cx / win.width, 1 - by / win.height);
            }

            // Two fingers on the touchpad: it goes as the swipe scrolls
            // (with natural scrolling, under the fingers). A mouse wheel's
            // notches don't move it.
            function glide(w: var): void {
                const notch = w.phase === Qt.NoScrollPhase && w.angleDelta.x % 120 === 0 && w.angleDelta.y % 120 === 0;
                if (!gliding && (notch || (w.pixelDelta.x === 0 && w.pixelDelta.y === 0)))
                    return;
                gliding = true;
                glideEnd.restart();
                if (w.phase === Qt.ScrollEnd) {
                    glideEnd.stop();
                    gliding = false;
                }
                moveTo(x + w.pixelDelta.x, y + w.pixelDelta.y);
            }

            function modifiers(): int {
                return (ctrl ? InputMethod.Ctrl : 0) | (alt ? InputMethod.Alt : 0);
            }

            function tapModifier(name: string): void {
                const now = Date.now();
                const quick = now - (lastTap[name] ?? 0) < 400;
                lastTap[name] = now;
                const was = board[name];
                board[name] = was === 0 ? 1 : was === 1 && quick ? 2 : 0;
            }

            function charOf(spec: var): string {
                return shift ? (spec.s ?? spec.t.toUpperCase()) : spec.t;
            }

            // ---- swipe typing ----------------------------------------------
            function canSwipe(k: Item): bool {
                return !!k && Config.osk.swipe && root.wordsReady && Osk.page === "letters" && !Osk.im.sensitive && !ctrl && !alt && k.isChar && /^[a-z]$/.test(k.spec.t);
            }

            function forgetSwipe(): void {
                cands = [];
                swiped = null;
                spaceOwed = false;
                tapped = false;
            }

            // a word in the case Shift asks for (and I as a capital)
            function cased(w: string, mode: int): string {
                if (mode === 2)
                    return w.toUpperCase();
                if (mode === 1 || w === "i" || w.startsWith("i'"))
                    return w.charAt(0).toUpperCase() + w.slice(1);
                return w;
            }

            function rubOut(n: int): void {
                for (let i = 0; i < n; i++)
                    Osk.im.key("BackSpace", 0);
            }

            // the finger lifted: its path (in the key area's coordinates)
            function endSwipe(path: var): void {
                const u = keyUnit;
                const centres = {};
                for (const k of keyItems) {
                    if (!k.isChar || !/^[a-z]$/.test(k.spec.t))
                        continue;
                    const c = k.mapToItem(touch, k.width / 2, k.height / 2);
                    centres[k.spec.t] = [c.x / u, c.y / u];
                }
                const found = Swipe.decode(path.map(p => [p[0] / u, p[1] / u]), centres, 4);
                if (found.length === 0) {
                    Sounds.play("lockout", 0.5);
                    return;
                }
                const mode = shift;
                const word = cased(found[0].word, mode);
                const lead = spaceOwed || tapped ? 1 : 0;
                if (!Osk.im.type((lead ? " " : "") + word, 0)) {
                    Sounds.play("lockout", 0.5);
                    return;
                }
                Sounds.play("key-up", 0.8);
                cands = found.map(f => f.word);
                candPick = 0;
                swiped = {
                    len: word.length,
                    lead: lead,
                    mode: mode,
                    tapped: tapped
                };
                spaceOwed = true;
                tapped = false;
                if (shift === 1)
                    shift = 0;
            }

            // a runner-up tapped: it goes in where the typed one was
            function chooseCand(i: int): void {
                if (!swiped || i === candPick || i < 0 || i >= cands.length)
                    return;
                const word = cased(cands[i], swiped.mode);
                rubOut(swiped.len);
                Osk.im.type(word, 0);
                swiped = {
                    len: word.length,
                    lead: swiped.lead,
                    mode: swiped.mode,
                    tapped: swiped.tapped
                };
                candPick = i;
                Sounds.play("tick");
            }

            // a key let go (or held, for one that repeats): what it does
            function fire(item: Item): bool {
                const spec = item.spec;
                if (spec.go) {
                    Osk.page = spec.go;
                    return true;
                }
                if (spec.hide) {
                    Osk.close();
                    return true;
                }
                if (spec.emoji) {
                    ShellState.emojiRequested(true, "");
                    return true;
                }
                if (spec.m) {
                    tapModifier(spec.m);
                    return true;
                }
                let ok, letter = false;
                if (spec.a === "BackSpace" && swiped && !modifiers()) {
                    // straight after a swipe: the whole word, and its space
                    const back = swiped;
                    forgetSwipe();
                    rubOut(back.len + back.lead);
                    // (as it was before that word)
                    tapped = back.tapped;
                    spaceOwed = back.lead === 1 && !tapped;
                    return true;
                }
                if (spec.a) {
                    ok = Osk.im.key(spec.a, modifiers() | (shift ? InputMethod.Shift : 0));
                } else {
                    const c = charOf(spec);
                    // the space owed after a swiped word, ahead of a letter
                    // or digit (punctuation sits against the word)
                    const lead = spaceOwed && !modifiers() && /^[A-Za-z0-9]$/.test(c);
                    ok = Osk.im.type((lead ? " " : "") + c, modifiers());
                    // (é and the like are letters too: they have a capital)
                    letter = ok && !modifiers() && (/^[0-9]$/.test(c) || c.toLowerCase() !== c.toUpperCase());
                }
                forgetSwipe();
                tapped = letter;
                // the ones held for one key let go
                if (shift === 1)
                    shift = 0;
                if (ctrl === 1)
                    ctrl = 0;
                if (alt === 1)
                    alt = 0;
                if (!ok)
                    item.refuse();
                return ok;
            }

            // another field: nothing is owed there
            Connections {
                target: Osk.im

                function onActiveChanged(): void {
                    board.forgetSwipe();
                }
            }

            // a touchpad swipe that stops without saying so
            Timer {
                id: glideEnd

                interval: 250
                onTriggered: board.gliding = false
            }

            Plate {
                anchors.fill: parent
                color: Colours.alpha(Colours.base, 0.94)
                accent: Osk.im.active ? Colours.coolant : Colours.engraving
                cut: Tokens.s(10)
            }

            // MANUAL INPUT  · QWERTY · [FIELD] [SECURE]      2 FINGERS: MOVE  ×
            Item {
                id: header

                x: board.pad
                y: board.pad - 2
                width: board.width - board.pad * 2
                height: Tokens.s(30)

                DragHandler {
                    id: grip

                    property point from

                    target: null
                    onActiveChanged: if (active)
                        from = Qt.point(board.x, board.y)
                    onActiveTranslationChanged: if (active)
                        board.moveTo(from.x + activeTranslation.x, from.y + activeTranslation.y)
                }
                HoverHandler {
                    cursorShape: grip.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                }

                Row {
                    id: legends

                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.s(8)

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "drag_indicator"
                        size: 18
                        color: Colours.engraving
                    }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !board.numbers
                        text: "Manual input"
                        label: true
                        color: Colours.bright
                    }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        text: board.numbers ? "Keypad" : Osk.page === "symbols" ? "· 123" : Osk.page === "more" ? "· #+=" : "· Qwerty"
                        label: true
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                    }
                    Chip {
                        anchors.verticalCenter: parent.verticalCenter
                        // no link: can't type at all; seat held: another
                        // input method has it, so fields don't call it up
                        readonly property bool fault: !Osk.im.typing || !Osk.im.available

                        text: !Osk.im.typing ? "No link" : !Osk.im.available ? "Seat held" : "Field"
                        lit: Osk.im.active || fault
                        colour: fault ? Colours.accent : Colours.coolant
                    }
                    Chip {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: Osk.im.active && Osk.im.sensitive
                        text: "Secure"
                        lit: true
                        colour: Colours.hazard
                    }
                }

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.s(10)

                    // the words the last swipe could have been: the lit one
                    // is typed, a tap on another swaps it in
                    Repeater {
                        model: board.cands

                        Rectangle {
                            id: cand

                            required property string modelData
                            required property int index
                            readonly property bool picked: index === board.candPick

                            anchors.verticalCenter: parent.verticalCenter
                            // the runners-up only where they clear the legends
                            visible: picked || header.width - legends.width > Tokens.s(300)
                            implicitWidth: candText.implicitWidth + Tokens.s(16)
                            implicitHeight: header.height - Tokens.s(4)
                            color: picked ? Colours.lampFill(Colours.coolant) : candTap.pressed ? Colours.surface1 : "transparent"
                            border.color: picked ? Colours.alpha(Colours.coolant, 0.8) : Colours.edgeStrong
                            border.width: 1

                            Txt {
                                id: candText

                                anchors.centerIn: parent
                                text: board.swiped ? board.cased(cand.modelData, board.swiped.mode) : cand.modelData
                                color: cand.picked ? Colours.coolant : Colours.bright
                                font.pixelSize: Tokens.font.small
                            }
                            TapHandler {
                                id: candTap

                                onTapped: board.chooseCand(cand.index)
                            }
                        }
                    }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        // only where it clears the legends on the left
                        visible: board.cands.length === 0 && !board.numbers && header.width > Tokens.s(520) && header.width - legends.width - closeIcon.width >= implicitWidth + Tokens.s(10) * 2
                        text: "2 fingers: move"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny - 1
                    }
                    Cross {
                        id: closeIcon

                        anchors.verticalCenter: parent.verticalCenter
                        size: 18
                        // (a finger has no hover: lit while it is down too)
                        hot: closeTap.pressed || closeOver.hovered

                        HoverHandler {
                            id: closeOver

                            margin: Tokens.s(10)
                        }
                        TapHandler {
                            id: closeTap

                            // a finger's worth round the small glyph
                            margin: Tokens.s(10)
                            onTapped: Osk.close()
                        }
                    }
                }
            }

            Column {
                id: keys

                x: board.pad
                y: header.y + header.height + Tokens.s(4)
                spacing: board.gap

                Repeater {
                    model: board.rows

                    Row {
                        id: rowItem

                        required property var modelData

                        spacing: board.gap

                        Repeater {
                            model: rowItem.modelData

                            Cap {
                                required property var modelData

                                kb: board
                                spec: modelData
                                width: Math.round(board.keyUnit * (modelData.w ?? 1) - board.gap)
                                height: board.keyHeight
                            }
                        }
                    }
                }
            }

            // Every finger on the keys, and the mouse. One finger: the key it
            // lands on types when it lifts. Two moving together: the keyboard
            // goes with them, and the keys they were on type nothing.
            MultiPointTouchArea {
                id: touch

                objectName: "oskTouch"
                // pointId: { key, sx, sy }
                property var held: ({})
                property bool moving: false
                property var twoFrom: null

                anchors.fill: keys
                mouseEnabled: true
                minimumTouchPoints: 1
                maximumTouchPoints: 10

                // the key under the pointer (the touchpad or a mouse: fingers
                // on the screen don't hover)
                HoverHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onPointChanged: board.hoverKey = hovered ? touch.keyAt(point.position.x, point.position.y) : null
                    onHoveredChanged: if (!hovered)
                        board.hoverKey = null
                }

                function keyAt(px: real, py: real): Item {
                    const slack = board.gap / 2 + 1;
                    for (const k of board.keyItems) {
                        const p = k.mapFromItem(touch, px, py);
                        if (p.x >= -slack && p.y >= -slack && p.x < k.width + slack && p.y < k.height + slack)
                            return k;
                    }
                    return null;
                }

                function fingers(): var {
                    return Object.values(held);
                }

                function centre(): point {
                    const f = fingers().slice(0, 2);
                    return Qt.point((f[0].sx + f[1].sx) / 2, (f[0].sy + f[1].sy) / 2);
                }

                // two fingers down: where they and the board start from (again
                // when a finger is swapped mid-move, so it doesn't jump)
                function anchor(): void {
                    twoFrom = fingers().length === 2 ? {
                        c: centre(),
                        x: board.x,
                        y: board.y
                    } : null;
                }

                function dropAll(): void {
                    for (const f of fingers())
                        f.key?.cancel();
                }

                onPressed: points => {
                    for (const p of points) {
                        const k = moving ? null : keyAt(p.x, p.y);
                        held[p.pointId] = {
                            key: k,
                            sx: p.sceneX,
                            sy: p.sceneY,
                            // swipe typing: the path from a letter, and
                            // whether it has left that letter yet
                            path: board.canSwipe(k) ? [[p.x, p.y]] : null,
                            swipe: false
                        };
                        k?.press();
                    }
                    // a second finger: no swipe (two move the board)
                    if (fingers().length > 1)
                        for (const f of fingers()) {
                            if (f.swipe)
                                board.trail = [];
                            f.path = null;
                            f.swipe = false;
                        }
                    anchor();
                }
                onUpdated: points => {
                    for (const p of points) {
                        const f = held[p.pointId];
                        if (f) {
                            f.sx = p.sceneX;
                            f.sy = p.sceneY;
                        }
                        if (!f?.path)
                            continue;
                        const last = f.path[f.path.length - 1];
                        if (Math.hypot(p.x - last[0], p.y - last[1]) < 2)
                            continue;
                        f.path.push([p.x, p.y]);
                        // off its first letter and onto another: a swipe,
                        // and that letter isn't a tap any more
                        if (!f.swipe && Math.hypot(p.x - f.path[0][0], p.y - f.path[0][1]) > board.keyUnit * 0.55 && keyAt(p.x, p.y) !== f.key) {
                            f.swipe = true;
                            f.key?.cancel();
                            board.trail = f.path;
                        }
                        if (f.swipe)
                            board.trailTick++;
                    }
                    if (!twoFrom || fingers().length !== 2)
                        return;
                    const c = centre();
                    const dx = c.x - twoFrom.c.x, dy = c.y - twoFrom.c.y;
                    if (!moving && Math.hypot(dx, dy) > 14) {
                        moving = true;
                        dropAll();
                    }
                    if (moving)
                        board.moveTo(twoFrom.x + dx, twoFrom.y + dy);
                }
                onReleased: points => {
                    for (const p of points) {
                        const f = held[p.pointId];
                        delete held[p.pointId];
                        if (f?.swipe) {
                            board.trail = [];
                            board.endSwipe(f.path);
                        } else if (f?.key && !moving) {
                            f.key.release();
                        }
                    }
                    if (fingers().length === 0)
                        moving = false;
                    anchor();
                }
                onCanceled: () => {
                    board.trail = [];
                    dropAll();
                    held = {};
                    moving = false;
                    twoFrom = null;
                }
            }

            // the swipe's trail, over the keys
            Canvas {
                id: trailCanvas

                readonly property int tick: board.trailTick
                readonly property var pts: board.trail

                anchors.fill: keys
                z: 5
                visible: board.trail.length > 1
                onTickChanged: requestPaint()
                onPtsChanged: requestPaint()
                onPaint: {
                    const g = getContext("2d");
                    g.clearRect(0, 0, width, height);
                    const p = board.trail;
                    if (p.length < 2)
                        return;
                    g.lineJoin = "round";
                    g.lineCap = "round";
                    g.strokeStyle = Colours.alpha(Colours.coolant, 0.75);
                    g.lineWidth = Math.max(3, board.keyUnit * 0.1);
                    g.beginPath();
                    g.moveTo(p[0][0], p[0][1]);
                    for (let i = 1; i < p.length; i++)
                        g.lineTo(p[i][0], p[i][1]);
                    g.stroke();
                }
            }

            // the key under the finger, magnified above it (the finger hides it)
            Item {
                id: bubble

                readonly property Item key: board.bubbleKey

                visible: key !== null && Config.osk.preview && !Osk.im.sensitive
                z: 10
                width: Math.max(board.keyUnit * 1.4, bubbleText.implicitWidth + Tokens.s(20))
                height: board.keyHeight * 1.35
                x: key ? key.mapToItem(board, 0, 0).x + key.width / 2 - width / 2 : 0
                y: key ? key.mapToItem(board, 0, 0).y - height - Tokens.s(6) : 0

                CutBox {
                    anchors.fill: parent
                    tl: Tokens.s(6)
                    br: Tokens.s(6)
                    color: Colours.surfaceContainerHigh
                    borderColor: Colours.coolant
                }
                Txt {
                    id: bubbleText

                    anchors.centerIn: parent
                    text: bubble.key ? bubble.key.caption : ""
                    color: Colours.bright
                    font.pixelSize: Math.round(board.keyHeight * 0.62)
                    font.weight: Font.Bold
                }
            }
        }
    }

    // a lit chip in the header
    component Chip: Rectangle {
        property string text
        property bool lit: false
        property color colour: Colours.coolant

        implicitWidth: chipText.implicitWidth + Tokens.s(12)
        implicitHeight: Tokens.s(18)
        color: lit ? Colours.lampFill(colour) : "transparent"
        border.color: lit ? Colours.alpha(colour, 0.8) : Colours.edge
        border.width: 1

        Txt {
            id: chipText

            anchors.centerIn: parent
            text: parent.text
            label: true
            color: parent.lit ? parent.colour : Colours.engraving
            font.pixelSize: Tokens.font.tiny - 1
        }
    }

    // one key: a cap on its skirt, pushed down while a finger is on it
    component Cap: Item {
        id: cap

        required property Item kb
        property var spec
        property bool down: false
        property bool repeated: false
        property bool refused: false

        readonly property bool isChar: spec.t !== undefined
        readonly property bool modifierOn: spec.m ? cap.kb[spec.m] > 0 : false
        readonly property bool modifierLocked: spec.m ? cap.kb[spec.m] === 2 : false
        readonly property bool hovered: cap.kb.hoverKey === cap
        // amber for a key pressed or a modifier held for the next key, teal
        // for a locked one or the key under the pointer
        readonly property color lamp: cap.refused ? Colours.accent : cap.down || (cap.modifierOn && !cap.modifierLocked) ? Colours.hazard : Colours.coolant
        readonly property bool lit: cap.refused || cap.down || cap.modifierOn || cap.hovered
        readonly property string caption: isChar ? (spec.t === " " ? "" : cap.kb.charOf(spec)) : (spec.l ?? "")
        readonly property color tone: spec.tone === "go" ? Colours.coolant : spec.tone === "mod" ? Colours.hazard : Colours.label

        function press(): void {
            Sounds.play("key-down", 0.8);
            down = true;
            repeated = false;
            if (spec.repeat)
                repeat.start();
            if (isChar)
                cap.kb.bubbleKey = cap;
        }
        function release(): void {
            const fire = down && !repeated;
            cancel();
            if (fire)
                cap.kb.fire(cap);
        }
        function cancel(): void {
            down = false;
            repeat.stop();
            if (cap.kb.bubbleKey === cap)
                cap.kb.bubbleKey = null;
        }
        function refuse(): void {
            refused = true;
            refusedTimer.restart();
        }

        Component.onCompleted: cap.kb.keyItems.push(cap)
        Component.onDestruction: {
            const i = cap.kb.keyItems.indexOf(cap);
            if (i >= 0)
                cap.kb.keyItems.splice(i, 1);
            if (cap.kb.bubbleKey === cap)
                cap.kb.bubbleKey = null;
        }

        // held: the first after a moment, then at the keyboard's rate
        Timer {
            id: repeat

            interval: cap.repeated ? 28 : 400
            repeat: true
            onTriggered: {
                cap.repeated = true;
                cap.kb.fire(cap);
            }
        }
        Timer {
            id: refusedTimer

            interval: 300
            onTriggered: cap.refused = false
        }

        // the skirt
        CutBox {
            y: Tokens.s(3)
            width: parent.width
            height: parent.height - Tokens.s(3)
            tl: Tokens.s(5)
            br: Tokens.s(5)
            color: Colours.crust
            borderColor: Colours.edge
        }

        Item {
            width: parent.width
            height: parent.height - Tokens.s(3)
            y: cap.down ? Tokens.s(3) : cap.modifierLocked ? 2 : 0

            CutBox {
                anchors.fill: parent
                tl: Tokens.s(5)
                br: Tokens.s(5)
                color: cap.lit && !(cap.hovered && !cap.down && !cap.modifierOn && !cap.refused) ? Colours.lampFill(cap.lamp) : cap.hovered ? Colours.alpha(Colours.coolant, 0.1) : cap.isChar ? Colours.surfaceContainerHigh : Colours.plateRaised
                borderColor: cap.lit ? cap.lamp : Colours.edgeStrong
            }
            // a locked modifier's LED
            Rectangle {
                visible: cap.modifierLocked
                x: Tokens.s(6)
                y: Tokens.s(4)
                width: parent.width - Tokens.s(6) * 2
                height: 2
                color: Colours.coolant
            }
            // the shifted legend, small in the corner
            Txt {
                visible: cap.isChar && cap.spec.s !== undefined
                x: Tokens.s(6)
                y: Tokens.s(3)
                text: cap.spec.s ?? ""
                color: cap.kb.shift ? Colours.bright : Colours.engraving
                font.pixelSize: Math.max(9, Math.round(cap.kb.keyHeight * 0.24))
            }
            Txt {
                visible: !cap.spec.icon
                anchors.centerIn: parent
                anchors.verticalCenterOffset: cap.isChar && cap.spec.s !== undefined ? Tokens.s(3) : 0
                text: cap.isChar ? (cap.spec.s !== undefined ? cap.spec.t : cap.caption) : cap.caption
                label: !cap.isChar
                color: cap.isChar ? Colours.bright : cap.modifierOn ? cap.lamp : cap.tone
                font.pixelSize: cap.isChar ? Math.round(cap.kb.keyHeight * 0.4) : Tokens.font.tiny
                font.weight: cap.isChar ? Font.Medium : Font.Bold
            }
            Icon {
                visible: !!cap.spec.icon
                anchors.centerIn: parent
                text: cap.spec.icon ?? ""
                // by the key, which goes by the screen: Icon's own scaling undone
                size: Math.round(cap.kb.keyHeight * 0.42) / Tokens.ui
                fill: cap.modifierOn ? 1 : 0
                color: cap.modifierOn ? cap.lamp : cap.tone
            }
        }
    }

    // The pages. A key: t types a character (s: with Shift, else t in
    // capitals); a presses a key by its keysym name; m is a modifier; go
    // turns to another page; hide puts the keyboard away; emoji opens the
    // emoji picker. w is its width in standard keys (a row is 13), icon a
    // Material Symbol, l a legend, repeat: repeats while held.
    //
    // Letters only on the first page; the symbols follow iOS: 123 with the
    // digits and the common ones, #+= (where Shift is) with the rest.
    readonly property var pages: {
        const keyed = (chars, w) => chars.split("").map(t => w ? {
                    t: t,
                    w: w
                } : {
                    t: t
                });
        const left = {
            a: "Left",
            icon: "keyboard_arrow_left",
            repeat: true
        };
        const right = {
            a: "Right",
            icon: "keyboard_arrow_right",
            repeat: true
        };
        // down, then up: h j k l
        const arrows = [left,
            {
                a: "Down",
                icon: "keyboard_arrow_down",
                repeat: true
            },
            {
                a: "Up",
                icon: "keyboard_arrow_up",
                repeat: true
            },
            right];
        const space = w => ({
                    t: " ",
                    icon: "space_bar",
                    w: w
                });
        const hide = w => ({
                    hide: true,
                    icon: "keyboard_hide",
                    w: w
                });
        const bottom = page => [hide(1), page === "letters" ? {
                    go: "symbols",
                    l: "123",
                    tone: "go",
                    w: 1.5
                } : {
                    go: "letters",
                    l: "Abc",
                    tone: "go",
                    w: 1.5
                },
                {
                    emoji: true,
                    icon: "mood"
                },
                {
                    m: "ctrl",
                    l: "Ctrl",
                    tone: "mod",
                    w: 1.25
                },
                {
                    m: "alt",
                    l: "Alt",
                    tone: "mod",
                    w: 1.25
                },
                space(3), ...arrows];
        const esc = {
            a: "Escape",
            l: "Esc",
            w: 1.5
        };
        const backspace = (w => ({
                        a: "BackSpace",
                        icon: "backspace",
                        repeat: true,
                        w: w
                    }));
        const tab = w => ({
                    a: "Tab",
                    icon: "keyboard_tab",
                    w: w
                });
        const enter = w => ({
                    a: "Return",
                    icon: "keyboard_return",
                    tone: "go",
                    w: w
                });
        const shift = {
            m: "shift",
            icon: "shift",
            tone: "mod",
            w: 3
        };
        // where Shift is on the letters: the other symbols page
        const turn = (to, l) => ({
                    go: to,
                    l: l,
                    tone: "mod",
                    w: 2.5
                });
        const marks = keyed(".,?!'", 1.6);
        return {
            letters: [[esc, ...keyed("qwertyuiop"), backspace(1.5)], [tab(2), ...keyed("asdfghjkl"), enter(2)], [shift, ...keyed("zxcvbnm"), shift], bottom("letters")],
            symbols: [[esc, ...keyed("1234567890"), backspace(1.5)], [tab(1.5), ...keyed("-/:;()$&@\""), enter(1.5)], [turn("more", "#+="), ...marks, turn("more", "#+=")], bottom("symbols")],
            more: [[esc, ...keyed("[]{}#%^*+="), backspace(1.5)], [tab(1.5), ...keyed("_\\|~<>`€£•"), enter(1.5)], [turn("symbols", "123"), ...marks, turn("symbols", "123")], bottom("more")],
            numbers: [[...keyed("123"), backspace(1)], keyed("456-"), [...keyed("789"), enter(1)], [
                    {
                        go: "letters",
                        l: "Abc",
                        tone: "go"
                    },
                    ...keyed(",0.")], [hide(1), left, space(1), right]]
        };
    }
}
