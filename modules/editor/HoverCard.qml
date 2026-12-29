// modules/editor/HoverCard.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components
import "DocLinks.js" as DocLinks

// What is under the pointer (a rest on it) or the cursor (Ctrl+I, Vim's K,
// and F8 as it lands on a fault): the faults there first, each with its
// severity's lamp, what it says, and who says it (the source and its code);
// then what the word is (HoverDoc): how it is written and its documentation,
// from the language server or the shell's own docs. In small print under
// them: where the words are from (`source`), what is still waited for
// (`waits`), and a word of the editor's own (`note`: the server that would
// say more). Long words wrap, and a long card scrolls: by the wheel, or a
// page at a time by the key that brought it (page()). It never takes the
// keys. It goes when the pointer moves off, on a key, when the text
// scrolls, or on Escape. A word of its code that the pointer rests on may
// have a card of its own over it (HoverStack).
Item {
    id: card

    property string text: ""
    property bool markdown: false
    // the language of the file (what code with no name is written in)
    property string lang: ""
    property string source: ""
    property string waits: ""
    property string note: ""
    // the folder of the file (what a relative path in the words is from)
    property string folder: ""
    // the editor's inks, for the code
    property var ink: ({})
    // [{severity (1 error .. 4 hint), message, source, code}]
    property var faults: []
    // what the words are about, for a word of theirs (codewithin.h)
    property var about: ({})
    // the pointer is over the card itself (not one that lies over it), and where
    readonly property bool hovered: over.hovered
    readonly property point pointer: over.point.position
    // how far down it is scrolled
    readonly property real scrolled: flick.contentY
    // the most it may take (the pane gives the room there is)
    property real maxWidth: Tokens.t(600)
    property real maxHeight: Tokens.t(360)
    readonly property real textRoom: Math.max(Tokens.t(40), maxWidth - Tokens.t(24))
    // there is more of it than it shows
    readonly property bool longer: flick.contentHeight > flick.height + 1

    signal followed(string link)
    // the pointer rests on a word of its code (HoverDoc)
    signal rested(var word, Item item, rect at)

    // on by a page, and from the end back to the top
    function page(): void {
        const end = Math.max(0, flick.contentHeight - flick.height);
        flick.contentY = flick.contentY >= end - 1 ? 0 : Math.min(end, flick.contentY + flick.height * 0.85);
    }
    function severityName(s: int): string {
        return s === 1 ? "ERROR" : s === 2 ? "WARNING" : s === 3 ? "INFO" : "HINT";
    }
    function severityGlyph(s: int): string {
        return s === 1 ? "error" : s === 2 ? "warning" : s === 3 ? "info" : "lightbulb";
    }
    function severityColour(s: int): color {
        return s === 1 ? Colours.accent : s === 2 ? Colours.hazard : s === 3 ? Colours.blue : Colours.label;
    }

    implicitWidth: Math.min(maxWidth, col.width + Tokens.t(24))
    implicitHeight: Math.min(maxHeight, col.height + Tokens.t(16))
    onTextChanged: flick.contentY = 0
    onFaultsChanged: flick.contentY = 0

    // (blocking: the text under the card is not under the pointer)
    HoverHandler {
        id: over

        blocking: true
    }
    // nor is a click or the wheel on it for the text
    MouseArea {
        anchors.fill: parent
        onWheel: event => event.accepted = true
    }

    CutBox {
        anchors.fill: parent
        tl: Tokens.t(6)
        br: Tokens.t(6)
        color: Colours.plateRaised
        // (a fault's card wears the worst one's colour)
        borderColor: card.faults.length > 0 ? Colours.alpha(card.severityColour(Math.min(...card.faults.map(f => f.severity))), 0.7) : Colours.edgeStrong
    }

    Flickable {
        id: flick

        objectName: "hoverText"

        x: Tokens.t(12)
        y: Tokens.t(8)
        width: parent.width - Tokens.t(24)
        height: parent.height - Tokens.t(16)
        clip: true
        contentWidth: width
        contentHeight: col.height
        boundsBehavior: Flickable.StopAtBounds
        // (in the margin, beside the words)
        T.ScrollBar.vertical: T.ScrollBar {
            parent: card
            x: card.width - Tokens.t(4) - width
            y: flick.y
            height: flick.height
            visible: size < 1
            width: Tokens.t(5)
            contentItem: Rectangle {
                implicitWidth: Tokens.t(5)
                color: Colours.edgeStrong
            }
        }

        Coast {
            target: flick
        }

        Column {
            id: col

            // as wide as its widest line, up to the room
            width: Math.min(card.textRoom, Math.max(body.visible ? body.wide : 0, small.visible ? small.wide : 0, faultsWide.width))
            spacing: Tokens.t(8)

            // (the faults' own widest, measured apart from `col` so its
            // width doesn't go round through them)
            Item {
                id: faultsWide

                width: {
                    let w = 0;
                    for (let i = 0; i < faultRows.count; i++)
                        w = Math.max(w, faultRows.itemAt(i)?.wide ?? 0);
                    return w;
                }
                height: 0
                visible: false
            }

            Repeater {
                id: faultRows

                model: card.faults

                Item {
                    id: fault

                    required property var modelData
                    readonly property color tone: card.severityColour(modelData.severity)
                    // what it would take on one line
                    readonly property real wide: lamp.width + Tokens.t(8) + Math.max(say.implicitWidth, who.implicitWidth)

                    objectName: "fault"
                    width: col.width
                    height: Math.max(lamp.height, words.height)

                    Icon {
                        id: lamp

                        text: card.severityGlyph(fault.modelData.severity)
                        fill: 1
                        size: Tokens.ti(15)
                        color: fault.tone
                    }
                    Column {
                        id: words

                        x: lamp.width + Tokens.t(8)
                        width: Math.max(0, parent.width - x)
                        spacing: Tokens.t(2)

                        Txt {
                            id: say

                            width: parent.width
                            // (a web address in it, as clippy and eslint
                            // write, is a link)
                            readonly property string linked: DocLinks.styled(fault.modelData.message, String(Colours.sky))

                            objectName: "faultWords"
                            text: linked || fault.modelData.message
                            textFormat: linked !== "" ? Text.RichText : Text.PlainText
                            onLinkActivated: link => card.followed(link)

                            HoverHandler {
                                cursorShape: say.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor
                            }
                            wrapMode: Text.Wrap
                            verticalAlignment: Text.AlignTop
                            font.pixelSize: Tokens.font.small
                            color: Colours.bright
                        }
                        Txt {
                            id: who

                            width: parent.width
                            text: card.severityName(fault.modelData.severity) + (fault.modelData.source ? " · " + fault.modelData.source : "") + (fault.modelData.code ? " · " + fault.modelData.code : "")
                            textFormat: Text.PlainText
                            label: true
                            // (a code is read as its server wrote it)
                            font.capitalization: Font.MixedCase
                            wrapMode: Text.Wrap
                            font.pixelSize: Tokens.font.tiny
                            color: fault.tone
                        }
                    }
                }
            }
            Rectangle {
                visible: card.faults.length > 0 && (body.visible || small.visible)
                width: col.width
                height: 1
                color: Colours.edge
            }
            HoverDoc {
                id: body

                visible: card.text !== ""
                width: col.width
                text: card.text
                markdown: card.markdown
                lang: card.lang
                folder: card.folder
                ink: card.ink
                onFollowed: link => card.followed(link)
                onRested: (word, item, at) => card.rested(word, item, at)
            }
            // the small print
            Column {
                id: small

                readonly property real wide: Math.max(from.visible ? from.implicitWidth : 0, waiting.visible ? waiting.implicitWidth : 0, noted.visible ? noted.implicitWidth : 0)

                visible: card.source !== "" || card.waits !== "" || card.note !== ""
                width: col.width
                spacing: Tokens.t(4)

                Small {
                    id: from

                    objectName: "hoverSource"
                    visible: card.source !== ""
                    text: card.source
                }
                Small {
                    id: waiting

                    objectName: "hoverWaits"
                    visible: card.waits !== ""
                    text: card.waits + " …"
                    color: Colours.hazard
                }
                Small {
                    id: noted

                    objectName: "hoverNote"
                    // (a sentence)
                    font.letterSpacing: 0
                    visible: card.note !== ""
                    text: card.note
                }
            }
        }
    }

    // a line of the small print
    component Small: Txt {
        width: parent?.width ?? 0
        label: true
        // (names are read as they are written)
        font.capitalization: Font.MixedCase
        font.pixelSize: Tokens.font.tiny
        wrapMode: Text.Wrap
    }
}
