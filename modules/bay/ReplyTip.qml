// modules/bay/ReplyTip.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// The reply not yet read, shown beside the bay's orange flag while the
// pointer rests on it: which tab it is from, then its words, plain, up to
// a limit, with a mark where there is more. Reading it here leaves the
// reply new and the flag out: only the tab itself, opened, takes them.
//
// Nothing of it is there while it is down: the words are fetched as it
// comes up (`said`), and what draws them is loaded with them.
T.ToolTip {
    id: tip

    // the pointer is on the flag
    property bool want: false
    // the bay is flipped (a bar on the right): the tip goes the other way
    property bool flipped: false
    // the height there is to draw in, px (the frame's own)
    property real room: 0
    // how long the pointer rests before it comes up, ms
    property int after: 350
    // the most that is shown of a reply: characters, and lines of the tip
    readonly property int most: 1200
    readonly property int lines: Math.max(4, Math.min(16, Math.floor(room * 0.5 / (Tokens.font.body * 1.4))))
    // never wider than this, nor than half the screen
    readonly property real wide: Math.min(Tokens.t(480), Math.max(Tokens.t(160), (parent?.Window.width ?? 0) / 2))
    // what is shown: {tab, text, more, failed}, or null while it is down
    property var said: null
    // (for the rig: what the words came to on the screen)
    readonly property bool cut: said !== null && (said.more || (contentItem.item?.clipped ?? false))

    // a reply's Markdown as plain words, its lines kept
    function plain(md: string): string {
        return String(md ?? "").replace(/\r/g, "").replace(/^[ \t]*```[^\n]*\n?/gm, "").replace(/`([^`\n]*)`/g, "$1").replace(/!?\[([^\]]*)\]\([^)]*\)/g, "$1").replace(/^[ \t]*#{1,6}[ \t]+/gm, "").replace(/^[ \t]*>[ \t]?/gm, "").replace(/(\*\*|__|~~)(\S(?:[^\n]*?\S)?)\1/g, "$2").replace(/[ \t]+$/gm, "").replace(/\n{3,}/g, "\n\n").trim();
    }

    // the reply to read on the tab the flag leads to (Assistant.wanted
    // goes the same way: the first tab with one), or null
    function unread(): var {
        const ch = Assistant.channels.find(c => c.unseen);
        if (!ch)
            return null;
        const row = ch.replyRow();
        let text = plain(row >= 0 ? ch.log.get(row).body : "");
        if (text === "")
            text = ch.failed ? "No reply came." : "A reply with no words: it is on the tab.";
        let more = false;
        if (text.length > most) {
            const head = text.slice(0, most);
            const space = head.search(/\s\S*$/);
            text = (space > most - 200 ? head.slice(0, space) : head).replace(/[\s.,;:]+$/, "");
            more = true;
        }
        return {
            tab: ch.name,
            text: text,
            more: more,
            failed: ch.failed
        };
    }

    onWantChanged: {
        if (want) {
            wait.restart();
        } else {
            wait.stop();
            close();
        }
    }
    onClosed: said = null

    Timer {
        id: wait

        interval: tip.after
        onTriggered: {
            if (!tip.want)
                return;
            tip.said = tip.unread();
            if (tip.said !== null)
                tip.open();
        }
    }
    // another reply, or this one read elsewhere, while it is up
    Connections {
        target: Assistant
        enabled: tip.visible

        function onWantedChanged(): void {
            tip.said = tip.unread();
            if (tip.said === null)
                tip.close();
        }
    }

    // beside the flag, on the screen's side of it, level with its top
    // (the template keeps it on the screen: `margins`)
    x: flipped ? -Tokens.s(8) : -width - Tokens.s(8)
    y: 0
    margins: Tokens.s(8)
    delay: 0
    padding: Tokens.t(9)
    leftPadding: Tokens.t(12)
    rightPadding: Tokens.t(12)
    implicitWidth: implicitContentWidth + leftPadding + rightPadding
    implicitHeight: implicitContentHeight + topPadding + bottomPadding
    // (closed by the code, never by a press: a popup that closes on one
    // takes that press, and the click on the flag would be lost)
    closePolicy: T.Popup.NoAutoClose

    contentItem: Loader {
        active: tip.said !== null
        sourceComponent: Column {
            id: words

            readonly property real most: tip.wide - tip.leftPadding - tip.rightPadding
            readonly property real fit: Math.min(most, Math.ceil(Math.max(head.implicitWidth, natural.implicitWidth, more.visible ? more.implicitWidth : 0)) + 1)
            readonly property bool clipped: body.truncated

            spacing: Tokens.t(6)

            Row {
                id: head

                spacing: Tokens.t(6)

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "forum"
                    size: Tokens.ti(14)
                    fill: 1
                    color: tip.said?.failed ? Colours.accent : Colours.peach
                }
                Txt {
                    objectName: "replyTipTab"
                    anchors.verticalCenter: parent.verticalCenter
                    label: true
                    text: tip.said?.tab ?? ""
                    color: tip.said?.failed ? Colours.accent : Colours.peach
                    font.weight: Font.Bold
                }
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    label: true
                    text: tip.said?.failed ? "The reply failed" : "Not yet read"
                }
            }
            Rectangle {
                width: words.fit
                height: 1
                color: Colours.edgeStrong
            }
            // (what the words would take in one line: the tip is no wider
            // than they need)
            Txt {
                id: natural

                visible: false
                text: body.text
            }
            Txt {
                id: body

                objectName: "replyTipWords"
                width: words.fit
                text: tip.said?.text ?? ""
                wrapMode: Text.Wrap
                maximumLineCount: tip.lines
                elide: Text.ElideRight
                verticalAlignment: Text.AlignTop
                lineHeight: 1.15
            }
            Txt {
                id: more

                objectName: "replyTipMore"
                visible: tip.said !== null && (tip.said.more || body.truncated)
                label: true
                text: "… More on the tab"
            }
        }
    }
    background: Rectangle {
        color: Colours.surfaceContainerHigh
        border.width: 1
        border.color: Colours.edgeStrong

        // the flag's own colour, on the side it is on
        Rectangle {
            x: tip.flipped ? 0 : parent.width - width
            width: 2
            height: parent.height
            color: tip.said?.failed ? Colours.accent : Colours.peach
        }
    }
}
