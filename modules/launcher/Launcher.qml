pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.services
import qs.components

// Launch control: a plate driven up out of the bottom of the frame with a
// search line and the installed applications. Type to search; arrows, Tab
// or Ctrl+J/K pick; Enter launches; Escape (or a click elsewhere) puts it
// away. The apps launched most come first. Opened with the global shortcut
// criticality:launcher or `ipc call launcher toggle`.
Item {
    id: root

    required property real leftEdge
    required property real thickness

    property bool isOpen: false
    readonly property alias hitbox: clipper
    readonly property real gusset: Math.max(8, Config.border.rounding)
    readonly property real gap: 14
    readonly property real frameEdge: height - thickness
    readonly property real centreX: Math.round(leftEdge + (width - leftEdge - thickness) / 2)

    // 0 in the frame .. 1 out; driven by `drive`, never bound
    property real reveal: 0
    readonly property real bodyWidth: console_.width + gap * 2
    readonly property real bodyHeight: console_.height + gap * 2

    readonly property int rowHeight: 44
    readonly property int shown: Math.max(3, Config.launcher.shown)

    property var results: []

    function open(): void {
        if (!Config.launcher.enabled)
            return;
        search.text = "";
        refresh();
        isOpen = true;
        search.forceActiveFocus();
        strike.restart();
    }

    function close(): void {
        isOpen = false;
    }

    function toggle(): void {
        if (isOpen)
            close();
        else
            open();
    }

    function refresh(): void {
        results = Apps.query(search.text);
        list.currentIndex = results.length > 0 ? 0 : -1;
        list.positionViewAtBeginning();
    }

    function launch(index: int): void {
        const e = results[index];
        if (!e)
            return;
        close();
        Apps.launch(e);
    }

    function move(by: int): void {
        if (results.length === 0)
            return;
        list.currentIndex = Math.max(0, Math.min(results.length - 1, list.currentIndex + by));
    }

    // the catalogue changes when apps are installed
    Connections {
        target: Apps

        function onEntriesChanged(): void {
            if (root.isOpen)
                root.refresh();
        }
    }

    Drive {
        target: root
        open: root.isOpen
        stroke: Tokens.anim.launcherStroke
        kick: kick
        axis: "y"
        outward: -1
    }

    // the visible window of the drawer, just inside the bottom frame edge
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
            // its frame side stays on the frame edge; the rest rises out
            y: root.frameEdge - root.bodyHeight * root.reveal - clipper.y
            width: root.bodyWidth + root.gusset * 2
            height: root.bodyHeight

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the plate joins it
            Rectangle {
                y: root.bodyHeight - 0.25
                width: parent.width
                height: 1.5
                color: Colours.frame
            }

            MachinedPlate {
                edge: "bottom"
                along: root.bodyWidth
                out: root.bodyHeight
                gusset: root.gusset
                cutStart: 26
                cutEnd: 12
                notchAt: 0.78
                accent: Colours.accent
            }

            Item {
                id: console_

                x: root.gusset + root.gap
                y: root.gap
                width: 560
                height: header.height + field.height + listBox.height + footer.height + 30

                PowerOn {
                    id: strike

                    target: console_
                }

                // LAUNCH CONTROL ......................... 142 PROGRAMS
                Item {
                    id: header

                    width: parent.width
                    height: 20

                    Rectangle {
                        width: 3
                        height: parent.height
                        color: Colours.accent
                    }
                    Txt {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: "LAUNCH CONTROL"
                        color: Colours.text
                        font.pixelSize: Tokens.font.body
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Txt {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: Apps.entries.length + " PROGRAMS"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                // the command line
                Item {
                    id: field

                    y: header.height + 10
                    width: parent.width
                    height: 38

                    CutBox {
                        anchors.fill: parent
                        tl: 8
                        br: 8
                        color: Colours.frame
                        borderColor: search.activeFocus ? Colours.alpha(Colours.accent, 0.6) : Colours.edgeStrong
                    }

                    Txt {
                        id: prompt

                        x: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: ">"
                        color: Colours.accent
                        font.pixelSize: Tokens.font.large
                        font.weight: Font.Bold
                    }

                    TextInput {
                        id: search

                        anchors.left: prompt.right
                        anchors.leftMargin: 10
                        anchors.right: count.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        color: Colours.bright
                        selectionColor: Colours.alpha(Colours.accent, 0.4)
                        selectedTextColor: Colours.bright
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.large
                        clip: true
                        // a block cursor that blinks like a terminal's
                        cursorDelegate: Rectangle {
                            width: 9
                            color: Colours.accent
                            opacity: blink.on ? 0.85 : 0

                            Timer {
                                id: blink

                                property bool on: true

                                running: search.activeFocus
                                interval: 530
                                repeat: true
                                onRunningChanged: on = true
                                onTriggered: on = !on
                            }
                        }

                        onTextChanged: root.refresh()

                        Keys.onPressed: event => {
                            const ctrl = event.modifiers & Qt.ControlModifier;
                            if (event.key === Qt.Key_Escape)
                                root.close();
                            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                root.launch(list.currentIndex);
                            else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab || (ctrl && (event.key === Qt.Key_J || event.key === Qt.Key_N)))
                                root.move(1);
                            else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (ctrl && (event.key === Qt.Key_K || event.key === Qt.Key_P)))
                                root.move(-1);
                            else if (event.key === Qt.Key_PageDown)
                                root.move(root.shown);
                            else if (event.key === Qt.Key_PageUp)
                                root.move(-root.shown);
                            else
                                return;
                            event.accepted = true;
                        }

                        Txt {
                            visible: search.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: "ENTER PROGRAM DESIGNATION"
                            label: true
                            color: Colours.engraving
                        }
                    }

                    Txt {
                        id: count

                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: search.text.length === 0 ? "" : root.results.length === 0 ? "NO MATCH" : root.results.length + " FOUND"
                        label: true
                        color: root.results.length === 0 ? Colours.accent : Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                Item {
                    id: listBox

                    y: field.y + field.height + 10
                    width: parent.width
                    height: root.rowHeight * root.shown

                    ListView {
                        id: list

                        anchors.fill: parent
                        clip: true
                        model: root.results
                        boundsBehavior: Flickable.StopAtBounds
                        // keyboard moves keep the current row on screen
                        onCurrentIndexChanged: if (currentIndex >= 0)
                            positionViewAtIndex(currentIndex, ListView.Contain)

                        delegate: Row_ {}
                    }

                    // a rod at the right edge: how far down the list you are
                    Rectangle {
                        visible: list.contentHeight > list.height
                        x: parent.width - 2
                        y: list.visibleArea.yPosition * parent.height
                        width: 2
                        height: Math.max(12, list.visibleArea.heightRatio * parent.height)
                        color: Colours.alpha(Colours.accent, 0.6)
                    }

                    Txt {
                        anchors.centerIn: parent
                        visible: root.results.length === 0
                        text: "NO PROGRAM ON FILE"
                        label: true
                        color: Colours.engraving
                    }
                }

                Item {
                    id: footer

                    y: listBox.y + listBox.height + 10
                    width: parent.width
                    height: 14

                    Rectangle {
                        y: -5
                        width: parent.width
                        height: 1
                        color: Colours.edge
                    }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "↑↓ SELECT   ↵ LAUNCH   ESC ABORT"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    Txt {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "ROUTE " + (list.currentIndex + 1).toString().padStart(2, "0")
                        visible: list.currentIndex >= 0
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }
        }
    }

    component Row_: Item {
        id: row

        required property DesktopEntry modelData
        required property int index
        readonly property bool current: ListView.isCurrentItem
        readonly property string iconPath: Quickshell.iconPath(modelData?.icon ?? "", true)

        width: ListView.view.width
        height: root.rowHeight

        Rectangle {
            anchors.fill: parent
            anchors.rightMargin: 6
            color: row.current ? Colours.alpha(Colours.accent, 0.1) : "transparent"
            border.color: row.current ? Colours.alpha(Colours.accent, 0.45) : "transparent"
            border.width: 1
        }
        Rectangle {
            visible: row.current
            width: 2
            height: parent.height
            color: Colours.accent
        }

        Txt {
            id: number

            x: 12
            anchors.verticalCenter: parent.verticalCenter
            text: (row.index + 1).toString().padStart(2, "0")
            color: row.current ? Colours.accent : Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }

        Item {
            id: iconBox

            x: 38
            anchors.verticalCenter: parent.verticalCenter
            width: 28
            height: 28

            IconImage {
                anchors.fill: parent
                visible: row.iconPath.length > 0
                source: row.iconPath
                asynchronous: true
            }
            Icon {
                anchors.centerIn: parent
                visible: row.iconPath.length === 0
                text: "apps"
                size: 22
                color: Colours.label
            }
        }

        Column {
            anchors.left: iconBox.right
            anchors.leftMargin: 12
            anchors.right: tags.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Txt {
                width: parent.width
                text: row.modelData?.name ?? ""
                elide: Text.ElideRight
                color: row.current ? Colours.bright : Colours.text
            }
            Txt {
                width: parent.width
                visible: text.length > 0
                text: row.modelData?.genericName || row.modelData?.comment || ""
                elide: Text.ElideRight
                label: true
                font.pixelSize: Tokens.font.tiny
                color: row.current ? Colours.alpha(Colours.accent, 0.9) : Colours.engraving
            }
        }

        Row {
            id: tags

            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Txt {
                visible: row.modelData?.runInTerminal ?? false
                text: "TERM"
                label: true
                font.pixelSize: Tokens.font.tiny
                color: Colours.coolant
            }
            Txt {
                visible: row.current
                text: "EXEC ↵"
                label: true
                font.pixelSize: Tokens.font.tiny
                color: Colours.accent
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            // only a real move picks the row, so the pointer resting on
            // the list doesn't fight the arrow keys
            onPositionChanged: list.currentIndex = row.index
            onClicked: root.launch(row.index)
        }
    }
}
