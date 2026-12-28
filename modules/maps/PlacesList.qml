// modules/maps/PlacesList.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// Down the left of the maps: the line a place is looked for in, what came of
// it, and the places you saved. A click or Enter goes to one; F2 renames a
// saved one and Delete takes it off the list, with a key to put it back.
Item {
    id: root

    // the row being renamed, by its number in Maps.places (-1: none)
    property int naming: -1
    // the keys are among these
    readonly property bool hasKeys: field.activeFocus || found.activeFocus || saved.activeFocus
    // something is half typed: the pointer leaves the keys where they are
    readonly property bool typing: naming >= 0 || (field.activeFocus && field.text.trim() !== "" && field.text.trim() !== Maps.asked)

    // the keys are to go back to the map
    signal done

    function search(): void {
        field.forceActiveFocus();
        field.selectAll();
    }
    // the list the keys were in last, for the pointer coming in
    function takeKeys(): void {
        if (hasKeys)
            return;
        if (Maps.hits.length > 0)
            found.forceActiveFocus();
        else if (saved.count > 0)
            saved.forceActiveFocus();
        else
            field.forceActiveFocus();
    }
    // rename the place just saved, its name ready to be typed over
    function nameNow(at: int): void {
        const row = Maps.list.findIndex(p => p.at === at);
        if (row < 0)
            return;
        saved.currentIndex = row;
        saved.positionViewAtIndex(row, ListView.Contain);
        naming = at;
    }

    Connections {
        target: Maps

        function onHitsChanged(): void {
            found.currentIndex = 0;
            // (Enter again takes the first. `focus`: the window may have
            // lost the keyboard meanwhile)
            if (Maps.hits.length > 0 && field.focus)
                found.forceActiveFocus();
        }
        function onPlacesChanged(): void {
            root.naming = -1;
        }
    }

    SetField {
        id: field

        objectName: "mapsSearch"
        width: parent.width
        scratch: true
        text: Maps.asked
        hint: "Find a place (Enter), or 51.5, -0.12"
        onAccepted: Maps.find(text)
        Keys.onDownPressed: Maps.hits.length > 0 ? found.forceActiveFocus() : saved.forceActiveFocus()
        Keys.onEscapePressed: {
            Maps.clear();
            root.done();
        }
    }

    // a row of either list
    component PlaceRow: Item {
        id: row

        required property int index
        property ListView view: null
        // (a list is a count of rows, and each asks for its own: a list
        // handed over whole would lose the row the keys are on at every
        // change)
        readonly property var place: view?.rows[index] ?? null
        property string glyph: ""
        property bool kept: false
        readonly property bool current: view?.currentIndex === index
        readonly property bool named: kept && root.naming === place?.at

        width: view?.width ?? 0
        height: Tokens.t(42)

        Rectangle {
            anchors.fill: parent
            color: row.current && row.view.activeFocus ? Colours.alpha(Colours.coolant, 0.12) : over.containsMouse ? Colours.plateRaised : "transparent"
        }
        Rectangle {
            visible: row.current && row.view.activeFocus
            width: 2
            height: parent.height
            color: Colours.coolant
        }
        MouseArea {
            id: over

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                row.view.currentIndex = row.index;
                row.view.forceActiveFocus();
                Sounds.play("key-down");
                Maps.go(row.place);
            }
        }
        Icon {
            id: badge

            x: Tokens.t(8)
            anchors.verticalCenter: parent.verticalCenter
            text: row.glyph
            size: Tokens.ti(17)
            color: row.current && row.view.activeFocus ? Colours.coolant : Colours.label
        }
        Column {
            x: badge.x + Tokens.t(26)
            anchors.verticalCenter: parent.verticalCenter
            width: (ends.visible ? ends.x : row.width) - x - Tokens.t(6)
            visible: !row.named
            spacing: Tokens.t(1)

            Txt {
                width: parent.width
                elide: Text.ElideRight
                text: row.place?.name ?? ""
                color: Colours.text
                font.pixelSize: Tokens.font.small
            }
            Txt {
                width: parent.width
                elide: Text.ElideRight
                text: row.place?.detail || (row.place ? Maps.written(row.place.lat, row.place.lon) : "")
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }
        }
        Row {
            id: ends

            anchors.right: parent.right
            anchors.rightMargin: Tokens.t(4)
            anchors.verticalCenter: parent.verticalCenter
            visible: row.kept && !row.named && (over.containsMouse || pencil.hovered || bin.hovered || (row.current && row.view.activeFocus))

            SetToolButton {
                id: pencil

                focusPolicy: Qt.NoFocus
                glyph: "edit"
                tip: "Rename  F2"
                onClicked: root.naming = row.place.at
            }
            SetToolButton {
                id: bin

                focusPolicy: Qt.NoFocus
                glyph: "delete"
                tone: Colours.hazard
                tip: "Off the list  Delete"
                onClicked: Maps.remove(row.place)
            }
        }
        Loader {
            x: badge.x + Tokens.t(24)
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - Tokens.t(6)
            active: row.named
            sourceComponent: SetField {
                objectName: "mapsName"
                scratch: true
                hint: "Its name"
                onAccepted: {
                    row.view.forceActiveFocus();
                    Maps.rename(row.place, text);
                    root.naming = -1;
                }
                // (left for something else in the window: what was typed is
                // taken. With the whole window left it waits)
                onActiveFocusChanged: if (!activeFocus && row.named && Window.active) {
                    Maps.rename(row.place, text);
                    root.naming = -1;
                }
                Keys.onEscapePressed: {
                    root.naming = -1;
                    row.view.forceActiveFocus();
                }
                Component.onCompleted: {
                    text = row.place.name;
                    forceActiveFocus();
                    selectAll();
                }
            }
        }
    }

    function keyed(view: ListView, event: var): void {
        const k = event.key;
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return;
        const last = view.count - 1;
        if (k === Qt.Key_Down || k === Qt.Key_J) {
            if (view === found && view.currentIndex >= last && saved.count > 0)
                saved.forceActiveFocus();
            else
                view.currentIndex = Math.min(last, view.currentIndex + 1);
        } else if (k === Qt.Key_Up || k === Qt.Key_K) {
            if (view.currentIndex > 0)
                view.currentIndex--;
            else if (view === saved && found.count > 0)
                found.forceActiveFocus();
            else
                field.forceActiveFocus();
        } else if (k === Qt.Key_G)
            view.currentIndex = event.modifiers & Qt.ShiftModifier ? last : 0;
        else if (k === Qt.Key_Slash)
            search();
        else if (k === Qt.Key_Escape && view === found) {
            Maps.clear();
            root.done();
        } else if (k === Qt.Key_Escape)
            root.done();
        else if (view.currentIndex < 0 || view.currentIndex > last)
            return;
        else if (k === Qt.Key_Return || k === Qt.Key_Enter)
            Maps.go(view.rows[view.currentIndex]);
        else if (view === saved && k === Qt.Key_F2)
            naming = view.rows[view.currentIndex].at;
        else if (view === saved && k === Qt.Key_Delete)
            Maps.remove(view.rows[view.currentIndex]);
        else
            return;
        event.accepted = true;
    }

    // ---- what was found ------------------------------------------------
    Txt {
        id: note

        objectName: "mapsSaid"
        y: field.height + Tokens.t(8)
        width: parent.width
        visible: text !== ""
        wrapMode: Text.Wrap
        text: Maps.searching ? "Looking" : Maps.said
        label: true
        color: Maps.searching ? Colours.coolant : Colours.hazard
        font.pixelSize: Tokens.font.tiny
    }
    ListView {
        id: found

        objectName: "mapsFound"
        y: note.y + (note.visible ? note.height + Tokens.t(6) : 0)
        width: parent.width
        height: Math.min(contentHeight, (root.height - y) * 0.55)
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        readonly property var rows: Maps.hits

        model: rows.length
        delegate: PlaceRow {
            view: found
            glyph: "location_on"
        }
        T.ScrollBar.vertical: SetScrollBar {}
        Keys.onPressed: event => root.keyed(found, event)

        Coast {
            target: found
        }
    }

    // ---- what was saved ------------------------------------------------
    Item {
        id: heading

        y: found.y + found.height + (found.height > 0 ? Tokens.t(10) : Tokens.t(4))
        width: parent.width
        height: Tokens.t(28)

        Txt {
            anchors.verticalCenter: parent.verticalCenter
            text: "Saved places"
            label: true
            font.pixelSize: Tokens.font.tiny
        }
        SetToolButton {
            objectName: "mapsPutBack"
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: Maps.removed !== null
            focusPolicy: Qt.NoFocus
            glyph: "undo"
            tone: Colours.hazard
            tip: "Put back " + (Maps.removed?.place?.name ?? "")
            onClicked: Maps.putBack()
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Colours.edge
        }
    }
    ListView {
        id: saved

        objectName: "mapsSaved"
        y: heading.y + heading.height + Tokens.t(4)
        width: parent.width
        height: root.height - y
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        readonly property var rows: Maps.list

        model: rows.length
        delegate: PlaceRow {
            view: saved
            glyph: "bookmark"
            kept: true
        }
        T.ScrollBar.vertical: SetScrollBar {}
        Keys.onPressed: event => root.keyed(saved, event)

        Coast {
            target: saved
        }
        Txt {
            visible: saved.count === 0
            y: Tokens.t(6)
            width: parent.width
            wrapMode: Text.Wrap
            text: "None yet. SAVE PLACE keeps the mark, or the middle of the map."
            color: Colours.label
            font.pixelSize: Tokens.font.small
        }
    }
}
