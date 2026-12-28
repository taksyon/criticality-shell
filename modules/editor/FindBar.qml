// modules/editor/FindBar.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// Find (Ctrl+F), find and replace (Ctrl+H) and go to a line (Ctrl+G), over
// the text shown. Every match is boxed (CodeMarks) as it is typed; Enter
// or F3 goes to the next, Shift the one before, and the count says which
// of how many. Aa matches case, .* takes the pattern as a regular
// expression (\1 in the replacement is its first group), \b whole words
// only. Escape puts it away, and the keys go back to the text.
Item {
    id: bar

    required property Item pane
    // "" (away), "find", "replace", "line"
    property string mode: ""
    // the CodeBuffer it searches
    property var buffer: null
    property bool caseSensitive: false
    property bool regex: false
    property bool word: false

    readonly property var doc: buffer ? buffer.doc : null

    implicitHeight: mode === "" ? 0 : column.implicitHeight + Tokens.t(10)
    visible: mode !== ""
    clip: true

    function open(m: string, prefill: string): void {
        mode = m;
        if (m === "line") {
            lineField.text = "";
            lineField.forceActiveFocus();
            return;
        }
        if (prefill !== "")
            findField.text = prefill;
        findField.forceActiveFocus();
        findField.selectAll();
        apply();
    }
    function close(): void {
        if (doc)
            doc.setFind("", false, false, false);
        mode = "";
        pane.focusEditor();
    }
    function apply(): void {
        if (doc && mode !== "" && mode !== "line")
            doc.setFind(findField.text, caseSensitive, regex, word);
    }
    // to the next match (the one before, backward), and select it
    function next(backward: bool): void {
        if (!buffer)
            return;
        // the pattern as typed, even inside the typing pause
        if (typing.running) {
            typing.stop();
            apply();
        }
        const e = buffer.edit;
        const r = doc.findNext(backward ? e.selectionStart : e.selectionEnd, backward);
        if (r.start === undefined)
            return;
        e.select(r.start, r.end);
        buffer.centre();
    }
    function replaceOne(): void {
        if (!buffer || buffer.edit.readOnly)
            return;
        const e = buffer.edit;
        const r = doc.replaceOne(e.selectionStart, e.selectionEnd, replaceField.text);
        if (r.start !== undefined) {
            e.select(r.start, r.end);
            buffer.centre();
        } else
            next(false);
    }
    function replaceAll(): void {
        if (!doc || buffer?.edit.readOnly)
            return;
        const n = doc.replaceAll(replaceField.text);
        Toasts.show("Procedures", n === 1 ? "1 replaced" : n + " replaced", "find_replace", "ok", 2500);
    }
    function goLine(): void {
        const m = lineField.text.trim().match(/^(\d+)(?:\s*[:,]\s*(\d+))?$/);
        if (buffer && m)
            buffer.goTo(parseInt(m[1]) - 1, m[2] ? parseInt(m[2]) - 1 : 0);
        close();
    }

    // the find and the matches go with the file shown
    property var last: null
    onBufferChanged: {
        if (last && last !== buffer && last.doc)
            last.doc.setFind("", false, false, false);
        last = buffer;
        apply();
    }
    onCaseSensitiveChanged: apply()
    onRegexChanged: apply()
    onWordChanged: apply()

    Timer {
        id: typing

        interval: 120
        onTriggered: bar.apply()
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
            // (outside the zoom, as the menus: EditorPane)
            scale: Zoom.factor("editor")
            transformOrigin: Item.TopLeft
            want: toggle.tip !== "" && flipHit.containsMouse
            text: toggle.tip
        }
    }

    // the keys a field passes on: F3, Enter, Escape and the editor's own
    function fieldKeys(e: var, field: Item): void {
        const shift = (e.modifiers & Qt.ShiftModifier) !== 0;
        if (e.key === Qt.Key_Escape)
            close();
        else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && field === findField)
            next(shift);
        else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && field === replaceField)
            replaceOne();
        else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && field === lineField)
            goLine();
        else if (e.key === Qt.Key_F3)
            next(shift);
        else if (!pane.commonKeys(e))
            return;
        e.accepted = true;
    }

    Rectangle {
        anchors.fill: parent
        color: Colours.surface0
    }
    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Colours.edge
    }

    Column {
        id: column

        x: Tokens.t(8)
        y: Tokens.t(5)
        width: parent.width - Tokens.t(16)
        spacing: Tokens.t(5)

        // find: the pattern, its switches, the count, the way. Where that
        // leaves the field less than t(160) (a narrow bench), the field has
        // the line and the rest goes on the next.
        Flow {
            id: findRow

            readonly property real rest: caseKey.width + regexKey.width + wordKey.width + count.width + prevKey.width + nextKey.width + shutKey.width + spacing * 7
            readonly property real room: width - findIcon.width - spacing - 1
            readonly property bool stacked: room - rest - spacing < Tokens.t(160)

            visible: bar.mode === "find" || bar.mode === "replace"
            width: parent.width
            spacing: Tokens.t(6)

            Icon {
                id: findIcon

                height: findField.height
                text: "search"
                size: Tokens.ti(15)
                color: Colours.coolant
            }
            SetField {
                id: findField

                width: findRow.stacked ? findRow.room : findRow.room - findRow.rest - findRow.spacing
                scratch: true
                hint: "Find"
                font.family: Procedures.face
                onTextChanged: typing.restart()
                Keys.onPressed: event => bar.fieldKeys(event, findField)
            }
            Toggle {
                id: caseKey

                legend: "Aa"
                tip: "Match case"
                on: bar.caseSensitive
                onFlipped: bar.caseSensitive = !bar.caseSensitive
            }
            Toggle {
                id: regexKey

                legend: ".*"
                tip: "Regular expression"
                on: bar.regex
                onFlipped: bar.regex = !bar.regex
            }
            Toggle {
                id: wordKey

                legend: "\\b"
                tip: "Whole words"
                on: bar.word
                onFlipped: bar.word = !bar.word
            }
            Txt {
                id: count

                height: findField.height
                verticalAlignment: Text.AlignVCenter
                width: Math.max(Tokens.t(96), implicitWidth)
                horizontalAlignment: Text.AlignHCenter
                label: true
                font.pixelSize: Tokens.font.tiny
                readonly property bool none: !bar.doc || bar.doc.matchCount === 0
                color: bar.doc?.findError ? Colours.accent : none && findField.text !== "" ? Colours.hazard : Colours.label
                text: !bar.doc ? "" : bar.doc.findError ? "BAD PATTERN" : findField.text === "" ? "" : none ? "NO MATCHES" : (bar.doc.matchIndex >= 0 ? bar.doc.matchIndex + 1 : "–") + " / " + bar.doc.matchCount + (bar.doc.matchCount >= 10000 ? "+" : "")
            }
            SetButton {
                id: prevKey

                glyph: "arrow_upward"
                text: ""
                implicitWidth: Tokens.t(30)
                tip: "The match before (Shift+F3)"
                onClicked: bar.next(true)
            }
            SetButton {
                id: nextKey

                glyph: "arrow_downward"
                text: ""
                implicitWidth: Tokens.t(30)
                tip: "The next match (F3)"
                onClicked: bar.next(false)
            }
            SetButton {
                id: shutKey

                glyph: "close"
                text: ""
                implicitWidth: Tokens.t(30)
                tip: "Put away (Escape)"
                onClicked: bar.close()
            }
        }

        // replace (its keys on the next line where find's are)
        Flow {
            visible: bar.mode === "replace"
            width: parent.width
            spacing: Tokens.t(6)

            Icon {
                height: replaceField.height
                text: "find_replace"
                size: Tokens.ti(15)
                color: Colours.hazard
            }
            SetField {
                id: replaceField

                width: findRow.stacked ? findRow.room : findField.width
                scratch: true
                hint: "Replace with"
                font.family: Procedures.face
                Keys.onPressed: event => bar.fieldKeys(event, replaceField)
            }
            SetButton {
                text: "REPLACE"
                tip: "This match, then on to the next (Enter)"
                onClicked: bar.replaceOne()
            }
            SetButton {
                text: "ALL"
                tone: Colours.hazard
                tip: "Every match, as one undo"
                enabled: !!bar.doc && bar.doc.matchCount > 0
                onClicked: bar.replaceAll()
            }
        }

        // go to a line
        Row {
            visible: bar.mode === "line"
            width: parent.width
            spacing: Tokens.t(6)

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: "format_list_numbered"
                size: Tokens.ti(15)
                color: Colours.coolant
            }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: "Go to line"
                label: true
                font.pixelSize: Tokens.font.tiny
            }
            SetField {
                id: lineField

                width: Tokens.t(200)
                scratch: true
                hint: "LINE or LINE:COL"
                Keys.onPressed: event => bar.fieldKeys(event, lineField)
            }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: bar.doc ? "of " + bar.doc.lineCount : ""
                color: Colours.label
                font.pixelSize: Tokens.font.small
            }
            SetButton {
                glyph: "close"
                tip: "Put away (Escape)"
                text: ""
                implicitWidth: Tokens.t(30)
                onClicked: bar.close()
            }
        }
    }
}
