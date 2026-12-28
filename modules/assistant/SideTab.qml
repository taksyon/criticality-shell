// modules/assistant/SideTab.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// One open tab in the left column of the assistant's desk (SideColumn): its
// lamp, its name, what it is doing, and under them its folder in the
// folder's own colour and how its conversation began. With the pointer on it, a code tab has the keys its row of the
// tabs list has: a name of your own, its folder, and the bin.
Item {
    id: tab

    required property PaneState pane
    // the tab (Assistant's Channel)
    required property var its
    // one line only (a low window)
    property bool short: false

    readonly property bool on: tab.pane.tab === tab.its.key
    readonly property bool naming: tab.pane.namingTab === tab.its.key
    readonly property bool warm: hover.hovered && !naming
    readonly property color lamp: tab.its.ask !== null ? Colours.accent : tab.its.busy || tab.its.lingering ? Colours.hazard : tab.its.unseen ? Colours.peach : Colours.surface2
    readonly property string began: {
        tab.its.log.count;
        return tab.pane.firstWords(tab.its);
    }

    objectName: "sideTab"
    height: tab.short ? Tokens.s(28) : name.implicitHeight + note.implicitHeight + Tokens.s(16)

    Rectangle {
        anchors.fill: parent
        anchors.bottomMargin: 1
        visible: tab.on || hover.hovered
        color: Colours.alpha(Colours.peach, tab.on ? 0.14 : 0.07)
    }
    Rectangle {
        visible: tab.on
        width: Tokens.s(2)
        height: parent.height - 1
        color: Colours.peach
    }
    HoverHandler {
        id: hover
    }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            Sounds.play("tick");
            tab.pane.goToTab(tab.its.key);
        }
    }

    Pip {
        id: lampPip

        x: Tokens.s(9)
        anchors.verticalCenter: name.verticalCenter
        blink: tab.its.busy || tab.its.lingering
        color: tab.lamp
    }
    Txt {
        id: name

        objectName: "sideTabName"
        x: Tokens.s(24)
        y: tab.short ? (parent.height - height) / 2 : Tokens.s(6)
        width: Math.max(0, (tab.warm ? acts.x : doing.x) - x - Tokens.s(6))
        elide: Text.ElideRight
        text: tab.its.title
        color: tab.on ? Colours.bright : Colours.text
        font.pixelSize: Tokens.font.small
        opacity: tab.naming ? 0 : 1
    }
    Loader {
        z: 2
        x: name.x - Tokens.s(5)
        y: name.y - Tokens.s(3)
        width: parent.width - x - Tokens.s(4)
        height: name.implicitHeight + Tokens.s(6)
        active: tab.naming
        sourceComponent: NameField {
            from: tab.its.name
            typed: tab.pane.namingText
            // (made again with the column, the box may have the keyboard)
            takes: typed === null || !tab.pane.entry.focus
            onKept: text => tab.pane.namingText = text
            onNamed: said => {
                const pane = tab.pane, key = tab.its.key;
                pane.namingTab = "";
                pane.engage();
                pane.nameTab(key, said);
            }
            onGivenUp: {
                tab.pane.namingTab = "";
                tab.pane.engage();
            }
        }
    }
    Txt {
        id: doing

        visible: !tab.warm && !tab.naming
        anchors.right: parent.right
        anchors.rightMargin: Tokens.s(8) + (placeMark.visible ? placeMark.width + Tokens.s(6) : 0)
        anchors.verticalCenter: name.verticalCenter
        text: tab.its.ask !== null ? "ASKS LEAVE" : tab.its.busy ? "WORKING" : tab.its.lingering ? "AGENTS" : tab.its.unseen ? "NEW" : ""
        label: true
        color: Qt.lighter(tab.lamp, 1.1)
        font.pixelSize: Tokens.font.tiny
    }
    Row {
        id: acts

        visible: tab.warm
        anchors.right: parent.right
        anchors.rightMargin: Tokens.s(8)
        anchors.verticalCenter: name.verticalCenter
        spacing: Tokens.s(11)

        Repeater {
            model: !tab.its.tools ? [] : [
                {
                    glyph: "edit",
                    tip: "Name this tab (emptied: " + tab.its.ownName + " again)",
                    run: () => tab.pane.beginName(tab.its.key)
                },
                {
                    glyph: "folder_open",
                    tip: "Pick the folder " + tab.its.name + " works in",
                    run: () => tab.pane.pickFolder(tab.its.key)
                }
            ].concat(tab.its.key === "code" ? [] : [
                {
                    glyph: "delete",
                    tip: "Close this tab: its conversation goes to the past ones",
                    bin: true,
                    run: () => {
                        tab.pane.dropTab(tab.its.key);
                        tab.pane.engage();
                    }
                }
            ])

            Icon {
                id: act

                required property var modelData

                objectName: "sideTabAct"
                text: act.modelData.glyph
                size: 14
                color: !actArea.containsMouse ? Colours.label : act.modelData.bin ? Colours.accent : Colours.bright

                MouseArea {
                    id: actArea

                    anchors.fill: parent
                    anchors.margins: -Tokens.s(5)
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Sounds.play(act.modelData.bin ? "dismiss" : "tick");
                        act.modelData.run();
                    }
                }
                SetTip {
                    want: actArea.containsMouse
                    text: act.modelData.tip
                }
            }
        }
    }
    // where it works, by the folder's last name and in the folder's own
    // colour (two tabs in one folder are in one colour), then how it began,
    // or, in amber, that a tab in another folder has the same repository
    Txt {
        id: place

        objectName: "sideTabPlace"
        readonly property real room: Math.max(0, parent.width - x - Tokens.s(8))

        visible: !tab.short && tab.its.tools
        x: name.x
        y: name.y + name.height + Tokens.s(2)
        width: Math.min(implicitWidth, note.text !== "" ? room * 0.6 : room)
        elide: Text.ElideMiddle
        text: Assistant.tilde(tab.its.directory).replace(/^.*\/(?=[^\/]+$)/, "")
        color: Assistant.folderInk(tab.its)
        font.family: tab.pane.summaryFace
        font.pixelSize: tab.pane.summaryPx
    }
    // (one line: the colour alone, on a folder)
    Icon {
        id: placeMark

        objectName: "sideTabMark"
        visible: tab.short && tab.its.tools && !tab.warm && !tab.naming
        anchors.right: parent.right
        anchors.rightMargin: Tokens.s(8)
        anchors.verticalCenter: name.verticalCenter
        text: "folder"
        size: 13
        color: place.color
    }
    Txt {
        id: note

        visible: !tab.short
        x: place.visible ? place.x + place.width + Tokens.s(8) : name.x
        y: place.y
        width: Math.max(0, place.x + place.room - x)
        elide: Text.ElideRight
        maximumLineCount: 1
        text: tab.its.neighbours.length > 0 ? tab.pane.neighbourWords(tab.its) : tab.began !== "" ? tab.began : tab.its.tools ? "" : "only talk: no files, no commands"
        color: tab.its.neighbours.length > 0 ? Colours.hazard : Colours.engraving
        font.family: tab.pane.summaryFace
        font.pixelSize: tab.pane.summaryPx
    }
}
