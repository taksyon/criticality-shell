// modules/editor/HoverStack.qml
pragma ComponentBehavior: Bound

import QtQuick
import Criticality
import qs.config

// The hover cards over the hover card: the pointer resting on a word in a
// card's code (HoverDoc) brings one that says what that is, and a word on
// that one another, a few deep. What there is to say is CodeAssist's to
// find (hoverWithin): a word it is not sure of brings no card.
//
// A card stays while the pointer is on it, on one that lies over it, or
// still at the word it is for. Off it, back on a card further down, those
// over that go; off them all, they all do. Escape takes the topmost
// (back()), and the others then stay till the pointer moves; a card scrolled
// takes those over it. The first card
// (`base`) is the pane's to show and put away.
Item {
    id: stack

    required property HoverCard base
    // the buffer's, while a card is up
    property CodeAssist assist: null
    // the editor's inks, for the code
    property var ink: ({})
    // the most a card takes, as the first one's
    property real maxWidth: Tokens.t(600)
    property real maxHeight: Tokens.t(360)

    // the cards, lowest first: {text, markdown, source, waits, about, lang,
    // folder, at: where the word it is for stands (here)}
    property var cards: []
    readonly property int depth: cards.length
    readonly property int most: 4
    // the pointer is on one of them, or lies still where one was
    readonly property bool hovered: level() > 0 || held
    // the word asked about, and no more said of it than `cards` has
    property var asked: null
    property int ticket: 0
    // Escape took a card from under the pointer, at `hushed`: till it moves
    // the cards left stay, wherever it now lies, and the word it lies on is
    // not asked about
    property bool held: false
    property point hushed: Qt.point(-1, -1)

    signal followed(string link)

    // the card `n` up (0: the first)
    function cardAt(n: int): HoverCard {
        return n === 0 ? base : (rows.itemAt(n - 1) as Loader)?.item as HoverCard;
    }
    // how far up the card is that the pointer is on, -1 for none
    function level(): int {
        for (let n = depth; n > 0; n--) {
            if (cardAt(n)?.hovered)
                return n;
        }
        return base.visible && base.hovered ? 0 : -1;
    }
    function pointer(n: int): point {
        const c = cardAt(n);
        return c.mapToItem(stack, c.pointer.x, c.pointer.y);
    }
    // the pointer, on card `n`, is still about at the word
    function near(n: int, at: rect): bool {
        const p = pointer(n);
        return Math.abs(p.y - at.y - at.height / 2) <= at.height && p.x >= at.x - Tokens.t(40) && p.x <= at.x + at.width + Tokens.t(40);
    }
    // the cards the pointer keeps up
    function kept(): int {
        if (held)
            return depth;
        const n = level();
        return n < 0 ? 0 : n < depth && near(n, cards[n].at) ? n + 1 : n;
    }
    // the pointer moved, or a card came or went under it
    function follow(): void {
        if (asked) {
            const n = level();
            // (gone from the word before the answer: it is for nobody)
            if (n < asked.level || n === asked.level && !near(n, asked.at))
                forget();
        }
        if (depth === 0 || kept() >= depth)
            away.stop();
        else if (!away.running)
            away.start();
    }
    function forget(): void {
        drop();
        assist?.cancelWithin();
    }
    // no more comes of what was asked: a card that is up with a part of it
    // has all it gets, and says no more that it waits
    function drop(): void {
        const n = asked ? asked.level : -1;
        asked = null;
        if (n >= 0 && cards[n]?.waits)
            cards = cards.map((c, i) => i === n ? Object.assign({}, c, {
                    waits: ""
                }) : c);
    }
    // no more than `n` cards
    function cut(n: int): void {
        if (asked && asked.level >= n)
            forget();
        if (depth > n)
            cards = cards.slice(0, n);
    }
    function clear(): void {
        asked = null;
        held = false;
        away.stop();
        if (depth > 0)
            cards = [];
    }
    // the topmost card away
    function back(): void {
        const n = level();
        if (n >= 0) {
            hushed = pointer(n);
            held = true;
        }
        cut(depth - 1);
        follow();
    }
    // the pointer rests on a word of card `n`
    function rested(n: int, word: var, item: Item, at: rect): void {
        if (n >= most || !assist || held || level() !== n)
            return;
        const card = cardAt(n), place = item.mapToItem(stack, at);
        // (its card is up already)
        const up = asked?.level === n ? asked : cards[n];
        if (up && up.at.x === place.x && up.at.y === place.y)
            return;
        ticket++;
        drop();
        asked = {
            level: n,
            at: place,
            lang: card.lang,
            folder: card.folder
        };
        assist.hoverWithin(ticket, Object.assign({
            about: card.about
        }, word));
    }

    onHoveredChanged: follow()

    // (over cards and text alike, and in nobody's way)
    HoverHandler {
        enabled: stack.held
        onPointChanged: {
            const p = point.position;
            if (hovered && (Math.abs(p.x - stack.hushed.x) >= 2 || Math.abs(p.y - stack.hushed.y) >= 2))
                stack.held = false;
        }
    }
    Connections {
        target: stack.assist

        function onHoveredWithin(ticket: int, answer: var): void {
            if (ticket !== stack.ticket || !stack.asked)
                return;
            const a = stack.asked;
            if (answer.text !== "")
                stack.cards = stack.cards.slice(0, a.level).concat([Object.assign({}, a, answer, {
                        folder: answer.about.path ? answer.about.path.slice(0, answer.about.path.lastIndexOf("/")) || "/" : a.folder
                    })]);
            // (else more is to come)
            if (answer.waits === "")
                stack.asked = null;
            stack.follow();
        }
    }
    Connections {
        target: stack.base

        function onRested(word: var, item: Item, at: rect): void {
            stack.rested(0, word, item, at);
        }
        function onPointerChanged(): void {
            stack.follow();
        }
        function onHoveredChanged(): void {
            stack.follow();
        }
        function onScrolledChanged(): void {
            stack.cut(0);
        }
    }
    // (as long as the first card is given to go: time to cross to a card)
    Timer {
        id: away

        interval: 500
        onTriggered: stack.cut(stack.kept())
    }

    Repeater {
        id: rows

        model: stack.most

        Loader {
            id: row

            required property int index
            readonly property var said: stack.cards[index] ?? null
            readonly property rect at: said?.at ?? Qt.rect(0, 0, 0, 0)
            // the room over the word and under it, as for the first card
            // (EditorPane.placeHover)
            readonly property real over: at.y - Tokens.t(4)
            readonly property real under: stack.height - at.y - at.height - Tokens.t(4)
            readonly property bool above: height <= over || over >= under

            active: said !== null
            x: Math.max(0, Math.min(stack.width - width, at.x - Tokens.t(16)))
            y: above ? Math.max(0, over - height) : Math.max(0, Math.min(stack.height - height, at.y + at.height + Tokens.t(4)))

            sourceComponent: HoverCard {
                objectName: "hoverOver"
                width: implicitWidth
                height: implicitHeight
                ink: stack.ink
                maxWidth: stack.maxWidth
                maxHeight: Math.max(Tokens.t(60), Math.min(stack.maxHeight, Math.max(row.over, row.under)))
                text: row.said?.text ?? ""
                markdown: row.said?.markdown ?? false
                source: row.said?.source ?? ""
                waits: row.said?.waits ?? ""
                about: row.said?.about ?? ({})
                lang: row.said?.lang ?? ""
                folder: row.said?.folder ?? ""
                onFollowed: link => stack.followed(link)
                onRested: (word, item, at) => stack.rested(row.index + 1, word, item, at)
                onPointerChanged: stack.follow()
                onHoveredChanged: stack.follow()
                onScrolledChanged: stack.cut(row.index + 1)
            }
        }
    }
}
