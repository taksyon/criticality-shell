// modules/grapher/Grapher.qml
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
import "Editor.js" as Editor

// GRAPHING CALCULATOR: the calculator's graph paper, in a window of its
// own (the graph key in the calculator's header, or
// `criticality-shell ipc call grapher toggle | open | close`).
//
// A sheet of lines down the left, the paper on the right. A line is typed
// where it is set, as it is written on paper (MathField): / makes a
// fraction of what is before it, ^ a power, sqrt a root, and Tab steps out
// of the part the cursor is in.
//   y = sin 2x      x^2 + y^2 = 9      y < x/2      x = y^2
//   (cos t, sin 3t)     r = 1 + cos theta     y = x^2 {x > 0}
//   f(x) = x^3 - ax     f'(x)     d/dx sin x     int, sum, prod
//   a = 2 (a slider)    L = [1...5]    y = Lx (a family)    (1, a)
// Enter adds a line, Backspace on an empty one takes it away, Up and Down
// move between them. The key at a line's end opens how it is drawn: its
// colour, weight and dashes, the span of t, a slider's ends. The sheet and
// the view are kept in $XDG_STATE_HOME/criticality/grapher.json. The folder
// key opens the shelf: the sheet kept under a name as a file in the Graphs
// folder of the documents (and opened from there again), the paper as a
// picture beside it.
AppWindow {
    id: win

    app: "grapher"
    firstWidth: Math.min(Tokens.t(1180), Math.round((screen?.width ?? 1600) * 0.9))
    firstHeight: Math.min(Tokens.t(740), Math.round((screen?.height ?? 1000) * 0.85))
    minimumSize: Qt.size(Tokens.t(640), Tokens.t(380))

    readonly property var palette: [Colours.displayAccent, Colours.displayCoolant, Colours.displayHazard, Colours.displayUranium, Colours.displayIon, Colours.displayBlue, Colours.displayPeach, Colours.displaySky]
    // the face the mathematics is set in: STIX Two Math where the shell
    // has it (CRITICALITY_MATH_FONT, or installed), which has the italic
    // letters of mathematics of its own; else a serif, slanted
    readonly property bool mathFace: Qt.fontFamilies().includes("STIX Two Math")
    readonly property string mathFamily: mathFace ? "STIX Two Math" : "DejaVu Serif"
    // the lines worked out together (Maths.sheet), and how the paper is to
    // draw each
    property var sheet: Maths.sheet([])
    property var looks: []
    property bool loaded: false
    // the shelf: sheets kept as files, by name
    readonly property string home: Quickshell.env("HOME") ?? ""
    readonly property string shelfDir: (Quickshell.env("XDG_DOCUMENTS_DIR") || home + "/Documents") + "/Graphs"
    property bool shelfOpen: false
    property string sheetName: ""
    property var shelved: []
    property string said: ""

    function work(): void {
        const texts = [];
        for (let i = 0; i < rows.count; i++)
            texts.push(rows.get(i).expr);
        const worked = Maths.sheet(texts), out = [];
        for (let i = 0; i < rows.count; i++) {
            const r = rows.get(i), polar = worked.lines[i].kind === "polar";
            const from = Maths.constant(r.tmin || "0", worked.env), to = Maths.constant(r.tmax || (polar ? "12pi" : "2pi"), worked.env);
            out.push({
                colour: palette[r.tone % palette.length],
                hidden: r.hide,
                width: r.weight,
                dash: r.dash,
                from: from,
                to: to
            });
        }
        looks = out;
        sheet = worked;
        if (loaded)
            save();
    }
    onPaletteChanged: work()

    // a line as text, as if typed: {math, expr}
    function typed(text: string): var {
        const st = Editor.create(Maths.names());
        Editor.typeText(st, text);
        return {
            math: Editor.dump(st),
            expr: Editor.toExpr(st.root)
        };
    }
    function blankRow(text: string, tone: int): var {
        const t = typed(text);
        return {
            math: t.math,
            expr: t.expr,
            tone: tone,
            hide: false,
            lo: -10,
            hi: 10,
            weight: 1,
            dash: 0,
            tmin: "",
            tmax: "",
            tuned: false
        };
    }
    function nextTone(): int {
        let n = 0;
        for (let i = 0; i < rows.count; i++)
            n = Math.max(n, rows.get(i).tone + 1);
        return n;
    }
    function add(at: int, text: string): void {
        rows.insert(at, blankRow(text, nextTone()));
        work();
        focusRow(at);
    }
    function drop(at: int): void {
        if (rows.count <= 1) {
            rows.set(0, blankRow("", rows.get(0).tone));
            work();
            focusRow(0);
            return;
        }
        rows.remove(at);
        work();
        focusRow(Math.max(0, at - 1));
    }
    function retype(at: int, text: string): void {
        const t = typed(text);
        rows.setProperty(at, "math", t.math);
        rows.setProperty(at, "expr", t.expr);
        work();
    }
    function tune(at: int, role: string, value: var): void {
        rows.setProperty(at, role, value);
        work();
    }
    function focusRow(at: int): void {
        if (at < 0 || at >= rows.count)
            return;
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

    function pack(): var {
        const out = [];
        for (let i = 0; i < rows.count; i++) {
            const r = rows.get(i);
            out.push({
                math: JSON.parse(r.math),
                expr: r.expr,
                tone: r.tone,
                hide: r.hide,
                lo: r.lo,
                hi: r.hi,
                weight: r.weight,
                dash: r.dash,
                tmin: r.tmin,
                tmax: r.tmax
            });
        }
        return {
            name: sheetName,
            rows: out,
            view: {
                x: plot.ox,
                y: plot.oy,
                scale: plot.ppu
            }
        };
    }
    function save(): void {
        store.save(pack());
    }
    // a name a file can have
    function clean(name: string): string {
        return name.replace(/[\/\x00-\x1f]/g, " ").replace(/^\.+/, "").trim() || "graph";
    }
    function short(path: string): string {
        return home !== "" && path.startsWith(home + "/") ? "~" + path.slice(home.length) : path;
    }
    function keepAs(name: string): void {
        if (writer.running)
            return;
        sheetName = clean(name);
        writer.command = ["sh", "-c", 'mkdir -p -- "$1" && printf "%s\\n" "$3" > "$1/$2.json"', "sh", shelfDir, sheetName, JSON.stringify(pack(), null, 1)];
        writer.running = true;
        save();
    }
    function picture(name: string): void {
        if (painter.running)
            return;
        sheetName = clean(name);
        painter.running = true;
        save();
    }
    function open(name: string): void {
        if (reader.running)
            return;
        reader.name = name;
        reader.command = ["cat", "--", `${shelfDir}/${name}.json`];
        reader.running = true;
    }
    function begin(kept: var): void {
        const had = Array.isArray(kept?.rows) ? kept.rows : [];
        for (const r of had) {
            if (typeof r?.expr !== "string")
                continue;
            // (a sheet from before lines were kept as written has only
            // their text)
            const row = blankRow(Array.isArray(r.math) ? "" : r.expr, Number(r.tone) || 0);
            if (Array.isArray(r.math)) {
                const st = Editor.create(Maths.names());
                Editor.load(st, JSON.stringify(r.math));
                row.math = Editor.dump(st);
                row.expr = Editor.toExpr(st.root);
            }
            row.hide = r.hide === true;
            row.lo = isFinite(r.lo) ? Number(r.lo) : -10;
            row.hi = isFinite(r.hi) ? Number(r.hi) : 10;
            row.weight = [0, 1, 2].includes(r.weight) ? r.weight : 1;
            row.dash = [0, 1, 2].includes(r.dash) ? r.dash : 0;
            row.tmin = typeof r.tmin === "string" ? r.tmin : "";
            row.tmax = typeof r.tmax === "string" ? r.tmax : "";
            rows.append(row);
        }
        if (rows.count === 0)
            rows.append(blankRow("", 0));
        if (typeof kept?.name === "string")
            sheetName = kept.name;
        const v = kept?.view;
        if (v && isFinite(v.x) && isFinite(v.y) && v.scale > 0) {
            plot.ox = v.x;
            plot.oy = v.y;
            plot.ppu = v.scale;
        }
        work();
        loaded = true;
        focusRow(rows.count - 1);
    }

    ListModel {
        id: rows
    }

    // (services/StateFile.qml: read as the window opens, and again when
    // something else changes it; one that can't be read is left alone)
    StateFile {
        id: store

        name: "grapher.json"
        tag: "grapher"
        newline: true
        // (each change saves; written once the changes stop for 700 ms, and
        // a save still waiting when the file changes elsewhere is dropped
        // with a toast, never written over it)
        delay: 700
        onTaken: (value, outside) => {
            if (!outside) {
                win.begin(store.broken !== "" ? null : value);
                if (store.broken !== "")
                    win.said = "grapher.json can't be read: this sheet isn't kept";
                return;
            }
            // changed elsewhere: that sheet, as the shelf opens one
            rows.clear();
            win.loaded = false;
            win.begin(value);
        }
    }
    // the window going: a change still waiting is written
    Component.onDestruction: store.flush()

    Process {
        id: writer

        onExited: code => {
            win.said = code === 0 ? `kept as ${win.short(win.shelfDir)}/${win.sheetName}.json` : `can't write to ${win.short(win.shelfDir)}`;
            lister.running = true;
        }
    }
    // the folder first, then the paper as it stands into it
    Process {
        id: painter

        command: ["mkdir", "-p", "--", win.shelfDir]
        onExited: code => {
            const to = `${win.shelfDir}/${win.sheetName}.png`;
            const ok = code === 0 && plot.grabToImage(shot => {
                win.said = shot.saveToFile(to) ? `drawn to ${win.short(to)}` : `can't write ${win.short(to)}`;
            });
            if (!ok)
                win.said = `can't write to ${win.short(win.shelfDir)}`;
        }
    }
    Process {
        id: lister

        command: ["ls", "-1t", "--", win.shelfDir]
        stdout: StdioCollector {
            onStreamFinished: win.shelved = text.split("\n").filter(f => f.endsWith(".json")).map(f => f.slice(0, -5))
        }
    }
    Process {
        id: reader

        property string name: ""

        stdout: StdioCollector {
            onStreamFinished: {
                let kept = null;
                try {
                    kept = JSON.parse(text);
                } catch (err) {}
                if (!Array.isArray(kept?.rows)) {
                    win.said = `${reader.name}.json is not a sheet`;
                    return;
                }
                rows.clear();
                win.loaded = false;
                win.begin(kept);
                win.sheetName = reader.name;
                win.said = `opened ${reader.name}`;
                win.save();
            }
        }
    }

    // a small key in a line's style strip
    component Chip: Rectangle {
        id: chip

        property bool on: false
        signal picked

        width: Tokens.t(30)
        height: Tokens.t(20)
        color: chipMouse.containsMouse ? Colours.surface1 : Colours.base
        border.width: 1
        border.color: on ? Colours.coolant : Colours.edgeStrong

        MouseArea {
            id: chipMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                Sounds.play("tick");
                chip.picked();
            }
        }
    }
    // a box for a number in it (a sum will do: 2pi)
    component Field: Rectangle {
        id: field

        property string value: ""
        property string hint: ""
        readonly property alias typed: box.text
        signal given(string text)
        signal entered(string text)

        width: Tokens.t(62)
        height: Tokens.t(20)
        color: Colours.crust
        border.width: 1
        border.color: box.activeFocus ? Colours.coolant : Colours.edge

        TextReach {
            field: box
        }
        TextInput {
            id: box
            TextScroll {}

            Keys.forwardTo: [boxVim]

            VimField {
                id: boxVim

                px: n => Tokens.t(n)
            }

            anchors.fill: parent
            anchors.leftMargin: Tokens.t(5)
            anchors.rightMargin: Tokens.t(5)
            text: field.value
            color: Colours.text
            selectionColor: Colours.coolant
            selectedTextColor: Colours.crust
            selectByMouse: true
            verticalAlignment: TextInput.AlignVCenter
            font.family: Tokens.font.mono
            font.pixelSize: Tokens.font.tiny
            renderType: Zoom.renderType(box)
            clip: true
            onEditingFinished: field.given(text.trim())
            onAccepted: field.entered(text.trim())

            Txt {
                visible: box.text === ""
                anchors.verticalCenter: parent.verticalCenter
                text: field.hint
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
        }
    }

    // ---- the sheet -------------------------------------------------------

    Item {
        id: side

        width: Math.max(Tokens.t(300), Math.min(Tokens.t(420), Math.round(parent.width * 0.36)))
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
                    glyph: win.shelfOpen ? "folder_open" : "folder"
                    tip: "Keep the sheet as a file, or open one kept"
                    onClicked: {
                        win.shelfOpen = !win.shelfOpen;
                        if (win.shelfOpen)
                            lister.running = true;
                    }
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

        // the shelf: a name to keep the sheet under, and the sheets kept
        Column {
            id: shelf

            visible: win.shelfOpen
            x: Tokens.t(12)
            width: parent.width - Tokens.t(24)
            height: visible ? implicitHeight : 0
            anchors.top: head.bottom
            anchors.topMargin: visible ? Tokens.t(10) : 0
            spacing: Tokens.t(6)

            Row {
                width: parent.width
                spacing: Tokens.t(6)

                Field {
                    id: named

                    width: parent.width - Tokens.t(84)
                    height: Tokens.t(28)
                    value: win.sheetName
                    hint: "a name to keep it under"
                    onEntered: text => win.keepAs(text)
                }
                SetButton {
                    implicitWidth: Tokens.t(36)
                    glyph: "save"
                    tip: "Keep the sheet under this name"
                    onClicked: win.keepAs(named.typed)
                }
                SetButton {
                    implicitWidth: Tokens.t(36)
                    glyph: "image"
                    tip: "The paper as a picture, under this name"
                    onClicked: win.picture(named.typed)
                }
            }
            Txt {
                width: parent.width
                text: win.said !== "" ? win.said : `in ${win.short(win.shelfDir)}`
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
                elide: Text.ElideMiddle
            }
            ListView {
                id: shelfList

                width: parent.width
                height: Math.min(contentHeight, Tokens.t(22) * 5)
                visible: count > 0
                clip: true
                model: win.shelved
                boundsBehavior: Flickable.StopAtBounds
                T.ScrollBar.vertical: SetScrollBar {}

                Coast {
                    target: shelfList
                }

                delegate: Rectangle {
                    id: kept

                    required property string modelData

                    width: ListView.view.width
                    height: Tokens.t(22)
                    color: keptMouse.containsMouse ? Colours.surface1 : "transparent"

                    Icon {
                        x: Tokens.t(4)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "show_chart"
                        size: Tokens.ti(14)
                        color: kept.modelData === win.sheetName ? Colours.coolant : Colours.engraving
                    }
                    Txt {
                        x: Tokens.t(24)
                        width: parent.width - Tokens.t(30)
                        anchors.verticalCenter: parent.verticalCenter
                        text: kept.modelData
                        color: Colours.text
                        font.pixelSize: Tokens.font.small
                        elide: Text.ElideRight
                    }
                    MouseArea {
                        id: keptMouse

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Sounds.play("tick");
                            win.open(kept.modelData);
                        }
                    }
                }
            }
            Rectangle {
                width: parent.width
                height: 1
                color: Colours.edge
            }
        }

        ListView {
            id: list

            anchors.top: shelf.bottom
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
            // every line kept, so none loses its cursor off the edge
            cacheBuffer: 100000
            T.ScrollBar.vertical: SetScrollBar {}

            // two fingers on a touchpad move it as far as they travel and
            // let it coast, rather than the view's own stepped wheel scroll
            Coast {
                target: list
            }

            delegate: Item {
                id: row

                required property int index
                required property string math
                required property int tone
                required property bool hide
                required property real lo
                required property real hi
                required property int weight
                required property int dash
                required property string tmin
                required property string tmax
                required property bool tuned

                readonly property var line: win.sheet.lines[index] ?? null
                readonly property string kind: line?.kind ?? "empty"
                readonly property var missing: line?.missing ?? []
                readonly property bool byLetter: kind === "parametric" || kind === "polar"
                readonly property bool draws: missing.length === 0 && (kind === "curve" || kind === "implicit" || kind === "point" || byLetter || (kind === "def" && line.params.length === 1 && line.params[0] === "x"))
                readonly property color colour: win.palette[tone % win.palette.length]
                readonly property bool slides: kind === "param" && line.literal !== null && line.literal !== undefined
                readonly property bool current: field.activeFocus

                function take(): void {
                    field.take(true);
                }

                width: list.width - Tokens.t(10)
                height: body.height + Tokens.t(10)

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
                    y: Tokens.t(14)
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
                            Sounds.play("tick");
                            win.tune(row.index, "hide", !row.hide);
                        }
                    }
                }

                Column {
                    id: body

                    x: Tokens.t(38)
                    y: Tokens.t(5)
                    width: parent.width - x - Tokens.t(50)
                    spacing: Tokens.t(3)

                    MathField {
                        id: field

                        width: parent.width
                        math: row.math
                        family: win.mathFamily
                        italicFace: win.mathFace
                        opacity: row.hide ? 0.55 : 1
                        hint: rows.count === 1 ? "y = sin x   x^2 + y^2 = 9   a = 2" : ""
                        onActiveFocusChanged: if (activeFocus)
                            list.currentIndex = row.index
                        onEdited: (math, expr) => {
                            rows.setProperty(row.index, "math", math);
                            rows.setProperty(row.index, "expr", expr);
                            win.work();
                        }
                        onEntered: win.add(row.index + 1, "")
                        onEmptied: if (rows.count > 1)
                            win.drop(row.index)
                        onStepped: by => win.focusRow(row.index + by)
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
                        width: parent.width
                        text: "= " + Maths.show(row.line?.value)
                        color: Colours.coolant
                        font.pixelSize: Tokens.font.body
                        elide: Text.ElideRight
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
                                    onClicked: {
                                        Sounds.play("tick");
                                        win.add(row.index + 1, want.modelData + "=1");
                                    }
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
                            onPicked: n => win.retype(row.index, row.line.name + "=" + win.number(n))
                        }
                        Txt {
                            id: high

                            anchors.verticalCenter: parent.verticalCenter
                            text: Maths.show(slider.to)
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                    }

                    // how it is drawn
                    Flow {
                        visible: row.tuned
                        width: parent.width
                        spacing: Tokens.t(5)
                        topPadding: Tokens.t(2)
                        bottomPadding: Tokens.t(3)

                        Repeater {
                            model: win.palette

                            Rectangle {
                                id: dab

                                required property int index
                                required property color modelData

                                width: Tokens.t(20)
                                height: width
                                radius: width / 2
                                color: modelData
                                border.width: 2
                                border.color: row.tone % win.palette.length === index ? Colours.bright : Colours.crust

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Sounds.play("tick");
                                        win.tune(row.index, "tone", dab.index);
                                    }
                                }
                            }
                        }
                        Item {
                            width: Tokens.t(4)
                            height: 1
                        }
                        Repeater {
                            model: 3

                            Chip {
                                id: heft

                                required property int index

                                on: row.weight === index
                                visible: row.draws && row.kind !== "point"
                                onPicked: win.tune(row.index, "weight", index)

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: parent.width - Tokens.t(10)
                                    height: [1, 2, 4][heft.index]
                                    color: Colours.text
                                }
                            }
                        }
                        Repeater {
                            model: 3

                            Chip {
                                id: cut

                                required property int index

                                on: row.dash === index
                                visible: row.draws && row.kind !== "point"
                                onPicked: win.tune(row.index, "dash", index)

                                Row {
                                    anchors.centerIn: parent
                                    spacing: [0, 3, 3][cut.index]

                                    Repeater {
                                        model: [1, 3, 5][cut.index]

                                        Rectangle {
                                            width: [Tokens.t(20), 5, 2][cut.index]
                                            height: 2
                                            color: Colours.text
                                        }
                                    }
                                }
                            }
                        }
                        // the span of t (or θ), a slider's ends
                        Row {
                            visible: row.byLetter || row.slides
                            spacing: Tokens.t(5)

                            Field {
                                value: row.byLetter ? row.tmin : win.number(row.lo)
                                hint: "0"
                                onGiven: text => {
                                    if (row.byLetter)
                                        win.tune(row.index, "tmin", text);
                                    else if (isFinite(Maths.constant(text, win.sheet.env)))
                                        win.tune(row.index, "lo", Maths.constant(text, win.sheet.env));
                                }
                            }
                            Txt {
                                anchors.verticalCenter: parent.verticalCenter
                                text: row.kind === "polar" ? "≤ θ ≤" : row.byLetter ? "≤ t ≤" : "to"
                                color: Colours.label
                                font.pixelSize: Tokens.font.tiny
                            }
                            Field {
                                value: row.byLetter ? row.tmax : win.number(row.hi)
                                hint: row.kind === "polar" ? "12pi" : "2pi"
                                onGiven: text => {
                                    if (row.byLetter)
                                        win.tune(row.index, "tmax", text);
                                    else if (isFinite(Maths.constant(text, win.sheet.env)))
                                        win.tune(row.index, "hi", Maths.constant(text, win.sheet.env));
                                }
                            }
                        }
                    }
                }

                // how it is drawn, opened and shut
                Icon {
                    anchors.right: cross.left
                    anchors.rightMargin: Tokens.t(7)
                    y: Tokens.t(13)
                    text: "tune"
                    size: Tokens.ti(16)
                    color: row.tuned ? Colours.coolant : tuneMouse.containsMouse ? Colours.text : Colours.engraving

                    MouseArea {
                        id: tuneMouse

                        anchors.fill: parent
                        anchors.margins: -Tokens.t(4)
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Sounds.play("tab");
                            rows.setProperty(row.index, "tuned", !row.tuned);
                        }
                    }
                }
                // takes the line away
                Icon {
                    id: cross

                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.t(8)
                    y: Tokens.t(13)
                    text: "close"
                    size: Tokens.ti(16)
                    color: crossMouse.containsMouse ? Colours.accent : Colours.engraving

                    MouseArea {
                        id: crossMouse

                        anchors.fill: parent
                        anchors.margins: -Tokens.t(4)
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Sounds.play("dismiss");
                            win.drop(row.index);
                        }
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
            text: "/ fraction · ^ power · Tab steps out"
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
            elide: Text.ElideRight
        }
    }

    // ---- the paper -------------------------------------------------------

    // the paper held at its size while the window is resized (it is drawn
    // afresh at every new size), and the paper as it was fading into it
    // drawn again
    ReflowHold {
        id: plotHold

        objectName: "plotHold"
        x: plot.x
        y: plot.y
        width: plot.width
        height: plot.height
        z: 1
        host: win
        target: plot
        liveWidth: Math.max(0, parent.width - side.x - side.width - Tokens.t(10))
        liveHeight: Math.max(0, parent.height - Tokens.t(20))
    }

    Plot {
        id: plot

        objectName: "plotPaper"
        x: side.x + side.width
        y: Tokens.t(10)
        width: plotHold.laidWidth
        height: plotHold.laidHeight
        sheet: win.sheet
        looks: win.looks
        onMoved: if (win.loaded)
            win.save()
    }
}
