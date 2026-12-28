// modules/tools/RegexWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The regex tester: a regular expression (JavaScript's kind: the shell's
// own) tried on a text as either is typed. Every match is lit in the text
// and listed below with its place and its groups; a pattern that can't be
// read says why. The flag keys: g every match (not only the first), i any
// case, m ^ and $ at each line, s the dot takes a line end too.
AppWindow {
    id: win

    // the flags that are on, as letters
    property string flags: "g"
    readonly property var result: Instruments.regexRun(pattern.text, flags, sample.text)
    readonly property var found: result.matches
    // where the matches are lit: [{x, y, w, h, n}], in the text's own space
    property var marks: []
    // no more than this many are lit and listed
    readonly property int shown: 200

    title: "Regex"
    shapePlate: panel.plate
    implicitWidth: Tokens.s(700)
    implicitHeight: Tokens.s(680)
    minimumSize: Qt.size(Tokens.s(460), Tokens.s(460))

    onClosed: Instruments.regexOpen = false
    onFoundChanged: remark.restart()

    function flag(letter: string): void {
        flags = flags.includes(letter) ? flags.replace(letter, "") : flags + letter;
    }

    // A match as boxes, one for each line of the text it is on: a line
    // ends where the next place is lower down; the last letter on a line
    // is as wide as the font's (it is a fixed-width one).
    function mark(): void {
        const out = [];
        let budget = 20000;
        for (let n = 0; n < found.length && n < shown && budget > 0; n++) {
            const from = found[n].index;
            const to = from + found[n].length;
            let at = sample.positionToRectangle(from);
            let x0 = at.x;
            let last = at;
            for (let p = from + 1; p <= to && budget > 0; p++, budget--) {
                const r = sample.positionToRectangle(p);
                if (r.y !== last.y) {
                    out.push({
                        x: x0,
                        y: last.y,
                        w: Math.max(2, last.x - x0 + (p - 1 > from || to > from ? metrics.advanceWidth("m") : 0)),
                        h: last.height,
                        n: n
                    });
                    x0 = r.x;
                }
                last = r;
            }
            out.push({
                x: x0,
                y: last.y,
                w: Math.max(2, last.x - x0),
                h: last.height,
                n: n
            });
        }
        marks = out;
    }

    // after the text has been laid out again
    Timer {
        id: remark

        interval: 0
        onTriggered: win.mark()
    }

    FontMetrics {
        id: metrics

        font: sample.font
    }

    component Field: Rectangle {
        color: Colours.crust
        border.color: Colours.edge
        clip: true
    }
    component Legend: Txt {
        label: true
        color: Colours.label
        font.pixelSize: Tokens.font.tiny
        font.letterSpacing: Tokens.font.tracking
    }

    Item {
        anchors.fill: parent
        focus: true

        Panel {
            id: panel

            anchors.fill: parent
            anchors.margins: Tokens.s(10)
            title: "REGEX"
            tag: win.result.error !== "" ? "CAN'T BE READ" : pattern.text === "" ? "NO PATTERN" : win.found.length + (win.result.more ? "+" : "") + (win.found.length === 1 ? " MATCH" : " MATCHES")
            accent: Colours.sky

            Column {
                id: col

                readonly property real boxHeight: Math.max(Tokens.s(90), (win.stageHeight - Tokens.s(290)) / 2)

                width: parent.width
                spacing: Tokens.s(8)

                // the pattern, and its flags
                Item {
                    width: parent.width
                    height: Math.max(pattern.implicitHeight + Tokens.s(16), flagKeys.height)

                    Field {
                        anchors.left: parent.left
                        anchors.right: flagKeys.left
                        anchors.rightMargin: Tokens.s(8)
                        height: parent.height
                        border.color: win.result.error !== "" ? Colours.red : Colours.edge

                        TextReach {
                            field: pattern
                        }
                        TextInput {
                            id: pattern
                            TextScroll {}

                            objectName: "regexPattern"

                            Keys.forwardTo: [patternVim]

                            VimField {
                                id: patternVim
                            }

                            anchors.fill: parent
                            anchors.margins: Tokens.s(8)
                            clip: true
                            focus: true
                            selectByMouse: true
                            color: Colours.bright
                            selectionColor: Colours.coolant
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.body
                        }
                        Txt {
                            visible: pattern.text === ""
                            x: Tokens.s(8)
                            anchors.verticalCenter: parent.verticalCenter
                            text: "THE PATTERN, WITHOUT ITS SLASHES"
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.small
                        }
                    }
                    Row {
                        id: flagKeys

                        anchors.right: parent.right
                        spacing: Tokens.s(6)

                        Repeater {
                            model: ["g", "i", "m", "s"]

                            Key {
                                required property string modelData

                                objectName: "regexFlag-" + modelData
                                width: Tokens.s(40)
                                text: modelData
                                asWritten: true
                                latch: true
                                lit: win.flags.includes(modelData)
                                lamp: Colours.sky
                                onClicked: win.flag(modelData)
                            }
                        }
                    }
                }
                Legend {
                    visible: win.result.error !== ""
                    width: parent.width
                    text: win.result.error.toUpperCase()
                    color: Colours.red
                    elide: Text.ElideRight
                }

                // the text it is tried on, its matches lit
                Legend {
                    text: "TRIED ON"
                }
                Field {
                    width: parent.width
                    height: col.boxHeight

                    TextReach {
                        field: sample
                    }
                    Flickable {
                        id: sampleFlick

                        Coast {
                            target: sampleFlick
                        }

                        anchors.fill: parent
                        anchors.margins: Tokens.s(8)
                        contentHeight: sample.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        Repeater {
                            model: win.marks

                            Rectangle {
                                required property var modelData

                                x: modelData.x
                                y: modelData.y
                                width: modelData.w
                                height: modelData.h
                                // one and the next apart by their shade
                                color: Colours.alpha(modelData.n % 2 ? Colours.coolant : Colours.sky, 0.3)
                                border.color: Colours.alpha(modelData.n % 2 ? Colours.coolant : Colours.sky, 0.7)
                            }
                        }

                        TextEdit {
                            id: sample

                            objectName: "regexSample"

                            Keys.forwardTo: [sampleVim]

                            VimField {
                                id: sampleVim
                            }

                            width: parent.width
                            height: Math.max(implicitHeight, sampleFlick.height)
                            selectByMouse: true
                            wrapMode: TextEdit.WrapAnywhere
                            textFormat: TextEdit.PlainText
                            color: Colours.text
                            selectionColor: Colours.alpha(Colours.coolant, 0.5)
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.body
                            onWidthChanged: remark.restart()
                        }
                    }
                    Txt {
                        visible: sample.text === ""
                        x: Tokens.s(8)
                        y: Tokens.s(8)
                        text: "TYPE OR PASTE THE TEXT TO TRY IT ON"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.small
                    }
                }

                // the matches, with their groups
                Legend {
                    text: win.found.length > win.shown ? "THE FIRST " + win.shown + " OF " + win.found.length + (win.result.more ? "+" : "") : "MATCHES AND THEIR GROUPS"
                }
                Field {
                    width: parent.width
                    height: col.boxHeight

                    Flickable {
                        id: listFlick

                        Coast {
                            target: listFlick
                        }

                        anchors.fill: parent
                        anchors.margins: Tokens.s(8)
                        contentHeight: list.height
                        boundsBehavior: Flickable.StopAtBounds

                        Column {
                            id: list

                            width: parent.width
                            spacing: Tokens.s(6)

                            Repeater {
                                model: win.found.slice(0, win.shown)

                                TextEdit {
                                    required property var modelData
                                    required property int index
                                    // "name: text" for a named group, its number otherwise
                                    readonly property string groups: modelData.groups.map((g, i) => "\n    " + (win.result.names[i] || String(i + 1)) + ": " + (g === null ? "(not in the match)" : JSON.stringify(g))).join("")

                                    width: list.width
                                    readOnly: true
                                    selectByMouse: true
                                    wrapMode: TextEdit.WrapAnywhere
                                    textFormat: TextEdit.PlainText
                                    text: "#" + (index + 1) + " @" + modelData.index + "  " + JSON.stringify(modelData.text) + groups
                                    color: Colours.text
                                    selectionColor: Colours.coolant
                                    font.family: Tokens.font.mono
                                    font.pixelSize: Tokens.font.small
                                }
                            }
                        }
                    }
                }

                Row {
                    anchors.right: parent.right
                    spacing: Tokens.s(8)

                    Key {
                        width: Tokens.s(132)
                        text: "COPY PATTERN"
                        enabled: pattern.text !== ""
                        onClicked: Instruments.copy(pattern.text)
                    }
                    Key {
                        width: Tokens.s(96)
                        text: "CLOSE"
                        onClicked: Instruments.regexOpen = false
                    }
                }
            }
        }
    }
}
