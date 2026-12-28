// modules/tools/SoundTrimWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components

// THE SOUND TRIMMER: a sound file with its two ends cut off, and spans
// cut out of the middle if wanted. With no file
// it lists the sound files on disk (MediaPicker.qml: the XDG music
// directory, the recordings, your own sounds and the downloads, newest
// first), searches them by name and takes a path typed or pasted in; with one it is the deck
// (SoundTrimDeck.qml): the waveform, a handle at each end, PLAY and SAVE.
// A file dropped on the window opens in it. The tool rack's TRIM SOUND
// key opens it, and so does:
//   crit-shell ipc call instruments soundtrim
//   crit-shell ipc call instruments soundtrimfile <path>
AppWindow {
    id: win

    readonly property string file: Instruments.soundTrimFile
    readonly property string fileName: file.slice(file.lastIndexOf("/") + 1)

    title: "Trim sound"
    shapePlate: panel.plate
    minimumSize: Qt.size(Tokens.t(720), Tokens.t(380))

    // the panel's body: the window less its margins, header and padding
    // (its width set from the window's, not the panel's, which is measured
    // from it)
    readonly property real bodyWidth: width - Tokens.s(10) * 2 - Tokens.s(14) * 2
    readonly property real bodyHeight: height - Tokens.s(10) * 2 - Tokens.s(34) - Tokens.s(14) * 2

    onClosed: Instruments.closeSoundTrim()
    onFileChanged: {
        if (file)
            keys.forceActiveFocus();
        else
            picker.reload();
    }
    Component.onCompleted: {
        Instruments.soundPane = keys;
        if (!file)
            picker.reload();
    }
    Component.onDestruction: if (Instruments.soundPane === keys)
        Instruments.soundPane = null

    Item {
        id: keys

        // (for the rig)
        readonly property MediaPicker fileList: picker
        readonly property Item fileDeck: deck.item

        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            if (deck.item)
                deck.item.key(event);
        }

        Panel {
            id: panel

            anchors.fill: parent
            anchors.margins: Tokens.s(10)
            title: "TRIM SOUND"
            tag: win.file ? win.fileName : picker.count("SOUND FILES")
            accent: Colours.coolant

            // (one item of a set size: the panel measures its children)
            Item {
                width: win.bodyWidth
                height: win.bodyHeight

                // ---- the deck ------------------------------------------------
                Loader {
                    id: deck

                    width: parent.width
                    height: win.bodyHeight
                    active: win.file.length > 0
                    visible: active
                    sourceComponent: SoundTrimDeck {
                        file: win.file
                        onPicking: Instruments.openSoundTrim("")
                    }
                }

                // ---- the list of sound files ---------------------------------
                MediaPicker {
                    id: picker

                    visible: !win.file
                    width: parent.width
                    listHeight: win.bodyHeight
                    kinds: Instruments.soundKinds
                    places: Instruments.soundPlaces
                    icon: "audio_file"
                    accent: Colours.coolant
                    hint: "SEARCH, OR A PATH: ~/Music/song.mp3 · OR DROP A FILE HERE"
                    none: "NO SOUND FILES FOUND · TYPE A PATH ABOVE"
                    onOpened: path => Instruments.openSoundTrim(path)
                }
            }
        }

        // a file let go on the window opens in it
        DropArea {
            anchors.fill: parent
            onDropped: drop => {
                const url = (drop.urls ?? []).map(u => String(u)).find(u => u.startsWith("file://"));
                if (url) {
                    drop.accept();
                    Instruments.openSoundTrim(url);
                }
            }
        }
    }
}
