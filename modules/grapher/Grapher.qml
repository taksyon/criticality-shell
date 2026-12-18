pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components
import qs.modules.settings
import "Maths.js" as Maths

// GRAPHING CALCULATOR: the calculator's graph paper, in a window of its
// own (the graph key in the calculator's header, or
// `criticality-shell ipc call grapher toggle | open | close`).
//
// A sheet of lines down the left, the paper on the right. A line is typed
// as it would be said and set above its text as it would be written:
//   y = sin 2x      x^2 + y^2 = 9      y < x/2       x = y^2
//   f(x) = x^3 - ax    a = 2 (a slider)    (1, a) (a point)    2 + 2
// Words turn to symbols as they are typed: pi π, theta θ, tau τ, sqrt √,
// <= ≤, >= ≥, * ·. Enter adds a line, Backspace on an empty one takes it
// away, Up and Down move between them. The sheet and the view are kept in
// $XDG_STATE_HOME/criticality/grapher.json.
FloatingWindow {
    id: win

    title: "Graphing calculator"
    color: Colours.base
    implicitWidth: Math.min(Tokens.t(1180), Math.round((screen?.width ?? 1600) * 0.9))
    implicitHeight: Math.min(Tokens.t(740), Math.round((screen?.height ?? 1000) * 0.85))
    minimumSize: Qt.size(Tokens.t(640), Tokens.t(380))

    onClosed: ShellState.grapherOpen = false

    readonly property var palette: [Colours.displayAccent, Colours.displayCoolant, Colours.displayHazard, Colours.displayUranium, Colours.displayIon, Colours.displayBlue, Colours.displayPeach, Colours.displaySky]
    // the lines worked out together (Maths.sheet), and what the paper
    // needs of each
    property var sheet: Maths.sheet([])
    property var tones: []
    property var hides: []
    property bool loaded: false

    function work(): void {
        const texts = [], t = [], h = [];
        for (let i = 0; i < rows.count; i++) {
            const r = rows.get(i);
            texts.push(r.expr);
            t.push(palette[r.tone % palette.length]);
            h.push(r.hide);
        }
        tones = t;
        hides = h;
        sheet = Maths.sheet(texts);
        if (loaded)
            keep.restart();
    }
    onPaletteChanged: work()

    function nextTone(): int {
        let n = 0;
        for (let i = 0; i < rows.count; i++)
            n = Math.max(n, rows.get(i).tone + 1);
        return n;
    }
    function add(at: int, text: string): void {
        rows.insert(at, {
            expr: text,
            tone: nextTone(),
            hide: false,
            lo: -10,
            hi: 10
        });
        work();
        focusRow(at);
    }
    function drop(at: int): void {
        if (rows.count <= 1) {
            rows.setProperty(0, "expr", "");
            work();
            return;
        }
        rows.remove(at);
        work();
        focusRow(Math.max(0, at - 1));
    }
    function focusRow(at: int): void {
        list.currentIndex = at;
        Qt.callLater(() => {
            list.positionViewAtIndex(at, ListView.Contain);
            const item = list.itemAtIndex(at);
            if (item)
                item.take();
        });
    }
    function number(v: real): string {
        return String(Number(v.toFixed(4)));
    }

    function save(): void {
        const out = [];
        for (let i = 0; i < rows.count; i++) {
            const r = rows.get(i);
            out.push({
                expr: r.expr,
                tone: r.tone,
                hide: r.hide,
                lo: r.lo,
                hi: r.hi
            });
        }
        store.setText(JSON.stringify({
            rows: out,
            view: {
                x: plot.ox,
                y: plot.oy,
                scale: plot.ppu
            }
        }, null, 1) + "\n");
    }
    function begin(kept: var): void {
        const list = Array.isArray(kept?.rows) ? kept.rows : [];
        for (const r of list) {
            if (typeof r?.expr !== "string")
                continue;
            rows.append({
                expr: r.expr,
                tone: Number(r.tone) || 0,
                hide: r.hide === true,
                lo: isFinite(r.lo) ? Number(r.lo) : -10,
                hi: isFinite(r.hi) ? Number(r.hi) : 10
            });
        }
        if (rows.count === 0)
            rows.append({
                expr: "",
                tone: 0,
                hide: false,
                lo: -10,
                hi: 10
            });
        const v = kept?.view;
        if (v && isFinite(v.x) && isFinite(v.y) && v.scale > 0) {
            plot.ox = v.x;
            plot.oy = v.y;
            plot.ppu = v.scale;
        }
        work();
        loaded = true;
        focusRow(0);
    }

    ListModel {
        id: rows
    }

    Timer {
        id: keep

        interval: 700
        onTriggered: win.save()
    }

    FileView {
        id: store

        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality/grapher.json"
        printErrors: false
        onLoaded: {
            let kept = null;
            try {
                kept = JSON.parse(text());
            } catch (err) {
                Logger.warn("grapher", `can't read ${path}: ${err}`);
            }
            if (!win.loaded)
                win.begin(kept);
        }
        onLoadFailed: if (!win.loaded)
            win.begin(null)
    }

    // ---- the sheet -------------------------------------------------------

    Item {
        id: side

        width: Math.max(Tokens.t(280), Math.min(Tokens.t(380), Math.round(parent.width * 0.36)))
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom

        Item {
            id: head

            x: Tokens.t(12)
            y: Tokens.t(10)
            width: parent.width - Tokens.t(24)
            height: Tokens.t(28)

            Rectangle {
                width: Tokens.t(3)
                height: parent.height
                color: Colours.coolant
            }
            Txt {
                x: Tokens.t(12)
                anchors.verticalCenter: parent.verticalCenter
                text: "GRAPH"
                color: Colours.text
                font.pixelSize: Tokens.font.body
                font.letterSpacing: Tokens.font.trackingWide
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(6)

                SetButton {
                    implicitWidth: Tokens.t(36)
                    glyph: "add"
                    tip: "Add a line"
                    onClicked: win.add(rows.count, "")
                }
                SetButton {
                    implicitWidth: Tokens.t(36)
                    glyph: "center_focus_weak"
                    tip: "The paper back to the origin"
                    onClicked: plot.home()
                }
                SetButton {
                    id: wipe

                    // twice to clear: the first click arms it
                    property bool armed: false

                    implicitWidth: armed ? Tokens.t(84) : Tokens.t(36)
                    text: armed ? "Sure?" : ""
                    tip: "Clear the sheet"
                    glyph: "delete_sweep"
                    tone: Colours.accent
                    onClicked: {
                        if (!armed) {
                            armed = true;
                            disarm.restart();
                            return;
                        }
                        armed = false;
                        rows.clear();
                        win.add(0, "");
                    }

                    Timer {
                        id: disarm

                        interval: 2500
                        onTriggered: wipe.armed = false
                    }
                }
            }
        }

        ListView {
            id: list

            anchors.top: head.bottom
            anchors.topMargin: Tokens.t(10)
            anchors.bottom: hint.top
            anchors.bottomMargin: Tokens.t(6)
            x: Tokens.t(12)
            width: parent.width - Tokens.t(18)
            clip: true
            model: rows
            spacing: Tokens.t(6)
            boundsBehavior: Flickable.StopAtBounds
            highlightFollowsCurrentItem: false
            T.ScrollBar.vertical: SetScrollBar {}

            delegate: Item {
                id: row

                required property int index
                required property string expr
                required property int tone
                required property bool hide
                required property real lo
                required property real hi

                readonly property var line: win.sheet.lines[index] ?? null
                readonly property string kind: line?.kind ?? "empty"
                readonly property var missing: line?.missing ?? []
                readonly property bool draws: missing.length === 0 && (kind === "curve" || kind === "implicit" || kind === "point" || (kind === "def" && line.param === "x"))
                readonly property color colour: win.palette[tone % win.palette.length]
                readonly property bool slides: kind === "param" && line.literal !== null && line.literal !== undefined
                readonly property bool current: input.activeFocus

                function take(): void {
                    input.forceActiveFocus();
                }
                onExprChanged: if (input.text !== expr)
                    input.text = expr

                width: list.width - Tokens.t(10)
                height: body.height + Tokens.t(12)

                Rectangle {
                    anchors.fill: parent
                    color: row.current ? Colours.surface0 : "transparent"
                    border.width: 1
                    border.color: row.current ? Colours.edgeStrong : Colours.edge
                }
                Rectangle {
                    width: Tokens.t(3)
                    height: parent.height
                    color: row.current ? Colours.coolant : "transparent"
                }

                // the lamp: its colour on the paper; a click hides the line
                Rectangle {
                    id: lamp

                    x: Tokens.t(12)
                    y: Tokens.t(10)
                    width: Tokens.t(18)
                    height: width
                    radius: width / 2
                    color: row.draws && !row.hide ? row.colour : "transparent"
                    border.width: 2
                    border.color: row.draws ? row.colour : Colours.engraving

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -Tokens.t(5)
                        enabled: row.draws
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            rows.setProperty(row.index, "hide", !row.hide);
                            win.work();
                        }
                    }
                }

                Column {
                    id: body

                    x: Tokens.t(40)
                    y: Tokens.t(6)
                    width: parent.width - x - Tokens.t(30)
                    spacing: Tokens.t(3)

                    // the line as it is written
                    Item {
                        visible: formula.box !== null
                        width: parent.width
                        height: formula.implicitHeight * formula.scale

                        Formula {
                            id: formula

                            line: row.kind === "error" || row.kind === "empty" ? null : row.line
                            transformOrigin: Item.TopLeft
                            scale: implicitWidth > parent.width ? parent.width / implicitWidth : 1
                            opacity: row.hide ? 0.5 : 1
                        }
                    }

                    TextInput {
                        id: input

                        width: parent.width
                        height: Tokens.t(22)
                        text: row.expr
                        color: formula.box !== null ? Colours.label : Colours.text
                        selectionColor: Colours.coolant
                        selectedTextColor: Colours.crust
                        selectByMouse: true
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.small
                        renderType: Text.NativeRendering
                        clip: true

                        onActiveFocusChanged: if (activeFocus)
                            list.currentIndex = row.index
                        onTextEdited: {
                            // words to symbols as they are typed
                            const smart = Maths.smarten(text, cursorPosition);
                            if (smart.text !== text) {
                                text = smart.text;
                                cursorPosition = smart.cursor;
                            }
                            rows.setProperty(row.index, "expr", text);
                            win.work();
                        }
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                win.add(row.index + 1, "");
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Backspace && text === "" && rows.count > 1) {
                                win.drop(row.index);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Up && row.index > 0) {
                                win.focusRow(row.index - 1);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Down && row.index < rows.count - 1) {
                                win.focusRow(row.index + 1);
                                event.accepted = true;
                            }
                        }

                        Txt {
                            visible: input.text === "" && rows.count === 1
                            anchors.verticalCenter: parent.verticalCenter
                            text: "y = sin x,  x^2 + y^2 = 9,  a = 2,  (1, 2)"
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.small
                        }
                    }

                    // what is wrong with it
                    Txt {
                        visible: row.kind === "error"
                        width: parent.width
                        text: row.line?.message ?? ""
                        color: Colours.hazard
                        font.pixelSize: Tokens.font.tiny
                        wrapMode: Text.Wrap
                    }

                    // what it comes to
                    Txt {
                        visible: row.missing.length === 0 && (row.kind === "value" || (row.kind === "param" && !row.slides))
                        text: "= " + Maths.show(row.line?.value)
                        color: Colours.coolant
                        font.pixelSize: Tokens.font.body
                    }

                    // a name nothing gives a value: a slider for the asking
                    Row {
                        visible: row.missing.length > 0
                        spacing: Tokens.t(6)

                        Txt {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "add a slider:"
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                        Repeater {
                            model: row.missing

                            // not a SetButton: its legend is in capitals,
                            // and a is not A
                            Rectangle {
                                id: want

                                required property string modelData

                                width: Math.max(Tokens.t(30), name.implicitWidth + Tokens.t(14))
                                height: Tokens.t(22)
                                color: wantMouse.containsMouse ? Colours.surface1 : Colours.base
                                border.width: 1
                                border.color: wantMouse.containsMouse ? Colours.coolant : Colours.edgeStrong

                                Txt {
                                    id: name

                                    anchors.centerIn: parent
                                    text: want.modelData
                                    color: Colours.text
                                    font.pixelSize: Tokens.font.small
                                }
                                MouseArea {
                                    id: wantMouse

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.add(row.index + 1, want.modelData + "=1")
                                }
                            }
                        }
                    }

                    // a = 2: the slider that moves it
                    Row {
                        visible: row.slides
                        width: parent.width
                        height: Tokens.t(28)
                        spacing: Tokens.t(6)

                        Txt {
                            id: low

                            anchors.verticalCenter: parent.verticalCenter
                            text: Maths.show(slider.from)
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                        SetSlider {
                            id: slider

                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - low.width - high.width - Tokens.t(12)
                            // the travel widens to hold a value typed past it
                            from: Math.min(row.lo, row.slides ? row.line.literal : row.lo)
                            to: Math.max(row.hi, row.slides ? row.line.literal : row.hi)
                            stepSize: (to - from) / 200
                            number: row.slides ? row.line.literal : 0
                            tone: row.colour
                            onPicked: n => {
                                rows.setProperty(row.index, "expr", row.line.name + "=" + win.number(n));
                                win.work();
                            }
                        }
                        Txt {
                            id: high

                            anchors.verticalCenter: parent.verticalCenter
                            text: Maths.show(slider.to)
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                }

                // takes the line away
                Icon {
                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.t(8)
                    y: Tokens.t(9)
                    text: "close"
                    size: Tokens.ti(16)
                    color: cross.containsMouse ? Colours.accent : Colours.engraving

                    MouseArea {
                        id: cross

                        anchors.fill: parent
                        anchors.margins: -Tokens.t(5)
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.drop(row.index)
                    }
                }
            }
        }

        Txt {
            id: hint

            x: Tokens.t(14)
            width: parent.width - Tokens.t(24)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Tokens.t(8)
            text: "pi π · theta θ · sqrt √ · <= ≤ · Enter adds a line"
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
            elide: Text.ElideRight
        }
    }

    // ---- the paper -------------------------------------------------------

    Plot {
        id: plot

        anchors.left: side.right
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.t(10)
        anchors.leftMargin: 0
        sheet: win.sheet
        colours: win.tones
        hidden: win.hides
        onMoved: if (win.loaded)
            keep.restart()
    }
}
