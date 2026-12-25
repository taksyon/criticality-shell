// modules/grapher/MathField.qml
import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components
import "Editor.js" as Editor
import "Maths.js" as Maths

// A line of mathematics, typed where it is set: the cursor moves through
// the fraction, the power and the root themselves (Editor.js). `math` is
// the line as kept (Editor's rows, as JSON); `edited` gives it back with
// the line written out flat for Maths.js to read.
//
// / puts what is before it over a new bottom, ^ opens a power, _ a
// subscript; sqrt, sum, prod and int become their signs and pi, theta and
// the other Greek names their letters; brackets come in pairs. Tab (or
// Right at the end) steps out of the part the cursor is in, Shift+Tab
// back; Up and Down go between a fraction's top and bottom.
Item {
    id: root

    property string math: "[]"
    property color colour: Colours.text
    property real size: Tokens.t(21)
    // the face, and whether it has the italic letters of mathematics
    property string family: "DejaVu Serif"
    property bool italicFace: false
    property string hint: ""

    signal edited(string math, string expr)
    // Enter; Backspace with nothing left; Up or Down with nowhere to go
    signal entered
    signal emptied
    signal stepped(int by)

    property var st: Editor.create(Maths.names())
    // `math` as this field last gave or took it
    property string own: "[]"
    readonly property real pad: Tokens.t(5)
    property real inkW: 0
    property real inkUp: 0
    property real inkDown: 0
    property real shift: 0
    property real cx: 0
    property real cy: 0
    property real ch: 0
    readonly property bool blank: inkW <= size * 0.61 && own === "[]"

    implicitHeight: Math.max(Tokens.t(36), Math.ceil(inkUp + inkDown) + pad * 2)
    clip: true

    function look(): var {
        return {
            names: st.names,
            italic: root.italicFace,
            colour: String(root.colour),
            dim: String(Colours.engraving),
            mark: String(Qt.alpha(Colours.coolant, 0.35)),
            least: Tokens.t(11),
            widthOf: (text, px, slanted) => {
                metrics.font.pixelSize = px;
                metrics.font.italic = slanted;
                return metrics.advanceWidth(text);
            },
            font: (px, slanted) => (slanted ? "italic " : "") + px + "px \"" + root.family + "\""
        };
    }
    function lay(): void {
        if (!st)
            return;
        const l = Editor.measure(st.root, size, look());
        inkW = l.w;
        inkUp = l.up;
        inkDown = l.down;
        const h = Math.max(Tokens.t(36), Math.ceil(l.up + l.down) + pad * 2);
        Editor.place(st.root, pad, Math.round((h - (l.up + l.down)) / 2 + l.up));
        const c = Editor.cursor(st);
        cx = c.x;
        cy = c.y;
        ch = c.h;
        // the cursor kept in sight on a line longer than the field
        if (cx - shift > width - pad * 2)
            shift = cx - width + pad * 2;
        else if (cx - shift < pad)
            shift = Math.max(0, cx - pad);
        // (and no further along than its end; from its start when nobody
        // is typing in it)
        shift = activeFocus ? Math.max(0, Math.min(shift, inkW + pad * 2 - width)) : 0;
        blink.restart();
        bar.on = true;
        canvas.requestPaint();
    }
    function commit(): void {
        own = Editor.dump(st);
        lay();
        edited(own, Editor.toExpr(st.root));
    }
    function take(atEnd: bool): void {
        forceActiveFocus();
        if (atEnd)
            Editor.end(st);
        lay();
    }
    onMathChanged: if (math !== own) {
        Editor.load(st, math);
        own = math;
        lay();
    }
    onSizeChanged: lay()
    onColourChanged: canvas.requestPaint()
    onFamilyChanged: lay()
    onWidthChanged: lay()
    onActiveFocusChanged: {
        if (!activeFocus)
            st.anchor = -1;
        lay();
    }
    Component.onCompleted: {
        Editor.load(st, math);
        own = math;
        lay();
    }

    Keys.onPressed: event => {
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const shifted = (event.modifiers & Qt.ShiftModifier) !== 0;
        let changed = false;
        switch (event.key) {
        case Qt.Key_Left:
            if (shifted)
                Editor.select(st, -1);
            else
                Editor.left(st);
            break;
        case Qt.Key_Right:
            if (shifted)
                Editor.select(st, 1);
            else
                Editor.right(st);
            break;
        case Qt.Key_Up:
            if (!Editor.vertical(st, true))
                root.stepped(-1);
            break;
        case Qt.Key_Down:
            if (!Editor.vertical(st, false))
                root.stepped(1);
            break;
        case Qt.Key_Home:
            if (shifted)
                Editor.select(st, -1e6);
            else
                Editor.home(st);
            break;
        case Qt.Key_End:
            if (shifted)
                Editor.select(st, 1e6);
            else
                Editor.end(st);
            break;
        case Qt.Key_Tab:
            Editor.tab(st, false);
            break;
        case Qt.Key_Backtab:
            Editor.tab(st, true);
            break;
        case Qt.Key_Backspace:
            {
                const got = Editor.backspace(st);
                if (got === "empty") {
                    event.accepted = true;
                    root.emptied();
                    return;
                }
                changed = got === true;
                break;
            }
        case Qt.Key_Delete:
            changed = Editor.del(st);
            break;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            event.accepted = true;
            root.entered();
            return;
        default:
            if (ctrl) {
                if (event.key === Qt.Key_A) {
                    Editor.selectAll(st);
                } else if (event.key === Qt.Key_C || event.key === Qt.Key_X) {
                    // what is picked out, or the whole line
                    if (!Editor.selection(st))
                        Editor.selectAll(st);
                    Quickshell.clipboardText = Editor.selectedText(st);
                    if (event.key === Qt.Key_X)
                        changed = Editor.removeSelection(st);
                } else if (event.key === Qt.Key_V) {
                    Editor.removeSelection(st);
                    Editor.typeText(st, String(Quickshell.clipboardText ?? "").slice(0, 400));
                    changed = true;
                } else {
                    return;
                }
            } else if (event.text.length === 1 && event.text >= " " && event.text !== "\x7f") {
                changed = Editor.key(st, event.text);
            } else {
                return;
            }
        }
        event.accepted = true;
        if (changed)
            commit();
        else
            lay();
    }

    FontMetrics {
        id: metrics

        font.family: root.family
    }

    Canvas {
        id: canvas

        x: -root.shift
        width: Math.max(root.width, Math.ceil(root.inkW + root.pad * 2 + 2))
        height: root.height
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            if (!root.st.root._l || root.st.root._l.x === undefined)
                return;
            ctx.textBaseline = "alphabetic";
            ctx.lineCap = "round";
            Editor.draw(ctx, root.st.root, root.look(), root.activeFocus ? root.st : null);
        }
    }

    Txt {
        visible: root.blank && root.hint !== ""
        x: root.pad + Tokens.t(8)
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - x
        text: root.hint
        color: Colours.engraving
        font.pixelSize: Tokens.font.small
        elide: Text.ElideRight
    }

    Rectangle {
        id: bar

        property bool on: true

        visible: root.activeFocus && on
        x: Math.round(root.cx - root.shift)
        y: Math.round(root.cy)
        width: Math.max(1, Tokens.t(2))
        height: Math.round(root.ch)
        color: Colours.coolant
    }
    Timer {
        id: blink

        interval: 530
        repeat: true
        running: root.activeFocus
        onTriggered: bar.on = !bar.on
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.IBeamCursor
        onPressed: event => {
            root.forceActiveFocus();
            root.st.cur = Editor.hit(root.st.root, event.x + root.shift, event.y);
            root.st.anchor = -1;
            root.lay();
        }
    }
}
