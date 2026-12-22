// modules/shiftlog/ShiftLogPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// THE SHIFT LOG: the operator's logbook and the work orders
// (services/ShiftLog).
//   - The LOG on the left: a page a day, each note under the time it was
//     made. PREV and NEXT turn the page, TODAY goes back to now, CALENDAR
//     opens the shift calendar on the same day. Type on the line at the
//     foot and Enter to write; a note starting with a time ("06:40 …")
//     is stamped with it, which is how a missed note goes in late. Click a
//     note to change it (emptied, it goes); the cross takes it out.
//   - The WORK ORDERS on the right: to-dos hung as tag-out cards, the
//     most pressing first and, among equals, the newest. CLEAR TAG closes
//     one and stamps when; a cleared card can be hung again, or held to
//     scrap it for good.
// From the launcher, `:log fixed the dongle` writes a note on today's
// page and `:wo replace the fan` hangs a card (`:wo --urgent replace the
// fan` an urgent one).
//
// A card carries pictures (screenshots): PASTE SHOT puts the clipboard's on
// it, and the darkroom's TO ORDER key brings a shot here in hand, shown
// over the cards until a card's ATTACH SHOT, or a new order, takes it. A
// click on a picture opens it; its corner mark, held, takes it off.
//   crit-shell ipc call shiftlog toggle | open | close | today | show <day>
Item {
    id: win

    // Escape: for the window it is in to go
    signal dismissed

    readonly property date pageDate: ShiftLog.day(ShiftLog.page)
    readonly property bool onToday: ShiftLog.page === ShiftLog.key(Time.now)
    readonly property var notes: ShiftLog.entries(ShiftLog.page)
    readonly property var cards: {
        ShiftLog.orders;
        return ShiftLog.sortedOrders();
    }
    // the note being changed, by id
    property string editing: ""
    // the priority a new work order gets
    property string priority: "normal"

    function prioColour(p: string): color {
        return p === "urgent" ? Colours.accent : p === "high" ? Colours.hazard : p === "low" ? Colours.label : Colours.coolant;
    }
    function prioName(p: string): string {
        return ShiftLog.priorities.find(x => x.key === p)?.name ?? "ROUTINE";
    }
    function when(ms: real): string {
        return ms > 0 ? Qt.formatDateTime(new Date(ms), "dd MMM HH:mm").toUpperCase() : "—";
    }
    function turn(days: int): void {
        editing = "";
        ShiftLog.page = ShiftLog.shift(ShiftLog.page, days);
        Sounds.play("tab");
    }
    // a note, with a time of its own at the front if it has one
    function write(text: string): void {
        const m = /^([01]\d|2[0-3])[:.]([0-5]\d)\s+(.+)$/.exec(text.trim());
        if (m ? ShiftLog.add(m[3], ShiftLog.page, m[1] + ":" + m[2]) : ShiftLog.add(text, ShiftLog.page, ""))
            Sounds.play("key-down");
    }

    Component.onCompleted: entry.forceActiveFocus()

    Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: win.dismissed()

        // ---- header ------------------------------------------------------
        Item {
            id: header

            x: Tokens.t(20)
            y: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            // the keys sit beside the title when they fit, under it when
            // the window is narrow or the text large; the height follows
            readonly property bool stacked: titles.x + Math.max(titleTxt.implicitWidth, subTxt.implicitWidth) + Tokens.t(16) + nav.implicitWidth > width
            height: stacked ? titles.y + titles.implicitHeight + Tokens.t(8) + nav.implicitHeight : Math.max(Tokens.t(44), titles.implicitHeight, nav.implicitHeight)

            Rectangle {
                width: Tokens.t(4)
                height: parent.height
                color: Colours.hazard
            }
            Column {
                id: titles

                x: Tokens.t(14)
                y: header.stacked ? 0 : (header.height - implicitHeight) / 2
                width: header.stacked ? parent.width - x : nav.x - Tokens.t(16) - x
                spacing: Tokens.t(3)

                Txt {
                    id: titleTxt

                    text: "SHIFT LOG"
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    id: subTxt

                    width: parent.width
                    elide: Text.ElideRight
                    text: [Qt.formatDate(win.pageDate, "dddd d MMMM yyyy").toUpperCase(), win.notes.length + (win.notes.length === 1 ? " ENTRY" : " ENTRIES"), ShiftLog.openCount + " OPEN ORDERS"].join("  ·  ")
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }
            Row {
                id: nav

                x: header.stacked ? titles.x : parent.width - width
                y: header.stacked ? titles.y + titles.implicitHeight + Tokens.t(8) : (header.height - height) / 2
                spacing: Tokens.t(8)

                SetButton {
                    glyph: "chevron_left"
                    text: "PREV"
                    onClicked: win.turn(-1)
                }
                SetButton {
                    glyph: "today"
                    text: "TODAY"
                    enabled: !win.onToday
                    onClicked: {
                        win.editing = "";
                        ShiftLog.page = ShiftLog.key(Time.now);
                        Sounds.play("tab");
                    }
                }
                SetButton {
                    glyph: "chevron_right"
                    text: "NEXT"
                    onClicked: win.turn(1)
                }
                SetButton {
                    glyph: "calendar_month"
                    text: "CALENDAR"
                    visible: Config.calendar.enabled
                    tone: Colours.hazard
                    onClicked: ShellState.calendarRequested(false, ShiftLog.page)
                }
            }
        }

        // ---- the log -----------------------------------------------------
        Item {
            id: left

            x: Tokens.t(20)
            y: header.y + header.height + Tokens.t(16)
            width: Math.round((parent.width - Tokens.t(60)) * 0.58)
            height: parent.height - y - Tokens.t(20)

            Rectangle {
                width: parent.width
                height: parent.height - entry.height - Tokens.t(8)
                color: Colours.display
                border.color: Colours.displayEdge
                border.width: 1

                ListView {
                    id: list

                    Coast {
                        target: list
                    }

                    anchors.fill: parent
                    anchors.margins: 1
                    clip: true
                    model: win.notes
                    boundsBehavior: Flickable.StopAtBounds
                    T.ScrollBar.vertical: T.ScrollBar {
                        width: Tokens.t(6)
                        contentItem: Rectangle {
                            color: Colours.edgeStrong
                        }
                    }

                    delegate: Item {
                        id: note

                        required property var modelData
                        required property int index
                        readonly property bool changing: win.editing === modelData.id

                        width: ListView.view.width
                        height: Math.max(Tokens.t(34), body.implicitHeight + Tokens.t(16))

                        Rectangle {
                            anchors.fill: parent
                            color: note.changing ? Colours.surface0 : hit.containsMouse ? Colours.surface1 : "transparent"
                        }
                        // the ruled line of the page
                        Rectangle {
                            y: parent.height - 1
                            width: parent.width
                            height: 1
                            color: Colours.alpha(Colours.displayEdge, 0.6)
                        }
                        Txt {
                            id: at

                            x: Tokens.t(12)
                            y: Tokens.t(9)
                            text: note.modelData.at
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.small
                            color: Colours.hazard
                        }
                        Txt {
                            id: body

                            visible: !note.changing
                            x: Tokens.t(70)
                            y: Tokens.t(8)
                            width: parent.width - x - Tokens.t(44)
                            text: note.modelData.text
                            wrapMode: Text.Wrap
                            color: Colours.displayText
                            font.pixelSize: Tokens.font.body
                        }
                        MouseArea {
                            id: hit

                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !note.changing
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                win.editing = note.modelData.id;
                                Sounds.play("tick");
                            }
                        }
                        SetField {
                            id: change

                            visible: note.changing
                            x: Tokens.t(66)
                            y: Tokens.t(4)
                            width: parent.width - x - Tokens.t(44)
                            scratch: true
                            onVisibleChanged: if (visible) {
                                text = note.modelData.at + " " + note.modelData.text;
                                forceActiveFocus();
                                selectAll();
                            }
                            Keys.onEscapePressed: {
                                win.editing = "";
                                entry.forceActiveFocus();
                            }
                            onAccepted: {
                                const m = /^([01]\d|2[0-3])[:.]([0-5]\d)\s*(.*)$/.exec(text.trim());
                                ShiftLog.edit(ShiftLog.page, note.modelData.id, m ? m[3] : text, m ? m[1] + ":" + m[2] : "");
                                win.editing = "";
                                Sounds.play("key-up");
                                entry.forceActiveFocus();
                            }
                        }
                        // strike it out
                        Icon {
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.t(14)
                            y: Tokens.t(8)
                            text: "close"
                            size: 18
                            visible: hit.containsMouse || strike.containsMouse || note.changing
                            color: strike.containsMouse ? Colours.accent : Colours.label

                            MouseArea {
                                id: strike

                                anchors.fill: parent
                                anchors.margins: -Tokens.t(4)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    win.editing = "";
                                    ShiftLog.remove(ShiftLog.page, note.modelData.id);
                                    Sounds.play("dismiss");
                                }
                            }
                        }
                    }
                }

                Txt {
                    anchors.centerIn: parent
                    visible: win.notes.length === 0
                    text: win.onToday ? "NOTHING LOGGED THIS SHIFT" : "NOTHING LOGGED THIS DAY"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.small
                }
            }

            SetField {
                id: entry

                anchors.bottom: parent.bottom
                width: parent.width
                implicitHeight: Tokens.t(32)
                scratch: true
                hint: win.onToday ? "Log an entry, Enter to write it (06:40 … to stamp it earlier)" : "An entry for this day: 06:40 … stamps it with a time"
                onAccepted: {
                    win.write(text);
                    text = "";
                    list.positionViewAtEnd();
                }
            }
        }

        // ---- work orders -------------------------------------------------
        Item {
            id: right

            x: left.x + left.width + Tokens.t(20)
            y: left.y
            width: parent.width - x - Tokens.t(20)
            height: left.height

            Txt {
                id: woTitle

                text: "WORK ORDERS"
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: Tokens.font.tracking
            }
            SetField {
                id: order

                y: woTitle.height + Tokens.t(6)
                width: parent.width
                scratch: true
                hint: ShiftLog.offered !== "" ? "Hang a new order with the shot: its title, Enter" : "Hang a work order: its title, Enter"
                onAccepted: {
                    if (ShiftLog.offered !== "" ? ShiftLog.addOrderWithOffered(text, win.priority) : ShiftLog.addOrder(text, win.priority))
                        Sounds.play("lever-on");
                    text = "";
                }
            }
            // wraps onto a second line when the column is narrow
            Flow {
                id: prios

                y: order.y + order.height + Tokens.t(6)
                width: parent.width
                spacing: Tokens.t(6)

                Repeater {
                    model: ShiftLog.priorities

                    SetButton {
                        required property var modelData
                        text: modelData.name
                        tone: win.prioColour(modelData.key)
                        glyph: win.priority === modelData.key ? "radio_button_checked" : "radio_button_unchecked"
                        onClicked: {
                            win.priority = modelData.key;
                            Sounds.play("tick");
                        }
                    }
                }
            }

            // a picture in hand (the darkroom's TO ORDER), and why the last
            // one didn't get onto its card
            Column {
                id: shotBar

                y: prios.y + prios.height + Tokens.t(8)
                width: parent.width
                spacing: Tokens.t(6)

                Item {
                    visible: ShiftLog.offered !== ""
                    width: parent.width
                    height: Math.max(Tokens.t(60), handSays.implicitHeight + Tokens.t(16))

                    CutBox {
                        anchors.fill: parent
                        tl: Tokens.t(8)
                        br: Tokens.t(8)
                        color: Colours.base
                        borderColor: Colours.hazard
                    }
                    Image {
                        id: handPic

                        x: Tokens.t(8)
                        y: Tokens.t(8)
                        width: Tokens.t(72)
                        height: parent.height - Tokens.t(16)
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        cache: false
                        sourceSize.width: 288
                        sourceSize.height: 192
                        source: ShiftLog.offered !== "" ? "file://" + encodeURI(ShiftLog.shotPath(ShiftLog.offered)) : ""
                    }
                    Txt {
                        id: handSays

                        x: handPic.x + handPic.width + Tokens.t(10)
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x - discard.width - Tokens.t(20)
                        wrapMode: Text.Wrap
                        text: "SHOT IN HAND · ATTACH IT TO A CARD, OR HANG A NEW ORDER WITH IT"
                        label: true
                        color: Colours.hazard
                        font.pixelSize: Tokens.font.tiny
                    }
                    SetButton {
                        id: discard

                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.t(8)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "DISCARD"
                        glyph: "delete"
                        tone: Colours.accent
                        onClicked: {
                            ShiftLog.dropOffered();
                            Sounds.play("lever-off");
                        }
                    }
                }
                Txt {
                    visible: ShiftLog.shotError !== ""
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: "NO PICTURE ATTACHED · " + ShiftLog.shotError.toUpperCase()
                    label: true
                    color: Colours.accent
                    font.pixelSize: Tokens.font.tiny
                }
            }

            Flickable {
                id: rack

                Coast {
                    target: rack
                }

                y: shotBar.y + shotBar.height + (shotBar.height > 0 ? Tokens.t(8) : Tokens.t(2))
                width: parent.width
                height: parent.height - y
                clip: true
                contentHeight: cardsCol.height
                boundsBehavior: Flickable.StopAtBounds
                T.ScrollBar.vertical: T.ScrollBar {
                    width: Tokens.t(6)
                    contentItem: Rectangle {
                        color: Colours.edgeStrong
                    }
                }

                Column {
                    id: cardsCol

                    width: rack.width - Tokens.t(10)
                    spacing: Tokens.t(8)

                    Repeater {
                        model: win.cards

                        Card {}
                    }
                }
            }
            // in the list area, outside the Flickable: its content is empty
            Txt {
                x: (rack.width - width) / 2
                y: rack.y + Tokens.t(24)
                visible: win.cards.length === 0
                text: "NO WORK ORDERS"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.small
            }
        }
    }

    // A tag-out card: a tag with a punched eyelet at the left, a band in
    // its priority's colour, the title, and when it was hung and cleared.
    // A cleared card goes grey and has its band struck through.
    component Card: Item {
        id: card

        required property var modelData
        readonly property color tone: modelData.open ? win.prioColour(modelData.priority) : Colours.label

        width: parent?.width ?? 0
        height: Math.max(Tokens.t(76), cardBody.implicitHeight + Tokens.t(20), actions.height + Tokens.t(20))
        opacity: modelData.open ? 1 : 0.6

        CutBox {
            anchors.fill: parent
            tl: Tokens.t(10)
            br: Tokens.t(10)
            color: Colours.base
            borderColor: card.modelData.open ? card.tone : Colours.edge
        }
        // the band and the eyelet the tag hangs from
        Rectangle {
            x: 1
            y: 1
            width: Tokens.t(30)
            height: parent.height - 2
            color: Colours.alpha(card.tone, card.modelData.open ? 0.85 : 0.3)

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: Tokens.t(10)
                width: Tokens.t(12)
                height: width
                radius: width / 2
                color: Colours.crust
                border.color: Colours.edgeStrong
                border.width: 1
            }
            HazardStripes {
                visible: card.modelData.open && card.modelData.priority === "urgent"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Tokens.t(18)
            }
        }
        Column {
            id: cardBody

            x: Tokens.t(42)
            y: Tokens.t(10)
            width: parent.width - x - actions.width - Tokens.t(16)
            spacing: Tokens.t(4)

            Txt {
                text: (card.modelData.open ? "DANGER · DO NOT OPERATE · " : "CLEARED · ") + win.prioName(card.modelData.priority)
                label: true
                color: card.tone
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: Tokens.font.tracking
            }
            Txt {
                width: parent.width
                text: card.modelData.title
                wrapMode: Text.Wrap
                color: card.modelData.open ? Colours.bright : Colours.text
                font.pixelSize: Tokens.font.body
                font.strikeout: !card.modelData.open
            }
            Txt {
                text: "HUNG " + win.when(card.modelData.created) + (card.modelData.open ? "" : "   CLEARED " + win.when(card.modelData.closed))
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
            // its pictures: a click opens one, the corner mark held takes
            // it off (held, so a slip doesn't lose it)
            Flow {
                visible: (card.modelData.shots ?? []).length > 0
                width: parent.width
                topPadding: Tokens.t(2)
                spacing: Tokens.t(6)

                Repeater {
                    model: card.modelData.shots ?? []

                    Item {
                        id: shot

                        required property string modelData

                        width: Tokens.t(84)
                        height: Tokens.t(56)

                        Rectangle {
                            anchors.fill: parent
                            color: Colours.crust
                            border.width: 1
                            border.color: opener.containsMouse ? Colours.edgeStrong : Colours.edge
                        }
                        Image {
                            anchors.fill: parent
                            anchors.margins: 1
                            clip: true
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                            sourceSize.width: 336
                            sourceSize.height: 224
                            source: "file://" + encodeURI(ShiftLog.shotPath(shot.modelData))
                        }
                        MouseArea {
                            id: opener

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Quickshell.execDetached(["xdg-open", ShiftLog.shotPath(shot.modelData)])
                        }
                        Rectangle {
                            anchors.right: parent.right
                            anchors.top: parent.top
                            width: Tokens.t(20)
                            height: Tokens.t(20)
                            color: Colours.crust
                            border.width: 1
                            border.color: remover.pressed ? Colours.accent : Colours.edge

                            Icon {
                                anchors.centerIn: parent
                                text: "close"
                                size: 13
                                color: remover.pressed ? Colours.accent : Colours.label
                            }
                            MouseArea {
                                id: remover

                                anchors.fill: parent
                                pressAndHoldInterval: 600
                                onPressAndHold: {
                                    ShiftLog.removeShot(card.modelData.id, shot.modelData);
                                    Sounds.play("lever-off");
                                }
                            }
                        }
                    }
                }
            }
        }
        Column {
            id: actions

            anchors.right: parent.right
            anchors.rightMargin: Tokens.t(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.t(6)

            SetButton {
                id: tagKey

                // (the two keys one width)
                width: Math.max(implicitWidth, shotKey.visible ? shotKey.implicitWidth : 0)
                text: card.modelData.open ? "CLEAR TAG" : "HANG TAG"
                glyph: card.modelData.open ? "task_alt" : "label"
                tone: card.modelData.open ? Colours.coolant : Colours.hazard
                onClicked: {
                    ShiftLog.setOpen(card.modelData.id, !card.modelData.open);
                    Sounds.play(card.modelData.open ? "lever-off" : "lever-on");
                }
            }
            // the shot in hand onto this card, or else the clipboard's
            // picture
            SetButton {
                id: shotKey

                visible: card.modelData.open
                width: Math.max(implicitWidth, tagKey.implicitWidth)
                text: ShiftLog.offered !== "" ? "ATTACH SHOT" : "PASTE SHOT"
                glyph: ShiftLog.offered !== "" ? "add_photo_alternate" : "content_paste"
                tone: ShiftLog.offered !== "" ? Colours.hazard : Colours.label
                onClicked: {
                    if (ShiftLog.offered === "")
                        ShiftLog.pasteShot(card.modelData.id);
                    else if (ShiftLog.takeOffered(card.modelData.id))
                        Sounds.play("lever-on");
                }
            }
            // scrapping one is held, so a slip doesn't lose it
            HoldButton {
                visible: !card.modelData.open
                width: Tokens.t(110)
                height: Tokens.t(26)
                label: "SCRAP"
                icon: "delete"
                accent: Colours.accent
                holdMs: 700
                onActivated: ShiftLog.removeOrder(card.modelData.id)
            }
        }
    }
}
