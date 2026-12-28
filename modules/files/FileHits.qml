// modules/files/FileHits.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A pane's search inside files (Ctrl+Alt+F), over its listing: the
// pane's search field is the query, and the lines of the files here and
// under that hold it are listed under the file each is in, with the line's
// number and the match lit. A click on a line (or Enter on it) opens the
// file in the editor at that line, or with the desktop's program when the
// editor is off. The searching is TextSearch's (ripgrep): at most `limit`
// lines, stopped as the query changes, and while the pane, the window or
// this view is away; the window's closing takes it with it.
FocusScope {
    id: root

    property var pane: null
    property bool on: false
    readonly property alias engine: engine
    readonly property alias list: list

    readonly property var rows: {
        const r = [];
        for (const f of engine.results) {
            r.push({
                file: true,
                path: f.path,
                rel: f.rel,
                count: f.hits.length
            });
            for (const h of f.hits)
                r.push({
                    file: false,
                    path: f.path,
                    line: h.line,
                    text: h.text
                });
        }
        return r;
    }
    readonly property string status: engine.busy ? "SEARCHING" : engine.error !== "" ? engine.error : engine.query === "" ? "TYPE TO SEARCH INSIDE THE FILES HERE AND UNDER" : engine.hitCount === 0 ? "NO MATCHES" : engine.hitCount + (engine.truncated ? "+" : "") + (engine.hitCount === 1 ? " LINE IN " : " LINES IN ") + engine.results.length + (engine.results.length === 1 ? " FILE" : " FILES")

    // a line: the file there, in the editor at its line; a file's row: the
    // file at its first match
    function take(i: int): void {
        const r = rows[i];
        if (!r)
            return;
        list.currentIndex = i;
        const hit = r.file ? rows[i + 1] : r;
        if (Config.editor.enabled) {
            const s = hit ? engine.span(hit.text) : null;
            Procedures.show("");
            Procedures.open(r.path, hit ? hit.line - 1 : -1, s ? s[0] : 0);
            Sounds.play(Sounds.pick("open-file", "tick"));
        } else
            Files.open(r.path, true);
    }
    function focusList(): void {
        if (rows.length === 0)
            return;
        if (list.currentIndex < 0)
            list.currentIndex = 0;
        list.forceActiveFocus();
    }

    TextSearch {
        id: engine

        root: root.pane ? root.pane.path : ""
        query: root.on ? root.pane.search : ""
        limit: 500
        wide: 300
        // (never while unseen: the pane hidden in one-pane mode, the window
        // away, or the view put back)
        live: root.on && root.visible && !!root.Window.window && root.Window.window.visible
        onTook: list.currentIndex = -1
        onQueryChanged: typing.restart()
    }
    Timer {
        id: typing

        interval: 300
        onTriggered: engine.run()
    }
    onOnChanged: if (!on)
        engine.clear()

    Rectangle {
        anchors.fill: parent
        color: Colours.display
    }
    // what was found, in a strip over the lines
    Rectangle {
        id: head

        width: parent.width
        height: Tokens.t(26)
        color: Colours.alpha(Colours.uranium, 0.08)

        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Colours.alpha(Colours.uranium, 0.5)
        }
        Icon {
            id: headIcon

            x: Tokens.t(8)
            anchors.verticalCenter: parent.verticalCenter
            size: 14
            text: "manage_search"
            color: Colours.uranium
        }
        Txt {
            objectName: "fileHitsStatus"
            anchors.left: headIcon.right
            anchors.leftMargin: Tokens.t(6)
            anchors.right: parent.right
            anchors.rightMargin: Tokens.t(8)
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            label: true
            font.pixelSize: Tokens.font.tiny
            color: engine.error !== "" ? Colours.accent : engine.truncated ? Colours.hazard : Colours.uranium
            text: root.status
        }
    }

    ListView {
        id: list

        Coast {
            target: list
        }

        y: head.height
        width: parent.width
        height: parent.height - y
        clip: true
        model: root.rows
        currentIndex: -1
        boundsBehavior: Flickable.StopAtBounds
        highlightMoveDuration: 0
        T.ScrollBar.vertical: T.ScrollBar {
            width: Tokens.t(6)
            visible: size < 1
            contentItem: Rectangle {
                color: Colours.edgeStrong
            }
        }
        Keys.onPressed: event => {
            const k = event.key;
            if (k === Qt.Key_Down || k === Qt.Key_J)
                list.currentIndex = Math.min(root.rows.length - 1, list.currentIndex + 1);
            else if (k === Qt.Key_Up || k === Qt.Key_K) {
                if (list.currentIndex <= 0)
                    root.pane.startInside();
                else
                    list.currentIndex--;
            } else if (k === Qt.Key_Return || k === Qt.Key_Enter)
                root.take(list.currentIndex);
            else if (k === Qt.Key_Escape) {
                // the search ends; the window stays
                root.pane.endSearch();
                root.pane.focusView();
            } else
                return;
            event.accepted = true;
        }

        delegate: Item {
            id: row

            required property var modelData
            required property int index
            readonly property bool picked: ListView.isCurrentItem
            readonly property var span: modelData.file ? null : root.engine.span(modelData.text)

            width: list.width
            height: Tokens.t(modelData.file ? 28 : 24)

            Rectangle {
                anchors.fill: parent
                color: row.picked ? Colours.alpha(Colours.uranium, 0.16) : hit.containsMouse ? Colours.surface1 : "transparent"
            }
            Rectangle {
                visible: row.picked
                width: Tokens.t(2)
                height: parent.height
                color: Colours.uranium
            }

            // a file: where it is under here, and how many lines
            Icon {
                id: fileIcon

                visible: row.modelData.file
                x: Tokens.t(8)
                anchors.verticalCenter: parent.verticalCenter
                size: 14
                text: "description"
                color: Colours.displayLabel
            }
            Txt {
                visible: row.modelData.file
                anchors.left: fileIcon.right
                anchors.leftMargin: Tokens.t(6)
                anchors.right: badge.left
                anchors.rightMargin: Tokens.t(6)
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideMiddle
                font.weight: Font.Bold
                font.pixelSize: Tokens.font.small
                color: Colours.displayText
                text: row.modelData.rel ?? ""
            }
            Rectangle {
                id: badge

                visible: row.modelData.file
                anchors.right: parent.right
                anchors.rightMargin: Tokens.t(10)
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(height, countText.implicitWidth + Tokens.t(10))
                height: Tokens.t(16)
                radius: height / 2
                color: Colours.alpha(Colours.uranium, 0.2)

                Txt {
                    id: countText

                    anchors.centerIn: parent
                    font.pixelSize: Tokens.font.tiny
                    color: Colours.uranium
                    text: row.modelData.count ?? ""
                }
            }

            // a line: its number, then the text with the match lit; a match
            // far along the line is brought into view
            Row {
                readonly property string text: (row.modelData.text ?? "").replace(/\t/g, "    ")
                readonly property var at: row.span ? root.engine.span(text) : null
                readonly property int from: at && at[0] > 24 ? at[0] - 16 : 0

                visible: !row.modelData.file
                x: Tokens.t(14)
                width: parent.width - x - Tokens.t(8)
                height: parent.height
                clip: true

                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.t(48)
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.tiny
                    color: Colours.displayLabel
                    text: row.modelData.line ?? ""
                }
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.small
                    color: Colours.displayText
                    text: (parent.from > 0 ? "…" : "") + (parent.at ? parent.text.slice(parent.from, parent.at[0]) : parent.text.slice(parent.from)).replace(/^\s+/, "")
                }
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !!parent.at
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.small
                    font.weight: Font.Bold
                    color: Colours.bright
                    text: parent.at ? parent.text.slice(parent.at[0], parent.at[1]) : ""

                    Rectangle {
                        z: -1
                        anchors.fill: parent
                        color: Colours.alpha(Colours.uranium, 0.35)
                    }
                }
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !!parent.at
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.small
                    color: Colours.displayText
                    text: parent.at ? parent.text.slice(parent.at[1]) : ""
                }
            }

            MouseArea {
                id: hit

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.take(row.index)
            }
        }
    }
}
