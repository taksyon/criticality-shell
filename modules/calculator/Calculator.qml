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
// whole expression with brackets. Opened with criticality:calculator, `ipc
// call calc toggle` or the lit slot in the frame; Escape clears it, then
// puts it away, and so does a click elsewhere. Enter or = works it out,
// Ctrl+C or a click on the display copies the answer.
Item {
    id: root

    required property real thickness

    property bool isOpen: false
    readonly property alias hitbox: clipper
    readonly property alias handle: handle
    // where the slot in the frame starts (the window puts it below the
    // gauges' drawer)
    property real handleY: height / 2
    readonly property real gusset: Math.max(8, Config.border.rounding)
    readonly property real gap: 14
    readonly property real frameEdge: width - thickness

    readonly property real keyWidth: 52
    readonly property real keyHeight: 38
    readonly property real keyGap: 6

    // 0 in the frame .. 1 out; driven by `Drive`, never bound
    property real reveal: 0
    readonly property real bodyWidth: keyWidth * 4 + keyGap * 3 + gap * 2
    readonly property real bodyHeight: content.implicitHeight + gap * 2
    // level with its slot, as far as the frame allows
    readonly property real plateY: Math.max(thickness + 8, Math.min(height - thickness - 8 - bodyHeight - gusset * 2, handle.y + handle.height / 2 - bodyHeight / 2 - gusset))

    // what is being keyed in, as shown (× ÷ − for * / -)
    property string entry: ""
    // the line above it: the sum just worked out, or a word about it
    property string note: ""
    property string answer: ""
    // the answer is on the display: a digit starts afresh, an operator
    // carries on from it
    property bool fresh: false

    readonly property var keypad: ["C", "(", ")", "⌫", "7", "8", "9", "÷", "4", "5", "6", "×", "1", "2", "3", "−", "0", ".", "=", "+"]

    function open(): void {
        if (!Config.calculator.enabled)
            return;
        isOpen = true;
        keys.forceActiveFocus();
    }

    function close(): void {
        isOpen = false;
    }

    function toggle(): void {
        if (isOpen)
            close();
        else
            open();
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
                entry = "+×÷−^%".includes(k) ? answer : "";
                fresh = false;
            }
            entry += k;
        }
    }

    function work(): void {
        if (!entry || bc.running)
            return;
        const sum = entry.replace(/×/g, "*").replace(/÷/g, "/").replace(/−/g, "-");
        // numbers, operators, brackets and bc's own function names: nothing
        // that could be more than a sum
        if (!/^[0-9a-z.+\-*\/^%() ]+$/.test(sum)) {
            note = "ERROR";
            return;
        }
        bc.sum = entry;
        bc.command = ["sh", "-c", "printf 'scale=12; %s\\n' \"$1\" | BC_LINE_LENGTH=0 timeout 2 bc -l 2>&1", "sh", sum];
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
                root.note = code === 127 ? "bc IS NOT INSTALLED" : code === 124 ? "TOOK TOO LONG" : /divide by zero/i.test(out) ? "DIVIDE BY ZERO" : "ERROR";
            }
        }
    }

    Drive {
        target: root
        open: root.isOpen
        stroke: Tokens.anim.osdStroke
        soundOut: "panel-out"
        soundIn: "panel-in"
        kick: kick
        axis: "x"
        outward: -1
    }

    Item {
        id: clipper

        x: root.frameEdge + 1 - width
        y: root.plateY
        width: (root.bodyWidth + 2) * root.reveal
        height: root.bodyHeight + root.gusset * 2
        clip: true
        visible: root.reveal > 0

        Item {
            id: drawer

            x: root.frameEdge - root.bodyWidth * root.reveal - clipper.x
            width: root.bodyWidth
            height: parent.height

            transform: Translate {
                id: kick
            }

            // keeps the frame's own column the frame's colour while the
            // plate knocks at its end stop (only over an opaque frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                x: root.frameEdge - clipper.x - drawer.x - kick.x
                width: 1
                height: parent.height
                color: Colours.frame
            }

            MachinedPlate {
                edge: "right"
                along: root.bodyHeight
                out: root.bodyWidth
                gusset: root.gusset
                cutStart: 18
                cutEnd: 10
                notchAt: 0.7
                accent: Colours.coolant
            }

            Column {
                id: content

                x: root.gap
                y: root.gusset + root.gap
                width: root.bodyWidth - root.gap * 2
                spacing: 10

                Item {
                    width: parent.width
                    height: 20

                    Rectangle {
                        width: 3
                        height: parent.height
                        color: Colours.coolant
                    }
                    Txt {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: "CALCULATOR"
                        color: Colours.text
                        font.pixelSize: Tokens.font.body
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Txt {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "BC"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                Display {
                    width: parent.width
                    implicitHeight: 58
                    padX: 10
                    padY: 6

                    Txt {
                        width: parent.width
                        text: root.note
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideLeft
                        color: Colours.displayLabel
                        font.pixelSize: Tokens.font.tiny
                    }
                    Txt {
                        y: 18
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
                        onClicked: root.copy()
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
                                keys.forceActiveFocus();
                            }
                        }
                    }
                }
            }
        }
    }

    // the slot in the right frame that brings it out
    FrameSlot {
        id: handle

        x: root.width - width
        y: Math.min(root.handleY, root.height - root.thickness - height - 8)
        thickness: root.thickness
        on: Config.calculator.enabled && Config.calculator.handle && root.thickness > 2
        lamp: Colours.coolant
        lit: root.isOpen
        onClicked: ShellState.calcRequested(true)
    }

    Item {
        id: keys

        focus: root.isOpen
        Keys.onPressed: event => {
            const ctrl = event.modifiers & Qt.ControlModifier;
            if (event.key === Qt.Key_Escape) {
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
            } else if (!ctrl && /^[0-9a-z.+\-*\/^%() ]$/.test(event.text)) {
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
