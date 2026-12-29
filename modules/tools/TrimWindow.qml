// modules/tools/TrimWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// TRIM VIDEO, the video trimmer: videos cut, joined and saved smaller. With
// no file it lists the videos on disk (MediaPicker.qml: the recordings,
// then the XDG videos directory, newest first) and takes a path typed or
// pasted in; with one it is the deck (TrimDeck.qml), which plays the edit
// (TrimEdit.qml) over a strip of its frames: the ends and spans out of the
// middle cut off, other clips after it, and each clip's crop, speed and
// level. ADD CLIP brings the list back for one more, and a file let go on
// the window is one too. The edit comes back after a restart of the shell.
// A finished recording opens here by itself (recording.trimAfter); the
// archive's TRIM key, the tool rack's TRIM VIDEO and the launcher's
// :trimvideo (or :trim) do too. The IPC calls kept their old names, so
// binds made for them still work.
//   crit-shell ipc call instruments trim
//   crit-shell ipc call instruments trimfile <path>
AppWindow {
    id: win

    readonly property string fileName: VideoTrim.nameOf(VideoTrim.file)
    // the list is up over an edit: for another video ("other") or for one
    // more clip ("add")
    property string listing: ""
    readonly property bool listed: listing !== "" || cuts.clips.length === 0

    app: "trim"
    shows: keys
    shapePlate: panel.plate
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(540))

    // the panel's body: the window less its margins, header and padding
    // (from the stage, which the window's zoom lays out smaller)
    readonly property real bodyWidth: stageWidth - Tokens.s(10) * 2 - Tokens.s(14) * 2
    readonly property real bodyHeight: stageHeight - Tokens.s(10) * 2 - Tokens.s(34) - Tokens.s(14) * 2

    // a video the shell was asked to open here
    function take(): void {
        const path = VideoTrim.wanted;
        VideoTrim.wanted = "";
        if (path)
            cuts.open(path);
    }
    function pick(path: string): void {
        const whole = Instruments.localPath(path);
        if (listing === "add" && cuts.clips.length)
            cuts.add(whole, deck.item?.index ?? cuts.clips.length - 1);
        else
            cuts.open(whole);
        picker.clearPath();
    }

    // (the deck's keys come to the window's item, which the line of the
    // list had while it was out)
    onListedChanged: {
        if (listed)
            picker.reload();
        else
            keys.forceActiveFocus();
    }
    Component.onCompleted: {
        VideoTrim.pane = keys;
        if (VideoTrim.wanted)
            take();
        else
            picker.reload();
    }
    Component.onDestruction: if (VideoTrim.pane === keys)
        VideoTrim.pane = null

    Connections {
        target: VideoTrim

        function onWantedChanged(): void {
            if (VideoTrim.wanted)
                Qt.callLater(win.take);
        }
    }

    TrimEdit {
        id: cuts

        onClipsChanged: {
            if (clips.length || !(busy || VideoTrim.wanted))
                VideoTrim.file = clips[0]?.path ?? "";
            win.listing = "";
        }
        // (one asked for that could not be read: the edit is still of the
        // video it was of)
        onBusyChanged: if (!busy && clips.length && !VideoTrim.wanted)
            VideoTrim.file = clips[0].path
    }
    TrimFrames {
        id: stills

        clips: cuts.clips
    }

    Item {
        id: keys

        // (for the rig)
        readonly property TrimEdit edit: cuts
        readonly property MediaPicker fileList: picker
        readonly property TrimDeck fileDeck: deck.item as TrimDeck

        function leaves(): var {
            const kept = cuts.leaves();
            return kept ? {
                edit: kept,
                clip: deck.item?.index ?? 0,
                at: Math.round(deck.item && !deck.item.playing ? deck.item.at : 0)
            } : null;
        }
        function takes(c: var): void {
            cuts.takes(c.edit, () => Qt.callLater(() => {
                    const clip = cuts.clips[Number(c.clip) || 0];
                    if (clip && deck.item)
                        deck.item.look(clip.id, Number(c.at) || 0);
                }));
        }

        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            if (!win.listed && deck.item)
                deck.item.key(event);
            else if (event.key === Qt.Key_Escape && win.listing !== "") {
                win.listing = "";
                event.accepted = true;
            }
        }

        Panel {
            id: panel

            anchors.fill: parent
            anchors.margins: Tokens.s(10)
            title: win.listing === "add" ? "TRIM VIDEO · ADD A CLIP" : "TRIM VIDEO"
            tag: win.listed ? picker.count("VIDEOS") : cuts.clips.length > 1 ? cuts.clips.length + " CLIPS · " + win.fileName : win.fileName
            accent: Colours.uranium

            // (one item of a set size: the panel measures its children)
            Item {
                width: win.bodyWidth
                height: win.bodyHeight

                // ---- the deck ------------------------------------------------
                Loader {
                    id: deck

                    width: parent.width
                    height: parent.height
                    active: cuts.clips.length > 0
                    visible: !win.listed
                    sourceComponent: TrimDeck {
                        edit: cuts
                        frames: stills
                        onPicking: win.listing = "other"
                        onAdding: win.listing = "add"
                        onTakeKeys: keys.forceActiveFocus()
                    }
                }

                // ---- the list of videos --------------------------------------
                Column {
                    visible: win.listed
                    width: parent.width
                    spacing: Tokens.s(10)

                    Row {
                        id: bar

                        visible: win.listing !== "" || trouble.text !== ""
                        width: parent.width
                        spacing: Tokens.s(12)

                        Key {
                            id: back

                            visible: win.listing !== ""
                            icon: "arrow_back"
                            text: "BACK TO THE EDIT"
                            onClicked: win.listing = ""
                        }
                        Txt {
                            id: trouble

                            visible: text !== ""
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - (back.visible ? back.width + parent.spacing : 0)
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            color: cuts.busy ? Colours.label : Colours.hazard
                            text: cuts.busy ? "Reading the video" : cuts.trouble
                        }
                    }
                    MediaPicker {
                        id: picker

                        width: parent.width
                        listHeight: win.bodyHeight - (bar.visible ? bar.height + parent.spacing : 0)
                        kinds: Instruments.videoKinds
                        places: ["4:" + (Instruments.recordingDir || "@VIDEOS/Recordings"), "4:@VIDEOS"]
                        icon: "movie"
                        accent: Colours.uranium
                        openText: win.listing === "add" ? "ADD" : "OPEN"
                        hint: "SEARCH, OR A PATH: ~/Videos/clip.mp4 · OR DROP A FILE HERE"
                        none: "NO VIDEOS FOUND · TYPE A PATH ABOVE"
                        onOpened: path => win.pick(path)
                    }
                }
            }
        }

        // files let go on the window: the first is opened, and what comes
        // after it, or comes to an edit, is a clip more
        DropArea {
            anchors.fill: parent
            enabled: !VideoTrim.busy
            onDropped: drop => {
                const paths = (drop.urls ?? []).map(u => String(u)).filter(u => u.startsWith("file://")).map(u => Instruments.localPath(u));
                if (!paths.length)
                    return;
                drop.accept();
                cuts.addAll(paths, win.listing === "other" || cuts.clips.length === 0);
            }
        }
    }
}
