// modules/settings/SoundMapEditor.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components
import qs.modules.tools

// The settings window's Sounds › Your sounds page: every sound the shell
// plays, by name (the files in assets/sounds, and the names only a folder
// of your own can hold: Sounds.optional), and for the one picked a
// file of your own to play in its place (Config.sounds.own), chosen from
// the sound files on disk or typed as a path. PLAY sounds what stands for
// it now; DEFAULT gives the file up. A choice goes through the window's
// store, so it can be undone like any other setting.
Item {
    id: root

    // the settings window's Store
    required property var store

    property var names: []
    property string current: names[0] ?? ""
    readonly property var mapped: store.value("sounds.own") ?? ({})
    readonly property int ownCount: Object.keys(mapped).filter(k => names.includes(k)).length

    function fileOf(name: string): string {
        const f = mapped[name];
        return typeof f === "string" ? f : "";
    }

    function setFile(name: string, path: string): void {
        const next = Object.assign({}, mapped);
        if (path.trim())
            next[name] = path.trim();
        else
            delete next[name];
        store.set("sounds.own", next);
    }

    // what a row says stands for the sound (`made` read so it is asked
    // again once the WAVs are made)
    function state(name: string): string {
        void Sounds.made;
        if (fileOf(name) && Sounds.unreadable.includes(name))
            return "CAN'T READ";
        if (fileOf(name))
            return Sounds.standing(name) === "own" ? "YOUR FILE" : "MAKING";
        if (Sounds.standing(name) === "directory")
            return "DIRECTORY";
        // (a shared sound plays in its place, or none)
        return Sounds.optional.includes(name) ? "NO FILE" : "BUNDLED";
    }

    Process {
        running: true
        command: ["sh", "-c", "cd \"$1\" && for f in *.wav; do echo \"${f%.wav}\"; done", "sh", Assets.dir + "/sounds"]
        stdout: StdioCollector {
            onStreamFinished: root.names = text.split("\n").filter(l => /^[a-z0-9][a-z0-9-]*$/.test(l)).concat(Sounds.optional).sort()
        }
    }

    Column {
        id: head

        x: Tokens.t(18)
        y: Tokens.t(14)
        width: parent.width - Tokens.t(36)
        spacing: Tokens.t(4)

        Txt {
            text: "SOUND BY SOUND  ·  " + root.ownCount + " OF " + root.names.length + " YOUR OWN"
            label: true
            color: Colours.coolant
            font.pixelSize: Tokens.font.small
        }
        Txt {
            width: parent.width
            text: "Pick a sound, then a file to play in its place: any format ffmpeg reads, the first 30 seconds of it."
            wrapMode: Text.Wrap
            color: Colours.label
            font.pixelSize: Tokens.font.tiny
        }
    }

    // ---- the names --------------------------------------------------------

    Rectangle {
        id: listBox

        x: Tokens.t(18)
        anchors.top: head.bottom
        anchors.topMargin: Tokens.t(12)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.t(18)
        width: Math.round((parent.width - Tokens.t(54)) * 0.42)
        color: Colours.mantle
        border.color: Colours.edge
        border.width: 1

        ListView {
            id: list

            anchors.fill: parent
            anchors.margins: 1
            clip: true
            model: root.names
            boundsBehavior: Flickable.StopAtBounds
            currentIndex: root.names.indexOf(root.current)

            T.ScrollBar.vertical: SetScrollBar {}

            Coast {
                target: list
            }

            delegate: T.ItemDelegate {
                id: row

                required property string modelData
                readonly property bool picked: modelData === root.current
                readonly property string said: root.state(modelData)

                width: list.width
                height: Tokens.t(30)
                hoverEnabled: true
                onClicked: root.current = modelData
                onDoubleClicked: Sounds.audition(modelData)

                background: Rectangle {
                    color: row.picked ? Colours.surface1 : row.hovered ? Colours.surface0 : "transparent"

                    Rectangle {
                        visible: row.picked
                        width: Tokens.t(3)
                        height: parent.height
                        color: Colours.coolant
                    }
                }
                contentItem: Item {
                    Txt {
                        x: Tokens.t(12)
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - tag.width - Tokens.t(38)
                        elide: Text.ElideRight
                        text: row.modelData
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.small
                        color: row.picked ? Colours.bright : Colours.text
                    }
                    Txt {
                        id: tag

                        anchors.right: parent.right
                        // (clear of the scroll bar, which lies over the rows)
                        anchors.rightMargin: Tokens.t(20)
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.said
                        label: true
                        font.pixelSize: Tokens.font.tiny
                        color: row.said === "YOUR FILE" ? Colours.coolant : row.said === "CAN'T READ" ? Colours.hazard : row.said === "BUNDLED" ? Colours.engraving : Colours.uranium
                    }
                }
            }
        }
    }

    // ---- the one picked ---------------------------------------------------

    Column {
        anchors.left: listBox.right
        anchors.leftMargin: Tokens.t(18)
        anchors.right: parent.right
        anchors.rightMargin: Tokens.t(18)
        anchors.top: listBox.top
        spacing: Tokens.t(10)
        visible: root.current !== ""

        Txt {
            text: root.current.toUpperCase()
            label: true
            color: Colours.bright
            font.pixelSize: Tokens.font.body
        }
        Txt {
            width: parent.width
            elide: Text.ElideMiddle
            text: root.fileOf(root.current) ? root.fileOf(root.current) : root.state(root.current) === "DIRECTORY" ? "Your sounds directory's " + root.current + ".wav" : "The shell's own sound"
            font.family: Tokens.font.mono
            font.pixelSize: Tokens.font.small
            color: root.state(root.current) === "CAN'T READ" ? Colours.hazard : Colours.text
        }
        Row {
            spacing: Tokens.t(8)

            SetButton {
                text: "PLAY"
                glyph: "play_arrow"
                onClicked: Sounds.audition(root.current)
            }
            SetButton {
                text: "DEFAULT"
                glyph: "restart_alt"
                tone: Colours.uranium
                enabled: root.fileOf(root.current) !== ""
                onClicked: root.setFile(root.current, "")
            }
        }
        Rectangle {
            width: parent.width
            height: 1
            color: Colours.edge
        }
        Txt {
            text: "A FILE OF YOUR OWN"
            label: true
            color: Colours.label
            font.pixelSize: Tokens.font.tiny
        }
        MediaPicker {
            id: picker

            width: parent.width
            listHeight: Math.max(Tokens.t(120), listBox.height - y - Tokens.t(60))
            kinds: Instruments.soundKinds
            places: Instruments.soundPlaces
            icon: "audio_file"
            accent: Colours.coolant
            hint: "OR A PATH: ~/Music/klaxon.ogg"
            none: "NO SOUND FILES FOUND · TYPE A PATH ABOVE"
            openText: "USE"
            onOpened: path => {
                root.setFile(root.current, path);
                clearPath();
            }
            Component.onCompleted: reload()
        }
    }
}
