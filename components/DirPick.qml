// components/DirPick.qml
pragma ComponentBehavior: Bound

import QtQuick
import Criticality
import qs.config
import qs.services

// A small file picker to put inside a panel: the folder on show named along
// the top with a key to go up, and under it what is in the folder, folders
// first, each with the file manager's icon (Glyph; the entries are the file
// manager's own DirModel). A click or `enter` goes into a folder (`went`: the
// host sets `path`) or takes a file (`picked`). `extras` are rows of the
// host's own at the head of the list ({label, icon}; `extra(index)` when one
// is taken), and ".." is a row there too, so the keys reach all of them:
// `step` and `enter`, from whoever has the keys. The row under the pointer is
// the one the keys go on from. For a window of its own with places, a
// preview and a name to save under, ask services/FilePicker instead.
Item {
    id: pick

    // the folder on show
    property string path: "/"
    property bool foldersOnly: false
    property bool showHidden: false
    property var extras: []
    property color lamp: Colours.peach
    // the row the keys are on, the extras and ".." counted first (-1: none)
    property int current: -1
    readonly property bool atRoot: pick.path === "/" || pick.path === ""
    // the rows before the folder's own
    readonly property int lead: pick.extras.length + (pick.atRoot ? 0 : 1)
    readonly property int rows: pick.lead + dir.count
    readonly property real rowH: Math.max(Tokens.s(34), Tokens.font.small + Tokens.s(18))
    // how tall it would be with every row in sight
    readonly property real fullHeight: line.height + Tokens.s(4) + Math.max(pick.rows, 1) * pick.rowH
    readonly property string status: dir.status
    readonly property alias view: list

    // a file taken, by its path
    signal picked(string path)
    // a folder to go to: the host sets `path` to it, or does not
    signal went(string path)
    signal extra(int index)

    function join(name: string): string {
        return (pick.atRoot ? "" : pick.path) + "/" + name;
    }
    function up(): void {
        if (!pick.atRoot)
            pick.went(pick.path.replace(/\/[^\/]*$/, "") || "/");
    }
    function take(index: int): void {
        if (index < 0 || index >= pick.rows)
            return;
        Sounds.play("tick");
        if (index < pick.extras.length) {
            pick.extra(index);
        } else if (index < pick.lead) {
            pick.up();
        } else {
            const it = dir.get(index - pick.lead);
            if (it.dir)
                pick.went(it.path);
            else
                pick.picked(it.path);
        }
    }
    function step(by: int): void {
        if (pick.rows === 0)
            return;
        pick.current = Math.max(0, Math.min(pick.rows - 1, pick.current + by));
        if (pick.current < pick.lead)
            list.positionViewAtBeginning();
        else
            list.positionViewAtIndex(pick.current - pick.lead, ListView.Contain);
    }
    function enter(): void {
        pick.take(pick.current);
    }

    // (another folder's rows: from the first of them again)
    onPathChanged: {
        list.positionViewAtBeginning();
        if (pick.current >= 0)
            pick.current = Math.min(pick.lead, Math.max(0, pick.rows - 1));
    }

    DirModel {
        id: dir

        path: pick.path
        showHidden: pick.showHidden
        foldersOnly: pick.foldersOnly
        foldersFirst: true
        sortBy: "name"
    }

    // one row: an extra, "..", or an entry of the folder
    component Line: Item {
        id: row

        required property int at
        property string label
        property string icon: ""
        property bool faint: false
        default property alias mark: slot.data

        objectName: "dirPickRow"
        width: list.width - Tokens.s(8)
        height: pick.rowH

        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 1
            anchors.bottomMargin: 1
            visible: rowArea.containsMouse || pick.current === row.at
            color: Colours.alpha(pick.lamp, 0.08)
            border.width: pick.current === row.at ? 1 : 0
            border.color: Colours.alpha(pick.lamp, 0.6)
        }
        Item {
            id: slot

            x: Tokens.s(8)
            width: Tokens.s(20)
            height: parent.height

            Icon {
                visible: row.icon !== ""
                anchors.centerIn: parent
                text: row.icon
                size: 16
                color: Colours.label
            }
        }
        Txt {
            x: Tokens.s(36)
            width: parent.width - x - Tokens.s(8)
            anchors.verticalCenter: parent.verticalCenter
            text: row.label
            elide: Text.ElideMiddle
            color: row.faint ? Colours.label : Colours.text
            font.pixelSize: Tokens.font.small
        }
        MouseArea {
            id: rowArea

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            // (the keys go on from the row the pointer is on: but only a
            // pointer that moves says so, not a list scrolled under it)
            onPositionChanged: if (pick.current >= 0)
                pick.current = row.at
            onClicked: pick.take(row.at)
        }
    }

    Item {
        id: line

        objectName: "dirPickPath"
        width: parent.width
        height: Math.max(Tokens.s(26), Tokens.font.tiny + Tokens.s(14))

        Key {
            id: upKey

            objectName: "dirPickUp"
            width: Tokens.s(30)
            height: parent.height
            cut: Tokens.s(4)
            icon: "arrow_upward"
            iconSize: 16
            tip: "The folder this one is in"
            enabled: !pick.atRoot
            opacity: enabled ? 1 : 0.4
            onClicked: pick.up()
        }
        Txt {
            x: upKey.width + Tokens.s(8)
            width: count.x - x - Tokens.s(8)
            anchors.verticalCenter: parent.verticalCenter
            text: Format.tilde(pick.path)
            // (a long path keeps its end)
            elide: Text.ElideLeft
            color: pick.lamp
            font.family: Tokens.font.mono
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            id: count

            anchors.right: parent.right
            anchors.rightMargin: Tokens.s(8)
            anchors.verticalCenter: parent.verticalCenter
            text: dir.status === "reading" ? "…" : dir.count === 1 ? "1 entry" : dir.count + " entries"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
    }

    ListView {
        id: list

        objectName: "dirPickList"
        y: line.height + Tokens.s(4)
        width: parent.width
        height: parent.height - y
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: dir
        headerPositioning: ListView.InlineHeader
        header: Column {
            width: list.width

            Repeater {
                model: pick.extras

                Line {
                    required property var modelData
                    required property int index

                    at: index
                    label: modelData.label ?? ""
                    icon: modelData.icon ?? ""
                }
            }
            Line {
                visible: !pick.atRoot
                height: visible ? pick.rowH : 0
                at: pick.extras.length
                label: ".."
                icon: "arrow_upward"
                faint: true
            }
        }
        delegate: Line {
            id: entry

            required property int index
            required property string name
            required property bool dir
            required property string suffix
            required property bool link
            required property bool broken
            required property bool special
            required property bool hidden

            at: pick.lead + index
            label: name.replace(/\n/g, "⏎")
            faint: hidden || broken

            Glyph {
                anchors.centerIn: parent
                isDir: entry.dir
                suffix: entry.suffix
                isLink: entry.link
                isBroken: entry.broken
                isSpecial: entry.special
                px: 18
            }
        }

        Coast {
            target: list
        }
    }

    Txt {
        anchors.horizontalCenter: list.horizontalCenter
        y: list.y + pick.lead * pick.rowH + Tokens.s(14)
        visible: dir.count === 0 && dir.status !== "reading"
        text: dir.status === "ready" ? (pick.foldersOnly ? "No folders in here" : "Nothing in here") : dir.error !== "" ? dir.error : "This folder can't be read"
        label: true
        color: Colours.engraving
        font.pixelSize: Tokens.font.small
    }
}
