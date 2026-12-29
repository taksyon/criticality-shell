// modules/assistant/TalkView.qml
pragma ComponentBehavior: Bound

import QtQuick
import Qt.labs.qmlmodels
import Quickshell
import qs.config
import qs.services
import qs.components

// The assistant's conversation: a ListView over the tab's transcript, one
// row a message or a tool's call (TalkRow), the end mark under them
// (TalkEnd). It holds on to the end as a reply grows, and goes to where
// its tab was last read when its pane is shown: the same words at the top
// of the plate and of the window, however wide each is (`held`).
ListView {
    id: view

    required property PaneState pane
    // the box it stands in, and the hold on its column (Conversation)
    required property Item box
    required property ReflowHold hold
    readonly property alias coast: talkCoast

    // At the end, and kept there as rows come in and the reply grows. Only
    // you let go of it (`leaving`, or a key that says so): the rows moving
    // under the view do not.
    property bool stick: true
    // the way the mouse wheel was last turned, until the view rests: -1 up
    property int wheelWay: 0
    property bool moving_: false
    // The place it is held at, or null: where the tab was last being read
    // (`spot`), as its pane was shown or was handed the conversation. The
    // same words stay at the top of the view as its rows are laid out (at
    // another width than they were read at), as a reply grows under them
    // and as the window is resized, until the view is moved by hand.
    property var held: null
    // Where this view was last noted to be read (`note`), its tab named in
    // it: null at the end. Assistant.readings has the tab's, which is that
    // of whichever pane was moved last.
    property var last: null
    // held there, but the end comes first: there is not that much under it
    property bool short: false
    // the rows just changed (another tab, the pane shown): the view
    // puts itself at their start as it takes them, after its count
    // has said so, so nothing is judged until it has, and only then
    // does it go to the end or back where it was read
    property bool settling: false

    // The conversation reads as a column of text: room either side
    // of it (assistant.margin), and no wider than a measure
    // (assistant.measure) however wide the plate or the window is,
    // in the middle of what there is.
    readonly property real gutter: Tokens.s(Math.max(0, Config.assistant.margin))
    // (the far side keeps clear of the mark that says how far down
    // the conversation the view is, whatever the margin)
    readonly property real far: Math.max(gutter, Tokens.s(8))
    // (the width the column is laid out in: the view's, held
    // while the window is resized)
    readonly property real room: view.hold.laidWidth - gutter - far
    readonly property real most: Config.assistant.measure > 0 ? Tokens.s(Config.assistant.measure) : view.hold.laidWidth
    readonly property real columnWidth: Math.max(Tokens.s(120), Math.min(room, most))
    readonly property real columnX: gutter + Math.round((room - columnWidth) / 2)
    // device pixels to a logical one (1.6 at a scale of 1.6)
    readonly property real dpr: QsWindow.window?.devicePixelRatio ?? 1

    // How tall each row is reckoned to be, from what is in it: how much
    // comes before each, and in all. The view's own height is a guess from
    // the few rows it has made, another at each step of a scroll, so a mark
    // drawn by it grew and shrank as it went; this stays as it is until a
    // row comes or goes. (The width in steps: not again at every pixel of a
    // resize.)
    readonly property int wide: Math.ceil(columnWidth / Tokens.s(80))
    readonly property var reckoned: {
        const before = [0];
        if (rows === null)
            return before;
        // (a reply is reckoned again once it is written)
        view.pane.talk.busy;
        const pane = view.pane, of = pane.stretches.of;
        const across = wide * Tokens.s(80);
        const lines = (words, px) => Math.max(1, Math.ceil(words * px * 0.52 / across));
        for (let i = 0; i < count; i++) {
            const r = rows.get(i);
            const line = pane.messagePx * 1.4, small = pane.commandPx * 1.4;
            let tall = Tokens.s(12);
            if (r?.role === undefined) {
                tall = 0;
            } else if (r.role === "tool") {
                const start = pane.focusing ? (of[i] ?? -1) : -1;
                if (start >= 0 && start !== i && pane.opened[pane.stretchKey(start)] !== true)
                    tall = 0;
                else
                    tall += start === i ? line * 1.5 : (r.why !== "" ? line : 0) + small * Math.min(2, lines(r.body.length, pane.commandPx));
            } else if (r.role === "note") {
                tall += small * Math.min(4, lines(r.body.length, pane.summaryPx));
            } else {
                // (its heading, then its words, a line more for each break)
                tall += line + line * (lines(r.body.length, pane.messagePx) + r.body.split("\n").length - 1);
            }
            before.push(before[i] + tall);
        }
        return before;
    }
    // The mark that says how far down the conversation the view is, as
    // shares of the box: how long it is, and where it begins. At the very
    // top and at the very end whatever the rows were reckoned at.
    readonly property real markLong: Math.max(0.03, Math.min(0.9, height / Math.max(1, reckoned[reckoned.length - 1])))
    readonly property real markAt: {
        contentHeight;
        const over = reachedAt(contentY + 0.5, false), under = reckoned[reckoned.length - 1] - reachedAt(contentY + height - 0.5, true);
        return over + under > 0 ? (1 - markLong) * over / (over + under) : 0;
    }
    // how much is reckoned to be over a height of the content
    function reachedAt(y: real, foot: bool): real {
        const i = indexAt(1, y);
        if (i < 0 || i + 1 >= reckoned.length)
            return foot ? reckoned[reckoned.length - 1] : 0;
        const it = itemAtIndex(i);
        const share = it && it.height > 0 ? Math.max(0, Math.min(1, (y - it.y) / it.height)) : 0;
        return reckoned[i] + (reckoned[i + 1] - reckoned[i]) * share;
    }

    // The row at the top of the view and where in its words that is
    // (TalkRow `spotAt`): what `held` and Assistant.readings hold. null
    // with no row there.
    function spot(): var {
        const i = indexAt(1, contentY + 0.5);
        const it = i >= 0 ? itemAtIndex(i) : null;
        return it ? {
            tab: view.pane.tab,
            row: i,
            origin: view.pane.talk.origin,
            key: it.callKey,
            spot: it.spotAt(contentY - it.y)
        } : null;
    }
    // Whether the rows on show are the tab's, and in their places. (Asked,
    // not bound: as the tab changes, `talk` and the rows follow in no set
    // order.)
    function ready(): bool {
        const talk = view.pane.talk;
        return !settling && view.pane.shown && count > 0 && talk.key === view.pane.tab && model === talk.log;
    }
    // where this is read, told to the service: the next pane to show the
    // tab (the window for the plate, this one again) opens there
    function note(): void {
        if (ready())
            Assistant.readings[view.pane.tab] = last = held ?? (stick ? null : spot());
    }

    // Go where the tab was last read, and stay there: called as the pane
    // shows or turns to another tab, before its rows are there or after.
    // (A tab's own key then goes to its end.)
    function back(): void {
        goTo(Assistant.readings[view.pane.tab] ?? null);
    }
    function goTo(place: var): void {
        if (!place || place.tab !== view.pane.tab) {
            held = null;
            stick = true;
            Qt.callLater(follow);
            return;
        }
        // (not at the end: it must not follow the rows down as they are
        // made)
        stick = false;
        held = place;
        keepPlace();
    }
    // moved by hand (a scroll, a key, a row opened): held no more
    function letGo(): void {
        if (held === null)
            return;
        held = null;
        short = false;
        judge();
    }
    // The index of the row it is held at, or -1 when that row is gone (the
    // conversation begun afresh). Its index only falls, as old rows are let
    // go of (first where that many fewer put it: rows read from a
    // transcript can be of the same moment, which is all their key has);
    // folded into its stretch, the stretch's own row stands for it.
    function heldRow(): int {
        const l = view.pane.talk.log;
        const same = i => {
            const r = l.get(i);
            return view.pane.talk.key + ":" + (r.ref !== "" ? r.ref : String(r.at)) === held.key;
        };
        const fell = held.row - (view.pane.talk.origin - held.origin);
        if (fell >= 0 && fell < l.count && same(fell))
            return fell;
        let i = Math.min(held.row, l.count - 1);
        while (i >= 0 && !same(i))
            i--;
        return i;
    }
    // Put the view where it is held. Laid out now, so that it is there
    // before the first frame; and again after anything that moves the rows
    // (their words are laid out in steps).
    function keepPlace(): void {
        if (held === null || moving_ || !ready())
            return;
        const i = held.tab === view.pane.tab ? heldRow() : -1;
        if (i < 0) {
            held = null;
            stick = true;
            toEnd();
            return;
        }
        moving_ = true;
        const at = standsFor(i), folded = at !== i;
        if (!itemAtIndex(at))
            positionViewAtIndex(at, ListView.Beginning);
        // (Until it stays: how far down there is to go is a guess while the
        // rows under it are not made, and going there makes them.)
        for (let go = 0; go < 4; go++) {
            const it = itemAtIndex(at);
            if (!it)
                break;
            const want = it.y + (folded ? 0 : it.heightOf(held.spot));
            const over = originY + contentHeight;
            short = want > over - view.box.height + 1;
            const y = Math.max(originY, Math.min(want, over - height));
            if (Math.abs(contentY - y) <= 0.5)
                break;
            contentY = y;
            forceLayout();
        }
        moving_ = false;
    }

    // Bring a row to the top, or as near to it as the end lets it. (Twice:
    // where the end is is a guess until the rows down there are made, which
    // the first makes.)
    function bring(row: int): void {
        moving_ = true;
        positionViewAtIndex(row, ListView.Beginning);
        forceLayout();
        positionViewAtIndex(row, ListView.Beginning);
        moving_ = false;
        settleStick();
    }
    // Most of a view up (-1) or down (1): the page keys.
    function page(way: int): void {
        nudge(way * height * 0.8);
    }
    // Up (less than 0) or down by so much, by hand (Markdown: a selection
    // dragged past the edge).
    function nudge(by: real): void {
        letGo();
        const over = originY + Math.max(0, contentHeight - height);
        const y = Math.max(originY, Math.min(over, contentY + by));
        moving_ = true;
        contentY = y;
        moving_ = false;
        settleStick();
    }

    function toEnd(): void {
        // (laying out the end changes the height that called it)
        if (moving_)
            return;
        moving_ = true;
        positionViewAtEnd();
        moving_ = false;
        if (count > 0 && adrift())
            Qt.callLater(follow);
    }

    // The row a row is seen as: itself, or the heading of the stretch it is
    // folded into.
    function standsFor(i: int): int {
        const of = view.pane.focusing ? (view.pane.stretches.of[i] ?? -1) : -1;
        return of >= 0 && of !== i && view.pane.opened[view.pane.stretchKey(of)] !== true ? of : i;
    }
    // Whether every row the view has made is folded away, of no height (a
    // stretch of calls that filled it, folded; its last call gone to, which
    // makes the rows from there). A ListView reckons the rows it has not
    // made by those it has: it takes them all to be of none then, says that
    // there is nothing over it, and stays there with the end mark alone at
    // its top, not to be scrolled off, until a row with a height comes in
    // (a reply, a minute later).
    function adrift(): bool {
        return contentHeight <= (footerItem?.height ?? 0) + 1;
    }
    // Back from there: to the heading of what was on show (the last row's
    // at the end), which makes it and the rows over it. Not in the change
    // that did it (`follow`, called later): the view is laying out then.
    function recover(): void {
        if (moving_ || !ready())
            return;
        let i = stick ? count - 1 : -1;
        for (const it of stick ? [] : contentItem.children) {
            if (it.pooled === false && it.index > i)
                i = it.index;
        }
        const row = i < 0 ? -1 : standsFor(i);
        if (row === i)
            return;
        moving_ = true;
        // (The place of a row not made is reckoned too, so all are where
        // the view stands: sent to where it is it lets go of its rows and
        // makes none. A pixel off first, it goes.)
        contentY -= 1;
        positionViewAtIndex(row, ListView.Beginning);
        forceLayout();
        moving_ = false;
        settleStick();
    }

    // Whether the view is at the end, judged against the whole
    // box and not the view: the view gives up the end key's lane
    // while the key shows, and judged against itself, a view a
    // lane short stays short of its end, so the key and its lane
    // would keep each other open.
    function atEnd(): bool {
        return contentY - originY >= contentHeight - view.box.height - Tokens.s(8);
    }

    // (with no rows there is nothing read: the place and the hold on the
    // end are those of the rows that were. Held, it is moved by its rows
    // being laid out, not by you)
    function judge(): void {
        if (moving_ || !ready() || held !== null)
            return;
        // (The view moves its own top as a row comes in or changes height,
        // and that is told as a scroll is. Taken for one, it let go of the
        // end at the very message it was to follow.)
        if (stick && !leaving()) {
            Qt.callLater(follow);
            return;
        }
        settleStick();
    }
    // held on to the end from here if this is it, and not if it is not
    function settleStick(): void {
        if (!ready() || held !== null)
            return;
        stick = atEnd();
        note();
    }
    // Whether you are moving the view away from the end now: fingers on the
    // pad or a coast after them going up, the wheel turned up, or a finger
    // on the screen. (Going down is no leaving: the rows that come in
    // meanwhile move the end on, not you.)
    function leaving(): bool {
        if (talkCoast.active === view) {
            if (talkCoast.vy !== 0)
                return talkCoast.vy < 0;
            const s = talkCoast.samples;
            if (s.length > 0)
                return s[s.length - 1].y < 0;
        }
        return moving && wheelWay <= 0;
    }
    // at the end by a key, or a message sent: held no more
    onStickChanged: if (stick) {
        held = null;
        short = false;
        note();
    }
    onMovementStarted: letGo()
    onMovementEnded: {
        wheelWay = 0;
        Qt.callLater(follow);
    }
    Connections {
        target: talkCoast

        // (fingers on the pad: they move the view themselves)
        function onSamplesChanged(): void {
            if (talkCoast.samples.length > 0)
                view.letGo();
            else
                Qt.callLater(view.follow);
        }
        // (a coast come to rest)
        function onVyChanged(): void {
            if (talkCoast.vy === 0)
                Qt.callLater(view.follow);
        }
    }

    objectName: "talkView"
    // The view coasts by fractions of a pixel (Coast), and text
    // drawn natively is set to whole device pixels: moved by a
    // fraction it shimmers against the rest of the plate as it
    // goes. The view takes the fraction back by where it stands in
    // its box (the plate's own place in its window counted: it can
    // be off the grid too), so the words are always on the pixel
    // grid wherever it is. Read again at each step of a scroll.
    y: {
        const top = view.box.mapToItem(null, 0, 0).y - contentY;
        return Math.round(top * dpr) / dpr - top;
    }
    width: parent.width
    visible: view.pane.listed === ""
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    // Only the rows in sight (and a little either side) are made,
    // and a row scrolled away is given to the next one that comes
    // in: a conversation of 300 rows makes a dozen or so, and a
    // change of the plate's width lays out those again, not all.
    reuseItems: true
    currentIndex: -1
    keyNavigationEnabled: false
    highlightFollowsCurrentItem: false
    // (a journal being caught up with brings its rows all at once, and
    // so does what was said elsewhere: they are made once it is, not
    // laid out again at each)
    // A pane not shown (each screen's shut plate, the window
    // closed) makes no rows: they would be made and laid out again
    // at every flush of a reply no one sees. They are made as it
    // shows, at the end.
    readonly property var rows: view.pane.talk.replaying || view.pane.talk.filling || !view.pane.shown ? null : view.pane.talk.log
    // (the model is given here and not bound, so the view knows it
    // is settling before it takes them: it says its new count
    // before it says it has a new model)
    function take(): void {
        if (model === rows)
            return;
        // (scrolled up as rows are filled in at the end: back to the very
        // words once they are)
        if (view.pane.talk.filling && !stick && held === null && ready())
            held = spot();
        settling = true;
        // (rows held for reuse are let go first: one made for a row
        // of another conversation, given a row of the same number
        // in this one, kept the words of the row it was made for)
        reuseItems = false;
        Assistant.timed("putting a conversation up", () => model = rows);
        reuseItems = true;
        // (a new model makes its first row current, and the current
        // row is kept made wherever the view is)
        currentIndex = -1;
        Qt.callLater(settled);
    }
    onRowsChanged: take()
    function settled(): void {
        settling = false;
        // (its rows are made and laid out here, at the place it is
        // to be at)
        Assistant.timed("putting a conversation up", () => {
            if (held !== null)
                keepPlace();
            else if (stick)
                toEnd();
            note();
        });
    }
    onCountChanged: {
        if (settling)
            return;
        follow();
    }
    onContentYChanged: judge()
    // (judged again as what is read grows or shrinks under a view
    // that stays: a row folded back can bring the end to it.) The
    // end is followed once the change is over, not in it: the
    // height the view gives the rows it has not made is a guess
    // that changes as it moves, and a move away from the end
    // changes it before the move itself is told.
    onContentHeightChanged: {
        if (held !== null || stick || adrift())
            Qt.callLater(follow);
        else
            judge();
    }
    // (not while you scroll up from the end: a slow scroll goes a pixel or
    // two at a time, and each would be taken back as the reply grows)
    function follow(): void {
        if (held !== null)
            keepPlace();
        else if (count > 0 && adrift())
            recover();
        else if (stick && leaving())
            judge();
        else if (stick)
            toEnd();
    }
    // (held, after the change: the end key's lane, which is of the height,
    // goes by where it is held)
    onHeightChanged: {
        if (held !== null || adrift())
            Qt.callLater(follow);
        else
            follow();
    }
    // Laid out at another width (the window made wider, a column of the desk
    // folded): the words at the top stay there. They are read as they were
    // last noted, before the rows are laid out again, and noted here: the
    // other pane, open on the same tab, may have been scrolled since.
    onColumnWidthChanged: {
        if (held === null && !stick && ready() && last?.tab === view.pane.tab)
            held = last;
        if (held !== null)
            Qt.callLater(follow);
    }
    // (the rows' parent goes by the name the column of rows had,
    // which the rig finds them by)
    Component.onCompleted: {
        contentItem.objectName = "talkColumn";
        take();
    }

    // (a kind of row a choice, each with rows of its own to reuse: a tool's
    // row given to a reply makes the reply's words from nothing)
    delegate: DelegateChooser {
        role: "role"

        DelegateChoice {
            roleValue: "claude"

            TalkRow {
                pane: view.pane
                view: view
            }
        }
        DelegateChoice {
            roleValue: "tool"

            TalkRow {
                pane: view.pane
                view: view
            }
        }
        DelegateChoice {
            TalkRow {
                pane: view.pane
                view: view
            }
        }
    }

    footer: TalkEnd {
        pane: view.pane
        view: view
    }

    Coast {
        id: talkCoast

        target: view
        // (only looked at: the view does the scrolling)
        mouseWheel: w => {
            view.wheelWay = w.angleDelta.y > 0 ? -1 : w.angleDelta.y < 0 ? 1 : 0;
            return false;
        }
    }
}
