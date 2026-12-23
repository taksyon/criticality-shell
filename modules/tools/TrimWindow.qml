// modules/tools/TrimWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components

// THE TRIMMER: a video with its two ends cut off. With no file it lists the
// videos on disk (MediaPicker.qml: the recordings, then the XDG videos
// directory, newest first) and takes a path typed or pasted in; with one
// it is the deck (TrimDeck.qml), which plays the video over a strip of
// its frames with a handle at each end. The deck is loaded by name, so a
// system without Qt Multimedia still has the rest of the shell, and a
// line here saying what is missing. A finished recording opens here by
// itself (recording.trimAfter); the archive's TRIM key and the tool rack
// do too.
//   crit-shell ipc call instruments trim
//   crit-shell ipc call instruments trimfile <path>
AppWindow {
    id: win

    readonly property string file: Instruments.trimFile
    readonly property string fileName: file.slice(file.lastIndexOf("/") + 1)

    title: "Trim video"
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(560))

    // the panel's body: the window less its margins, header and padding
    readonly property real bodyHeight: height - Tokens.s(10) * 2 - Tokens.s(34) - Tokens.s(14) * 2

    onClosed: Instruments.closeTrim()
    // (the deck's keys come to the window's item, which the line of the
    // list had while it was out)
    onFileChanged: {
        if (file)
            keys.forceActiveFocus();
        else
            picker.reload();
    }
    Component.onCompleted: if (!file)
        picker.reload()

    Item {
        id: keys

        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            if (deck.item)
                deck.item.key(event);
        }

        Panel {
            anchors.fill: parent
            anchors.margins: Tokens.s(10)
            title: "TRIM"
            tag: win.file ? win.fileName : picker.files.length + " VIDEOS"
            accent: Colours.uranium

            // (one item of a set size: the panel measures its children)
            Item {
                width: parent.width
                height: win.bodyHeight

                // ---- the deck ------------------------------------------------
                Loader {
                    id: deck

                    width: parent.width
                    height: win.bodyHeight
                    active: win.file.length > 0
                    visible: active
                    source: "TrimDeck.qml"
                    onLoaded: {
                        item.file = Qt.binding(() => win.file);
                        item.picking.connect(() => Instruments.openTrim(""));
                    }
                }
                Txt {
                    visible: deck.active && deck.status === Loader.Error
                    width: parent.width
                    wrapMode: Text.WordWrap
                    color: Colours.hazard
                    text: "The trimmer plays the video with Qt Multimedia, which isn't installed (qt6-multimedia, with its FFmpeg backend)."
                }

                // ---- the list of videos --------------------------------------
                MediaPicker {
                    id: picker

                    visible: !win.file
                    width: parent.width
                    listHeight: win.bodyHeight
                    kinds: ["mp4", "mkv", "webm", "mov", "m4v", "avi"]
                    places: ["4:" + (Instruments.recordingDir || "@VIDEOS/Recordings"), "4:@VIDEOS"]
                    icon: "movie"
                    accent: Colours.uranium
                    hint: "OR A PATH: ~/Videos/clip.mp4"
                    none: "NO VIDEOS FOUND · TYPE A PATH ABOVE"
                    onOpened: path => Instruments.openTrim(path)
                }
            }
        }
    }
}
