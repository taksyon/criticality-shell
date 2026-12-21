// modules/files/FilesPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// FUEL HANDLING: the shell's file manager (services/Files).
//   - The PLACES down the left: home, the XDG directories, the drives
//     mounted (services/Drives) and the GTK bookmarks.
//   - Two DIRECTORIES side by side (FilePane.qml): Tab goes from one to
//     the other; drag between them to copy (Shift to move), or F5 to copy
//     and F6 to move what is picked to the other.
//   - The KEYS along the top act on what is picked in the pane keys go to.
// Keys, in a pane: arrows, Enter to open, Backspace or Alt+Up to go up,
// Alt+Left/Right back and forward, Space to pick, Ctrl+A all, Ctrl+C/X/V,
// F2 rename, Ctrl+Shift+N new folder, Delete to the trash, Shift+Delete
// for good (held), Ctrl+H hidden files, Ctrl+G grid, Ctrl+L the path,
// Ctrl+F or just typing to search, Ctrl+E (or EDIT) the picked files in
// the text editor (Procedures).
// The TERMINAL docks under the directories (FilesTerminal.qml): F4, Ctrl+`
// bring it up and put it away from anywhere in the window (Ctrl+T too,
// from the panes); it follows the pane keys go to. Ctrl+Shift+T (or a middle click on a
// folder) opens the launcher's terminal there instead, in a window.
//   crit-shell ipc call files toggle | open [dir] | close
Item {
    id: root

    // Escape: for the window it is in to go
    signal dismissed

    property int activeSide: 0
    readonly property var panes: [left, right]
    readonly property var here: panes[activeSide]
    readonly property var there: panes[1 - activeSide]

    // the prompt open: "" | "rename" | "mkdir" | "delete"
    property string asking: ""
    // an unmounted volume clicked in the places: go there once it mounts
    property string mountWanted: ""
    Connections {
        target: Drives

        function onDrivesChanged(): void {
            if (root.mountWanted === "")
                return;
            for (const d of Drives.drives)
                for (const v of d.volumes)
                    if (v.device === root.mountWanted && v.mountPoints.length > 0) {
                        root.mountWanted = "";
                        root.here.go(v.mountPoints[0], false);
                        root.here.focusView();
                        return;
                    }
        }
    }
    property var askPaths: []

    function ask(what: string): void {
        if (what === "terminal") {
            toggleTerminal();
            return;
        }
        askPaths = here.picked;
        if (what !== "mkdir" && askPaths.length === 0)
            return;
        asking = what;
        if (what !== "delete") {
            answer.text = what === "rename" ? Files.base(askPaths[0]) : "";
            answer.forceActiveFocus();
            if (what === "rename") {
                // the name without its ending picked, ready to type over
                const dot = answer.text.lastIndexOf(".");
                answer.select(0, dot > 0 ? dot : answer.text.length);
            }
        } else
            deleteHold.forceActiveFocus();
        Sounds.play("tick");
    }
    function answered(): void {
        const t = answer.text.trim();
        if (asking === "rename")
            Files.rename(askPaths[0], t);
        else if (asking === "mkdir")
            Files.mkdir(here.path, t);
        unask();
    }
    function toggleTerminal(): void {
        dock.open = !dock.open;
    }
    function unask(): void {
        asking = "";
        here.focusView();
    }
    function toOther(move: bool): void {
        if (here.picked.length > 0 && here.path !== there.path)
            Files.transfer(here.picked, there.path, move);
    }

    // the places: [{ name, path, icon }], headed by kind
    readonly property var places: {
        const out = [
            {
                head: "Station"
            },
            {
                name: "Home",
                path: Files.home,
                icon: "home"
            },
            {
                name: "Root",
                path: "/",
                icon: "storage"
            }
        ].concat(Files.xdg);
        // every volume on a drive udisks lists (USB sticks and disks), the
        // unmounted ones too: a click on one mounts it and goes there
        const vols = [];
        for (const d of Drives.drives)
            for (const v of d.volumes) {
                for (const m of v.mountPoints)
                    vols.push({
                        name: v.label || Files.base(m) || m,
                        path: m,
                        icon: "usb"
                    });
                if (v.mountPoints.length === 0 && v.mountable)
                    vols.push({
                        name: Drives.volumeName(v),
                        path: "",
                        icon: "usb_off",
                        volume: v
                    });
            }
        if (vols.length > 0)
            out.push({
                head: "Casks"
            }, ...vols);
        if (Files.bookmarks.length > 0)
            out.push({
                head: "Marked"
            }, ...Files.bookmarks);
        return out;
    }

    Component.onCompleted: {
        if (Files.startPath !== "")
            left.go(Files.startPath, false);
        Files.startPath = "";
        left.focusView();
    }
    Connections {
        target: Files

        // asked to open again while open: the pane keys go to goes there
        function onStartPathChanged(): void {
            if (Files.startPath === "")
                return;
            root.here.go(Files.startPath, false);
            Files.startPath = "";
        }
    }

    Item {
        anchors.fill: parent
        Keys.onPressed: event => {
            const k = event.key;
            if (k === Qt.Key_Tab || k === Qt.Key_Backtab) {
                root.activeSide = 1 - root.activeSide;
                root.here.focusView();
            } else if (k === Qt.Key_F5)
                root.toOther(false);
            else if (k === Qt.Key_F6)
                root.toOther(true);
            else if (k === Qt.Key_Escape) {
                if (root.asking !== "")
                    root.unask();
                else
                    root.dismissed();
            } else
                return;
            event.accepted = true;
        }

        // ---- header ------------------------------------------------------
        Item {
            id: header

            x: Tokens.t(20)
            y: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            height: Math.max(Tokens.t(44), tools.height)

            Rectangle {
                width: Tokens.t(4)
                height: parent.height
                color: Files.busy !== "" ? Colours.hazard : Colours.coolant
            }
            Column {
                x: Tokens.t(14)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(3)

                Txt {
                    text: "FUEL HANDLING"
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    text: Files.busy !== "" ? Files.busy + "…" : Files.clip.paths.length > 0 ? Files.clip.paths.length + (Files.clip.cut ? " CUT" : " COPIED") + " · CTRL+V TO PLACE" : "IDLE"
                    label: true
                    color: Files.busy !== "" ? Colours.hazard : Colours.coolant
                    font.pixelSize: Tokens.font.tiny
                }
            }
            // two rows of six: in one row of twelve they ran over the title
            Grid {
                id: tools

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                columns: 6
                spacing: Tokens.t(6)

                SetButton {
                    glyph: "content_copy"
                    text: "COPY"
                    enabled: root.here.picked.length > 0
                    onClicked: {
                        Files.copy(root.here.picked, false);
                        root.here.focusView();
                    }
                }
                SetButton {
                    glyph: "content_cut"
                    text: "CUT"
                    enabled: root.here.picked.length > 0
                    onClicked: {
                        Files.copy(root.here.picked, true);
                        root.here.focusView();
                    }
                }
                SetButton {
                    glyph: "content_paste"
                    text: "PASTE"
                    enabled: Files.clip.paths.length > 0
                    onClicked: {
                        Files.paste(root.here.path);
                        root.here.focusView();
                    }
                }
                SetButton {
                    glyph: "create_new_folder"
                    text: "FOLDER"
                    onClicked: root.ask("mkdir")
                }
                SetButton {
                    glyph: "code"
                    text: "EDIT"
                    visible: Config.editor.enabled
                    onClicked: root.here.edit()
                }
                SetButton {
                    glyph: "edit"
                    text: "RENAME"
                    enabled: root.here.picked.length === 1
                    onClicked: root.ask("rename")
                }
                SetButton {
                    glyph: "delete"
                    text: "TRASH"
                    tone: Colours.hazard
                    enabled: root.here.picked.length > 0
                    onClicked: {
                        Files.trash(root.here.picked);
                        root.here.focusView();
                    }
                }
                SetButton {
                    glyph: "delete_forever"
                    text: "DELETE"
                    tone: Colours.accent
                    enabled: root.here.picked.length > 0
                    onClicked: root.ask("delete")
                }
                SetButton {
                    glyph: "terminal"
                    text: "TERMINAL"
                    onClicked: root.toggleTerminal()
                }
                SetButton {
                    glyph: root.here.showHidden ? "visibility" : "visibility_off"
                    text: "HIDDEN"
                    onClicked: {
                        root.here.showHidden = !root.here.showHidden;
                        Sounds.play("tick");
                        root.here.focusView();
                    }
                }
                SetButton {
                    glyph: root.here.grid ? "view_list" : "grid_view"
                    text: root.here.grid ? "LIST" : "GRID"
                    onClicked: {
                        root.here.grid = !root.here.grid;
                        Sounds.play("tick");
                        root.here.focusView();
                    }
                }
            }
        }

        // ---- places ------------------------------------------------------
        Rectangle {
            id: side

            x: Tokens.t(20)
            y: header.y + header.height + Tokens.t(16)
            width: Tokens.t(190)
            height: parent.height - y - prompt.height - dock.height - Tokens.t(20)
            color: Colours.display
            border.color: Colours.displayEdge
            border.width: 1

            ListView {
                id: placesList

                Coast {
                    target: placesList
                }

                anchors.fill: parent
                anchors.margins: 1
                clip: true
                model: root.places
                boundsBehavior: Flickable.StopAtBounds
                T.ScrollBar.vertical: T.ScrollBar {
                    width: Tokens.t(6)
                    contentItem: Rectangle {
                        color: Colours.edgeStrong
                    }
                }

                delegate: Item {
                    id: place

                    required property var modelData
                    readonly property bool isHead: modelData.head !== undefined
                    readonly property bool isHere: !isHead && root.here.path === modelData.path

                    width: ListView.view.width
                    height: isHead ? Tokens.t(28) : Tokens.t(28)

                    Rectangle {
                        anchors.fill: parent
                        visible: !place.isHead
                        color: place.isHere ? Colours.alpha(Colours.coolant, 0.14) : placeHit.containsMouse ? Colours.surface1 : "transparent"
                    }
                    Rectangle {
                        visible: place.isHere
                        width: 2
                        height: parent.height
                        color: Colours.coolant
                    }
                    Txt {
                        visible: place.isHead
                        x: Tokens.t(10)
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Tokens.t(4)
                        label: true
                        font.pixelSize: Tokens.font.tiny
                        color: Colours.displayLabel
                        text: place.modelData.head ?? ""
                    }
                    Icon {
                        visible: !place.isHead
                        x: Tokens.t(10)
                        anchors.verticalCenter: parent.verticalCenter
                        size: 16
                        text: place.modelData.icon ?? ""
                        color: place.isHere ? Colours.coolant : Colours.displayLabel
                    }
                    Txt {
                        visible: !place.isHead
                        x: Tokens.t(34)
                        width: parent.width - x - Tokens.t(8)
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        font.pixelSize: Tokens.font.small
                        color: Colours.displayText
                        text: place.modelData.name ?? ""
                    }
                    MouseArea {
                        id: placeHit

                        anchors.fill: parent
                        enabled: !place.isHead
                        hoverEnabled: true
                        onClicked: {
                            if (place.modelData.volume) {
                                root.mountWanted = place.modelData.volume.device;
                                Drives.mount(place.modelData.volume, false);
                                Sounds.play("tick");
                                return;
                            }
                            root.here.go(place.modelData.path, false);
                            root.here.focusView();
                            Sounds.play("tick");
                        }
                    }
                    // a drop on a place: into it
                    DropArea {
                        anchors.fill: parent
                        enabled: !place.isHead
                        keys: ["crit-files"]
                        onDropped: drop => {
                            const src = drop.source;
                            if (!src)
                                return;
                            Files.transfer(src.paths, place.modelData.path, src.move);
                            Sounds.play("drop");
                            drop.accept(Qt.CopyAction);
                        }
                        Rectangle {
                            anchors.fill: parent
                            visible: parent.containsDrag
                            color: "transparent"
                            border.color: Colours.coolant
                            border.width: 1
                        }
                    }
                }
            }
        }

        // ---- the two directories -------------------------------------------
        FilePane {
            id: left

            x: side.x + side.width + Tokens.t(12)
            y: side.y
            width: Math.round((parent.width - x - Tokens.t(20) - Tokens.t(8)) / 2)
            height: side.height
            z: active ? 1 : 0
            active: root.activeSide === 0
            onActivated: root.activeSide = 0
            onAsk: what => root.ask(what)
        }
        FilePane {
            id: right

            x: left.x + left.width + Tokens.t(8)
            y: side.y
            width: parent.width - x - Tokens.t(20)
            height: side.height
            z: active ? 1 : 0
            active: root.activeSide === 1
            onActivated: root.activeSide = 1
            onAsk: what => root.ask(what)
        }

        // ---- the terminal, docked ------------------------------------------
        FilesTerminal {
            id: dock

            x: left.x
            y: side.y + side.height
            width: right.x + right.width - x
            height: implicitHeight
            directory: root.here.path
            // the directories keep a few rows at least
            maxHeight: Math.max(minHeight, parent.height - side.y - prompt.height - Tokens.t(20) - Tokens.t(160))
            onOpenChanged: if (!open)
                root.here.focusView()
        }
        Shortcut {
            sequences: ["F4", "Ctrl+`"]
            onActivated: root.toggleTerminal()
        }

        // ---- the prompt: a name to give, or a delete to hold ----------------
        Item {
            id: prompt

            x: Tokens.t(20)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            height: root.asking === "" ? 0 : Tokens.t(44)
            visible: root.asking !== ""
            clip: true

            Txt {
                id: promptLabel

                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.t(190)
                label: true
                color: root.asking === "delete" ? Colours.accent : Colours.coolant
                text: root.asking === "rename" ? "Rename to" : root.asking === "mkdir" ? "New folder" : root.asking === "delete" ? "Delete for good" : ""
            }
            SetField {
                id: answer

                visible: root.asking === "rename" || root.asking === "mkdir"
                x: promptLabel.width + Tokens.t(12)
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x - okKey.width - Tokens.t(12)
                scratch: true
                hint: root.asking === "mkdir" ? "A name for it" : ""
                Keys.onReturnPressed: root.answered()
                Keys.onEnterPressed: root.answered()
                Keys.onEscapePressed: root.unask()
            }
            SetButton {
                id: okKey

                visible: answer.visible
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                glyph: "check"
                text: "DONE"
                onClicked: root.answered()
            }

            Txt {
                visible: root.asking === "delete"
                x: promptLabel.width + Tokens.t(12)
                width: parent.width - x - deleteHold.width - cancelKey.width - Tokens.t(24)
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideMiddle
                font.pixelSize: Tokens.font.small
                text: root.askPaths.length === 1 ? root.askPaths[0] : root.askPaths.length + " items, not to the trash"
            }
            SetButton {
                id: cancelKey

                visible: root.asking === "delete"
                anchors.right: deleteHold.left
                anchors.rightMargin: Tokens.t(12)
                anchors.verticalCenter: parent.verticalCenter
                text: "CANCEL"
                onClicked: root.unask()
            }
            HoldButton {
                id: deleteHold

                visible: root.asking === "delete"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: Tokens.t(40)
                implicitWidth: Tokens.t(240)
                accent: Colours.accent
                label: "DELETE"
                detail: "FOR GOOD · HOLD"
                icon: "delete_forever"
                onActivated: {
                    Files.remove(root.askPaths);
                    root.unask();
                }
            }
        }
    }
}
