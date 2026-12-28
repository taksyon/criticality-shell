// modules/assistant/PastList.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The past conversations in the left column of the assistant's desk
// (SideColumn): a search line, and under it those of the tab on show (the
// code tabs share theirs), newest first under the day each was had on. A
// press takes one back onto the tab, as in the list the history key brings
// up. From the search line the arrows go down the list, Enter takes the
// row, Escape empties the line and then goes back to the box.
Item {
    id: past

    required property PaneState pane
    readonly property alias line: line
    // the least of it there is any use in: the line, a day and a
    // conversation
    readonly property real least: line.height + Tokens.s(4 + 26 + 28)
    readonly property var talk: past.pane.talk
    // (a tab at work keeps its own conversation)
    readonly property bool shut: past.talk.busy
    // {head} for a day, {i, title, at, ...} for one of its conversations
    // (`i`: its place in the history)
    readonly property var rows: past.sorted(past.talk.history, line.text)
    property int current: -1

    function dayOf(at: real): string {
        const d = new Date(at), now = new Date();
        const days = Math.round((new Date(now.getFullYear(), now.getMonth(), now.getDate()) - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 86400000);
        if (days <= 0)
            return "TODAY";
        if (days === 1)
            return "YESTERDAY";
        return Qt.formatDateTime(d, days < 7 ? "dddd" : d.getFullYear() === now.getFullYear() ? "d MMMM" : "d MMMM yyyy");
    }
    // those with every word looked for in their name, title or folder
    function sorted(list: var, looked: string): var {
        // (read again as the window comes back into view: a day may have
        // gone by)
        past.pane.inView;
        const words = looked.toLowerCase().split(/\s+/).filter(w => w !== "");
        const out = [];
        let day = "";
        for (let i = 0; i < list.length; i++) {
            const a = list[i];
            const hay = (Assistant.rowTitle(a) + " " + (a.dir ?? "")).toLowerCase();
            if (!words.every(w => hay.includes(w)))
                continue;
            const d = dayOf(a.at);
            if (d !== day)
                out.push({
                    head: day = d
                });
            out.push({
                i: i,
                title: Assistant.rowTitle(a),
                at: a.at,
                outside: !!a.outside,
                where: (a.outside ? past.pane.whereHad(a.where) : past.talk.tools ? Assistant.channel(a.tab || "code").title : "") + (past.talk.tools && a.dir ? " · " + Assistant.tilde(a.dir) : "")
            });
        }
        return out;
    }
    function step(by: int): void {
        for (let i = current + by; i >= 0 && i < rows.length; i += by)
            if (!rows[i].head) {
                current = i;
                // (the first one with its day in sight)
                view.positionViewAtIndex(i === 1 ? 0 : i, ListView.Contain);
                return;
            }
    }
    function take(row: var): void {
        if (!row || row.head)
            return;
        if (shut) {
            Sounds.play("lockout");
            return;
        }
        Sounds.play("tick");
        past.talk.resume(row.i);
        past.pane.sheet = "";
        past.pane.view.stick = true;
        past.pane.engage();
    }
    onRowsChanged: current = -1

    SetField {
        id: line

        objectName: "pastSearch"
        width: parent.width
        height: Tokens.s(28)
        scratch: true
        hint: "Search"
        leftPadding: Tokens.s(28)
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Down || event.key === Qt.Key_Up)
                past.step(event.key === Qt.Key_Down ? 1 : -1);
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                past.take(past.rows[past.current] ?? (text !== "" ? past.rows[1] : null));
            else if (event.key === Qt.Key_Escape && text !== "")
                clear();
            else if (event.key === Qt.Key_Escape)
                past.pane.engage();
            else
                return;
            event.accepted = true;
        }

        Icon {
            x: Tokens.s(8)
            anchors.verticalCenter: parent.verticalCenter
            text: "search"
            size: 14
            color: Colours.displayLabel
        }
    }

    ListView {
        id: view

        objectName: "pastView"
        y: line.height + Tokens.s(4)
        width: parent.width
        height: Math.max(0, parent.height - y)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: -1
        reuseItems: true
        opacity: past.shut ? 0.5 : 1
        model: past.rows

        delegate: Item {
            id: row

            required property var modelData
            required property int index
            readonly property bool head: !!modelData.head

            objectName: head ? "pastDay" : "pastRow"
            width: view.width
            height: head ? Tokens.s(26) : Tokens.s(28)

            DeskHead {
                visible: row.head
                width: parent.width
                anchors.bottom: parent.bottom
                text: row.modelData.head ?? ""
            }
            Rectangle {
                visible: !row.head && (area.containsMouse || past.current === row.index)
                anchors.fill: parent
                color: Colours.alpha(Colours.peach, 0.08)
                border.width: past.current === row.index ? 1 : 0
                border.color: Colours.alpha(Colours.peach, 0.6)
            }
            Txt {
                visible: !row.head
                x: Tokens.s(9)
                width: Math.max(0, tail.x - x - Tokens.s(8))
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                maximumLineCount: 1
                text: row.modelData.title ?? ""
                color: area.containsMouse ? Colours.bright : Colours.text
                font.pixelSize: Tokens.font.small
            }
            MouseArea {
                id: area

                anchors.fill: parent
                enabled: !row.head
                hoverEnabled: true
                cursorShape: past.shut ? Qt.ForbiddenCursor : Qt.PointingHandCursor
                onClicked: past.take(row.modelData)
                onContainsMouseChanged: {
                    if (containsMouse)
                        tip.row = row;
                    else if (tip.row === row)
                        tip.row = null;
                }
            }
            // when, or (the pointer on it) its bin; one Claude Code keeps
            // says so by its glyph
            Item {
                id: tail

                readonly property bool warm: area.containsMouse || dropArea.containsMouse

                visible: !row.head
                anchors.right: parent.right
                anchors.rightMargin: Tokens.s(8)
                width: warm ? drop.width : when.width
                height: parent.height

                Txt {
                    id: when

                    visible: !tail.warm
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.head ? "" : Qt.formatDateTime(new Date(row.modelData.at), "hh:mm")
                    color: row.modelData.outside ? Colours.coolant : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Icon {
                    id: drop

                    objectName: "pastDrop"
                    visible: tail.warm
                    anchors.verticalCenter: parent.verticalCenter
                    text: "delete"
                    size: 14
                    color: dropArea.containsMouse ? Colours.accent : Colours.label

                    MouseArea {
                        id: dropArea

                        anchors.fill: parent
                        anchors.margins: -Tokens.s(6)
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Sounds.play("dismiss");
                            past.talk.forget(row.modelData.i);
                            past.pane.engage();
                        }
                    }
                }
            }
        }

        Coast {
            target: view
        }
    }
    // The title whole, where it was had and when (one tip for all of them).
    // It lies over the rows under it, so it comes up only for a pointer that
    // rests on one, not for one on its way down the list.
    SetTip {
        id: tip

        objectName: "pastTip"

        property Item row: null
        readonly property var its: row?.modelData ?? null

        parent: row ?? past
        want: row !== null
        after: 1400
        onRowChanged: again()
        text: !its || its.head ? "" : its.title + "\n" + Qt.formatDateTime(new Date(its.at), "d MMMM hh:mm") + (its.where !== "" ? " · " + its.where : "") + (past.shut ? "\nThis tab is at work: it can be taken back once it is done" : "")
    }
    Txt {
        visible: past.rows.length === 0
        anchors.horizontalCenter: parent.horizontalCenter
        y: view.y + Tokens.s(14)
        text: line.text !== "" ? "NONE LIKE THAT" : "NONE PUT AWAY YET"
        label: true
        color: Colours.engraving
        font.pixelSize: Tokens.font.tiny
    }
}
