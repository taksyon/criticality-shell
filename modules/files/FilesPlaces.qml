// modules/files/FilesPlaces.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The PLACES down the left of the file manager (FilesPane.qml) and of the
// file picker (modules/picker/PickerPane.qml): the station (home, the trash,
// the home folders, or what the plus beside its name has made of it:
// Files.station), the drives (with a key to unmount each), the GTK bookmarks
// and the folders last visited. A click takes the pane the keys are in
// there; an unmounted volume is mounted first. In the picker the files last
// opened for whoever asks are among them (PickerRecents.qml): a click goes to
// one, a double click takes it. With the keys (the pointer in the file
// manager's side column gives them), the arrows walk the places and Enter
// opens the one they are on, as a click does. A place of the station is
// carried up or down to another row of it by the pointer (a finger holds it
// first), and the order is kept: Files.orderStation.
ListView {
    id: root

    // the window it is in: here (the pane the keys are in), panes, slim
    // (icons alone) and placeMenu()
    required property var win
    // the trash among them (the picker has no use for it)
    property bool trash: true
    // [{ name, path }]: the picker's recent files
    property var files: []

    // what is in the trash, for the count beside Spent fuel (read off the
    // GUI thread again after each job)
    DirModel {
        id: trashCount

        path: root.trash ? "trash:" : ""
        showHidden: true
    }
    Connections {
        target: Files

        function onFinished(words: string, cmd: var, code: int): void {
            if (root.trash)
                trashCount.refresh();
        }
    }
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
                        root.win.here.enter(v.mountPoints[0], "");
                        root.win.here.focusView();
                        return;
                    }
        }
    }
    function goPlace(place: var, pane: var): void {
        // (out from under a sheet laid over the panes)
        win.sheet = "";
        if (place.volume && !place.path) {
            mountWanted = place.volume.device;
            Drives.mount(place.volume, false);
            return;
        }
        pane.enter(place.path, "");
        pane.focusView();
    }
    // a volume goes out, by our key or from the bar: the panes leave it (a
    // folder being shown keeps nothing open, but the docked terminal's shell
    // sitting in it would)
    Connections {
        target: Drives

        function onLeaving(folders: var): void {
            for (const p of root.win.panes)
                if (folders.some(at => p.path === at || p.path.startsWith(at + "/")))
                    p.go(Files.home, false, "");
        }
    }
    function unmount(place: var, eject: bool): void {
        if (eject && place.drive)
            Drives.eject(place.drive);
        else
            Drives.unmount(place.volume);
        Sounds.play("tick");
    }
    // something is in the trash
    readonly property bool trashFull: trashCount.count > 0
    // the places: [{ name, path, icon, from }], headed by kind
    readonly property var places: {
        // (each says which group it is `from`: its menu goes by that)
        const out = [
            {
                head: "Station",
                station: true
            },
            ...Files.station.filter(p => trash || p.path !== "trash:").map(p => Object.assign({
                    from: "station"
                }, p))];
        if (files.length > 0)
            out.push({
                head: "Recent files",
                clears: true
            }, ...files.map(f => ({
                        name: f.name,
                        path: f.path,
                        from: "opened",
                        icon: Files.glyph(f.path.toLowerCase().match(/[^\/.]\.([^\/.]+)$/)?.[1] ?? "", false, false)
                    })));
        // every volume on a drive udisks lists (USB sticks and disks), the
        // unmounted ones too: a click on one mounts it and goes there
        const vols = [];
        for (const d of Drives.drives)
            for (const v of d.volumes) {
                for (const m of v.mountPoints)
                    vols.push({
                        name: v.label || Files.base(m) || m,
                        path: m,
                        from: "casks",
                        icon: "usb",
                        volume: v,
                        drive: d
                    });
                if (v.mountPoints.length === 0 && v.mountable)
                    vols.push({
                        name: Drives.volumeName(v),
                        path: "",
                        from: "casks",
                        icon: "usb_off",
                        volume: v,
                        drive: d
                    });
            }
        if (vols.length > 0)
            out.push({
                head: "Casks"
            }, ...vols);
        // (one that is in the station too is there, not twice)
        const marked = Files.bookmarks.filter(b => !Files.inStation(b.path));
        if (marked.length > 0)
            out.push({
                head: "Marked"
            }, ...marked.map(b => Object.assign({
                    from: "marked"
                }, b)));
        const recent = (Files.view.recent ?? []).slice(0, Files.recentMost).filter(p => !Files.inStation(p) && !Files.bookmarks.some(b => b.path === p));
        if (recent.length > 0)
            out.push({
                head: files.length > 0 ? "Recent folders" : "Recent"
            }, ...recent.map(p => ({
                        name: Files.base(p) || "/",
                        path: p,
                        from: "recent",
                        icon: "history"
                    })));
        return out;
    }

    // ---- the keys ------------------------------------------------------------
    // They are here (and stay said so while the window is without them: the
    // edge round the column goes by it).
    readonly property bool hasKeys: focus
    // the place the arrows are on: its row in `places`, -1 before any
    property int cursor: -1
    function takeKeys(): void {
        if (cursor < 0 || cursor >= places.length || places[cursor].head !== undefined)
            cursor = places.findIndex(p => p.head === undefined);
        forceActiveFocus();
    }
    // the next place that way, over the heads (`far`: the last one that
    // way); at an end it stays
    function walk(by: int, far: bool): void {
        let at = cursor;
        for (let i = cursor + by; i >= 0 && i < places.length; i += by)
            if (places[i].head === undefined) {
                at = i;
                if (!far)
                    break;
            }
        cursor = at;
        positionViewAtIndex(at, ListView.Contain);
    }
    function openPlace(place: var): void {
        if (place.from === "opened")
            win.goFile(place.path);
        else
            goPlace(place, win.here);
    }
    // (the list changed under it: a drive went, a folder was visited)
    onPlacesChanged: if (cursor >= places.length || (cursor >= 0 && places[cursor].head !== undefined))
        cursor = places.findIndex(p => p.head === undefined)
    keyNavigationEnabled: false
    Keys.onPressed: event => {
        const k = event.key;
        const vim = root.win.actions?.vim ?? false;
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) {
            event.accepted = false;
            return;
        }
        // (the window's Escape is the one that gives them back: it shuts
        // what is open over the panes first)
        if (k === Qt.Key_Escape) {
            event.accepted = false;
            return;
        }
        event.accepted = true;
        if (k === Qt.Key_Down || (vim && k === Qt.Key_J))
            walk(1, false);
        else if (k === Qt.Key_Up || (vim && k === Qt.Key_K))
            walk(-1, false);
        else if (k === Qt.Key_Home)
            walk(-1, true);
        else if (k === Qt.Key_End)
            walk(1, true);
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) && cursor >= 0 && cursor < places.length)
            openPlace(places[cursor]);
        else if (k === Qt.Key_Right || (vim && k === Qt.Key_L))
            // back to the directory they came from
            win.here.focusView();
        else
            event.accepted = false;
    }

    // ---- a place of the station carried to another row --------------------
    // Nothing of the list changes while it is in hand (a row made anew
    // would drop it): the row travels with the pointer and the ones it
    // passes step aside, and the order is written as it is set down.
    readonly property var stationRows: places.filter(p => p.from === "station").map(p => p.path)
    readonly property real rowHeight: Tokens.t(32)
    // its path ("" with none in hand), the row it came from and the one it
    // is over, and how far it has travelled
    property string carried: ""
    property int carryFrom: -1
    property int carryTo: -1
    property real carryBy: 0
    function lift(path: string): bool {
        const at = stationRows.indexOf(path);
        if (carried !== "" || at < 0 || stationRows.length < 2)
            return false;
        carryFrom = at;
        carryTo = at;
        carryBy = 0;
        carried = path;
        Sounds.carry("station-carry", 0.6);
        return true;
    }
    function carry(by: real): void {
        if (carried === "")
            return;
        carryBy = Math.max(-carryFrom * rowHeight, Math.min((stationRows.length - 1 - carryFrom) * rowHeight, by));
        carryTo = carryFrom + Math.round(carryBy / rowHeight);
    }
    // down where it is (`keep`), or back where it came from
    function setDown(keep: bool): void {
        if (carried === "")
            return;
        const order = stationRows.slice();
        if (keep && carryTo !== carryFrom)
            order.splice(carryTo, 0, order.splice(carryFrom, 1)[0]);
        else
            keep = false;
        carried = "";
        carryFrom = -1;
        carryTo = -1;
        carryBy = 0;
        Sounds.putDown("station-carry");
        // (once the press is over: the rows are made anew by it)
        if (keep)
            Qt.callLater(() => Files.orderStation(order));
    }
    Component.onDestruction: if (carried !== "")
        Sounds.stop("station-carry")

    Coast {
        target: root
    }

    clip: true
    model: places
    boundsBehavior: Flickable.StopAtBounds
    T.ScrollBar.vertical: T.ScrollBar {
        width: Tokens.t(6)
        visible: size < 1
        contentItem: Rectangle {
            color: Colours.edgeStrong
        }
    }

    delegate: Item {
        id: place

        required property var modelData
        required property int index
        // the arrows are on it
        readonly property bool isCursor: root.hasKeys && root.cursor === index
        readonly property bool isHead: modelData.head !== undefined
        // What a pointer resting on it is told. With the places as icons
        // alone (the window narrow, or tiled), each one's name, and where it
        // is when that is short and says more than the name; a file by its
        // whole path either way.
        readonly property string hint: {
            if (isHead)
                return "";
            const path = modelData.path ?? "";
            if (isFile)
                return root.win.here.shortDir(path);
            if (!root.win.slim)
                return "";
            const where = path === "" ? "not mounted" : path === "trash:" ? "the trash" : FilePicker.tilde(path);
            return where.length > 40 || where === modelData.name ? modelData.name : modelData.name + " (" + where + ")";
        }
        readonly property alias tip: placeTip
        readonly property bool isFile: modelData.from === "opened"
        readonly property bool isHere: !isHead && modelData.path !== "" && (isFile ? root.win.here.currentPath : root.win.here.path) === modelData.path
        readonly property bool mounted: !!modelData.volume && modelData.path !== ""
        readonly property string doing: modelData.volume ? (Drives.busy[modelData.volume.device] ?? "") : ""
        // on its way out, with a question (the drives panel has it)
        readonly property bool asks: !!modelData.drive && (Drives.outs[modelData.drive.path]?.asks ?? false)

        // its row among the station's (-1: not one of them)
        readonly property int slot: modelData.from === "station" ? root.stationRows.indexOf(modelData.path) : -1
        readonly property bool isCarried: slot >= 0 && root.carried === modelData.path
        // in hand it goes with the pointer; passed by the one in hand, a row
        // towards where that came from
        readonly property real shift: root.carried === "" || slot < 0 ? 0 : isCarried ? root.carryBy : root.carryFrom < slot && slot <= root.carryTo ? -root.rowHeight : root.carryTo <= slot && slot < root.carryFrom ? root.rowHeight : 0

        // (over the rows it passes)
        z: isCarried ? 2 : 0
        transform: Translate {
            y: place.shift

            Behavior on y {
                enabled: root.carried !== "" && !place.isCarried && root.visible

                NumberAnimation {
                    duration: Tokens.anim.fast
                    easing.type: Easing.OutCubic
                }
            }
        }
        // set down while this press lasts: the rows are made anew
        Component.onDestruction: if (placeHit.carries)
            root.setDown(false)

        width: ListView.view.width
        height: isHead ? (!root.win.slim ? Tokens.t(26) : modelData.station ? Tokens.t(28) : Tokens.t(10)) : Tokens.t(32)

        Rectangle {
            anchors.fill: parent
            visible: !place.isHead
            color: place.isCarried ? Colours.surface1 : place.isHere ? Colours.alpha(Colours.coolant, 0.14) : placeHit.containsMouse ? Colours.surface1 : "transparent"
            border.width: place.isCarried ? 1 : 0
            border.color: Colours.displayCoolant
        }
        Rectangle {
            visible: place.isHere
            width: 2
            height: parent.height
            color: Colours.coolant
        }
        Rectangle {
            objectName: place.isCursor ? "placeCursor" : ""
            anchors.fill: parent
            visible: place.isCursor
            color: "transparent"
            border.color: Colours.displayCoolant
            border.width: 1
        }
        Txt {
            id: headName

            visible: place.isHead && !root.win.slim
            x: Tokens.t(10)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Tokens.t(4)
            label: true
            font.pixelSize: Tokens.font.tiny
            color: Colours.displayLabel
            text: place.modelData.head ?? ""
        }
        Rectangle {
            visible: place.isHead && root.win.slim && !place.modelData.station
            anchors.centerIn: parent
            width: parent.width - Tokens.t(16)
            height: 1
            color: Colours.displayEdge
        }
        // the station's own key, level with its name: which places are in it
        MouseArea {
            objectName: place.modelData.station ? "stationPlus" : ""
            visible: place.modelData.station === true
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: root.win.slim ? parent.width : Tokens.t(34)
            height: root.win.slim ? parent.height : headName.height + Tokens.t(8)
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.win.editStation("")

            Icon {
                anchors.centerIn: parent
                size: Tokens.ti(16)
                text: "add"
                color: parent.containsMouse || root.win.sheet === "station" ? Colours.coolant : Colours.displayLabel
            }
            SetTip {
                want: parent.containsMouse && root.win.sheet === ""
                text: "The station's places: add, take out, put in order"
            }
        }
        // a list's own key: all of it off
        MouseArea {
            objectName: place.modelData.clears ? "recentFilesClear" : ""
            visible: place.modelData.clears === true && !root.win.slim
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: Tokens.t(34)
            height: headName.height + Tokens.t(8)
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                Sounds.play("tick");
                root.win.forgetFile("");
            }

            Icon {
                anchors.centerIn: parent
                size: Tokens.ti(16)
                text: "playlist_remove"
                color: parent.containsMouse ? Colours.coolant : Colours.displayLabel
            }
            SetTip {
                want: parent.containsMouse
                text: "Clear this list (the files stay where they are)"
            }
        }
        Icon {
            visible: !place.isHead
            x: root.win.slim ? Math.round((parent.width - width) / 2) : Tokens.t(10)
            anchors.verticalCenter: parent.verticalCenter
            size: 16
            text: place.modelData.icon ?? ""
            color: place.isHere ? Colours.coolant : Colours.displayLabel
        }
        Txt {
            visible: !place.isHead && !root.win.slim
            x: Tokens.t(34)
            width: parent.width - x - Tokens.t(8) - (ejectKey.visible ? ejectKey.width : 0) - (binCount.visible ? binCount.width + Tokens.t(6) : 0)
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
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: place.isCarried ? Qt.ClosedHandCursor : Qt.ArrowCursor

            // A place of the station is carried: by the pointer as soon as
            // it has gone a little way, by a finger once it has rested on
            // it (a finger that moves at once scrolls the list, and a hold
            // let go where it began is the menu, as on any other place).
            property bool byFinger: false
            // where the press went down, in the list
            property real downY: 0
            // this press has it in hand, by a hold
            property bool carries: false
            property bool byHold: false
            // (the release that set it down is no click)
            property bool wasCarried: false

            onPressed: mouse => {
                byFinger = mouse.source !== Qt.MouseEventNotSynthesized;
                // (the list would take a pointer going up or down for a flick)
                preventStealing = !byFinger && place.slot >= 0 && mouse.button === Qt.LeftButton;
                downY = mapToItem(root, mouse.x, mouse.y).y;
                wasCarried = false;
                byHold = false;
            }
            onPositionChanged: mouse => {
                if (!pressed || place.slot < 0 || !(mouse.buttons & Qt.LeftButton))
                    return;
                const y = mapToItem(root, mouse.x, mouse.y).y;
                if (!carries) {
                    if (byFinger || Math.abs(y - downY) < Tokens.t(6) || !root.lift(place.modelData.path))
                        return;
                    carries = true;
                }
                root.carry(y - downY);
            }
            onReleased: mouse => {
                preventStealing = false;
                if (!carries)
                    return;
                // (held, and let go where it was: the menu a hold is for)
                const menu = byHold && Math.abs(root.carryBy) < Tokens.t(6);
                carries = false;
                wasCarried = true;
                root.setDown(!menu);
                if (menu)
                    root.win.placeMenu(root.win.here, place.modelData, place, mouse.x, mouse.y, true);
            }
            onCanceled: {
                preventStealing = false;
                if (carries) {
                    carries = false;
                    root.setDown(false);
                }
            }
            onClicked: mouse => {
                if (wasCarried)
                    return;
                if (mouse.button === Qt.RightButton)
                    root.win.placeMenu(root.win.here, place.modelData, place, mouse.x, mouse.y, false);
                else {
                    root.cursor = place.index;
                    root.openPlace(place.modelData);
                }
            }
            onDoubleClicked: mouse => {
                if (place.isFile && mouse.button === Qt.LeftButton)
                    root.win.take(place.modelData.path);
            }
            onPressAndHold: mouse => {
                if (carries)
                    return;
                if (place.slot >= 0 && mouse.button === Qt.LeftButton && root.lift(place.modelData.path)) {
                    carries = true;
                    byHold = true;
                    preventStealing = true;
                    downY = mapToItem(root, mouse.x, mouse.y).y;
                } else
                    root.win.placeMenu(root.win.here, place.modelData, place, mouse.x, mouse.y, true);
            }

            // (which one it is, where the name alone does not say: a file
            // by its folder, and any place while they are icons alone)
            SetTip {
                id: placeTip

                want: placeHit.containsMouse && !placeHit.pressed && root.carried === "" && place.hint !== ""
                text: place.hint
            }
        }
        // how much is in the trash
        Txt {
            id: binCount

            visible: place.modelData.path === "trash:" && !root.win.slim && trashCount.count > 0
            anchors.right: parent.right
            anchors.rightMargin: Tokens.t(10)
            anchors.verticalCenter: parent.verticalCenter
            text: trashCount.count
            font.pixelSize: Tokens.font.tiny
            color: Colours.displayLabel
        }
        // a mounted volume: out with it, the whole drive where it can be
        // pulled
        MouseArea {
            id: ejectKey

            visible: place.mounted && !root.win.slim
            anchors.right: parent.right
            width: Tokens.t(34)
            height: parent.height
            hoverEnabled: true
            // the whole drive, or its volume alone
            readonly property bool whole: !!place.modelData.drive && (place.modelData.drive.ejectable || place.modelData.drive.removable || place.modelData.drive.canPowerOff)
            onClicked: root.unmount(place.modelData, whole)

            SetTip {
                want: ejectKey.containsMouse && place.doing === ""
                text: ejectKey.whole ? "Eject the drive" : "Unmount it"
            }
            Icon {
                anchors.centerIn: parent
                size: 16
                text: place.asks ? "priority_high" : place.doing !== "" ? "progress_activity" : "eject"
                color: parent.containsMouse || place.asks ? Colours.hazard : Colours.displayLabel

                RotationAnimation on rotation {
                    running: place.doing !== "" && !place.asks && ejectKey.visible
                    onStopped: parent.rotation = 0
                    loops: Animation.Infinite
                    from: 0
                    to: 360
                    duration: 900
                }
            }
        }
        // a drop on a place: into it
        DropArea {
            anchors.fill: parent
            enabled: !place.isHead && !place.isFile && !!place.modelData.path
            keys: ["crit-files"]
            onDropped: drop => {
                const src = drop.source;
                if (!src || !place.modelData.path)
                    return;
                if (place.modelData.path === "trash:")
                    Files.trash(src.paths);
                else
                    Files.transfer(src.paths, place.modelData.path, src.move);
                Sounds.play(Sounds.pick("files-drop", "tab"));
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
