// modules/editor/SearchPanel.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The editor's search across the files of the project folder
// (Ctrl+Shift+F), down the left where the file tree is: a query with Aa,
// .* and \b as in find, and the lines that match, under the file each is
// in. A click on a line (or Enter on it) opens the file there.
//
// ripgrep does the searching when it is on PATH, so a project's
// .gitignore and its hidden files are left out as they are in most
// editors; grep (which the package brings) does it otherwise, leaving out
// .git and node_modules. Either one's lines are cut down here to LIMIT,
// each to WIDE characters: a search of a large tree must not swamp the
// window it is drawn in. A search stopped for the next one (the query
// typed on) takes its tool with it, and nothing is searched while the
// panel is away: the search is made when it is next shown.
Item {
    id: panel

    required property Item pane
    // the folder searched
    property string root: ""
    property bool caseSensitive: false
    property bool regex: false
    property bool word: false

    // [{path, rel, hits: [{line, text}]}], in the order the tool gave them;
    // text is the line as it is in the file (its tabs too: the column of
    // the match is counted in it)
    property var results: []
    // the paths of the files folded away
    property var folded: ({})
    property int hitCount: 0
    property bool truncated: false
    property string error: ""
    readonly property bool busy: search.running
    readonly property string query: field.text

    readonly property int limit: 2000
    readonly property int wide: 400

    signal openAt(string path, int line, int column)

    function open(prefill: string): void {
        if (prefill !== "")
            field.text = prefill;
        field.forceActiveFocus();
        field.selectAll();
        run();
    }
    function focusField(): void {
        field.forceActiveFocus();
    }

    // ---- the search --------------------------------------------------------------
    // a search asked for while one runs: that one is stopped and this one
    // follows it
    property bool again: false
    // the folder or a switch changed while the panel was away
    property bool stale: false
    function run(): void {
        typing.stop();
        if (!visible) {
            stale = true;
            return;
        }
        stale = false;
        if (search.running) {
            again = true;
            search.running = false;
            return;
        }
        if (query === "" || root === "") {
            results = [];
            hitCount = 0;
            truncated = false;
            error = "";
            return;
        }
        search.workingDirectory = root;
        search.command = ["bash", "-c", script, "search", query, caseSensitive ? "1" : "0", regex ? "1" : "0", word ? "1" : "0", String(limit + 1)];
        search.running = true;
    }
    // rg when it is there, grep when not; each prints path NUL line:text.
    // (grep's -P is closest to ripgrep's and JavaScript's patterns.) The
    // tool runs behind the shell, which waits for `head`: stopped (TERM),
    // or once head has its lines, the shell ends the tool, which would
    // otherwise read the rest of the tree with nobody listening.
    readonly property string script: 'q=$1 c=$2 r=$3 w=$4 n=$5\n' + 'trap \'kill $(jobs -pr) 2>/dev/null\' TERM\n' + 'if command -v rg >/dev/null 2>&1; then\n' + '  a=(--line-number --no-heading --color=never --null --max-columns=' + wide + ' --max-columns-preview)\n' + '  [ "$c" = 1 ] && a+=(-s) || a+=(-i); [ "$r" = 1 ] || a+=(-F); [ "$w" = 1 ] && a+=(-w)\n' + '  rg "${a[@]}" -e "$q" . | head -n "$n" &\n' + 'else\n' + '  a=(-rnHI --null --color=never --exclude-dir=.git --exclude-dir=node_modules)\n' + '  [ "$c" = 1 ] || a+=(-i); [ "$r" = 1 ] && a+=(-P) || a+=(-F); [ "$w" = 1 ] && a+=(-w)\n' + '  grep "${a[@]}" -e "$q" . | head -n "$n" &\n' + 'fi\n' + 'wait $!\n' + 'kill $(jobs -pr) 2>/dev/null\n' + 'exit 0\n'

    function took(out: string, err: string): void {
        const files = [];
        const byPath = {};
        const lines = out.split("\n");
        let hits = 0;
        for (const l of lines) {
            const nul = l.indexOf("\0");
            if (nul < 0)
                continue;
            if (hits >= limit) {
                truncated = true;
                break;
            }
            let rel = l.slice(0, nul);
            if (rel.startsWith("./"))
                rel = rel.slice(2);
            const rest = l.slice(nul + 1);
            const colon = rest.indexOf(":");
            const line = parseInt(rest.slice(0, colon));
            if (colon < 0 || isNaN(line))
                continue;
            let f = byPath[rel];
            if (!f) {
                f = byPath[rel] = {
                    path: root.replace(/\/$/, "") + "/" + rel,
                    rel: rel,
                    hits: []
                };
                files.push(f);
            }
            f.hits.push({
                line: line,
                text: rest.slice(colon + 1, colon + 1 + wide)
            });
            hits++;
        }
        if (hits < limit)
            truncated = false;
        hitCount = hits;
        // (by path: ripgrep searches files side by side and prints them as
        // they finish, another order each time)
        files.sort((a, b) => a.rel < b.rel ? -1 : a.rel > b.rel ? 1 : 0);
        results = files;
        // a bad pattern says so on stderr and finds nothing
        error = hits === 0 ? fault(err) : "";
        // (a new model makes the ListView pick its first row: nothing is
        // picked until the arrows pick it)
        list.currentIndex = -1;
    }

    // what the tool said was wrong, in a few words: the last line of
    // ripgrep's four on a bad pattern ("error: unclosed group"), else the
    // first line, without the tool's name. A file that could not be read
    // is no fault of the query's: such lines are left out.
    function fault(said: string): string {
        const lines = said.split("\n").filter(l => l.trim() !== "" && l.indexOf("Permission denied") < 0 && !/\(os error \d+\)\s*$/.test(l));
        if (lines.length === 0)
            return "";
        const line = lines[0].indexOf("regex parse error") >= 0 ? lines[lines.length - 1] : lines[0];
        return line.trim().replace(/^(rg|grep|error): */, "");
    }
    // a line as it is drawn: a tab as four spaces
    function drawn(text: string): string {
        return text.replace(/\t/g, "    ");
    }

    Process {
        id: search

        stdout: StdioCollector {
            id: out
        }
        stderr: StdioCollector {
            id: err
        }
        onExited: {
            if (panel.again) {
                panel.again = false;
                Qt.callLater(panel.run);
            } else
                panel.took(out.text, err.text);
        }
    }
    Timer {
        id: typing

        interval: 300
        onTriggered: panel.run()
    }
    onCaseSensitiveChanged: run()
    onRegexChanged: run()
    onWordChanged: run()
    onRootChanged: run()
    onVisibleChanged: if (visible && stale)
        run()

    // where the query is in a line, for its light: [start, end] or null
    readonly property var finder: {
        if (query === "")
            return null;
        try {
            const body = regex ? query : query.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
            return new RegExp(word ? "\\b(?:" + body + ")\\b" : body, caseSensitive ? "" : "i");
        } catch (e) {
            return null;
        }
    }
    function span(text: string): var {
        const m = finder ? finder.exec(text) : null;
        return m && m[0].length > 0 ? [m.index, m.index + m[0].length] : null;
    }

    // the rows shown: each file, then its lines unless it is folded
    readonly property var rows: {
        const r = [];
        for (const f of results) {
            r.push({
                file: true,
                path: f.path,
                rel: f.rel,
                count: f.hits.length
            });
            if (!folded[f.path])
                for (const h of f.hits)
                    r.push({
                        file: false,
                        path: f.path,
                        line: h.line,
                        text: h.text
                    });
        }
        return r;
    }
    function fold(path: string): void {
        // (the rows are a new model, which sends the view back to its top
        // and picks its first row: the file's row stays where it was on
        // the panel, and picked)
        const i = rows.findIndex(r => r.file && r.path === path);
        const item = list.itemAtIndex(i);
        const down = item ? item.y - list.contentY : 0;
        const f = Object.assign({}, folded);
        if (f[path])
            delete f[path];
        else
            f[path] = true;
        folded = f;
        if (i < 0)
            return;
        list.currentIndex = i;
        list.positionViewAtIndex(i, ListView.Beginning);
        list.contentY -= down;
        list.returnToBounds();
    }
    function take(i: int): void {
        const row = rows[i];
        if (!row)
            return;
        list.currentIndex = i;
        Sounds.play("tick");
        if (row.file)
            fold(row.path);
        else {
            const s = span(row.text);
            openAt(row.path, row.line - 1, s ? s[0] : 0);
        }
    }

    // the field's keys: Enter searches (or opens the line picked), the
    // arrows pick a line, Escape gives the keys back to the text
    function fieldKeys(e: var): void {
        const k = e.key;
        if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            if (list.currentIndex >= 0 && !typing.running)
                take(list.currentIndex);
            else
                run();
        } else if (k === Qt.Key_Down)
            list.currentIndex = Math.min(rows.length - 1, list.currentIndex + 1);
        else if (k === Qt.Key_Up)
            list.currentIndex = Math.max(-1, list.currentIndex - 1);
        else if (k === Qt.Key_Escape)
            pane.focusEditor();
        else if (!pane.commonKeys(e))
            return;
        e.accepted = true;
    }

    component Toggle: Item {
        id: toggle

        property string legend
        property bool on: false
        property string tip
        signal flipped

        implicitWidth: Math.max(Tokens.t(30), face.implicitWidth + Tokens.t(12))
        implicitHeight: Tokens.t(26)

        CutBox {
            anchors.fill: parent
            tl: Tokens.t(4)
            br: Tokens.t(4)
            color: toggle.on ? Colours.alpha(Colours.coolant, 0.25) : flipHit.containsMouse ? Colours.surface0 : Colours.base
            borderColor: toggle.on ? Colours.coolant : Colours.edge
        }
        Txt {
            id: face

            anchors.centerIn: parent
            text: toggle.legend
            font.pixelSize: Tokens.font.small
            font.weight: Font.Bold
            color: toggle.on ? Colours.bright : Colours.label
        }
        MouseArea {
            id: flipHit

            anchors.fill: parent
            hoverEnabled: true
            onClicked: {
                toggle.flipped();
                Sounds.play("tick");
            }
        }
        SetTip {
            want: toggle.tip !== "" && flipHit.containsMouse
            text: toggle.tip
        }
    }

    Column {
        id: head

        x: Tokens.t(8)
        y: Tokens.t(8)
        width: parent.width - Tokens.t(16)
        spacing: Tokens.t(6)

        // SEARCH, and the folder it looks in
        Row {
            width: parent.width
            spacing: Tokens.t(6)

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: "manage_search"
                size: Tokens.ti(16)
                color: Colours.coolant
            }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: "Search"
                label: true
                color: Colours.bright
            }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x
                text: panel.root.replace(/\/$/, "").split("/").pop() || "/"
                elide: Text.ElideLeft
                horizontalAlignment: Text.AlignRight
                color: Colours.label
                font.pixelSize: Tokens.font.small
            }
        }
        SetField {
            id: field

            objectName: "editorSearchField"
            width: parent.width
            scratch: true
            hint: "Search the folder"
            font.family: Procedures.face
            onTextChanged: typing.restart()
            Keys.onPressed: event => panel.fieldKeys(event)
        }
        Row {
            width: parent.width
            spacing: Tokens.t(6)

            Toggle {
                id: caseKey

                legend: "Aa"
                tip: "Match case"
                on: panel.caseSensitive
                onFlipped: panel.caseSensitive = !panel.caseSensitive
            }
            Toggle {
                id: regexKey

                legend: ".*"
                tip: "Regular expression"
                on: panel.regex
                onFlipped: panel.regex = !panel.regex
            }
            Toggle {
                id: wordKey

                legend: "\\b"
                tip: "Whole words"
                on: panel.word
                onFlipped: panel.word = !panel.word
            }
            // how many, in how many files; or why none
            Txt {
                objectName: "editorSearchCount"
                height: caseKey.height
                width: parent.width - x
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideRight
                label: true
                font.pixelSize: Tokens.font.tiny
                color: panel.error !== "" ? Colours.accent : panel.truncated ? Colours.hazard : Colours.label
                text: panel.busy ? "SEARCHING" : panel.error !== "" ? panel.error : panel.query === "" ? "" : panel.hitCount === 0 ? "NO MATCHES" : panel.hitCount + (panel.truncated ? "+" : "") + " IN " + panel.results.length + (panel.results.length === 1 ? " FILE" : " FILES")

                // (what is wrong can be longer than the room here)
                HoverHandler {
                    id: countHover
                }
                SetTip {
                    want: panel.error !== "" && countHover.hovered
                    text: panel.error
                }
            }
        }
    }
    Rectangle {
        y: head.y + head.height + Tokens.t(7)
        width: parent.width
        height: 1
        color: Colours.displayEdge
    }

    ListView {
        id: list

        objectName: "editorSearchList"
        y: head.y + head.height + Tokens.t(8)
        width: parent.width
        height: parent.height - y
        clip: true
        model: panel.rows
        currentIndex: -1
        boundsBehavior: Flickable.StopAtBounds
        highlightMoveDuration: 0

        Coast {
            target: list
        }

        delegate: Item {
            id: row

            required property var modelData
            required property int index
            readonly property bool picked: ListView.isCurrentItem
            readonly property var span: modelData.file ? null : panel.span(modelData.text)

            width: list.width
            height: Tokens.t(modelData.file ? 26 : 22)

            Rectangle {
                anchors.fill: parent
                color: row.picked ? Colours.alpha(Colours.coolant, 0.18) : rowHit.containsMouse ? Colours.alpha(Colours.displayLabel, 0.1) : "transparent"
            }
            Rectangle {
                visible: row.picked
                width: Tokens.t(2)
                height: parent.height
                color: Colours.coolant
            }

            // a file: its fold, its name, where it is, how many lines
            Row {
                visible: row.modelData.file
                x: Tokens.t(6)
                width: parent.width - x - Tokens.t(8)
                height: parent.height
                spacing: Tokens.t(5)

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: panel.folded[row.modelData.path] ? "chevron_right" : "expand_more"
                    size: Tokens.ti(15)
                    color: Colours.displayLabel
                }
                Txt {
                    id: fileName

                    anchors.verticalCenter: parent.verticalCenter
                    // (a long name gives way: the count stays on the panel)
                    width: Math.min(implicitWidth, Math.max(0, parent.width - x - badge.width - parent.spacing))
                    text: (row.modelData.rel ?? "").split("/").pop()
                    elide: Text.ElideMiddle
                    color: Colours.displayText
                    font.weight: Font.Bold
                    font.pixelSize: Tokens.font.small
                }
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - x - badge.width - parent.spacing)
                    text: (row.modelData.rel ?? "").split("/").slice(0, -1).join("/")
                    elide: Text.ElideLeft
                    color: Colours.displayLabel
                    font.pixelSize: Tokens.font.tiny
                }
                Rectangle {
                    id: badge

                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(height, countText.implicitWidth + Tokens.t(10))
                    height: Tokens.t(16)
                    radius: height / 2
                    color: Colours.alpha(Colours.coolant, 0.2)

                    Txt {
                        id: countText

                        anchors.centerIn: parent
                        text: row.modelData.count ?? ""
                        color: Colours.displayCoolant
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }

            // a line: its number, then the text with the match lit; a match
            // far along the line is brought into view, the start cut off
            Row {
                readonly property string text: row.modelData.text ?? ""
                readonly property int from: row.span && row.span[0] > 24 ? row.span[0] - 16 : 0

                visible: !row.modelData.file
                x: Tokens.t(24)
                width: parent.width - x - Tokens.t(6)
                height: parent.height
                clip: true

                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.t(40)
                    text: row.modelData.line ?? ""
                    color: Colours.displayLabel
                    font.family: Procedures.face
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    text: (parent.from > 0 ? "…" : "") + panel.drawn((row.span ? parent.text.slice(parent.from, row.span[0]) : parent.text.slice(parent.from)).replace(/^\s+/, ""))
                    color: Colours.displayText
                    font.family: Procedures.face
                    font.pixelSize: Tokens.font.small
                }
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !!row.span
                    text: row.span ? panel.drawn(parent.text.slice(row.span[0], row.span[1])) : ""
                    color: Colours.bright
                    font.family: Procedures.face
                    font.pixelSize: Tokens.font.small
                    font.weight: Font.Bold

                    Rectangle {
                        z: -1
                        anchors.fill: parent
                        color: Colours.alpha(Colours.displayCoolant, 0.35)
                    }
                }
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !!row.span
                    text: row.span ? panel.drawn(parent.text.slice(row.span[1])) : ""
                    color: Colours.displayText
                    font.family: Procedures.face
                    font.pixelSize: Tokens.font.small
                }
            }

            MouseArea {
                id: rowHit

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: panel.take(row.index)
            }
        }
    }
}
