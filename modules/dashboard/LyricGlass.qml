// modules/dashboard/LyricGlass.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The tape deck's lyrics, on a glass under the cover art (services/Lyrics).
// With times the line being sung is lit, a mark beside it, the others dim,
// and the sheet moves to keep it in place; with a time for each word the
// sung part of the line is lit word by word. It can still be scrolled by
// hand: it goes back to the singing a few seconds after the last touch.
// Without times the whole text is there to scroll through. With no lyrics
// the glass stays, with a dim note, so the deck is the same height from
// track to track.
Display {
    id: root

    // the deck's page is the one in view
    property bool live: false
    // a hand scrolled it: it is left where it was put for a while
    property bool held: false
    // how far down the glass the line being sung is kept
    readonly property real keep: 0.4

    padX: Tokens.s(8)
    padY: Tokens.s(6)

    function esc(s: string): string {
        return s.replace(/&/g, "&amp;").replace(/</g, "&lt;");
    }
    // a line with its first `n` letters in the colour of what is sung
    function inked(s: string, n: int): string {
        return n <= 0 ? esc(s) : "<font color=\"" + Colours.displayCoolant + "\">" + esc(s.slice(0, n)) + "</font>" + esc(s.slice(n));
    }

    // Bring the line being sung to its place on the glass.
    function follow(eased: bool): void {
        const i = Lyrics.current;
        if (!Lyrics.following || held || i < 0)
            return;
        let item = list.itemAtIndex(i);
        if (!item) {
            // too far off to have been made: go there at once
            list.positionViewAtIndex(i, ListView.Center);
            item = list.itemAtIndex(i);
            eased = false;
        }
        if (!item)
            return;
        const top = list.originY, bottom = top + Math.max(0, list.contentHeight - list.height);
        const want = Math.max(top, Math.min(bottom, item.y + item.height / 2 - list.height * keep));
        glide.stop();
        if (eased && live && Tokens.anim.normal > 0 && Math.abs(want - list.contentY) > 0.5) {
            glide.from = list.contentY;
            glide.to = want;
            glide.start();
        } else {
            list.contentY = want;
        }
    }
    function hold(): void {
        if (!Lyrics.following)
            return;
        glide.stop();
        held = true;
        back.restart();
    }

    onLiveChanged: follow(false)
    onHeightChanged: follow(false)

    Connections {
        target: Lyrics

        function onCurrentChanged(): void {
            root.follow(true);
        }
        // another sheet (another track, or a richer answer for this one):
        // from the top, or straight to where the singing is
        function onSheetChanged(): void {
            root.held = false;
            back.stop();
            glide.stop();
            Qt.callLater(() => root.follow(false));
        }
        function onFollowingChanged(): void {
            root.held = false;
            back.stop();
            root.follow(false);
        }
    }

    Timer {
        id: back

        // (runs once after a scroll by hand, never by itself)
        interval: 4000
        onTriggered: {
            root.held = false;
            root.follow(true);
        }
    }

    Anim {
        id: glide

        target: list
        property: "contentY"
    }

    ListView {
        id: list

        objectName: "lyricLines"
        anchors.fill: parent
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        spacing: Tokens.s(4)
        model: Lyrics.lines

        onDraggingChanged: if (dragging)
            root.hold()
        onFlickingChanged: if (flicking)
            root.hold()

        delegate: Item {
            id: row

            required property var modelData
            required property int index
            readonly property bool sungNow: Lyrics.following && index === Lyrics.current
            readonly property bool byWord: modelData.marks.length > 0
            // how many letters of it are sung, while it is the line
            readonly property int lit: sungNow && byWord && Lyrics.sung > 0 ? modelData.marks[Math.min(Lyrics.sung, modelData.marks.length) - 1] : 0

            width: ListView.view.width
            height: words.implicitHeight

            // the mark beside the line being sung
            Rectangle {
                width: 2
                height: parent.height
                visible: row.sungNow
                color: Colours.displayCoolant
            }
            Txt {
                id: words

                x: Tokens.s(8)
                width: parent.width - x
                wrapMode: Text.Wrap
                verticalAlignment: Text.AlignTop
                // A line with word times is styled text, for the colour of
                // its sung part, and is so from the start, so that nothing
                // is laid out anew as it becomes the line. The words are a
                // stranger's: `inked` spells out every < and &, so no tag
                // of theirs is ever read.
                textFormat: row.byWord ? Text.StyledText : Text.PlainText
                // (a break in the singing, and the blank between two verses)
                text: row.byWord ? root.inked(row.modelData.text, row.lit) : row.modelData.text || (Lyrics.synced === "none" ? " " : "· · ·")
                color: row.sungNow ? Colours.displayBright : Lyrics.following ? Colours.displayLabel : Colours.displayText
                fades: root.live
                font.pixelSize: Tokens.font.small
            }
        }

        Coast {
            id: coast

            target: list
            // (a wheel's notch still goes to the view: it is only noted)
            mouseWheel: w => {
                root.hold();
                return false;
            }
            onOwnsChanged: if (owns === 1)
                root.hold()
            onVyChanged: if (vy !== 0)
                root.hold()
        }
    }

    Txt {
        objectName: "lyricNote"
        anchors.centerIn: parent
        width: parent.width - Tokens.s(8)
        visible: Lyrics.state !== "ready"
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: Lyrics.state === "loading" ? "Reading lyrics…" : Players.active ? "No lyrics from source" : "No lyrics"
        label: true
        color: Colours.displayLabel
        font.pixelSize: Tokens.font.tiny
    }
}
