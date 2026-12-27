// modules/settings/SettingsWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQml
import QtQuick.Shapes
import QtQuick.Templates as T
import Quickshell
import qs.config
import qs.services
import qs.components

// SETTINGS: every key of shell.json in a window of its own, made as the
// darkroom is: a plate with the controls, and a tray that slides out from
// under each of its sides. At the left the parts of the shell, a tab each;
// at the right what the control under the pointer does, over the file as a
// tree and how much of it is off its default. The menus and their keys
// slide out of the key at the plate's top left, the search out of the one
// at its top right. It floats (services/Hypr.qml). A change is written to
// shell.json at once and the shell follows it live; Ctrl+Z takes it back.
//
//   criticality-shell ipc call settings toggle | open [section] | close
//
// What it shows comes from Schema.qml; the file is Store.qml's.
AppWindow {
    id: win

    app: "settings"
    shows: desk
    shapePlate: face
    shapeTrays: [tabTray, infoTray]

    // Afloat and drawn in its shape, the window has clear room for both
    // trays from the start, so sliding them never resizes the plate. As a
    // rectangle (no plugin, a tile, fullscreen) the plate fills it, and
    // gives a tray its room as it comes out. (As much on either side, so
    // the plate stands in the middle of the screen with both in.)
    readonly property real trayRoom: Math.max(tabTray.room, infoTray.room) * 2 + desk.margin * 2
    // (by what may be, not by how it stands now: the size it asks for goes
    // by it, and must not change as it is tiled by hand)
    minimumSize: shape.able ? Qt.size(Math.min(roomWidth, trayRoom + desk.least), Tokens.t(380)) : Qt.size(Tokens.t(480), Tokens.t(380))
    // settings.size is the plate's share of the screen, with the trays
    // beside it
    firstWidth: Math.min(roomWidth, Math.round((screen?.width ?? Tokens.t(2160)) * share + trayRoom))
    firstHeight: Math.min(roomHeight, Math.round((screen?.height ?? Tokens.t(1480)) * share + desk.margin * 2))

    Schema {
        id: plan
    }
    Store {
        id: book

        schema: plan
    }

    Connections {
        target: ShellState

        function onSettingsSectionRequested(): void {
            desk.asked();
        }
    }
    Component.onCompleted: desk.asked()

    Item {
        id: desk

        anchors.fill: parent

        // which tab: a section of the schema, or one past them for the
        // table of everything
        property int section: 0
        property int page: 0
        readonly property bool all: section >= plan.sections.length
        readonly property var here: all ? null : plan.sections[section]
        property string query: ""
        readonly property bool searching: query.trim() !== "" && !all
        // a page with an editor of its own in place of fields (Schema)
        readonly property string custom: !here || searching ? "" : here.pages[Math.min(page, here.pages.length - 1)].custom ?? ""
        // a page that is another window's pane (the network settings, the
        // displays, ...): it has the whole width, with no details beside it
        readonly property var panes: ({
                network: "../radios/NetworkPane.qml",
                bluetooth: "../radios/BluetoothPane.qml",
                displays: "../displays/DisplaysPane.qml",
                plant: "../plantroom/PlantPane.qml"
            })
        readonly property bool paned: custom in panes

        // ---- the trays -----------------------------------------------
        // the room round the plates
        readonly property real margin: Tokens.s(10)
        // the least the plate is worked at
        readonly property real least: Tokens.t(420)
        // out (both start in), where there is room for both beside the
        // plate...
        property bool tabbed: false
        property bool details: false
        readonly property bool both: width - (win.shape.afloat ? win.trayRoom : tabTray.room + infoTray.room + margin * 2) >= least
        // ...and where there is not, the one that is ("tabs", "details" or
        // "" for neither), and the one it put away
        readonly property bool one: width - margin * 2 - Math.max(tabTray.room, infoTray.room) >= least
        property string front: ""
        property string behind: ""
        readonly property bool tabsOut: both ? tabbed : front === "tabs"
        readonly property bool infoOut: !paned && (both ? details : front === "details")

        // what is out stays out as the window is made narrower, as far as
        // there is room; too narrow for a tray, both go in
        onOneChanged: settle()
        onBothChanged: if (!both)
            settle()
        function settle(): void {
            front = !one ? "" : tabbed ? "tabs" : details ? "details" : "";
            behind = one && tabbed && details ? "details" : "";
        }
        // a tray's key: out, or back in
        function turn(which: string): void {
            if (both) {
                if (which === "tabs")
                    tabbed = !tabbed;
                else
                    details = !details;
                return;
            }
            if (front === which) {
                front = behind;
                behind = "";
            } else {
                behind = front;
                front = which;
            }
            // (so they are out in a wider window too, and after a restart)
            tabbed = front === "tabs" || behind === "tabs";
            details = front === "details" || behind === "details";
        }

        // ---- the header's two slides ---------------------------------
        property bool menuOut: false
        property bool findOut: false

        function find(): void {
            if (all)
                section = 0;
            findOut = true;
            // (no room for both: the menus go in)
            if (!header.roomy)
                menuOut = false;
            search.forceActiveFocus();
            search.selectAll();
        }
        // put away, the search is over
        function found(): void {
            search.text = "";
            findOut = false;
        }
        // a section's tab
        function pick(i: int): void {
            section = i;
            page = 0;
            if (!both && !one) {
                front = "";
                tabbed = false;
            }
        }

        // (a page left behind no longer has the keyboard's setting on it)
        onSectionChanged: {
            focusKey = "";
            unhint();
        }
        onPageChanged: {
            focusKey = "";
            unhint();
        }

        // the setting under the pointer, the one with the keyboard, and
        // the one the view was last sent to
        property string pointKey: ""
        property string focusKey: ""
        property string flashKey: ""
        readonly property var shownField: plan.byKey[pointKey] ?? plan.byKey[focusKey] ?? null

        // the rows on show, by key (each FieldRow signs in)
        property var rows: ({})

        readonly property var fonts: Qt.fontFamilies()

        // what the middle pane lists
        readonly property var groups: {
            if (!here)
                return [];
            if (!searching)
                return here.pages[Math.min(page, here.pages.length - 1)].groups;
            const q = query.trim().toLowerCase();
            const out = [];
            // (by its part: Common has some of them again)
            for (const sec of plan.parts) {
                for (const p of sec.pages) {
                    for (const g of p.groups) {
                        const hits = g.fields.filter(fd => (fd.k + " " + fd.label + " " + fd.tip + " " + g.title).toLowerCase().includes(q));
                        if (hits.length > 0)
                            out.push({
                                title: sec.title + " · " + g.title,
                                fields: hits
                            });
                    }
                }
            }
            return out;
        }

        // (QML's JS has no flatMap)
        function shownFields(): var {
            return groups.reduce((all, g) => all.concat(g.fields), []);
        }
        function changedIn(fields: var): int {
            book.rev;
            return fields.filter(fd => !book.isDefault(fd.k)).length;
        }
        function sectionFields(i: int): var {
            return (plan.sections[i]?.pages ?? []).reduce((all, p) => p.groups.reduce((some, g) => some.concat(g.fields), all), []);
        }

        // what comes back with the window after a restart (AppWindow.shows):
        // the page and how far down it is, by the section's name, as a new
        // build may have others, and which trays are out
        function leaves(): var {
            return {
                section: all ? "all" : here.id,
                page: page,
                query: query,
                details: details,
                tabs: tabbed,
                down: downAt.at
            };
        }
        function takes(c: var): void {
            go(String(c.section ?? ""));
            page = all ? 0 : Math.max(0, Math.min(here.pages.length - 1, Number(c.page) || 0));
            search.text = String(c.query ?? "");
            findOut = query !== "";
            details = c.details === true;
            tabbed = c.tabs === true;
            settle();
            downAt.go(Number(c.down));
        }
        ScrollBack {
            id: downAt

            target: pane
        }
        // the section it was opened for, once: opened with none it is on
        // the first, Common
        function asked(): void {
            if (ShellState.settingsSection)
                go(ShellState.settingsSection);
            ShellState.settingsSection = "";
        }
        function go(name: string): void {
            const i = name === "all" ? plan.sections.length : plan.sections.findIndex(s => s.id === name);
            if (i >= 0) {
                section = i;
                page = 0;
            }
        }
        // bring a setting's control into view and light it
        function reveal(key: string): void {
            const fd = plan.byKey[key];
            if (!fd)
                return;
            query = "";
            found();
            section = fd.section;
            page = fd.page;
            tree.reveal(key);
            Qt.callLater(() => {
                const row = desk.rows[key];
                if (!row)
                    return;
                const y = row.mapToItem(pane.contentItem, 0, 0).y;
                pane.contentY = Math.max(0, Math.min(pane.contentHeight - pane.height, y - Tokens.t(60)));
                desk.flashKey = key;
                row.forceActiveFocus();
            });
        }

        // the tooltip over a setting's name
        function hint(item: Item, fd: var, hover: var): void {
            if (item) {
                tip.want = false;
                tip.fd = fd;
                tip.source = hover;
                tip.parent = item;
                tip.text = fd.tip + "\n" + fd.k;
                tip.want = true;
            } else if (tip.fd === fd) {
                tip.want = false;
            }
        }
        function unhint(): void {
            tip.want = false;
        }
        function menu(fd: var, item: Item, x: real, y: real): void {
            unhint();
            fieldMenu.fd = fd;
            fieldMenu.popup(item, x, y);
        }
        function resetPage(): void {
            book.resetAll(shownFields().map(fd => fd.k));
        }
        function copy(text: string): void {
            Quickshell.clipboardText = text;
        }

        SetTip {
            id: tip

            property var fd: null
        }

        SetMenu {
            id: fieldMenu

            property var fd: null
            readonly property bool changed: {
                book.rev;
                return !!fd && !book.isDefault(fd.k);
            }
            readonly property bool hosted: !!fd && book.hosted(fd.k)

            // (it stays on the plates: the clear room beside them is not
            // the window's to the pointer)
            leftMargin: (win.shape.afloat && !desk.tabsOut ? plate.x : desk.margin) * win.appZoom
            rightMargin: (win.shape.afloat && !desk.infoOut ? desk.width - plate.x - plate.width : desk.margin) * win.appZoom
            topMargin: desk.margin * win.appZoom
            bottomMargin: desk.margin * win.appZoom

            T.Action {
                text: "Reset to default"
                enabled: fieldMenu.changed && !book.readOnly
                onTriggered: book.reset(fieldMenu.fd.k)
            }
            // a value of this machine's own (hosts.<name>), or the shared
            // one again
            T.Action {
                text: fieldMenu.hosted ? "Back to the shared value" : "Only on this machine (" + book.host + ")"
                enabled: !!fieldMenu.fd && !book.readOnly && book.host !== "" && fieldMenu.fd.k !== "hosts"
                onTriggered: fieldMenu.hosted ? book.shared(fieldMenu.fd.k) : book.hostOnly(fieldMenu.fd.k)
            }
            SetMenuSeparator {}
            T.Action {
                text: "Copy key"
                onTriggered: desk.copy(fieldMenu.fd.k)
            }
            T.Action {
                text: "Copy value"
                onTriggered: desk.copy(JSON.stringify(book.value(fieldMenu.fd.k)))
            }
            T.Action {
                text: "Copy default"
                onTriggered: desk.copy(JSON.stringify(fieldMenu.fd.d))
            }
            SetMenuSeparator {}
            T.Action {
                text: "Show in the outline"
                enabled: desk.infoOut
                onTriggered: tree.reveal(fieldMenu.fd.k)
            }
        }

        // ---- the sections: tabs, on the left tray ----------------------
        SideTray {
            id: tabTray

            objectName: "settingsTabTray"
            side: "left"
            beside: plate
            wide: Tokens.t(186)
            out: desk.tabsOut
            glides: win.backingWindowVisible

            SetTabBar {
                id: tabs

                anchors.fill: parent
                vertical: true
                // (the tabs don't drive the section: a click asks for it,
                // and the bar is set from it, so the menu and a search
                // hit move it too)
                function follow(): void {
                    if (currentIndex !== desk.section)
                        currentIndex = desk.section;
                }
                onCountChanged: follow()
                onCurrentIndexChanged: follow()

                Connections {
                    target: desk

                    function onSectionChanged(): void {
                        tabs.follow();
                    }
                }

                Repeater {
                    model: plan.sections

                    SetTabButton {
                        required property var modelData
                        required property int index
                        readonly property int off: desk.changedIn(desk.sectionFields(index))

                        width: tabs.width
                        vertical: true
                        text: modelData.title
                        glyph: modelData.icon
                        note: off > 0 ? String(off) : ""
                        onClicked: desk.pick(index)
                    }
                }
                SetTabButton {
                    onClicked: desk.pick(plan.sections.length)
                    width: tabs.width
                    vertical: true
                    text: "All settings"
                    glyph: "table_rows"
                    tone: Colours.hazard
                    note: book.changed > 0 ? String(book.changed) : ""
                }
            }
        }

        // ---- the plate -------------------------------------------------
        Item {
            id: plate

            objectName: "settingsPlate"
            // the trays have their room beside it, out or in
            readonly property bool clear: win.shape.afloat && desk.both
            readonly property real leftRoom: clear ? win.trayRoom / 2 - desk.margin : tabTray.room * tabTray.slid
            readonly property real rightRoom: clear ? leftRoom : infoTray.room * infoTray.slid
            readonly property real pad: Tokens.s(14)

            z: 1
            x: Math.round(desk.margin + leftRoom)
            y: desk.margin
            width: Math.round(desk.width - desk.margin * 2 - leftRoom - rightRoom)
            height: Math.round(desk.height - desk.margin * 2)

            // edged as the darkroom's: one device pixel of the accent
            CutBox {
                id: face

                anchors.fill: parent
                tl: Tokens.s(12)
                br: Tokens.s(12)
                color: Colours.alpha(Colours.plate, 0.97)
                borderColor: Colours.alpha(Colours.accent, 0.9)
                borderWidth: 1 / (win.screen?.devicePixelRatio || 1)
            }

            // ---- header: the menus out of one key, the search out of the
            // other, each from behind it
            Item {
                id: header

                readonly property real gap: Tokens.t(6)
                // the room between the two keys, and whether it holds both
                readonly property real between: findKey.x - menuKey.x - menuKey.width - gap * 2
                readonly property bool roomy: between >= menuBar.implicitWidth + gap + Tokens.t(200)

                x: plate.pad
                y: Tokens.s(12)
                width: parent.width - x * 2
                height: menuKey.height

                Key {
                    id: menuKey

                    objectName: "settingsMenuKey"
                    width: Tokens.t(34)
                    height: Tokens.t(32)
                    icon: "menu"
                    iconSize: Tokens.ti(18)
                    latch: true
                    lit: desk.menuOut
                    lamp: Colours.coolant
                    onClicked: {
                        desk.menuOut = !desk.menuOut;
                        if (!desk.menuOut)
                            menuBar.dismissAll();
                    }

                    SetTip {
                        want: menuKey.hovered && !menuKey.pressed
                        text: "Menus and tools"
                    }
                }
                Item {
                    id: slot

                    objectName: "settingsMenus"
                    readonly property real room: header.between - (finder.goal > 0 ? finder.goal + header.gap : 0)
                    readonly property real goal: desk.menuOut ? Math.max(0, Math.min(options.implicitWidth, room)) : 0

                    x: menuKey.width + header.gap
                    width: goal
                    height: header.height
                    clip: true
                    visible: goal > 0 || width > 0

                    Behavior on width {
                        enabled: win.backingWindowVisible
                        Anim {}
                    }

                    Row {
                        id: options

                        x: Math.min(0, slot.width - Math.min(options.implicitWidth, slot.room))
                        anchors.verticalCenter: parent.verticalCenter

                        SetMenuBar {
                            id: menuBar

                            background: null

                            SetMenu {
                                title: "File"
                                onTaken: desk.menuOut = false

                                T.Action {
                                    text: "Open shell.json in an editor"
                                    shortcut: "Ctrl+O"
                                    onTriggered: Quickshell.execDetached(["xdg-open", Config.path])
                                }
                                T.Action {
                                    text: "Copy the file's path"
                                    onTriggered: desk.copy(Config.path)
                                }
                                T.Action {
                                    text: "Read it again"
                                    shortcut: "F5"
                                    onTriggered: book.reload()
                                }
                                SetMenuSeparator {}
                                T.Action {
                                    text: "Close"
                                    shortcut: "Ctrl+W"
                                    onTriggered: ShellState.settingsOpen = false
                                }
                            }
                            SetMenu {
                                title: "Edit"
                                onTaken: desk.menuOut = false

                                T.Action {
                                    id: undoAction

                                    text: "Undo"
                                    shortcut: "Ctrl+Z"
                                    enabled: book.canUndo && !book.readOnly
                                    onTriggered: book.undo()
                                }
                                T.Action {
                                    id: redoAction

                                    text: "Redo"
                                    shortcut: "Ctrl+Shift+Z"
                                    enabled: book.canRedo && !book.readOnly
                                    onTriggered: book.redo()
                                }
                                SetMenuSeparator {}
                                T.Action {
                                    id: resetPageAction

                                    text: desk.searching ? "Reset what was found" : "Reset this page"
                                    enabled: !desk.all && !book.readOnly && desk.changedIn(desk.shownFields()) > 0
                                    onTriggered: desk.resetPage()
                                }
                                T.Action {
                                    text: "Reset this section"
                                    enabled: !desk.all && !book.readOnly && desk.changedIn(desk.sectionFields(desk.section)) > 0
                                    onTriggered: book.resetAll(desk.sectionFields(desk.section).map(fd => fd.k))
                                }
                                T.Action {
                                    text: "Reset everything"
                                    enabled: !book.readOnly && book.changed > 0
                                    onTriggered: confirm.open()
                                }
                                SetMenuSeparator {}
                                T.Action {
                                    text: "Find a setting"
                                    shortcut: "Ctrl+F"
                                    onTriggered: desk.find()
                                }
                            }
                            SetMenu {
                                title: "View"
                                onTaken: desk.menuOut = false

                                T.Action {
                                    text: "Sections"
                                    shortcut: "F8"
                                    checkable: true
                                    checked: desk.tabsOut
                                    // (a checkable action unbinds its own `checked`)
                                    onTriggered: {
                                        desk.turn("tabs");
                                        checked = Qt.binding(() => desk.tabsOut);
                                    }
                                }
                                T.Action {
                                    text: "Details"
                                    shortcut: "F9"
                                    enabled: !desk.paned
                                    checkable: true
                                    checked: desk.infoOut
                                    onTriggered: {
                                        desk.turn("details");
                                        checked = Qt.binding(() => desk.infoOut);
                                    }
                                }
                                T.Action {
                                    text: "All settings"
                                    shortcut: "Ctrl+L"
                                    checkable: true
                                    checked: desk.all
                                    onTriggered: {
                                        desk.section = checked ? plan.sections.length : 0;
                                        checked = Qt.binding(() => desk.all);
                                    }
                                }
                                SetMenuSeparator {}
                                SetMenu {
                                    id: goMenu

                                    title: "Go to"
                                    onTaken: desk.menuOut = false

                                    Instantiator {
                                        model: plan.sections
                                        delegate: T.Action {
                                            required property var modelData
                                            required property int index

                                            text: modelData.title
                                            shortcut: index < 9 ? "Alt+" + (index + 1) : ""
                                            checkable: true
                                            checked: desk.section === index
                                            onTriggered: {
                                                desk.pick(index);
                                                checked = Qt.binding(() => desk.section === index);
                                            }
                                        }
                                        onObjectAdded: (index, object) => goMenu.insertAction(index, object)
                                        onObjectRemoved: (index, object) => goMenu.removeAction(object)
                                    }
                                }
                            }
                            SetMenu {
                                title: "Help"
                                onTaken: desk.menuOut = false

                                T.Action {
                                    text: "About these settings"
                                    onTriggered: about.open()
                                }
                            }
                        }
                        // the tools, a group at a time as far as there is
                        // room (each is a row of the menus too)
                        ToolGroup {
                            id: undoTools

                            visible: menuBar.implicitWidth + implicitWidth <= slot.room

                            SetToolButton {
                                objectName: "settingsUndo"
                                glyph: "undo"
                                tip: "Undo (Ctrl+Z)"
                                action: undoAction
                            }
                            SetToolButton {
                                glyph: "redo"
                                tip: "Redo (Ctrl+Shift+Z)"
                                action: redoAction
                            }
                        }
                        ToolGroup {
                            id: fileTools

                            visible: undoTools.visible && menuBar.implicitWidth + undoTools.implicitWidth + implicitWidth <= slot.room

                            SetToolButton {
                                glyph: "restart_alt"
                                tone: Colours.hazard
                                tip: "Put this page back to its defaults"
                                action: resetPageAction
                            }
                            SetToolButton {
                                glyph: "sync"
                                tip: "Read shell.json again (F5)"
                                onClicked: book.reload()
                            }
                            SetToolButton {
                                glyph: "edit_document"
                                tip: "Open shell.json in an editor (Ctrl+O)"
                                onClicked: Quickshell.execDetached(["xdg-open", Config.path])
                            }
                        }
                        ToolGroup {
                            visible: fileTools.visible && menuBar.implicitWidth + undoTools.implicitWidth + fileTools.implicitWidth + implicitWidth <= slot.room

                            SetToolButton {
                                glyph: "table_rows"
                                tip: "Every setting in one table (Ctrl+L)"
                                // (lit from the state; the click sets that)
                                checked: desk.all
                                onClicked: desk.section = desk.all ? 0 : plan.sections.length
                            }
                            SetToolButton {
                                glyph: "right_panel_open"
                                tip: "Details (F9)"
                                enabled: !desk.paned
                                // (lit from the state; the click sets that)
                                checked: desk.infoOut
                                onClicked: desk.turn("details")
                            }
                        }
                    }
                }

                Item {
                    id: finder

                    objectName: "settingsFinder"
                    // (menus out and no room for both: it waits behind its
                    // key, with what was typed)
                    readonly property real goal: !desk.findOut || (desk.menuOut && !header.roomy) ? 0 : Math.max(0, Math.min(Tokens.t(280), header.between - (desk.menuOut ? menuBar.implicitWidth + header.gap : 0)))
                    // (as wide going in as it was out)
                    property real held: goal
                    onGoalChanged: if (goal > 0)
                        held = goal

                    anchors.right: findKey.left
                    anchors.rightMargin: header.gap
                    width: goal
                    height: header.height
                    clip: true
                    visible: goal > 0 || width > 0

                    Behavior on width {
                        enabled: win.backingWindowVisible
                        Anim {}
                    }

                    SetField {
                        id: search

                        objectName: "settingsSearch"
                        anchors.verticalCenter: parent.verticalCenter
                        width: finder.held - clearKey.width - Tokens.t(4)
                        scratch: true
                        hint: "find a setting  (Ctrl+F)"
                        onTextChanged: desk.query = text
                        // (Escape clears it, and then puts it away)
                        Keys.onEscapePressed: {
                            if (text !== "") {
                                text = "";
                            } else {
                                desk.found();
                                desk.forceActiveFocus();
                            }
                        }
                    }
                    SetToolButton {
                        id: clearKey

                        objectName: "settingsSearchClear"
                        anchors.left: search.right
                        anchors.leftMargin: Tokens.t(4)
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: "close"
                        tip: "Clear the search and put it away"
                        onClicked: desk.found()
                    }
                }
                Key {
                    id: findKey

                    objectName: "settingsFindKey"
                    x: parent.width - width
                    width: Tokens.t(34)
                    height: menuKey.height
                    icon: "search"
                    iconSize: Tokens.ti(18)
                    latch: true
                    lit: desk.findOut
                    lamp: Colours.coolant
                    onClicked: finder.goal > 0 ? desk.found() : desk.find()

                    SetTip {
                        want: findKey.hovered && !findKey.pressed
                        text: "Find a setting (Ctrl+F)"
                    }
                }
            }

            // can't be written: say so, over stripes
            Item {
                id: banner

                readonly property bool on: book.readOnly || book.broken !== ""

                visible: on
                y: header.y + header.height + Tokens.s(8)
                width: parent.width
                height: on ? Tokens.t(34) : 0

                HazardStripes {
                    width: parent.width
                    height: Tokens.t(5)
                    colour: book.broken ? Colours.accent : Colours.hazard
                }
                Txt {
                    x: Tokens.t(16)
                    y: Tokens.t(5)
                    width: parent.width - x * 2
                    height: parent.height - y
                    text: book.broken ? "shell.json isn't valid JSON (" + book.broken + "): nothing is written until it is mended." : "shell.json can't be written here (a file managed by Home Manager, say): the settings are shown, not changed."
                    color: book.broken ? Colours.accent : Colours.hazard
                    font.pixelSize: Tokens.font.tiny
                    elide: Text.ElideRight
                }
            }

            // ---- heading: the section, between the trays' keys, its pages
            // under it
            Item {
                id: heading

                readonly property real titleHeight: Tokens.t(46)

                y: banner.y + banner.height
                width: parent.width
                height: titleHeight + (pages.visible ? pages.height + Tokens.t(2) : 0) + (desk.all ? tools.height + Tokens.t(10) : 0)

                TrayKey {
                    id: tabKey

                    objectName: "settingsTabKey"
                    x: plate.pad
                    side: "left"
                    name: "Sections"
                    out: desk.tabsOut
                    tip: out ? "Sections in (F8)" : "Sections out (F8)"
                    onClicked: desk.turn("tabs")
                }
                TrayKey {
                    id: infoKey

                    objectName: "settingsInfoKey"
                    x: parent.width - plate.pad - width
                    enabled: !desk.paned
                    side: "right"
                    name: "Details"
                    out: desk.infoOut
                    tip: out ? "Details in (F9)" : "Details out (F9)"
                    onClicked: desk.turn("details")
                }
                Row {
                    id: titled

                    readonly property real room: heading.width - (plate.pad + Math.max(tabKey.width, infoKey.width) + Tokens.t(10)) * 2

                    x: Math.round((parent.width - width) / 2)
                    height: Tokens.t(36)
                    spacing: Tokens.t(14)

                    Txt {
                        id: headline

                        objectName: "settingsTitle"
                        height: parent.height
                        width: Math.min(implicitWidth, titled.room)
                        elide: Text.ElideRight
                        text: desk.all ? "All settings" : desk.searching ? "Found" : desk.here?.title ?? ""
                        label: true
                        color: Colours.bright
                        font.pixelSize: Tokens.font.large
                        font.weight: Font.Bold
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Txt {
                        id: counted

                        objectName: "tableCount"
                        height: parent.height
                        width: Math.max(0, Math.min(implicitWidth, titled.room - headline.width - titled.spacing))
                        elide: Text.ElideRight
                        visible: desk.searching || desk.all
                        text: desk.all ? table.rows.length + " of " + plan.fields.length : desk.groups.reduce((n, g) => n + g.fields.length, 0) + " for \"" + desk.query.trim() + "\""
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                    }
                }
                // the pages of a section: tabs under its name
                SetTabBar {
                    id: pages

                    visible: !!desk.here && !desk.searching && desk.here.pages.length > 1
                    x: Math.round((parent.width - width) / 2)
                    anchors.bottom: parent.bottom
                    // all the tabs side by side (worked out from the
                    // titles: the template's own content width follows
                    // the width the bar is given)
                    readonly property real natural: !desk.here ? 0 : desk.here.pages.reduce((w, p) => w + Math.ceil(tabFace.advanceWidth(p.title.toUpperCase()) + 1.3 * p.title.length) + Tokens.t(14) * 2 + 2, 0)

                    // as wide as the plate at the most: more tabs than fit
                    // scroll sideways (the bar's list clips, and brings the
                    // lit tab into view)
                    width: Math.min(natural, parent.width - plate.pad * 2)

                    FontMetrics {
                        id: tabFace

                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.tiny
                        font.letterSpacing: 1.3
                        font.weight: Font.Bold
                    }
                    function follow(): void {
                        if (count > desk.page && currentIndex !== desk.page)
                            currentIndex = desk.page;
                    }
                    // (new tabs for a new section: the bar only lights
                    // one when its index changes, so make it)
                    onCountChanged: currentIndex = -1
                    onCurrentIndexChanged: follow()

                    Connections {
                        target: desk

                        function onPageChanged(): void {
                            pages.follow();
                        }
                    }

                    Repeater {
                        model: desk.here?.pages ?? []

                        SetTabButton {
                            required property var modelData
                            required property int index

                            // its own width: left to the bar, the tabs
                            // share its width equally whatever they say
                            width: implicitWidth
                            text: modelData.title
                            onClicked: desk.page = index
                        }
                    }
                }
                // the table's own filter, under the title: the tick at the
                // left and the field at the right, or a row each where one
                // has no room for both
                Item {
                    id: tools

                    readonly property real gap: Tokens.t(12)
                    readonly property bool twoRows: width < changedOnly.implicitWidth + gap + Tokens.t(110)

                    visible: desk.all
                    x: Tokens.t(18)
                    y: heading.titleHeight
                    width: parent.width - x * 2
                    height: twoRows ? changedOnly.height + Tokens.t(6) + tableFilter.height : Math.max(changedOnly.height, tableFilter.height)

                    SetCheck {
                        id: changedOnly

                        objectName: "tableChangedOnly"
                        y: tools.twoRows ? 0 : Math.round((parent.height - height) / 2)
                        width: Math.min(implicitWidth, parent.width)
                        text: "Only what is off its default"
                    }
                    SetField {
                        id: tableFilter

                        objectName: "tableFilter"
                        x: tools.twoRows ? 0 : parent.width - width
                        y: parent.height - height
                        width: tools.twoRows ? parent.width : Math.min(Tokens.t(220), parent.width - changedOnly.width - tools.gap)
                        scratch: true
                        hint: "filter"
                        Keys.onEscapePressed: text = ""
                    }
                }
                Rectangle {
                    x: plate.pad
                    anchors.bottom: parent.bottom
                    width: parent.width - x * 2
                    height: 1
                    color: Colours.edge
                }
            }

            // ---- the controls ----------------------------------------
            Item {
                id: floor

                x: Tokens.s(4)
                width: parent.width - x * 2
                anchors.top: heading.bottom
                anchors.bottom: foot.top

                AllTable {
                    id: table

                    visible: desk.all
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: Tokens.t(12)
                    store: book
                    schema: plan
                    filter: tableFilter.text
                    changedOnly: changedOnly.checked
                    onChosen: key => desk.reveal(key)
                }

                Txt {
                    visible: desk.searching && desk.groups.length === 0
                    anchors.centerIn: pane
                    text: "No setting matches \"" + desk.query.trim() + "\""
                    color: Colours.label
                    font.pixelSize: Tokens.font.small
                }

                Loader {
                    active: desk.custom === "scheme"
                    visible: active
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width

                    sourceComponent: SchemeEditor {}
                }

                Loader {
                    active: desk.custom === "soundmap"
                    visible: active
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width

                    sourceComponent: SoundMapEditor {
                        store: book
                    }
                }

                // (by path: those modules use this one's controls, so
                // importing them here would go round in a circle)
                Loader {
                    active: desk.paned
                    visible: active
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width
                    clip: true
                    source: desk.paned ? Qt.resolvedUrl(desk.panes[desk.custom]) : ""
                }

                Flickable {
                    id: pane

                    visible: !desk.all && !desk.custom
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width
                    contentHeight: body.height + Tokens.t(18) * 2
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    // (what the tip was for has moved from under the pointer)
                    onContentYChanged: desk.unhint()

                    T.ScrollBar.vertical: SetScrollBar {}

                    Column {
                        id: body

                        x: Tokens.t(18)
                        y: Tokens.t(18)
                        width: pane.width - Tokens.t(18) * 2 - Tokens.t(6)
                        spacing: Tokens.t(16)

                        Repeater {
                            model: desk.groups

                            SetGroup {
                                id: group

                                required property var modelData
                                readonly property int off: desk.changedIn(modelData.fields)

                                width: body.width
                                title: modelData.title + (off > 0 ? "  ·  " + off + " changed" : "")
                                tone: off > 0 ? Colours.hazard : Colours.label

                                Flow {
                                    id: flow

                                    width: group.availableWidth
                                    spacing: Tokens.t(6)

                                    Repeater {
                                        model: group.modelData.fields

                                        FieldRow {
                                            id: fieldRow

                                            required property var modelData

                                            fd: modelData
                                            store: book
                                            ui: desk
                                            // tick boxes two to a line, where there is room
                                            width: fd.kind === "check" && flow.width > Tokens.t(520) ? Math.floor((flow.width - flow.spacing) / 2) : flow.width

                                            Component.onCompleted: desk.rows[fd.k] = fieldRow
                                            Component.onDestruction: if (desk.rows[fd.k] === fieldRow)
                                                delete desk.rows[fd.k]
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Coast {
                        target: pane
                    }
                }
            }

            // ---- foot: how the file stands, and where it is -------------
            Item {
                id: foot

                objectName: "settingsFoot"
                x: plate.pad
                anchors.bottom: parent.bottom
                width: parent.width - x * 2
                height: Tokens.t(30)

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Colours.edge
                }
                Rectangle {
                    id: lamp

                    x: Tokens.t(4)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.t(7)
                    height: Tokens.t(7)
                    radius: width / 2
                    color: book.broken ? Colours.accent : book.readOnly ? Colours.hazard : book.pending ? Colours.coolant : Colours.uranium
                }
                Txt {
                    anchors.left: lamp.right
                    anchors.leftMargin: Tokens.t(8)
                    anchors.right: parent.right
                    anchors.rightMargin: face.br
                    height: parent.height
                    text: (book.broken ? "NOT JSON" : book.readOnly ? "READ ONLY" : book.pending ? "WRITING" : book.savedAt > 0 ? "SAVED " + Qt.formatTime(new Date(book.savedAt), "hh:mm:ss") : "LIVE") + "  ·  " + Config.path
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: 0.6
                    elide: Text.ElideMiddle
                }
            }
        }

        // ---- what a setting does, over the file as a tree: the right tray
        SideTray {
            id: infoTray

            objectName: "settingsInfoTray"
            side: "right"
            beside: plate
            wide: Tokens.t(250)
            out: desk.infoOut
            glides: win.backingWindowVisible

            SetSplit {
                anchors.fill: parent
                anchors.bottomMargin: tally.height + Tokens.t(10)
                orientation: Qt.Vertical

                Rectangle {
                    T.SplitView.preferredHeight: Tokens.t(250)
                    T.SplitView.minimumHeight: Tokens.t(120)
                    color: "transparent"
                    clip: true

                    Column {
                        id: sheet

                        readonly property var fd: desk.shownField
                        readonly property bool hosted: !!fd && book.hosted(fd.k)

                        width: parent.width
                        spacing: Tokens.t(8)

                        Txt {
                            text: "Details"
                            label: true
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                            font.weight: Font.Bold
                        }
                        Txt {
                            width: parent.width
                            visible: !sheet.fd
                            text: "Point at a setting, or Tab to one, to read what it does."
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.small
                            wrapMode: Text.Wrap
                        }
                        Txt {
                            width: parent.width
                            visible: !!sheet.fd
                            text: sheet.fd?.label ?? ""
                            color: Colours.bright
                            font.pixelSize: Tokens.font.body
                            font.weight: Font.Bold
                            wrapMode: Text.Wrap
                        }
                        Txt {
                            width: parent.width
                            visible: !!sheet.fd
                            text: sheet.fd?.k ?? ""
                            color: Colours.coolant
                            font.pixelSize: Tokens.font.tiny
                            wrapMode: Text.WrapAnywhere
                        }
                        Txt {
                            width: parent.width
                            visible: !!sheet.fd
                            text: sheet.fd?.tip ?? ""
                            color: Colours.text
                            font.pixelSize: Tokens.font.small
                            wrapMode: Text.Wrap
                            lineHeight: 1.15
                        }
                        Txt {
                            width: parent.width
                            visible: !!sheet.fd
                            text: sheet.fd ? "Default  " + JSON.stringify(sheet.fd.d) : ""
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                            wrapMode: Text.WrapAnywhere
                            maximumLineCount: 3
                            elide: Text.ElideRight
                        }
                        Txt {
                            width: parent.width
                            visible: sheet.hosted
                            text: sheet.hosted ? "HOST  " + book.host + " has its own value. The others have " + JSON.stringify(book.sharedValue(sheet.fd.k)) : ""
                            color: Colours.coolant
                            font.pixelSize: Tokens.font.tiny
                            wrapMode: Text.WrapAnywhere
                            maximumLineCount: 3
                            elide: Text.ElideRight
                        }
                        SetButton {
                            visible: !!sheet.fd
                            text: "Reset to default"
                            glyph: "restart_alt"
                            tone: Colours.hazard
                            enabled: {
                                book.rev;
                                return !!sheet.fd && !book.readOnly && !book.isDefault(sheet.fd.k);
                            }
                            onClicked: book.reset(sheet.fd.k)
                        }
                        SetButton {
                            visible: !!sheet.fd && book.host !== "" && sheet.fd.k !== "hosts"
                            text: sheet.hosted ? "Back to the shared value" : "Only on this machine"
                            glyph: sheet.hosted ? "public" : "computer"
                            enabled: !book.readOnly
                            onClicked: sheet.hosted ? book.shared(sheet.fd.k) : book.hostOnly(sheet.fd.k)
                        }
                    }
                }

                Rectangle {
                    T.SplitView.fillHeight: true
                    T.SplitView.minimumHeight: Tokens.t(76)
                    color: "transparent"

                    Txt {
                        id: treeTitle

                        y: Tokens.t(8)
                        text: "shell.json"
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                        font.weight: Font.Bold
                        font.letterSpacing: Tokens.font.tracking
                    }
                    OutlineTree {
                        id: tree

                        objectName: "settingsTree"
                        anchors.fill: parent
                        anchors.topMargin: Tokens.t(30)
                        store: book
                        schema: plan
                        onChosen: key => desk.reveal(key)
                    }
                }
            }
            // how much of the file is off its default
            Column {
                id: tally

                objectName: "settingsTally"
                anchors.bottom: parent.bottom
                width: parent.width
                spacing: Tokens.t(6)

                Txt {
                    text: book.changed + " OF " + plan.fields.length + " OFF DEFAULT"
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: 0.6
                }
                SetProgress {
                    width: parent.width
                    tone: Colours.hazard
                    value: book.changed / Math.max(1, plan.fields.length)
                }
            }
        }

        Sheet {
            id: confirm

            implicitHeight: asked.height + padding * 2

            contentItem: Item {
                Column {
                    id: asked

                    width: parent.width
                    spacing: Tokens.t(14)

                    Txt {
                        text: "Reset everything"
                        label: true
                        color: Colours.hazard
                        font.pixelSize: Tokens.font.small
                        font.weight: Font.Bold
                    }
                    Txt {
                        width: parent.width
                        text: book.changed + " settings go back to their defaults. Ctrl+Z brings them back."
                        font.pixelSize: Tokens.font.small
                        wrapMode: Text.Wrap
                    }
                    Row {
                        anchors.right: parent.right
                        spacing: Tokens.t(8)

                        SetButton {
                            text: "Cancel"
                            onClicked: confirm.close()
                        }
                        SetButton {
                            text: "Reset"
                            glyph: "restart_alt"
                            tone: Colours.accent
                            onClicked: {
                                book.resetAll(plan.fields.map(fd => fd.k));
                                confirm.close();
                            }
                        }
                    }
                }
            }
        }

        Sheet {
            id: about

            implicitHeight: told.height + padding * 2

            contentItem: Item {
                Column {
                    id: told

                    width: parent.width
                    spacing: Tokens.t(12)

                    Txt {
                        text: "Shell settings"
                        label: true
                        color: Colours.hazard
                        font.pixelSize: Tokens.font.small
                        font.weight: Font.Bold
                    }
                    Txt {
                        width: parent.width
                        text: "Every key of shell.json. A change is written to the file at once and the shell follows it live; a key the file doesn't hold reads as its default.\n\nAn amber diamond marks a setting that is off its default. Right-click one for its menu; point at its name to read what it does."
                        font.pixelSize: Tokens.font.small
                        wrapMode: Text.Wrap
                        lineHeight: 1.15
                    }
                    Txt {
                        width: parent.width
                        text: Config.path
                        color: Colours.coolant
                        font.pixelSize: Tokens.font.tiny
                        wrapMode: Text.WrapAnywhere
                    }
                    SetButton {
                        anchors.right: parent.right
                        text: "Close"
                        onClicked: about.close()
                    }
                }
            }
        }
    }

    // a tray's key, at the plate's top corner on its side: the arrow
    // points the way the tray will go, and the tray's name under it is lit
    // while it is out
    component TrayKey: Item {
        id: trayKey

        property string side: "left"
        property string name: ""
        property bool out: false
        property string tip: ""
        signal clicked

        width: Math.max(cap.width, word.implicitWidth)
        height: word.y + word.height

        Key {
            id: cap

            x: trayKey.side === "left" ? 0 : trayKey.width - width
            width: Tokens.t(34)
            height: Tokens.t(28)
            icon: (trayKey.side === "left") === trayKey.out ? "arrow_forward" : "arrow_back"
            iconSize: Tokens.ti(16)
            onClicked: trayKey.clicked()

            SetTip {
                want: cap.hovered && !cap.pressed
                text: trayKey.tip
            }
        }
        Txt {
            id: word

            objectName: "trayName"
            x: trayKey.side === "left" ? 0 : trayKey.width - width
            y: cap.height + Tokens.t(2)
            text: trayKey.name
            label: true
            color: !trayKey.enabled ? Colours.surface2 : trayKey.out ? Colours.coolant : beneath.containsMouse ? Colours.bright : Colours.label
            font.pixelSize: Tokens.font.tiny
            font.weight: Font.Bold
            font.letterSpacing: 0.6

            // (the word is the key's too)
            MouseArea {
                id: beneath

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: cap.byHand()
            }
        }
    }

    // a few tool buttons with a line before them
    component ToolGroup: Row {
        spacing: Tokens.t(2)

        Item {
            width: Tokens.t(13)
            height: Tokens.t(26)

            Rectangle {
                anchors.centerIn: parent
                width: 1
                height: Tokens.t(16)
                color: Colours.edgeStrong
            }
        }
    }
    // ---- dialogs -------------------------------------------------
    component Sheet: T.Popup {
        id: dialog

        // over the middle of the plate
        parent: T.Overlay.overlay
        x: Math.round((plate.x + plate.width / 2) * win.appZoom - width / 2)
        y: Math.round((plate.y + plate.height / 2) * win.appZoom - height / 2)
        width: Tokens.t(420)
        padding: Tokens.t(18)
        modal: true
        focus: true
        closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside

        // (the plates alone go dim, not the clear room round them)
        T.Overlay.modal: Item {
            Rectangle {
                visible: !win.seeThrough
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.55)
            }
            Shape {
                visible: win.seeThrough
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    fillColor: Qt.rgba(0, 0, 0, 0.55)
                    strokeWidth: -1

                    PathPolyline {
                        path: win.seeThrough && win.shape.points.length > 0 ? win.shape.points.concat([win.shape.points[0]]) : []
                    }
                }
            }
        }
        background: Rectangle {
            color: Colours.surfaceContainer
            border.width: 1
            border.color: Colours.edgeStrong

            Rectangle {
                width: parent.width
                height: 2
                color: Colours.hazard
            }
        }
    }
}
