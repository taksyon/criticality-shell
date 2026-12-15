pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Criticality
import qs.config
import qs.services
import qs.components

// MANUAL INPUT: the on-screen keyboard, a key panel floating over the
// windows (nothing is pushed out of its way). It comes up on the focused
// screen; drag it by its header, or with two fingers anywhere on it. Keys
// type on release, so a second finger landing to move it types nothing;
// Backspace and the arrows repeat while held. Shift, Ctrl and Alt hold for
// the next key; tapped twice they lock. Services/Osk.qml says when it's up.
Scope {
    id: root

    // the screen it comes up on: the focused one when it opens
    property ShellScreen target: Quickshell.screens[0] ?? null
    property real reveal: Osk.shown ? 1 : 0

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

        WlrLayershell.namespace: "criticality-osk"
        WlrLayershell.layer: WlrLayer.Overlay
        // it never takes the keyboard: the field being typed into keeps it
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        // the board's place, without the rise it comes in on: a Region
        // takes in an item's transform once and doesn't follow it
        mask: Region {
            item: hitbox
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
            // the key the preview shows
            property Item bubbleKey: null

            readonly property bool numbers: Osk.page === "numbers"
            readonly property var rows: root.pages[Osk.page] ?? root.pages.letters
            readonly property real pad: 8
            readonly property real gap: 4
            readonly property real full: Math.max(480, Math.min(win.width - 16, win.width * Config.osk.width))
            // a standard key's width; a row is 15 of them
            readonly property real unit: (full - pad * 2 + gap) / 15
            readonly property real keyUnit: numbers ? unit * 1.75 : unit
            readonly property real keyHeight: Math.round(Math.max(34, Math.min(64, unit * 0.86)))
            readonly property int columns: numbers ? 4 : 15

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
                if (spec.m) {
                    tapModifier(spec.m);
                    return true;
                }
                let ok;
                if (spec.a)
                    ok = Osk.im.key(spec.a, modifiers() | (shift ? InputMethod.Shift : 0));
                else
                    ok = Osk.im.type(charOf(spec), modifiers());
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

            Plate {
                anchors.fill: parent
                color: Colours.alpha(Colours.base, 0.94)
                accent: Osk.im.active ? Colours.coolant : Colours.engraving
                cut: 10
            }

            // MANUAL INPUT  · QWERTY · [FIELD] [SECURE]      2 FINGERS: MOVE  ×
            Item {
                id: header

                x: board.pad
                y: board.pad - 2
                width: board.width - board.pad * 2
                height: 30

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
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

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
                        text: board.numbers ? "Keypad" : Osk.page === "symbols" ? "· Symbols" : "· Qwerty"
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
                    spacing: 10

                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !board.numbers && header.width > 520
                        text: "2 fingers: move"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny - 1
                    }
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "close"
                        size: 18
                        color: closeTap.pressed ? Colours.accent : Colours.label

                        TapHandler {
                            id: closeTap

                            // a finger's worth round the small glyph
                            margin: 10
                            onTapped: Osk.close()
                        }
                    }
                }
            }

            Column {
                id: keys

                x: board.pad
                y: header.y + header.height + 4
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

                // pointId: { key, sx, sy }
                property var held: ({})
                property bool moving: false
                property var twoFrom: null

                anchors.fill: keys
                mouseEnabled: true
                minimumTouchPoints: 1
                maximumTouchPoints: 10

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
                            sy: p.sceneY
                        };
                        k?.press();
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
                        if (f?.key && !moving)
                            f.key.release();
                    }
                    if (fingers().length === 0)
                        moving = false;
                    anchor();
                }
                onCanceled: () => {
                    dropAll();
                    held = {};
                    moving = false;
                    twoFrom = null;
                }
            }

            // the key under the finger, magnified above it (the finger hides it)
            Item {
                id: bubble

                readonly property Item key: board.bubbleKey

                visible: key !== null && Config.osk.preview && !Osk.im.sensitive
                z: 10
                width: Math.max(board.keyUnit * 1.4, bubbleText.implicitWidth + 20)
                height: board.keyHeight * 1.35
                x: key ? key.mapToItem(board, 0, 0).x + key.width / 2 - width / 2 : 0
                y: key ? key.mapToItem(board, 0, 0).y - height - 6 : 0

                CutBox {
                    anchors.fill: parent
                    tl: 6
                    br: 6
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

        implicitWidth: chipText.implicitWidth + 12
        implicitHeight: 18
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
        readonly property string caption: isChar ? (spec.t === " " ? "" : cap.kb.charOf(spec)) : (spec.l ?? "")
        readonly property color tone: spec.tone === "go" ? Colours.coolant : spec.tone === "mod" ? Colours.hazard : Colours.label

        function press(): void {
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
            y: 3
            width: parent.width
            height: parent.height - 3
            tl: 5
            br: 5
            color: Colours.crust
            borderColor: Colours.edge
        }

        Item {
            width: parent.width
            height: parent.height - 3
            y: cap.down ? 3 : cap.modifierLocked ? 2 : 0

            CutBox {
                anchors.fill: parent
                tl: 5
                br: 5
                color: cap.refused ? Colours.lampFill(Colours.accent) : cap.down ? Colours.surface0 : cap.modifierOn ? Colours.lampFill(Colours.hazard) : cap.isChar ? Colours.surfaceContainerHigh : Colours.plateRaised
                borderColor: cap.refused ? Colours.accent : cap.modifierOn ? Colours.hazard : cap.down ? Colours.coolant : Colours.edgeStrong
            }
            // a locked modifier's LED
            Rectangle {
                visible: cap.modifierLocked
                x: 6
                y: 4
                width: parent.width - 12
                height: 2
                color: Colours.hazard
            }
            // the shifted legend, small in the corner
            Txt {
                visible: cap.isChar && cap.spec.s !== undefined
                x: 6
                y: 3
                text: cap.spec.s ?? ""
                color: cap.kb.shift ? Colours.bright : Colours.engraving
                font.pixelSize: Math.max(9, Math.round(cap.kb.keyHeight * 0.24))
            }
            Txt {
                visible: !cap.spec.icon
                anchors.centerIn: parent
                anchors.verticalCenterOffset: cap.isChar && cap.spec.s !== undefined ? 3 : 0
                text: cap.isChar ? (cap.spec.s !== undefined ? cap.spec.t : cap.caption) : cap.caption
                label: !cap.isChar
                color: cap.isChar ? Colours.bright : cap.modifierOn ? Colours.hazard : cap.tone
                font.pixelSize: cap.isChar ? Math.round(cap.kb.keyHeight * 0.4) : Tokens.font.tiny
                font.weight: cap.isChar ? Font.Medium : Font.Bold
            }
            Icon {
                visible: !!cap.spec.icon
                anchors.centerIn: parent
                text: cap.spec.icon ?? ""
                size: Math.round(cap.kb.keyHeight * 0.42)
                fill: cap.modifierOn ? 1 : 0
                color: cap.modifierOn ? Colours.hazard : cap.tone
            }
        }
    }

    // The pages. A key: t types a character (s: with Shift, else t in
    // capitals); a presses a key by its keysym name; m is a modifier; go
    // turns to another page; hide puts the keyboard away. w is its width
    // in standard keys (a row is 15), icon a Material Symbol, l a legend,
    // repeat: repeats while held.
    readonly property var pages: {
        const keyed = (pairs, shifted) => pairs.split("").map((t, i) => shifted ? {
                    t: t,
                    s: shifted[i]
                } : {
                    t: t
                });
        const bottom = page => [
                {
                    hide: true,
                    icon: "keyboard_hide",
                    w: 1.25
                },
                page === "letters" ? {
                    go: "symbols",
                    l: "Sym",
                    tone: "go",
                    w: 1.5
                } : {
                    go: "letters",
                    l: "Abc",
                    tone: "go",
                    w: 1.5
                },
                {
                    m: "alt",
                    l: "Alt",
                    tone: "mod",
                    w: 1.25
                },
                {
                    t: " ",
                    icon: "space_bar",
                    w: 7
                },
                {
                    a: "Left",
                    icon: "keyboard_arrow_left",
                    repeat: true
                },
                {
                    a: "Up",
                    icon: "keyboard_arrow_up",
                    repeat: true
                },
                {
                    a: "Down",
                    icon: "keyboard_arrow_down",
                    repeat: true
                },
                {
                    a: "Right",
                    icon: "keyboard_arrow_right",
                    repeat: true
                }
            ];
        const esc = {
            a: "Escape",
            l: "Esc"
        };
        const backspace = {
            a: "BackSpace",
            icon: "backspace",
            repeat: true,
            w: 2
        };
        const tab = {
            a: "Tab",
            icon: "keyboard_tab",
            w: 1.5
        };
        const ctrl = {
            m: "ctrl",
            l: "Ctrl",
            tone: "mod",
            w: 1.75
        };
        const enter = {
            a: "Return",
            icon: "keyboard_return",
            tone: "go",
            w: 2.25
        };
        const shift = w => ({
                    m: "shift",
                    icon: "shift",
                    tone: "mod",
                    w: w
                });
        const digits = [esc, ...keyed("1234567890-=", "!@#$%^&*()_+"), backspace];
        return {
            letters: [digits, [tab, ...keyed("qwertyuiop"), ...keyed("[]", "{}"),
                    {
                        t: "\\",
                        s: "|",
                        w: 1.5
                    }
                ], [ctrl, ...keyed("asdfghjkl"), ...keyed(";'", ":\""), enter], [shift(2.25), ...keyed("zxcvbnm"), ...keyed(",./", "<>?"), shift(2.75)], bottom("letters")],
            symbols: [digits, [tab, ...keyed("!@#$%^&*()"), ...keyed("[]"),
                    {
                        t: "\\",
                        w: 1.5
                    }
                ], [ctrl, ...keyed("`~_+{}|:\""), ...keyed("<>"), enter], [shift(2.25), ...keyed("éèàçñüöß€£"), shift(2.75)], bottom("symbols")],
            numbers: [keyed("123").concat([
                    {
                        a: "BackSpace",
                        icon: "backspace",
                        repeat: true
                    }
                ]), keyed("456-"), keyed("789").concat([
                    {
                        a: "Return",
                        icon: "keyboard_return",
                        tone: "go"
                    }
                ]), [
                    {
                        go: "letters",
                        l: "Abc",
                        tone: "go"
                    }
                ].concat(keyed(",0.")), [
                    {
                        hide: true,
                        icon: "keyboard_hide"
                    },
                    {
                        a: "Left",
                        icon: "keyboard_arrow_left",
                        repeat: true
                    },
                    {
                        t: " ",
                        icon: "space_bar"
                    },
                    {
                        a: "Right",
                        icon: "keyboard_arrow_right",
                        repeat: true
                    }
                ]]
        };
    }
}
