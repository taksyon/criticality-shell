// modules/files/StationEditor.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// THE STATION's places (the plus beside its name in FilesPlaces.qml): which
// folders are there, what each is called and in what order. A row is
// dragged by its handle, or moved with the two arrows; the cross takes it
// out (the folder itself is left alone). Below, the usual places that are
// not there to put back, and a field for any other folder. It is
// Files.station, kept as it is changed; both the file manager and the file
// picker show it.
FilesSheet {
    id: root

    // the window it is over: its pane's folder is the one offered
    required property var win
    // the row whose name is wanted ("" for none): it gets the keys
    property string naming: ""
    // why the folder typed will not do
    property string said: ""
    property int ticket: 0
    property string wanted: ""

    readonly property string hereDir: win.here.inTrash ? "" : win.here.path
    // the usual places taken out
    readonly property var unused: Files.usualPlaces.filter(p => !Files.inStation(p.path))

    title: "STATION"
    about: "The places at the head of the side bar. A change is kept at once."
    objectName: "stationEditor"

    // the rows here, so that one being dragged is not made anew at each step
    ListModel {
        id: rows
    }
    function read(): void {
        const now = [];
        for (let i = 0; i < rows.count; i++)
            now.push([rows.get(i).path, rows.get(i).name]);
        const want = Files.station.map(p => [p.path, p.name]);
        if (JSON.stringify(now) === JSON.stringify(want))
            return;
        rows.clear();
        for (const p of Files.station)
            rows.append({
                path: p.path,
                name: p.name,
                icon: p.icon
            });
    }
    function write(): void {
        const out = [];
        for (let i = 0; i < rows.count; i++)
            out.push({
                path: rows.get(i).path,
                name: rows.get(i).name
            });
        Files.setStation(out);
    }
    function move(from: int, to: int): void {
        if (to < 0 || to >= rows.count || from === to)
            return;
        rows.move(from, to, 1);
    }
    function add(text: string): void {
        let p = text.trim().replace(/^file:\/\/(?=\/)/, "").replace(/^~(?=\/|$)/, Files.home);
        if (p.length > 1)
            p = p.replace(/\/+$/, "") || "/";
        said = "";
        if (p === "")
            return;
        if (!p.startsWith("/"))
            said = "A whole path, from / or ~";
        else if (Files.inStation(p))
            said = "It is there already";
        else {
            // looked at first, off the GUI thread
            wanted = p;
            ticket = Files.ops.describe(p);
        }
    }
    Connections {
        target: Files.ops

        function onDescribed(ticket: int, facts: var): void {
            if (ticket === 0 || ticket !== root.ticket)
                return;
            root.ticket = 0;
            if (facts.error)
                root.said = "No such folder: " + FilePicker.tilde(root.wanted);
            else if (!facts.dir)
                root.said = "That is a file, not a folder";
            else {
                Files.addToStation(root.wanted);
                newPath.text = "";
            }
        }
    }
    Connections {
        target: Files

        function onStationChanged(): void {
            root.read();
        }
    }
    // to the name of the row wanted, picked to be typed over
    function toName(): void {
        for (let i = 0; naming !== "" && i < rows.count; i++)
            if (rows.get(i).path === naming)
                rowsView.itemAt(i)?.toName();
    }
    onNamingChanged: Qt.callLater(toName)
    Component.onCompleted: {
        read();
        Qt.callLater(toName);
    }

    Column {
        id: list

        width: parent.width
        spacing: Tokens.t(4)

        Txt {
            visible: rows.count === 0
            width: parent.width
            text: "No places. Add one below, or put the usual ones back."
            color: Colours.label
            font.pixelSize: Tokens.font.small
            wrapMode: Text.Wrap
        }
        Repeater {
            id: rowsView

            model: rows

            Rectangle {
                id: row

                required property int index
                required property string path
                required property string name
                required property string icon

                function toName(): void {
                    nameBox.forceActiveFocus();
                    nameBox.selectAll();
                }

                objectName: "stationRow"
                width: list.width
                height: Tokens.t(34)
                color: grip.pressed ? Colours.surface1 : Colours.surface0
                border.width: 1
                border.color: grip.pressed ? Colours.coolant : Colours.edge

                Icon {
                    x: Tokens.t(6)
                    anchors.verticalCenter: parent.verticalCenter
                    text: "drag_indicator"
                    size: Tokens.ti(18)
                    color: grip.containsMouse || grip.pressed ? Colours.coolant : Colours.label
                }
                MouseArea {
                    id: grip

                    objectName: "stationGrip"
                    width: Tokens.t(30)
                    height: parent.height
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    onPressed: Sounds.play("tick")
                    onPositionChanged: mouse => {
                        if (!pressed)
                            return;
                        const y = mapToItem(list, mouse.x, mouse.y).y;
                        root.move(row.index, Math.max(0, Math.min(rows.count - 1, Math.floor(y / (row.height + list.spacing)))));
                    }
                    onReleased: root.write()
                    onCanceled: root.write()
                }
                Icon {
                    id: kind

                    x: Tokens.t(34)
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.icon
                    size: Tokens.ti(16)
                    color: Colours.label
                }
                SetField {
                    id: nameBox

                    objectName: "stationName"
                    x: kind.x + Tokens.t(26)
                    width: Math.round((parent.width - x - keys.width - Tokens.t(20)) * 0.42)
                    anchors.verticalCenter: parent.verticalCenter
                    hint: Files.placeName(row.path)
                    value: row.name
                    onPicked: text => {
                        // (nothing typed: its own name again)
                        rows.setProperty(row.index, "name", text.trim() || Files.placeName(row.path));
                        nameBox.sync();
                        root.write();
                    }
                }
                Txt {
                    x: nameBox.x + nameBox.width + Tokens.t(10)
                    width: keys.x - x - Tokens.t(10)
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.path === "trash:" ? "the trash" : FilePicker.tilde(row.path)
                    elide: Text.ElideMiddle
                    color: Colours.label
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.tiny
                }
                Row {
                    id: keys

                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.t(4)
                    anchors.verticalCenter: parent.verticalCenter

                    SetToolButton {
                        glyph: "arrow_upward"
                        tip: "Further up"
                        enabled: row.index > 0
                        onClicked: {
                            root.move(row.index, row.index - 1);
                            root.write();
                        }
                    }
                    SetToolButton {
                        glyph: "arrow_downward"
                        tip: "Further down"
                        enabled: row.index < rows.count - 1
                        onClicked: {
                            root.move(row.index, row.index + 1);
                            root.write();
                        }
                    }
                    SetToolButton {
                        objectName: "stationRemove"
                        glyph: "close"
                        tone: Colours.hazard
                        tip: "Out of the station (the folder stays)"
                        onClicked: Files.removeFromStation(row.path)
                    }
                }
            }
        }
    }

    SetGroup {
        width: parent.width
        title: "Add a place"

        contentItem: Column {
            spacing: Tokens.t(8)

            Item {
                width: parent.width
                height: newPath.implicitHeight

                SetField {
                    id: newPath

                    objectName: "stationNew"
                    width: parent.width - addKeys.width - Tokens.t(8)
                    scratch: true
                    hint: "A folder: /srv, ~/Projects"
                    onTextEdited: root.said = ""
                    Keys.onReturnPressed: root.add(text)
                    Keys.onEnterPressed: root.add(text)
                }
                Row {
                    id: addKeys

                    anchors.right: parent.right
                    spacing: Tokens.t(6)

                    // (the file picker does not ask another of itself)
                    BrowseKey {
                        visible: !root.win.here.picker
                        want: ({
                                caller: "files:station",
                                mode: "folder",
                                title: "A place for the station",
                                start: root.hereDir
                            })
                        onGot: answer => root.add(answer.path)
                    }
                    SetButton {
                        objectName: "stationAdd"
                        glyph: "add"
                        text: "ADD"
                        enabled: newPath.text.trim() !== ""
                        onClicked: root.add(newPath.text)
                    }
                }
            }
            Txt {
                objectName: "stationSaid"
                visible: text !== ""
                width: parent.width
                text: root.said
                color: Colours.accent
                font.pixelSize: Tokens.font.tiny
                wrapMode: Text.Wrap
            }
            // the folder shown, and the usual places taken out
            Flow {
                width: parent.width
                spacing: Tokens.t(6)

                SetButton {
                    objectName: "stationHere"
                    visible: root.hereDir !== "" && !Files.inStation(root.hereDir) && !root.unused.some(p => p.path === root.hereDir)
                    glyph: "my_location"
                    text: "THE FOLDER SHOWN"
                    tip: FilePicker.tilde(root.hereDir)
                    onClicked: Files.addToStation(root.hereDir)
                }
                Repeater {
                    model: root.unused

                    SetButton {
                        required property var modelData

                        glyph: modelData.icon
                        text: modelData.name
                        onClicked: Files.addToStation(modelData.path)
                    }
                }
            }
        }
    }
    SetButton {
        objectName: "stationReset"
        glyph: "restart_alt"
        text: "THE USUAL PLACES"
        tip: "Home, root, the trash and your own folders, as they came"
        enabled: Files.stationOwn
        onClicked: Files.setStation(null)
    }
}
