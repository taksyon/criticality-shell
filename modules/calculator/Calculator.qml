// modules/calculator/Calculator.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components

// The calculator: a small plate driven out of the right side of the frame
// below the gauges, with a display and a keypad. The sums are done by `bc
// -l`, so what the keys can't say can be typed: sqrt(2), 2^64, s(1), a
// whole expression with brackets. The f(x) key in the header folds out a
// second bank of keys for bc's functions, named as a calculator names them
// (sin, ln, √, xʸ: defined for bc in `prelude`), with DEG to work the
// angles in degrees. Opened with criticality:calculator, `ipc
// call calc toggle` or the lit slot in the frame; Escape clears it, then
// puts it away, and so does a click elsewhere. The lock key in the header
// keeps it out through both; a click elsewhere then only takes the keyboard
// away, and a click on the plate brings it back. Enter or = works it out,
// Ctrl+C or a click on the display copies the answer.
Item {
    id: root

    required property real thickness
    // laid out for the right frame and shown mirrored in the left one (a
    // bar on the right): the window flips this whole item, and what is
    // read on the plate is flipped back
    property bool mirrored: false

    property bool isOpen: false
    readonly property alias hitbox: clipper
    readonly property alias handle: handle
    readonly property alias tag: tag
    // held out by the lock key
    property bool locked: false
    // it has the keyboard: always while unlocked, and while locked until
    // a click elsewhere
    property bool engaged: true
    readonly property bool wantsKeyboard: isOpen && (!locked || engaged)
    // border.tools "dark": the pointer is against this edge of the frame
    // (the window says), which wakes the slot
    property bool edgeAwake: false
    // where the slot in the frame starts (the window puts it below the
    // gauges' drawer)
    property real handleY: height / 2
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    readonly property real frameEdge: width - thickness
    // In the top frame instead (along a bottom bar): its slot lies along
    // the top frame at `slotX`, and the plate comes down out of it.
    property bool atTop: false
    property real slotX: thickness

    readonly property real keyWidth: Tokens.s(52)
    readonly property real keyHeight: Tokens.s(38)
    readonly property real keyGap: Tokens.s(6)

    // 0 in the frame .. 1 out; driven by `Drive`, never bound
    property real reveal: 0
    readonly property real bankWidth: keyWidth * 3 + keyGap * 3
    // the function bank: folded out by the f(x) key
    property bool extended: false
    property real bankOut: extended ? 1 : 0
    onExtendedChanged: if (reveal > 0)
        Sounds.move(extended ? Sounds.pick("bank-out", "tray-out") : Sounds.pick("bank-in", "tray-in"))
    readonly property real bodyWidth: keyWidth * 4 + keyGap * 3 + gap * 2 + bankWidth * bankOut

    Behavior on bankOut {
        Anim {
            duration: Tokens.anim.normal
        }
    }

    // angles in degrees (sin, cos, tan take them, atan gives them)
    property bool degrees: false
    readonly property real bodyHeight: content.implicitHeight + gap * 2
    // by itself, level with its slot; dragged along the frame, where the
    // operator left it (the frame's mover, through its `placing`; kept in
    // PlateSizes, the side's place and the top's apart); either way as far
    // as the frame allows (a dragged one clear of its cut corners)
    readonly property real homeY: Math.max(thickness + Tokens.s(8), Math.min(height - thickness - Tokens.s(8) - bodyHeight - gusset * 2, handle.y + handle.height / 2 - bodyHeight / 2 - gusset))
    readonly property real endGap: PlateSizes.endGap(height - thickness * 2 - bodyHeight - gusset * 2, Tokens.s(8))
    readonly property real leastY: Math.min(homeY, thickness + endGap)
    readonly property real mostY: Math.max(homeY, height - thickness - endGap - bodyHeight - gusset * 2)
    readonly property real plateY: PlateSizes.place("calc", "y", leastY, mostY, homeY)
    // across, out of the top: under its slot, or where it was left (its
    // body against the left frame at the least)
    readonly property real leastX: thickness - gusset
    readonly property real mostX: Math.max(leastX, width - thickness - Math.max(Tokens.s(8), Tokens.border.rounding) - bodyWidth - gusset * 2)
    readonly property real homeX: Math.min(width - thickness - Tokens.s(8) - bodyWidth - gusset * 2, handle.x + handle.width / 2 - bodyWidth / 2 - gusset)
    readonly property real wantX: PlateSizes.place("calc", "x", leastX, mostX, homeX)
    readonly property real plateX: inCorner ? thickness - 1 : wantX
    // pushed into the top-left corner: joined to the left frame as well
    // (MachinedPlate's corner), braced into it below
    readonly property bool inCorner: atTop && wantX < thickness + Tokens.s(40)
    readonly property var placing: atTop ? {
        axis: "x",
        edge: "top",
        // (in the corner its body is against the left frame, however near
        // to it that was asked for)
        at: inCorner ? leastX : wantX,
        from: leastX,
        to: mostX,
        home: homeX < thickness + Tokens.s(40) ? leastX : homeX,
        corner: inCorner,
        press: () => grabbed()
    } : {
        axis: "y",
        edge: "right",
        at: plateY,
        from: leastY,
        to: mostY,
        home: homeY,
        press: () => grabbed()
    }
    readonly property real brace: inCorner ? gusset : 0

    // what is being keyed in, as shown (× ÷ − for * / -)
    property string entry: ""
    // the line above it: the sum just worked out, or a word about it
    property string note: ""
    property string answer: ""
    // the answer is on the display: a digit starts afresh, an operator
    // carries on from it
    property bool fresh: false

    // the function bank: what the key says, and what it keys in
    readonly property var bank: [
        {
            cap: "DEG",
            put: ""
        },
        {
            cap: "π",
            put: "π"
        },
        {
            cap: ",",
            put: ","
        },
        {
            cap: "sin",
            put: "sin("
        },
        {
            cap: "cos",
            put: "cos("
        },
        {
            cap: "tan",
            put: "tan("
        },
        {
            cap: "tan⁻¹",
            put: "atan("
        },
        {
            cap: "ln",
            put: "ln("
        },
        {
            cap: "log",
            put: "log("
        },
        {
            cap: "√",
            put: "√("
        },
        {
            cap: "x²",
            put: "^2"
        },
        {
            cap: "xʸ",
            put: "^"
        },
        {
            cap: "eˣ",
            put: "exp("
        },
        {
            cap: "Jₙ",
            put: "j("
        },
        {
            cap: "mod",
            put: "%"
        }
    ]

    // The calculator's names, for bc (GNU bc: names longer than a letter),
    // a line each. k turns the angles: 1 for radians. Sums are done to 20
    // places and rnd() rounds the answer to 10, so sin(30) in degrees is
    // 0.5 and not 0.49999999999999999999. mod() is the remainder bc's own
    // % only gives at scale 0; pow() takes powers that aren't whole.
    readonly property string prelude: ["scale=20", "pi=4*a(1)", "k=" + (degrees ? "pi/180" : "1"), "define sin(x) { return (s(x*k)); }", "define cos(x) { return (c(x*k)); }", "define tan(x) { return (s(x*k)/c(x*k)); }", "define atan(x) { return (a(x)/k); }", "define ln(x) { return (l(x)); }", "define log(x) { return (l(x)/l(10)); }", "define exp(x) { return (e(x)); }", "define pow(x,y) { return (e(y*l(x))); }", "define mod(x,y) { auto s,r; s=scale; scale=0; r=x%y; scale=s; return (r); }", "define rnd(x) { auto s; s=scale; scale=10; if (x<0) x=(x-0.00000000005)/1 else x=(x+0.00000000005)/1; scale=s; return (x); }", ""].join("\n")

    readonly property var keypad: ["C", "(", ")", "⌫", "7", "8", "9", "÷", "4", "5", "6", "×", "1", "2", "3", "−", "0", ".", "=", "+"]

    function open(): void {
        if (!Config.calculator.enabled)
            return;
        isOpen = true;
        Stacking.raise("calc");
        engage();
    }

    // `force`: close even when locked (its own shortcut, slot or IPC,
    // fullscreen)
    function close(force = false): void {
        if (locked && !force) {
            engaged = false;
            return;
        }
        locked = false;
        isOpen = false;
    }

    function toggle(): void {
        if (isOpen)
            close(true);
        else
            open();
    }

    function engage(): void {
        engaged = true;
        keys.forceActiveFocus();
    }

    // taken hold of to be moved: as a press on its plate
    function grabbed(): void {
        engage();
    }

    function clear(): void {
        entry = "";
        note = "";
        answer = "";
        fresh = false;
    }

    function press(k: string): void {
        if (k === "C") {
            clear();
        } else if (k === "⌫") {
            if (fresh)
                clear();
            else
                entry = entry.slice(0, -1);
        } else if (k === "=") {
            work();
        } else {
            if (fresh) {
                // an operator goes on from the answer; anything else starts over
                entry = "+×÷−^%".includes(k[0]) ? answer : "";
                fresh = false;
            }
            entry += k;
        }
    }

    function work(): void {
        if (!entry || bc.running)
            return;
        const sum = entry.replace(/×/g, "*").replace(/÷/g, "/").replace(/−/g, "-").replace(/π/g, "pi").replace(/√/g, "sqrt");
        // numbers, operators, brackets and bc's own function names: nothing
        // that could be more than a sum
        if (!/^[0-9a-z.,+\-*\/^%() ]+$/.test(sum)) {
            note = "ERROR";
            return;
        }
        // between two plain numbers % is the remainder; bc's own % isn't
        // (not with decimal places to work to)
        const modded = sum.replace(/(\d+(?:\.\d+)?) *% *(\d+(?:\.\d+)?)/g, "mod($1,$2)");
        if (modded.includes("%")) {
            note = "KEY IT AS mod(a,b)";
            return;
        }
        bc.sum = entry;
        bc.command = ["sh", "-c", "printf '%srnd(%s)\\n' \"$1\" \"$2\" | BC_LINE_LENGTH=0 timeout 2 bc -l 2>&1", "sh", prelude, modded];
        bc.running = true;
    }

    // bc's number, as a person writes it: 2.500000000000 -> 2.5, -.5 -> -0.5
    function tidy(n: string): string {
        if (n.includes("."))
            n = n.replace(/0+$/, "").replace(/\.$/, "");
        n = n.replace(/^(-?)\./, "$10.");
        return n === "" || n === "-0" || n === "-" ? "0" : n;
    }

    function copy(): void {
        if (!answer)
            return;
        Quickshell.execDetached(["wl-copy", "--", answer]);
        note = "COPIED";
        Sounds.play("copy");
    }

    Process {
        id: bc

        property string sum

        stdout: StdioCollector {
            id: said
        }
        onExited: code => {
            const out = said.text.trim();
            if (code === 0 && /^-?\d*\.?\d+$/.test(out)) {
                root.answer = root.tidy(out);
                root.note = bc.sum + " =";
                root.entry = root.answer;
                root.fresh = true;
            } else {
                root.note = code === 127 ? "bc IS NOT INSTALLED" : code === 124 ? "TOOK TOO LONG" : /divide by zero/i.test(out) ? "DIVIDE BY ZERO" : /scale in exponent/i.test(out) ? "WHOLE POWERS: pow(x,y)" : /negative/i.test(out) ? "NO REAL ANSWER" : "ERROR";
            }
        }
    }

    Drive {
        target: root
        sound: "calculator"
        open: root.isOpen
        stroke: Tokens.anim.osdStroke
        soundOut: "panel-out"
        soundIn: "panel-in"
        kick: kick
        axis: root.atTop ? "y" : "x"
        outward: root.atTop ? 1 : -1
    }

    Item {
        id: clipper

        x: root.atTop ? root.plateX : root.frameEdge + 1 - width
        y: root.atTop ? root.thickness - 1 : root.plateY
        // (a corner plate's window reaches a pixel into the left frame, over
        // its hairline: the frame leaves the line out where a window crosses it)
        width: root.atTop ? root.bodyWidth + root.gusset * (root.inCorner ? 1 : 2) + (root.inCorner ? 1 : 0) : (root.bodyWidth + 2) * root.reveal
        height: root.atTop ? (root.bodyHeight + root.brace + 2) * root.reveal : root.bodyHeight + root.gusset * 2
        clip: true
        visible: root.reveal > 0

        Item {
            id: drawer

            x: root.atTop ? (root.inCorner ? 1 : 0) : root.frameEdge - root.bodyWidth * root.reveal - clipper.x
            y: root.atTop ? 1 - root.bodyHeight * (1 - Math.min(1, root.reveal)) : 0
            width: root.atTop ? parent.width - x : root.bodyWidth
            height: root.atTop ? root.bodyHeight + root.brace : parent.height

            transform: Translate {
                id: kick
            }

            // keeps the frame's own column the frame's colour while the
            // plate knocks at its end stop (only over an opaque frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                x: root.atTop ? 0 : root.frameEdge - clipper.x - drawer.x - kick.x
                y: root.atTop ? -drawer.y - kick.y : 0
                width: root.atTop ? parent.width : 1
                height: root.atTop ? 1 : parent.height
                color: Colours.frame
            }

            // the left frame's hairline, where a corner plate joins it
            Rectangle {
                visible: root.inCorner && Colours.panelOpacity >= 1
                x: -1
                width: 1.5
                height: parent.height
                color: Colours.frame
            }

            MachinedPlate {
                edge: root.atTop ? "top" : "right"
                corner: root.inCorner
                along: root.atTop ? root.bodyWidth : root.bodyHeight
                out: root.atTop ? root.bodyHeight : root.bodyWidth
                gusset: root.gusset
                cutStart: Tokens.s(18)
                cutEnd: Tokens.s(10)
                notchAt: 0.7
                accent: Colours.coolant
            }

            // a click on the plate gives a locked calculator the keyboard back
            MouseArea {
                anchors.fill: parent
                onPressed: root.engage()
            }

            Column {
                id: content

                // (the window lays this module out mirrored, for the left
                // frame: what is read stays the right way round)
                transform: Scale {
                    origin.x: content.width / 2
                    xScale: root.mirrored ? -1 : 1
                }

                x: root.atTop ? (root.inCorner ? 0 : root.gusset) + root.gap : root.gap
                y: root.atTop ? root.gap : root.gusset + root.gap
                width: root.bodyWidth - root.gap * 2
                spacing: Tokens.s(10)

                Item {
                    width: parent.width
                    height: Tokens.s(22)

                    Rectangle {
                        width: Tokens.s(3)
                        height: parent.height
                        color: Colours.coolant
                    }
                    Txt {
                        x: Tokens.s(12)
                        // clear of the keys on the right: at a large font
                        // scale the title steps down rather than run under them
                        width: Math.max(0, graphKey.x - x - Tokens.s(6))
                        elide: Text.ElideRight
                        anchors.verticalCenter: parent.verticalCenter
                        text: "CALCULATOR"
                        color: Colours.text
                        font.pixelSize: Tokens.font.body
                        // its tracking closes up where the room is short
                        font.letterSpacing: Math.max(0.5, Math.min(Tokens.font.trackingWide, (width - calcTitle.advanceWidth) / text.length))

                        TextMetrics {
                            id: calcTitle

                            text: "CALCULATOR"
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.body
                        }
                    }
                    // the lock: a latching key that keeps the plate out
                    Key {
                        id: lockKey

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -1
                        width: Tokens.s(22)
                        height: Tokens.s(22)
                        cut: Tokens.s(4)
                        latch: true
                        lit: root.locked
                        icon: root.locked ? "lock" : "lock_open"
                        tip: root.locked ? "Let it go away again" : "Keep it out"
                        iconSize: 12
                        onClicked: {
                            root.locked = !root.locked;
                            root.engage();
                        }
                    }
                    // folds the function bank out and in
                    Key {
                        id: bankKey

                        anchors.right: lockKey.left
                        anchors.rightMargin: Tokens.s(6)
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -1
                        width: Math.max(Tokens.s(40), implicitWidth - Tokens.s(6))
                        height: Tokens.s(22)
                        cut: Tokens.s(4)
                        text: "f(x)"
                        asWritten: true
                        fontSize: Tokens.font.tiny
                        latch: true
                        lit: root.extended
                        lamp: Colours.coolant
                        onClicked: {
                            root.extended = !root.extended;
                            root.engage();
                        }
                    }
                    // the graphing calculator, in a window of its own
                    Key {
                        id: graphKey

                        anchors.right: bankKey.left
                        anchors.rightMargin: Tokens.s(6)
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -1
                        width: Tokens.s(26)
                        height: Tokens.s(22)
                        cut: Tokens.s(4)
                        icon: "show_chart"
                        tip: ShellState.grapherOpen ? "Put the grapher away" : "The grapher, in its own window"
                        iconSize: 14
                        latch: true
                        lit: ShellState.grapherOpen
                        lamp: Colours.coolant
                        // (and the plate away, unless locked out: the
                        // window wants the keyboard)
                        onClicked: {
                            ShellApps.find("grapher").toggle();
                            if (ShellState.grapherOpen)
                                root.close();
                        }
                    }
                }

                Display {
                    width: parent.width
                    implicitHeight: Tokens.s(58)
                    padX: Tokens.s(10)
                    padY: Tokens.s(6)

                    Txt {
                        width: parent.width
                        text: root.note
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideLeft
                        color: Colours.displayLabel
                        font.pixelSize: Tokens.font.tiny
                    }
                    Txt {
                        y: Tokens.s(18)
                        width: parent.width
                        text: root.entry || "0"
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideLeft
                        color: root.fresh ? Colours.displayUranium : Colours.displayText
                        font.pixelSize: Tokens.font.large
                        font.weight: Font.Bold
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: root.answer ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            root.copy();
                            root.engage();
                        }
                    }
                }

                Row {
                    // the function bank, sliding out from under the keypad
                    Item {
                        width: root.bankWidth * root.bankOut
                        height: bankGrid.height
                        clip: true
                        visible: root.bankOut > 0

                        Grid {
                            id: bankGrid

                            columns: 3
                            spacing: root.keyGap

                            Repeater {
                                model: root.bank

                                Key {
                                    required property var modelData
                                    readonly property bool isDeg: modelData.cap === "DEG"

                                    width: root.keyWidth
                                    height: root.keyHeight
                                    text: isDeg && !root.degrees ? "RAD" : modelData.cap
                                    asWritten: true
                                    fontSize: Tokens.font.small
                                    latch: isDeg
                                    lit: isDeg && root.degrees
                                    lamp: Colours.hazard
                                    onClicked: {
                                        if (isDeg)
                                            root.degrees = !root.degrees;
                                        else
                                            root.press(modelData.put);
                                        root.engage();
                                    }
                                }
                            }
                        }
                    }

                    Grid {
                        columns: 4
                        spacing: root.keyGap

                        Repeater {
                            model: root.keypad

                            Key {
                                required property string modelData

                                width: root.keyWidth
                                height: root.keyHeight
                                text: modelData
                                fontSize: Tokens.font.body
                                lit: modelData === "="
                                lamp: Colours.coolant
                                onClicked: {
                                    root.press(modelData);
                                    root.engage();
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // the slot in the right frame (or the top) that brings it out
    FrameSlot {
        id: handle

        x: root.atTop ? root.slotX : root.width - width
        y: root.atTop ? 0 : Math.min(root.handleY, root.height - root.thickness - height - Tokens.s(8))
        thickness: root.thickness
        across: root.atTop
        // (the service bay has its key instead: border.tools "bay")
        on: Config.calculator.enabled && Config.calculator.handle && root.thickness > 2 && !FrameTools.bay
        lamp: Colours.coolant
        lit: root.isOpen
        open: root.isOpen
        awake: root.edgeAwake
        onClicked: ShellState.calcRequested(true)
    }
    // what the slot is, while the pointer is on it
    SlotTag {
        id: tag

        slot: handle
        icon: "calculate"
        accent: Colours.coolant
        suppressed: root.reveal > 0
        mirrored: root.mirrored
    }

    Item {
        id: keys

        focus: root.isOpen
        Keys.onPressed: event => {
            const ctrl = event.modifiers & Qt.ControlModifier;
            if (event.key === Qt.Key_Escape) {
                // (locked, the last Escape only lets go of the keyboard)
                if (root.entry || root.note)
                    root.clear();
                else
                    root.close();
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.text === "=") {
                root.work();
            } else if (event.key === Qt.Key_Backspace) {
                root.press("⌫");
            } else if (event.key === Qt.Key_Delete) {
                root.clear();
            } else if (ctrl && event.key === Qt.Key_C) {
                root.copy();
            } else if (!ctrl && /^[0-9a-z.,+\-*\/^%() ]$/.test(event.text)) {
                root.press(({
                        "*": "×",
                        "/": "÷",
                        "-": "−"
                    })[event.text] ?? event.text);
            } else {
                return;
            }
            event.accepted = true;
        }
    }
}
