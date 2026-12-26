// modules/settings/SoundMapRow.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// A row of the Your sounds page (SoundMapEditor): a key to hear the sound,
// its name, the file it plays, a key to look for a file on disk and one
// back to the usual file. The name and the file are boxes to click, which
// then take typing and have a list to pick from; what is picked is asked
// about under them, with what it will do, before anything changes. In a
// narrow window the file goes under the name.
Item {
    id: root

    required property string name
    // the SoundMapEditor it is in
    required property var page
    property bool tight: false

    readonly property string said: page.state(name)
    readonly property string file: page.playing(name)
    readonly property bool yours: page.fileOf(name) !== ""
    readonly property bool asked: page.asking?.name === name
    readonly property string typing: page.editing?.name === name ? page.editing.what : ""

    readonly property real pad: Tokens.t(10)
    readonly property real gap: Tokens.t(6)
    readonly property real line: Tokens.t(26)

    objectName: "sound-" + name
    height: boxes.height + pad + (asked ? question.height + pad : 0)

    // a box to click: the words as a field has them
    component Box: Rectangle {
        id: box

        property string text: ""
        property string hint: ""
        property color ink: Colours.displayText
        property bool open: true
        // where it is cut short: a path keeps its end
        property int cut: Text.ElideRight
        signal clicked

        height: root.line
        color: Colours.display
        border.width: 1
        border.color: over.containsMouse && open ? Colours.edgeStrong : Colours.displayEdge

        Txt {
            x: Tokens.t(8)
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x * 2
            text: box.text || box.hint
            elide: box.cut
            color: box.text ? box.ink : Colours.displayLabel
            font.family: Tokens.font.mono
            font.pixelSize: Tokens.font.small
            font.italic: !box.text
        }
        MouseArea {
            id: over

            anchors.fill: parent
            hoverEnabled: true
            enabled: box.open
            cursorShape: enabled ? Qt.IBeamCursor : Qt.ArrowCursor
            onClicked: box.clicked()
        }
    }
    // the same box typed in, with the names there are under it
    component Typed: SetCombo {
        id: combo

        required property string what
        property string starts: ""
        property bool done: false

        readonly property bool inFront: Window.active
        onInFrontChanged: if (inFront)
            Qt.callLater(combo.finish)
        // (left for something else in the window, not with the window)
        function finish(): void {
            if (!done && !activeFocus && !popup.visible && inFront) {
                done = true;
                root.page.stopEditing();
            }
        }

        free: true
        value: starts
        onPicked: v => {
            done = true;
            // (this box goes with the asking)
            Qt.callLater(root.page.ask, root.name, what, v);
        }
        // (taken as it is: back to the box it was)
        onAccepted: if (!done)
            Qt.callLater(root.page.stopEditing)
        Keys.onEscapePressed: {
            done = true;
            root.page.stopEditing();
        }
        onActiveFocusChanged: if (!activeFocus)
            Qt.callLater(combo.finish)
        Component.onCompleted: {
            // (the line in it, not the box, which hands the keys on only as
            // it gets them)
            contentItem.forceActiveFocus();
            contentItem.selectAll();
        }
    }

    // yours, or one that can't be read: a mark down the left
    Rectangle {
        width: Tokens.t(3)
        height: parent.height - 1
        visible: root.yours || root.said === "DIRECTORY"
        color: root.said === "CAN'T READ" ? Colours.hazard : root.yours ? Colours.coolant : Colours.uranium
    }
    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Colours.edge
    }

    Item {
        id: boxes

        // (clear of the scroll bar, which lies over the rows)
        x: root.pad
        y: Math.round(root.pad / 2)
        width: parent.width - x - Tokens.t(16)
        height: root.tight ? root.line * 2 + root.gap : root.line

        readonly property real keyLeft: play.width + root.gap
        readonly property real tools: Tokens.t(30) * 2 + root.gap * 2
        readonly property real tagRoom: root.tight ? 0 : Tokens.t(84) + root.gap
        readonly property real nameRoom: root.tight ? width - keyLeft : Math.round((width - keyLeft) * 0.34)
        readonly property real fileLeft: root.tight ? keyLeft : keyLeft + nameRoom + root.gap
        readonly property real fileTop: root.tight ? root.line + root.gap : 0
        readonly property real fileRoom: width - fileLeft - tools - tagRoom

        SetButton {
            id: play

            objectName: "soundPlay"
            width: Tokens.t(30)
            glyph: "play_arrow"
            tip: "Hear it"
            Accessible.name: "PLAY"
            onClicked: Sounds.audition(root.name)
        }
        Box {
            objectName: "soundKey"
            visible: root.typing !== "key"
            x: boxes.keyLeft
            width: boxes.nameRoom
            text: root.name
            ink: Colours.bright
            // (no file, nothing to give to another)
            open: root.file !== "" && !root.page.locked
            onClicked: root.page.edit(root.name, "key")
        }
        Loader {
            active: root.typing === "key"
            x: boxes.keyLeft
            width: boxes.nameRoom

            sourceComponent: Typed {
                objectName: "soundKeyField"
                width: boxes.nameRoom
                what: "key"
                starts: root.name
                options: root.page.names
            }
        }
        Box {
            objectName: "soundFile"
            visible: root.typing !== "file"
            x: boxes.fileLeft
            y: boxes.fileTop
            width: boxes.fileRoom
            text: root.file
            hint: "none: a shared sound plays"
            cut: Text.ElideMiddle
            ink: root.said === "CAN'T READ" ? Colours.displayHazard : root.yours ? Colours.displayCoolant : Colours.displayText
            open: !root.page.locked
            onClicked: root.page.edit(root.name, "file")
        }
        Loader {
            active: root.typing === "file"
            x: boxes.fileLeft
            y: boxes.fileTop
            width: boxes.fileRoom

            sourceComponent: Typed {
                objectName: "soundFileField"
                width: boxes.fileRoom
                what: "file"
                starts: root.file
                options: root.page.bundled.map(n => n + ".wav")
            }
        }
        SetButton {
            id: look

            objectName: "soundBrowse"
            x: boxes.fileLeft + boxes.fileRoom + root.gap
            y: boxes.fileTop
            width: Tokens.t(30)
            glyph: "folder_open"
            tip: "Look for a file on disk"
            Accessible.name: "BROWSE"
            enabled: !root.page.locked
            onClicked: root.page.browse(root.name)
        }
        SetButton {
            objectName: "soundDefault"
            x: look.x + look.width + root.gap
            y: boxes.fileTop
            width: Tokens.t(30)
            glyph: "restart_alt"
            tone: Colours.uranium
            tip: "Back to its usual file"
            Accessible.name: "DEFAULT"
            enabled: root.yours && !root.page.locked
            onClicked: root.page.ask(root.name, "file", "")
        }
        Txt {
            visible: !root.tight
            anchors.right: parent.right
            height: root.line
            text: root.said
            label: true
            font.pixelSize: Tokens.font.tiny
            font.letterSpacing: 1
            color: root.said === "YOUR FILE" ? Colours.coolant : root.said === "CAN'T READ" ? Colours.hazard : root.said === "BUNDLED" ? Colours.engraving : Colours.uranium
        }
    }

    // ---- ARE YOU SURE? ------------------------------------------------------
    Loader {
        id: question

        active: root.asked
        visible: active
        x: root.pad
        y: boxes.y + boxes.height + Math.round(root.pad / 2)
        width: boxes.width

        sourceComponent: Rectangle {
            readonly property string fault: root.page.fault(root.page.asking)

            objectName: "soundSure"
            width: question.width
            height: words.height + Tokens.t(9) * 2
            color: Colours.alpha(Colours.hazard, 0.08)
            border.width: 1
            border.color: Colours.alpha(Colours.hazard, 0.6)

            Column {
                id: words

                x: Tokens.t(12)
                y: Tokens.t(9)
                width: parent.width - x * 2
                spacing: Tokens.t(7)

                Txt {
                    text: parent.parent.fault ? "THAT CAN'T BE" : "ARE YOU SURE?"
                    label: true
                    color: Colours.hazard
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    objectName: "soundSays"
                    width: parent.width
                    text: parent.parent.fault || root.page.consequence(root.page.asking)
                    wrapMode: Text.Wrap
                    color: Colours.text
                    font.pixelSize: Tokens.font.small
                }
                Row {
                    spacing: Tokens.t(8)

                    SetButton {
                        objectName: "soundDo"
                        visible: !words.parent.fault
                        text: "CHANGE IT"
                        glyph: "check"
                        tone: Colours.hazard
                        onClicked: root.page.doIt()
                    }
                    SetButton {
                        objectName: "soundLeave"
                        text: "LEAVE IT"
                        glyph: "close"
                        tone: Colours.label
                        onClicked: root.page.asking = null
                    }
                }
            }
        }
    }
}
