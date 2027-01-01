// modules/handover/HandoverPlate.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The shift handover: what the shift before left, on a plate driven up out
// of the bottom frame, where the launcher comes out. A line each for the
// work orders that hang open, what is left on the checklist and the alarms
// since the login before (services/Handover.qml says them); a press on a
// line, or its number, leads to its place (the shift log, the checklist's
// plate, the annunciator) and puts the plate away. Any other key, DISMISS
// or a click elsewhere puts it away and leads nowhere.
//
// Under them, what is new in the shell (services/News.qml): the entries
// of NEWS.md since the build that ran before, or with nothing new the last
// few, each with its heading and the sentence or two on what changed, in
// a list a few entries tall that scrolls. TRY on an entry puts its lines
// to try (not shown here) on the checklist under its heading; ALL TO
// CHECKLIST (or the A key) does so for every entry listed. Put away, the
// plate has shown them: the next rebuild lists what comes after.
//
// The lock key in its header keeps it out (as a tool plate's does): a
// click elsewhere, a key or another plate then only takes the keyboard
// from it, and DISMISS, the lock again, its own shortcut or a fullscreen
// window put it away.
//
// It comes by itself once a login (handover.atLogin), after a rebuild
// with something new (handover.news), and whenever it is asked for: `ipc
// call handover open`. After a rebuild it leaves the keyboard alone until
// the pointer is on it (`engaged`). Its lines are read while it is out
// and follow what they say; put away, it reads nothing.
Item {
    id: root

    required property real leftEdge
    required property real thickness

    property bool isOpen: false
    // it has the keyboard: not when it came by itself under somebody's
    // typing, until the pointer comes to it
    property bool engaged: true
    // kept out: the lock key in the header
    property bool locked: false
    readonly property bool wantsKeyboard: isOpen && engaged
    readonly property alias hitbox: clipper
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    readonly property real frameEdge: height - thickness
    readonly property real centreX: Math.round(Math.max(width / 2, leftEdge + bodyWidth / 2 + gusset + 2))

    // 0 in the frame .. 1 out; driven by `Drive`, never bound
    property real reveal: 0
    readonly property real past: Math.max(0, reveal - 1) * bodyHeight
    // as wide as reads well at the text's size, and no wider than the
    // frame has room for
    readonly property real bodyWidth: Math.min(Tokens.s(400) + Tokens.t(220), width - leftEdge - thickness - gusset * 2 - Tokens.s(24))
    readonly property real bodyHeight: console_.height + gap * 2

    // what it says, while it is out (and on its way in)
    readonly property bool reading: isOpen || reveal > 0
    readonly property var lines: reading ? Handover.lines() : []
    readonly property var news: reading ? News.listed() : []
    readonly property bool newsFresh: News.fresh.length > 0
    // the list of what is new is as tall as its entries, up to a few of
    // them (`newsMost`; the rest scroll) and to what the frame has room
    // for over the rest of the plate
    // (the other parts by name: the whole less the list would follow the
    // list's own height)
    readonly property real newsRoom: Math.max(Tokens.s(80), height - thickness * 2 - Tokens.s(40) - gap * 2 - head.height - lineList.height - newsHead.height - foot.height - console_.spacing * 4)

    readonly property real newsMost: Tokens.s(80) + Tokens.t(180)

    onIsOpenChanged: Handover.out = isOpen

    // `quiet`: without the keyboard, until the pointer comes to it
    function open(quiet = false): void {
        engaged = !quiet;
        isOpen = true;
        Stacking.raise("handover");
        if (engaged)
            keys.forceActiveFocus();
    }

    // `force`: put away even when locked (DISMISS, its own shortcut or
    // IPC, a plate that comes out where it is, fullscreen)
    function close(force = false): void {
        if (!isOpen)
            return;
        if (locked && !force) {
            engaged = false;
            return;
        }
        locked = false;
        isOpen = false;
        // what was new has been shown
        News.acknowledge();
    }

    function engage(): void {
        if (!isOpen)
            return;
        engaged = true;
        keys.forceActiveFocus();
    }

    function tryAll(): void {
        if (News.tryAll() > 0)
            Sounds.play("tick");
    }

    function toggle(): void {
        if (isOpen)
            close(true);
        else
            open();
    }

    // to a line's place, the plate away first (its place may be a plate
    // that this one would lie over)
    function go(key: string): void {
        close();
        Handover.lead(key);
    }

    Drive {
        target: root
        sound: "handover"
        soundOut: Sounds.pick("launcher-out", "servo")
        soundIn: Sounds.pick("launcher-in", "drawer-in")
        open: root.isOpen
        stroke: Tokens.anim.launcherStroke
        kick: kick
        axis: "y"
        outward: -1
        onLanded: lock.hit()
        onReleased: lock.release()
    }

    Item {
        id: clipper

        x: root.centreX - root.bodyWidth / 2 - root.gusset - 1
        y: root.frameEdge + 1 - height
        width: root.bodyWidth + root.gusset * 2 + 2
        height: (root.bodyHeight + 2) * root.reveal
        clip: true
        visible: root.reveal > 0

        Item {
            id: drawer

            x: 1
            y: root.frameEdge - root.bodyHeight * root.reveal - clipper.y
            width: root.bodyWidth + root.gusset * 2
            height: root.bodyHeight + root.past

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the plate joins it (only
            // over an opaque frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                y: root.bodyHeight + root.past - 0.25
                width: parent.width
                height: 1.5
                color: Colours.frame
            }
            // and keeps the frame's own row the frame's colour while the
            // plate knocks at its end stop
            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                y: root.frameEdge - clipper.y - drawer.y - kick.y
                width: parent.width
                height: 1
                color: Colours.frame
            }

            MachinedPlate {
                id: slab

                edge: "bottom"
                along: root.bodyWidth
                out: root.bodyHeight + root.past
                gusset: root.gusset
                cutStart: Tokens.s(12)
                cutEnd: Tokens.s(26)
                notchAt: 0.22
                accent: Colours.coolant
            }

            // (a press on the plate is not a click elsewhere, and gives
            // it the keyboard, as the pointer on it does)
            MouseArea {
                anchors.fill: parent
                onPressed: root.engage()
            }
            HoverHandler {
                onHoveredChanged: if (hovered)
                    root.engage()
            }

            Column {
                id: console_

                x: root.gusset + root.gap
                y: root.gap
                width: root.bodyWidth - root.gap * 2
                spacing: Tokens.s(10)

                // SHIFT HANDOVER ............................ THU 31 DEC
                Item {
                    id: head

                    width: parent.width
                    height: Math.max(Tokens.s(26), title.implicitHeight)

                    Rectangle {
                        width: Tokens.s(3)
                        height: Tokens.s(20)
                        anchors.verticalCenter: parent.verticalCenter
                        color: Colours.coolant
                    }
                    Txt {
                        id: title

                        x: Tokens.s(12)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "SHIFT HANDOVER"
                        color: Colours.text
                        font.pixelSize: Tokens.font.body
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Txt {
                        objectName: "handoverCause"
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.rightMargin: lockKey.width + Tokens.s(10)
                        width: Math.max(0, parent.width - anchors.rightMargin - title.x - title.implicitWidth - Tokens.s(12))
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideRight
                        label: true
                        text: Handover.cause === "login" ? "Logged in " + Handover.stamp(Handover.began) : Handover.cause === "news" ? "After a rebuild" : "As it stands"
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    // the lock: a latching key that keeps the plate out
                    Key {
                        id: lockKey

                        objectName: "handoverLock"
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: Tokens.s(22)
                        height: Tokens.s(22)
                        cut: Tokens.s(4)
                        latch: true
                        lit: root.locked
                        icon: root.locked ? "lock" : "lock_open"
                        tip: root.locked ? "Let it go away again" : "Keep it out"
                        iconSize: 12
                        onClicked: {
                            root.locked = !root.locked;
                            root.engage();
                        }
                    }
                }

                // ---- the lines
                Column {
                    id: lineList

                    width: parent.width
                    spacing: Tokens.s(4)

                    Repeater {
                        model: root.lines.length

                        delegate: Item {
                            id: line

                            required property int index
                            readonly property var said: root.lines[index] ?? null
                            readonly property bool quiet: (said?.count ?? 0) === 0
                            readonly property color tone: quiet ? Colours.label : said.tone === "alarm" ? Colours.accent : said.tone === "warn" ? Colours.hazard : Colours.text
                            readonly property string key: said?.key ?? ""

                            objectName: "handoverLine"
                            width: parent.width
                            height: words.implicitHeight + Tokens.s(14)

                            CutBox {
                                anchors.fill: parent
                                tl: Tokens.s(6)
                                br: Tokens.s(6)
                                color: press.containsMouse ? Colours.alpha(Colours.coolant, 0.1) : Colours.frame
                                borderColor: press.containsMouse ? Colours.alpha(Colours.coolant, 0.6) : Colours.edge
                            }
                            // the number that leads there
                            Txt {
                                id: number

                                x: Tokens.s(10)
                                anchors.verticalCenter: parent.verticalCenter
                                text: String(line.index + 1)
                                label: true
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                            }
                            Icon {
                                id: glyph

                                x: number.x + number.implicitWidth + Tokens.s(8)
                                anchors.verticalCenter: parent.verticalCenter
                                text: line.said?.icon ?? ""
                                size: 20
                                color: line.quiet ? Colours.label : line.tone
                            }
                            Column {
                                id: words

                                x: glyph.x + glyph.width + Tokens.s(10)
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - x - arrow.width - Tokens.s(14)
                                spacing: Tokens.s(2)

                                Txt {
                                    objectName: "handoverLegend"
                                    width: parent.width
                                    label: true
                                    text: line.said?.legend ?? ""
                                    font.pixelSize: Tokens.font.tiny
                                    elide: Text.ElideRight
                                }
                                Txt {
                                    objectName: "handoverSays"
                                    width: parent.width
                                    text: line.said?.says ?? ""
                                    color: line.tone
                                    font.pixelSize: Tokens.font.body
                                    wrapMode: Text.Wrap
                                    verticalAlignment: Text.AlignTop
                                }
                                Txt {
                                    objectName: "handoverDetail"
                                    visible: text !== ""
                                    width: parent.width
                                    text: line.said?.detail ?? ""
                                    color: Colours.label
                                    font.pixelSize: Tokens.font.small
                                    elide: Text.ElideRight
                                    maximumLineCount: 2
                                    wrapMode: Text.Wrap
                                    verticalAlignment: Text.AlignTop
                                }
                            }
                            Icon {
                                id: arrow

                                anchors.right: parent.right
                                anchors.rightMargin: Tokens.s(6)
                                anchors.verticalCenter: parent.verticalCenter
                                text: "chevron_right"
                                size: 20
                                color: press.containsMouse ? Colours.coolant : Colours.engraving
                            }
                            MouseArea {
                                id: press

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play("tick");
                                    root.go(line.key);
                                }
                            }
                        }
                    }
                }

                // ---- what is new: NEW SINCE THE LAST BUILD ........ ALL TO CHECKLIST
                Item {
                    id: newsHead

                    visible: root.news.length > 0
                    width: parent.width
                    height: allKey.height

                    Rectangle {
                        width: Tokens.s(3)
                        height: Tokens.s(16)
                        anchors.verticalCenter: parent.verticalCenter
                        color: root.newsFresh ? Colours.uranium : Colours.engraving
                    }
                    Txt {
                        objectName: "handoverNewsTitle"
                        x: Tokens.s(12)
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, allKey.x - x - Tokens.s(8))
                        elide: Text.ElideRight
                        label: true
                        text: root.newsFresh ? "New since the last build · " + root.news.length : "Nothing new · the latest changes"
                        color: root.newsFresh ? Colours.uranium : Colours.label
                        font.pixelSize: Tokens.font.tiny
                    }
                    Key {
                        id: allKey

                        objectName: "handoverTryAll"
                        anchors.right: parent.right
                        height: Tokens.s(28)
                        text: "ALL TO CHECKLIST"
                        fontSize: Tokens.font.tiny
                        lamp: Colours.uranium
                        enabled: root.news.some(e => !News.onList(e))
                        onClicked: root.tryAll()
                    }
                }
                Flickable {
                    id: newsView

                    objectName: "handoverNews"
                    visible: root.news.length > 0
                    width: parent.width
                    height: Math.min(entries.height, root.newsMost, root.newsRoom)
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    contentHeight: entries.height

                    Column {
                        id: entries

                        width: newsView.width - Tokens.s(6)
                        spacing: Tokens.s(10)

                        Repeater {
                            model: root.news.length

                            delegate: Item {
                                id: entry

                                required property int index
                                readonly property var said: root.news[index] ?? null
                                readonly property bool listed: said !== null && News.onList(said)

                                objectName: "handoverEntry"
                                width: entries.width
                                height: told.implicitHeight

                                Column {
                                    id: told

                                    width: parent.width - tryKey.width - Tokens.s(10)
                                    spacing: Tokens.s(2)

                                    Txt {
                                        objectName: "handoverEntryTitle"
                                        width: parent.width
                                        text: entry.said?.title ?? ""
                                        color: Colours.text
                                        font.pixelSize: Tokens.font.body
                                        wrapMode: Text.Wrap
                                        verticalAlignment: Text.AlignTop
                                    }
                                    Txt {
                                        width: parent.width
                                        label: true
                                        text: entry.said?.date ?? ""
                                        color: Colours.engraving
                                        font.pixelSize: Tokens.font.tiny
                                    }
                                    // what changed (its lines to try
                                    // go to the checklist, by TRY)
                                    Txt {
                                        objectName: "handoverEntryAbout"
                                        visible: text !== ""
                                        width: parent.width
                                        text: entry.said?.about ?? ""
                                        color: Colours.label
                                        font.pixelSize: Tokens.font.small
                                        wrapMode: Text.Wrap
                                        verticalAlignment: Text.AlignTop
                                    }
                                }
                                Key {
                                    id: tryKey

                                    objectName: "handoverTry"
                                    anchors.right: parent.right
                                    width: Math.max(Tokens.s(64), implicitWidth)
                                    height: Tokens.s(28)
                                    text: entry.listed ? "ON LIST" : "TRY"
                                    fontSize: Tokens.font.tiny
                                    lamp: Colours.uranium
                                    latch: true
                                    lit: entry.listed
                                    enabled: !entry.listed
                                    tip: entry.listed ? "Its lines are on the checklist" : "Put its lines on the checklist, to try"
                                    onClicked: {
                                        if (entry.said && News.tryOut(entry.said.id) > 0)
                                            Sounds.play("tick");
                                    }
                                }
                            }
                        }
                    }

                    Coast {
                        target: newsView
                    }
                }

                // ---- what the keys do, and the key that puts it away
                Item {
                    id: foot

                    width: parent.width
                    height: dismissKey.height

                    Txt {
                        x: Tokens.s(12)
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, dismissKey.x - x - Tokens.s(8))
                        elide: Text.ElideRight
                        label: true
                        text: root.news.length > 0 ? "1 2 3 go there   A try all   other keys dismiss" : "1 2 3 go there   any other key dismisses"
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    Key {
                        id: dismissKey

                        objectName: "handoverDismiss"
                        anchors.right: parent.right
                        height: Tokens.s(30)
                        text: "DISMISS"
                        fontSize: Tokens.font.tiny
                        onClicked: root.close(true)
                    }
                }
            }

            RailLock {
                id: lock

                x: root.gusset
                width: root.bodyWidth
                height: drawer.height
                plate: slab
                tone: Colours.coolant
                fade: drawer
            }
        }
    }

    // has the keyboard while the plate is out: a line's number leads
    // there, A puts what is new on the checklist, and any other key that
    // types something, or Escape, Enter,
    // Backspace, Delete or Tab, puts the plate away. Not Shift or Super
    // alone, nor a volume or brightness key: those are not meant for it.
    Item {
        id: keys

        focus: root.isOpen && root.engaged

        Keys.onPressed: event => {
            if (!root.isOpen)
                return;
            const n = event.key - Qt.Key_1;
            if (n >= 0 && n < root.lines.length && !(event.modifiers & ~Qt.KeypadModifier)) {
                Sounds.play("tick");
                root.go(root.lines[n].key);
            } else if (event.key === Qt.Key_A && !event.modifiers && root.news.length > 0) {
                root.tryAll();
            } else if (event.text !== "" || [Qt.Key_Escape, Qt.Key_Return, Qt.Key_Enter, Qt.Key_Backspace, Qt.Key_Delete, Qt.Key_Tab].includes(event.key)) {
                root.close();
            } else {
                return;
            }
            event.accepted = true;
        }
    }
}
