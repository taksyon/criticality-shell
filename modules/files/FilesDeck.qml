// modules/files/FilesDeck.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings
import qs.modules.tools

// The sample deck, at the foot of the places while the file under the
// cursor of the pane the keys are in is a sound or a video: its name, and
// for a sound PLAY (STOP while it plays), where it is and how long it
// runs, and a bar to click to go to a point of it; TRIM opens the file in
// the sound trimmer or, a video, in the trimmer. The player is the sound
// trimmer's (SoundTrimPlayer.qml), loaded by name and only while a sound
// is shown, so without Qt Multimedia only PLAY is missing, and nothing is
// held open while the deck is away.
Rectangle {
    id: root

    // the pane the keys are in
    property var pane: null
    readonly property string file: pane && !pane.inTrash ? pane.currentPath : ""
    readonly property string suffix: {
        const name = file.slice(file.lastIndexOf("/") + 1);
        const dot = name.lastIndexOf(".");
        return dot > 0 ? name.slice(dot + 1).toLowerCase() : "";
    }
    readonly property bool isSound: suffix !== "" && Instruments.soundKinds.includes(suffix)
    readonly property bool isVideo: suffix !== "" && Instruments.videoKinds.includes(suffix)
    readonly property bool wanted: isSound || isVideo
    readonly property var player: loader.item
    readonly property bool playing: !!player && player.playing
    readonly property real position: player ? player.position : 0
    readonly property real duration: player ? player.duration : 0
    readonly property string fault: player ? player.fault : ""

    function toggle(): void {
        if (!player)
            return;
        // (from the top again once it has run to its end)
        if (player.playing)
            player.stop();
        else
            player.play(duration > 0 && position >= duration - 50 ? 0 : position);
    }
    function trim(): void {
        if (player)
            player.stop();
        if (isSound)
            Instruments.openSoundTrim(file);
        else if (isVideo)
            Instruments.openTrim(file);
    }
    // a key of the deck takes the keyboard as it is clicked: hand it back
    // to the directory, or the arrows and the vim keys stop moving the
    // cursor until a row is clicked
    function keysBack(): void {
        if (pane)
            pane.focusView();
    }

    objectName: "filesDeck"
    implicitHeight: !wanted ? 0 : isSound ? Tokens.t(112) : Tokens.t(84)
    // (inside the places' plate, which draws the edge round both)
    color: Colours.display
    clip: true

    Loader {
        id: loader

        active: root.visible && root.isSound
        source: Qt.resolvedUrl("../tools/SoundTrimPlayer.qml")
        onLoaded: item.source = Qt.binding(() => root.isSound ? Instruments.fileUrl(root.file) : "")
    }

    // a top edge in the tone of the kind, as a channel strip's
    Rectangle {
        width: parent.width
        height: Tokens.t(2)
        color: root.isSound ? Colours.coolant : Colours.uranium
        opacity: root.playing ? 1 : 0.5
    }
    Txt {
        id: head

        x: Tokens.t(10)
        y: Tokens.t(10)
        label: true
        font.pixelSize: Tokens.font.tiny
        color: root.playing ? Colours.coolant : Colours.displayLabel
        text: (root.isSound ? "SOUND" : "VIDEO") + (root.playing ? " · PLAYING" : "")
    }
    Txt {
        anchors.right: parent.right
        anchors.rightMargin: Tokens.t(10)
        y: head.y
        label: true
        font.pixelSize: Tokens.font.tiny
        color: Colours.displayLabel
        text: root.suffix.toUpperCase()
    }
    Txt {
        id: name

        x: Tokens.t(10)
        y: head.y + head.implicitHeight + Tokens.t(4)
        width: parent.width - Tokens.t(20)
        elide: Text.ElideMiddle
        font.pixelSize: Tokens.font.small
        color: Colours.displayText
        text: root.file.slice(root.file.lastIndexOf("/") + 1)
    }

    // where it is: a click goes there
    Item {
        id: track

        visible: root.isSound
        x: Tokens.t(10)
        y: name.y + name.implicitHeight + Tokens.t(8)
        width: parent.width - Tokens.t(20)
        height: Tokens.t(10)

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: Tokens.t(3)
            color: Colours.alpha(Colours.coolant, 0.2)

            Rectangle {
                width: root.duration > 0 ? parent.width * Math.min(1, root.position / root.duration) : 0
                height: parent.height
                color: Colours.coolant
            }
        }
        MouseArea {
            anchors.fill: parent
            enabled: root.duration > 0
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: mouse => {
                Sounds.play("tape-seek");
                root.player.play(root.duration * Math.max(0, Math.min(1, mouse.x / width)));
            }
        }
    }
    Txt {
        id: readout

        objectName: "filesDeckTime"
        visible: root.isSound
        x: Tokens.t(10)
        y: track.y + track.height + Tokens.t(2)
        width: parent.width - Tokens.t(20)
        elide: Text.ElideRight
        font.family: Tokens.font.mono
        font.pixelSize: Tokens.font.tiny
        color: root.fault !== "" ? Colours.hazard : Colours.displayText
        text: root.fault !== "" ? root.fault : Instruments.clock(root.position) + " / " + (root.duration > 0 ? Instruments.clock(root.duration) : "--:--.-")
    }

    Row {
        x: Tokens.t(10)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.t(8)
        spacing: Tokens.t(6)

        SetButton {
            objectName: "filesDeckPlay"
            visible: root.isSound
            width: Math.round((root.width - Tokens.t(26)) / 2)
            enabled: !!root.player
            glyph: root.playing ? "stop" : "play_arrow"
            text: root.playing ? "STOP" : "PLAY"
            onClicked: {
                root.toggle();
                root.keysBack();
            }
        }
        SetButton {
            objectName: "filesDeckTrim"
            width: root.isSound ? Math.round((root.width - Tokens.t(26)) / 2) : root.width - Tokens.t(20)
            glyph: "content_cut"
            text: "TRIM"
            tone: root.isSound ? Colours.coolant : Colours.uranium
            tip: root.isSound ? "Open it in the sound trimmer" : "Open it in the trimmer"
            onClicked: {
                root.trim();
                root.keysBack();
            }
        }
    }
}
