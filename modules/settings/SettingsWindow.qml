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

// SETTINGS: every key of shell.json in a window of its own, made as a
// tablet (components/Slate.qml): the controls on its screen, a hand grip at
// either side, and one key in its chin that sends both grips out with a
// panel behind each, or back in. At the left the parts of the shell, a tab
// each; at the right what the control under the pointer does, over the file
// as a tree and how much of it is off its default. The menus and their keys
// slide out of the key at the screen's top left, the search out of the one
// at its top right, over the title between them. It floats
// (services/Hypr.qml). A change is written to shell.json at once and the
// shell follows it live; Ctrl+Z takes it back.
//
//   criticality-shell ipc call settings toggle | open [section] | close
//
// What it shows comes from Schema.qml; the file is Store.qml's.
AppWindow {
    id: win

    app: "settings"
    shows: desk
    shapePlate: face
    shapeTrays: [tabTray, infoTray].concat(face.ends)
    dropsNarrower: true

    // Afloat and drawn in its shape, the window has clear room for both
    // panels from the start, so sliding them never resizes the tablet. As a
    // rectangle (no plugin, a tile, fullscreen) the tablet fills it, grips
    // and all, and gives a panel its room as it comes out. (As much on
    // either side, so the tablet stands in the middle of the screen.)
    readonly property real trayRoom: Math.max(tabTray.room, infoTray.room) * 2 + desk.margin * 2
    // (by what may be, not by how it stands now: the size it asks for goes
    // by it, and must not change as it is tiled by hand)
    minimumSize: shape.able ? Qt.size(Math.min(roomWidth, trayRoom + desk.least), Tokens.t(380)) : Qt.size(Tokens.t(480), Tokens.t(380))
    // settings.size is the tablet's share of the screen, with the panels
    // beside it
    firstWidth: Math.min(roomWidth, Math.round((screen?.width ?? Tokens.t(2160)) * share + trayRoom))
    firstHeight: Math.min(roomHeight, Math.round((screen?.height ?? Tokens.t(1480)) * share + desk.margin * 2 + face.rise * 2))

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

        // The keys go with the pointer between the outline's tree and
        // what is beside it (the table of everything, or the pages, which
        // only take them off the tree). Not while a setting is half typed:
        // its field takes what is in it when the keys leave (a line to
        // search or filter by takes nothing, and lets go). Nor while they
        // are in a menu, a list or a sheet up over the window.
        readonly property bool keysHeld: {
            // (whatever pops up is the overlay's while it is up, wherever
            // the keys are meanwhile: a field's own menu leaves them in it)
            if ((T.Overlay.overlay?.visibleChildren.length ?? 0) > 0)
                return true;
            const i = Window.activeFocusItem;
            if (!i)
                return false;
            // (a SetField says what it holds, `value`; a box of another
            // kind is taken to be half typed)
            if ((i instanceof TextInput || i instanceof TextEdit) && i.scratch !== true)
                return i.value === undefined || i.text !== i.value;
            for (let p = i; p; p = p.parent)
                if (p === desk || p === win.zoomStage)
                    return false;
            return true;
        }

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

        // ---- the panels ----------------------------------------------
        // the room round the tablet
        readonly property real margin: Tokens.s(10)
        // the least the tablet is worked at
        readonly property real least: Tokens.t(440)
        // what is beside it now is either both panels at once (in at
        // first), where there is room for both...
        property bool open: false
        readonly property bool both: width - (win.shape.afloat ? win.trayRoom : tabTray.room + infoTray.room + margin * 2) >= least
        // ...or, where there is not, the one in front ("tabs", "details" or
        // "" for neither)
        readonly property bool one: width - margin * 2 - Math.max(tabTray.room, infoTray.room) - tabTray.grip >= least
        property string front: ""
        readonly property bool tabsOut: both ? open : front === "tabs"
        readonly property bool infoOut: !paned && (both ? open : front === "details")

        // out, they stay out as the window is made narrower, as far as
        // there is room; too narrow for one, both go in
        onOneChanged: settle()
        onBothChanged: if (!both)
            settle()
        function settle(): void {
            front = one && open ? "tabs" : "";
        }
        // what the one key does next: "out", "in", or in a narrow window a
        // step further, "tabs", "details" and "in"
        readonly property string next: both ? (tabsOut || infoOut ? "in" : "out") : tabsOut ? (paned ? "in" : "details") : infoOut ? "in" : "tabs"
        function panels(): void {
            const to = next;
            if (!both)
                front = to === "in" ? "" : to;
            // (so they are out in a wider window too, and after a restart)
            open = to !== "in";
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
                open = false;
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
        // the one the details are of: the last that was pointed at or given
        // the keyboard. They stay as the pointer leaves it, so that it can
        // go to the keys under them, and another it only crosses on the way
        // there does not take them (`dwell`).
        property string readKey: ""
        // ...or the one a click holds them on, until it is let go: clicked
        // again, another clicked, Escape, or the key by the details' title
        property string heldKey: ""
        readonly property var shownField: plan.byKey[heldKey] ?? plan.byKey[readKey] ?? null

        onPointKeyChanged: {
            if (pointKey === "" || pointKey === readKey)
                dwell.stop();
            else if (readKey === "")
                readKey = pointKey;
            else
                dwell.restart();
        }
        onFocusKeyChanged: if (focusKey !== "")
            readKey = focusKey
        // (what is no longer listed is not read on; a pointer that stays is
        // over another row now, which says so itself)
        onGroupsChanged: {
            const here = shownFields().map(fd => fd.k);
            pointKey = "";
            if (!here.includes(readKey))
                readKey = "";
            if (!here.includes(heldKey))
                heldKey = "";
        }
        // the panel put away: nothing to see that is held
        onInfoOutChanged: if (!infoOut)
            heldKey = ""

        function hold(key: string): void {
            readKey = key;
            heldKey = heldKey === key ? "" : key;
            // (for Escape, where nothing in here has the keyboard)
            if (Window.activeFocusItem === win.zoomStage)
                forceActiveFocus();
        }
        Keys.onEscapePressed: event => {
            event.accepted = heldKey !== "";
            heldKey = "";
        }
        Timer {
            id: dwell

            interval: 140
            onTriggered: desk.readKey = desk.pointKey
        }

        // the rows on show, by key (each FieldRow signs in)
        property var rows: ({})

        readonly property var fonts: Qt.fontFamilies()

        // what the middle pane lists
        readonly property var groups: {
            if (!here)
                return [];
            // This machine: every setting it has a value of its own for,
            // under the part each lives in
            if (!searching && here.id === "machine") {
                book.rev;
                return plan.parts.map(sec => ({
                            title: sec.title,
                            fields: sec.pages.reduce((all, p) => p.groups.reduce((some, g) => some.concat(g.fields.filter(fd => book.hosted(fd.k))), all), [])
                        })).filter(g => g.fields.length > 0);
            }
            if (!searching)
                return here.pages[Math.min(page, here.pages.length - 1)].groups;
            const q = query.trim().toLowerCase();
            const out = [];
            // (by its part: Common has some of them again)
            for (const sec of plan.parts) {
                for (const p of sec.pages) {
                    for (const g of p.groups) {
                        const hits = g.fields.filter(fd => (fd.k + " " + fd.label + " " + fd.tip + " " + g.title + " " + fd.trial).toLowerCase().includes(q));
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
        // how many settings this machine has a value of its own for
        readonly property int hostedCount: {
            book.rev;
            return plan.fields.filter(fd => book.hosted(fd.k)).length;
        }
        // THIS MACHINE ONLY, on or off (a row's HOST key, its menu, the key
        // under its details): on starts this machine's own value at the
        // one in force. Off drops it, asked about first where the two
        // differ (both are shown)
        function hostToggle(fd: var): void {
            if (!fd || book.readOnly || book.host === "" || fd.k.split(".")[0] === "hosts")
                return;
            if (!book.hosted(fd.k))
                book.hostOnly(fd.k);
            else if (book.same(book.value(fd.k), book.sharedValue(fd.k)))
                book.shared(fd.k);
            else
                unhost.ask(fd);
        }
        function sectionFields(i: int): var {
            return (plan.sections[i]?.pages ?? []).reduce((all, p) => p.groups.reduce((some, g) => some.concat(g.fields), all), []);
        }

        // what comes back with the window after a restart (AppWindow.shows):
        // the page and how far down it is, by the section's name, as a new
        // build may have others, and whether the panels are out
        function leaves(): var {
            return {
                section: all ? "all" : here.id,
                page: page,
                query: query,
                panels: open,
                down: downAt.at
            };
        }
        function takes(c: var): void {
            go(String(c.section ?? ""));
            page = all ? 0 : Math.max(0, Math.min(here.pages.length - 1, Number(c.page) || 0));
            search.text = String(c.query ?? "");
            findOut = query !== "";
            open = c.panels === true;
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
        // the page with an editor of its own (`custom`), wherever it is
        function goTo(custom: string): void {
            for (const [si, sec] of plan.sections.entries()) {
                const pi = sec.pages.findIndex(p => p.custom === custom);
                if (pi < 0)
                    continue;
                found();
                section = si;
                page = pi;
                return;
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
            heldKey = "";
            readKey = key;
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

            // (it stays on the tablet: the clear room beside it is not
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
                onTriggered: desk.hostToggle(fieldMenu.fd)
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

        // ---- the sections: tabs, on the left panel ---------------------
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
                        // (This machine: how many it has of its own)
                        readonly property int off: modelData.id === "machine" ? desk.hostedCount : desk.changedIn(desk.sectionFields(index))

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

        // ---- the tablet ------------------------------------------------
        Item {
            id: plate

            objectName: "settingsPlate"
            // the panels have their room beside it, out or in
            readonly property bool clear: win.shape.afloat && desk.both
            readonly property real leftRoom: clear ? win.trayRoom / 2 - desk.margin : tabTray.stands
            readonly property real rightRoom: clear ? leftRoom : infoTray.stands

            z: 1
            x: Math.round(desk.margin + leftRoom)
            y: desk.margin + face.rise
            width: Math.round(desk.width - desk.margin * 2 - leftRoom - rightRoom)
            height: Math.round(desk.height - desk.margin * 2 - face.rise * 2)

            // edged as the darkroom's: one device pixel of the accent
            Slate {
                id: face

                anchors.fill: parent
                chinWide: panelsKey.width + Tokens.s(24)
                borderColor: Colours.alpha(Colours.accent, 0.9)
                borderWidth: 1 / (win.screen?.devicePixelRatio || 1)
            }

            // ---- its screen
            Item {
                id: glass

                readonly property real pad: Tokens.s(14)

                x: Tokens.s(18)
                y: x
                width: parent.width - x * 2
                height: foot.y - y

                CutBox {
                    objectName: "settingsGlass"
                    anchors.fill: parent
                    tl: Tokens.s(18)
                    tr: Tokens.s(6)
                    br: Tokens.s(18)
                    bl: Tokens.s(6)
                    color: Colours.plate
                    borderColor: Colours.edgeStrong
                }
                CornerTicks {
                    atTop: true
                    arm: Tokens.s(12)
                    inset: Tokens.s(5)
                    color: Colours.alpha(Colours.coolant, 0.55)
                }

                // ---- header: the menus out of one key, the search out of the
                // other, each from behind it
                Item {
                    id: header

                    readonly property real gap: Tokens.t(6)
                    // the room between the two keys, and whether it holds both
                    readonly property real between: findKey.x - menuKey.x - menuKey.width - gap * 2
                    readonly property bool roomy: between >= menuBar.implicitWidth + gap + Tokens.t(200)

                    x: glass.pad
                    y: Tokens.s(9)
                    width: parent.width - x * 2
                    height: menuKey.height

                    // the section's name, in the middle: it gives way to
                    // what slides out over it, and stays where that leaves
                    // it clear (while searching it says how many were found)
                    Row {
                        id: titled

                        readonly property real middle: header.width / 2
                        readonly property real room: Math.max(0, 2 * Math.min(middle - menuKey.width - header.gap * 2 - (slot.goal > 0 ? slot.goal + header.gap : 0), findKey.x - header.gap * 2 - (finder.goal > 0 ? finder.goal + header.gap : 0) - middle))
                        readonly property real natural: headline.implicitWidth + (counted.visible ? spacing + counted.implicitWidth : 0)
                        readonly property bool over: slot.goal > 0 || finder.goal > 0
                        // (and is back once that is all the way in)
                        readonly property bool shown: over ? natural <= room : !(slot.visible || finder.visible)

                        x: Math.round(middle - width / 2)
                        height: parent.height
                        spacing: Tokens.t(14)
                        opacity: shown ? 1 : 0
                        visible: opacity > 0

                        Behavior on opacity {
                            enabled: win.backingWindowVisible
                            Anim {
                                duration: Tokens.anim.fast
                            }
                        }

                        Txt {
                            id: headline

                            objectName: "settingsTitle"
                            height: parent.height
                            width: Math.min(implicitWidth, titled.over ? implicitWidth : titled.room)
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
                            width: Math.max(0, Math.min(implicitWidth, titled.over ? implicitWidth : titled.room - headline.width - titled.spacing))
                            elide: Text.ElideRight
                            visible: desk.searching || desk.all
                            text: desk.all ? table.rows.length + " of " + plan.fields.length : desk.groups.reduce((n, g) => n + g.fields.length, 0) + " for \"" + desk.query.trim() + "\""
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                    }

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
                    SlideOut {
                        id: slot

                        objectName: "settingsMenus"
                        readonly property real room: header.between - (finder.goal > 0 ? finder.goal + header.gap : 0)

                        x: menuKey.width + header.gap
                        height: header.height
                        out: desk.menuOut
                        full: Math.min(options.implicitWidth, room)
                        slides: win.backingWindowVisible

                        Row {
                            id: options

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
                                    T.Action {
                                        text: "Go back to an earlier copy"
                                        onTriggered: desk.goTo("snapshots")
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
                                        text: "Panels"
                                        shortcut: "F8"
                                        checkable: true
                                        checked: panelsKey.lit
                                        // (a checkable action unbinds its own `checked`)
                                        onTriggered: {
                                            desk.panels();
                                            checked = Qt.binding(() => panelsKey.lit);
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
                            }
                        }
                    }

                    SlideOut {
                        id: finder

                        objectName: "settingsFinder"
                        anchors.right: findKey.left
                        anchors.rightMargin: header.gap
                        height: header.height
                        leftward: true
                        // (menus out and no room for both: it waits behind its
                        // key, with what was typed)
                        out: desk.findOut && (!desk.menuOut || header.roomy)
                        full: Math.min(Tokens.t(280), header.between - (desk.menuOut ? menuBar.implicitWidth + header.gap : 0))
                        slides: win.backingWindowVisible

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
                    y: header.y + header.height + (on ? Tokens.s(8) : 0)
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

                // ---- heading: the pages of the section, or the table's
                // tick and filter, under the title
                Item {
                    id: heading

                    y: banner.y + banner.height + Tokens.s(7)
                    width: parent.width
                    height: (pages.visible ? pages.height + Tokens.t(2) : 0) + (desk.all ? tools.height + Tokens.t(10) : 0) + 1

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
                        width: Math.min(natural, parent.width - glass.pad * 2)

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
                    // the table's own filter: the tick at the
                    // left and the field at the right, or a row each where one
                    // has no room for both
                    Item {
                        id: tools

                        readonly property real gap: Tokens.t(12)
                        readonly property bool twoRows: width < changedOnly.implicitWidth + gap + Tokens.t(110)

                        visible: desk.all
                        x: Tokens.t(18)
                        width: parent.width - x * 2
                        height: twoRows ? changedOnly.height + Tokens.t(6) + tableFilter.height : Math.max(changedOnly.height, tableFilter.height)

                        SetCheck {
                            id: changedOnly

                            objectName: "tableChangedOnly"
                            y: tools.twoRows ? 0 : Math.round((parent.height - height) / 2)
                            width: Math.min(implicitWidth, parent.width)
                            // (short beside a panel in the narrowest window)
                            text: tools.width < Tokens.t(250) ? "Only off default" : "Only what is off its default"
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
                        x: glass.pad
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
                    // (the scroll bar ends clear of the screen's cut corner)
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Tokens.s(14)

                    // (the pages have no keys of their own to take: a
                    // field has them by a click or Tab, as before)
                    HoverFocus {
                        when: !desk.keysHeld
                        onEntered: {
                            if (desk.all)
                                table.takeKeys();
                            else if (tree.hasKeys)
                                desk.forceActiveFocus();
                        }
                    }

                    AllTable {
                        id: table

                        objectName: "settingsTable"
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
                        objectName: "settingsNone"
                        visible: desk.groups.length === 0 && (desk.searching || ["trials", "machine"].includes(desk.here?.id))
                        anchors.centerIn: pane
                        width: pane.width - Tokens.t(60)
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: desk.searching ? "No setting matches \"" + desk.query.trim() + "\"" : desk.here?.id === "machine" ? book.host + " has no values of its own: every setting here is the shared one. Point at a setting and click HOST beside its name to give this machine its own." : "Nothing is waiting to be tried"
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

                    Loader {
                        active: desk.custom === "snapshots"
                        visible: active
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: parent.width

                        sourceComponent: SnapshotsPane {
                            store: book
                            onAsked: name => goBack.ask(name)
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

                                    Column {
                                        width: group.availableWidth
                                        spacing: Tokens.t(10)

                                        Flow {
                                            id: flow

                                            width: parent.width
                                            spacing: Tokens.t(6)

                                            Repeater {
                                                model: group.modelData.fields

                                                FieldRow {
                                                    id: fieldRow

                                                    required property var modelData

                                                    fd: modelData
                                                    store: book
                                                    ui: desk
                                                    tappable: desk.infoOut
                                                    held: desk.heldKey === fd.k
                                                    trialTagged: !group.modelData.note
                                                    onTapped: desk.hold(fd.k)
                                                    // tick boxes two to a line, where there is room
                                                    width: fd.kind === "check" && flow.width > Tokens.t(520) ? Math.floor((flow.width - flow.spacing) / 2) : flow.width

                                                    Component.onCompleted: desk.rows[fd.k] = fieldRow
                                                    Component.onDestruction: if (desk.rows[fd.k] === fieldRow)
                                                        delete desk.rows[fd.k]
                                                }
                                            }
                                        }
                                        // (the To try page: what to try, under
                                        // the setting)
                                        Txt {
                                            objectName: "trialNote"
                                            visible: text !== ""
                                            x: Tokens.t(14)
                                            width: parent.width - x
                                            text: group.modelData.note ?? ""
                                            color: Colours.label
                                            font.pixelSize: Tokens.font.small
                                            wrapMode: Text.Wrap
                                            lineHeight: 1.15
                                        }
                                        // a group that goes with an app has the key that
                                        // opens it (`tool` in Schema.qml)
                                        SetButton {
                                            objectName: group.modelData.tool ? "groupTool-" + group.modelData.tool.key : ""
                                            visible: !!group.modelData.tool
                                            text: group.modelData.tool?.label ?? ""
                                            tip: group.modelData.tool?.tip ?? ""
                                            onClicked: ShellApps.find(group.modelData.tool.key)?.open()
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
            }

            // ---- foot, on the steel under the screen: how the file stands
            // and where it is, the panels' key over the chin, and what the
            // tablet is called
            Item {
                id: foot

                objectName: "settingsFoot"
                anchors.bottom: parent.bottom
                width: parent.width
                height: panelsKey.height + Tokens.s(8)

                Rectangle {
                    id: lamp

                    x: Tokens.s(24)
                    anchors.verticalCenter: panelsKey.verticalCenter
                    width: Tokens.t(7)
                    height: Tokens.t(7)
                    radius: width / 2
                    color: book.broken ? Colours.accent : book.readOnly ? Colours.hazard : book.pending ? Colours.coolant : Colours.uranium
                }
                Txt {
                    anchors.left: lamp.right
                    anchors.leftMargin: Tokens.t(9)
                    anchors.right: panelsKey.left
                    anchors.rightMargin: Tokens.s(20)
                    anchors.verticalCenter: panelsKey.verticalCenter
                    // (where there is no room for a path worth reading, how
                    // it stands alone)
                    text: (book.broken ? "NOT JSON" : book.readOnly ? "READ ONLY" : book.pending ? "WRITING" : book.savedAt > 0 ? "SAVED " + Qt.formatTime(new Date(book.savedAt), "hh:mm:ss") : "LIVE") + (width >= Tokens.t(170) ? "  ·  " + Config.path : "")
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: 0.6
                    elide: Text.ElideMiddle
                }
                // the one key: both panels out, or both in (one after the
                // other where there is room for one alone)
                T.Button {
                    id: panelsKey

                    objectName: "settingsPanelsKey"
                    readonly property bool lit: desk.tabsOut || desk.infoOut
                    readonly property color ink: lit ? Colours.coolant : hovered || visualFocus ? Colours.bright : Colours.text

                    x: Math.round((parent.width - width) / 2)
                    y: parent.height - height
                    width: Tokens.t(148)
                    height: Tokens.t(28)
                    text: "Panels"
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    // (flat: it only lights, and has no tick as it comes up)
                    onPressed: Sounds.play("key-down")
                    onClicked: desk.panels()

                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                    }
                    SetTip {
                        want: panelsKey.hovered && !panelsKey.down
                        text: ({
                                out: "Panels out",
                                tabs: "Sections out",
                                details: "Details out",
                                "in": "Panels in"
                            })[desk.next] + " (F8)"
                    }

                    background: CutBox {
                        cut: height / 2 - 0.5
                        color: panelsKey.down ? Colours.surface1 : panelsKey.lit ? Colours.lampFill(Colours.coolant) : panelsKey.hovered ? Colours.surface0 : Colours.crust
                        borderColor: panelsKey.lit || panelsKey.visualFocus ? Colours.coolant : panelsKey.hovered ? Colours.engraving : Colours.edgeStrong
                    }
                    contentItem: Item {
                        Row {
                            anchors.centerIn: parent
                            spacing: Tokens.t(8)

                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: panelsKey.lit ? "keyboard_double_arrow_right" : "keyboard_double_arrow_left"
                                size: Tokens.ti(16)
                                color: panelsKey.ink
                            }
                            Txt {
                                anchors.verticalCenter: parent.verticalCenter
                                text: panelsKey.text
                                label: true
                                color: panelsKey.ink
                                font.pixelSize: Tokens.font.tiny
                                font.weight: Font.Bold
                                font.letterSpacing: 1.4
                            }
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: panelsKey.lit ? "keyboard_double_arrow_left" : "keyboard_double_arrow_right"
                                size: Tokens.ti(16)
                                color: panelsKey.ink
                            }
                        }
                    }
                }
                Txt {
                    objectName: "settingsName"
                    x: parent.width - Tokens.s(46) - width
                    anchors.verticalCenter: panelsKey.verticalCenter
                    visible: x > panelsKey.x + panelsKey.width + Tokens.s(16)
                    text: "Field slate  ·  " + Config.plant.unitName
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: 1.6
                }
            }
        }

        // ---- what a setting does, over the file as a tree: the right panel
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

                Flickable {
                    id: sheetView

                    objectName: "settingsDetails"
                    T.SplitView.preferredHeight: Tokens.t(250)
                    T.SplitView.minimumHeight: Tokens.t(120)
                    contentHeight: sheet.height
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    // (a long description puts the keys under it past the
                    // divider)
                    T.ScrollBar.vertical: SetScrollBar {}

                    Coast {
                        target: sheetView
                    }

                    Column {
                        id: sheet

                        readonly property var fd: desk.shownField
                        readonly property bool hosted: !!fd && book.hosted(fd.k)

                        onFdChanged: sheetView.contentY = 0
                        width: sheetView.width - Tokens.t(12)
                        spacing: Tokens.t(8)

                        Item {
                            width: parent.width
                            height: letGo.implicitHeight

                            Txt {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Details"
                                label: true
                                color: Colours.label
                                font.pixelSize: Tokens.font.tiny
                                font.weight: Font.Bold
                            }
                            // kept on the one that was clicked: lets go
                            LetGo {
                                id: letGo

                                objectName: "settingsLetGo"
                                visible: desk.heldKey !== ""
                                anchors.right: parent.right
                                onClicked: desk.heldKey = ""
                            }
                        }
                        Txt {
                            width: parent.width
                            visible: !sheet.fd
                            text: "Point at a setting, or Tab to one, to read what it does. Click one, beside its control, to hold it here."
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
                        // merged switched off until tried: what to try
                        Txt {
                            objectName: "settingsTrial"
                            width: parent.width
                            visible: !!sheet.fd?.trial
                            text: sheet.fd?.trial ? "TRIAL  Off until it has been tried. " + sheet.fd.trial : ""
                            color: Colours.uranium
                            font.pixelSize: Tokens.font.tiny
                            wrapMode: Text.Wrap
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
                            objectName: "settingsHostKey"
                            text: sheet.hosted ? "Back to the shared value" : "Only on this machine"
                            glyph: sheet.hosted ? "public" : "computer"
                            enabled: !book.readOnly
                            onClicked: desk.hostToggle(sheet.fd)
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

                        HoverFocus {
                            when: !desk.keysHeld
                            onEntered: tree.takeKeys()
                        }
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

        // THIS MACHINE ONLY turned off where this machine's value is not
        // the shared one: both are shown, and which is to stay is asked
        Sheet {
            id: unhost

            property var fd: null
            readonly property string key: fd?.k ?? ""
            readonly property var own: {
                book.rev;
                return key ? book.value(key) : undefined;
            }
            readonly property var others: {
                book.rev;
                return key ? book.sharedValue(key) : undefined;
            }

            function ask(field: var): void {
                fd = field;
                open();
            }

            objectName: "settingsUnhost"
            width: Math.min(Tokens.t(520), (plate.width - Tokens.t(40)) * win.appZoom)
            implicitHeight: parting.height + padding * 2

            contentItem: Item {
                Column {
                    id: parting

                    width: parent.width
                    spacing: Tokens.t(12)

                    Txt {
                        text: "Back to the shared value"
                        label: true
                        color: Colours.hazard
                        font.pixelSize: Tokens.font.small
                        font.weight: Font.Bold
                    }
                    Txt {
                        width: parent.width
                        text: (unhost.fd?.label ?? "") + " (" + unhost.key + ") is not the same on " + book.host + " as on the other machines. One of the two goes:"
                        font.pixelSize: Tokens.font.small
                        wrapMode: Text.Wrap
                        lineHeight: 1.15
                    }
                    Repeater {
                        model: [
                            {
                                name: "ownValue",
                                who: book.host + " has",
                                v: unhost.own
                            },
                            {
                                name: "sharedValue",
                                who: "The others have",
                                v: unhost.others
                            }
                        ]

                        Column {
                            id: side

                            required property var modelData

                            width: parting.width
                            spacing: Tokens.t(3)

                            Txt {
                                text: side.modelData.who
                                label: true
                                color: Colours.label
                                font.pixelSize: Tokens.font.tiny
                            }
                            Rectangle {
                                width: parent.width
                                height: shownValue.height + Tokens.t(10)
                                color: Colours.display
                                border.width: 1
                                border.color: Colours.displayEdge

                                Txt {
                                    id: shownValue

                                    objectName: side.modelData.name
                                    x: Tokens.t(8)
                                    y: Tokens.t(5)
                                    width: parent.width - x * 2
                                    text: JSON.stringify(side.modelData.v) ?? "not set"
                                    color: Colours.displayText
                                    font.pixelSize: Tokens.font.tiny
                                    wrapMode: Text.WrapAnywhere
                                    maximumLineCount: 5
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                    Txt {
                        width: parent.width
                        text: "Ctrl+Z brings back what was dropped."
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                        wrapMode: Text.Wrap
                    }
                    Flow {
                        width: parent.width
                        spacing: Tokens.t(8)
                        layoutDirection: Qt.RightToLeft

                        SetButton {
                            objectName: "unhostShare"
                            text: "Use " + book.host + "'s everywhere"
                            glyph: "public"
                            enabled: !!unhost.key && book.canShareOwn(unhost.key)
                            onClicked: {
                                book.shareOwn(unhost.key);
                                unhost.close();
                            }
                        }
                        SetButton {
                            objectName: "unhostDrop"
                            text: "Use the shared value"
                            glyph: "computer"
                            tone: Colours.accent
                            onClicked: {
                                book.shared(unhost.key);
                                unhost.close();
                            }
                        }
                        SetButton {
                            text: "Cancel"
                            onClicked: unhost.close()
                        }
                    }
                }
            }
        }

        // going back to an earlier shell.json: what will change, first
        Sheet {
            id: goBack

            property string name: ""
            property string why: ""
            // [{ key, now, then }], as it stood when asked and since
            readonly property var differs: name !== "" ? book.differsFrom(name) ?? [] : []

            function ask(copy: string): void {
                why = "";
                name = copy;
                open();
            }
            function say(v: var): string {
                return v === undefined ? "not set" : JSON.stringify(v);
            }

            objectName: "settingsGoBack"
            width: Math.min(Tokens.t(560), (plate.width - Tokens.t(40)) * win.appZoom)
            implicitHeight: going.height + padding * 2

            contentItem: Item {
                Column {
                    id: going

                    width: parent.width
                    spacing: Tokens.t(12)

                    Txt {
                        text: "Go back"
                        label: true
                        color: Colours.hazard
                        font.pixelSize: Tokens.font.small
                        font.weight: Font.Bold
                    }
                    Txt {
                        objectName: "goBackSays"
                        width: parent.width
                        text: "shell.json goes back to how it stood at " + Qt.formatDateTime(new Date(SettingsSnapshots.timeOf(goBack.name)), "HH:mm:ss, ddd d MMM") + ": " + (goBack.differs.length === 1 ? "1 setting changes" : goBack.differs.length + " settings change") + ". How it stands now is kept as a copy first, and Ctrl+Z brings it back too."
                        font.pixelSize: Tokens.font.small
                        wrapMode: Text.Wrap
                        lineHeight: 1.15
                    }
                    Rectangle {
                        width: parent.width
                        height: Math.min(Tokens.t(240), changes.contentHeight + 2)
                        color: Colours.display
                        border.width: 1
                        border.color: Colours.displayEdge

                        ListView {
                            id: changes

                            objectName: "goBackChanges"
                            anchors.fill: parent
                            anchors.margins: 1
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: goBack.differs

                            T.ScrollBar.vertical: SetScrollBar {}

                            delegate: Column {
                                id: change

                                required property var modelData

                                width: changes.width - Tokens.t(10)
                                padding: Tokens.t(6)

                                Txt {
                                    width: parent.width - parent.padding * 2
                                    text: change.modelData.key
                                    color: Colours.displayText
                                    font.pixelSize: Tokens.font.tiny
                                    elide: Text.ElideMiddle
                                }
                                Txt {
                                    width: parent.width - parent.padding * 2
                                    text: goBack.say(change.modelData.now) + "  →  " + goBack.say(change.modelData.then)
                                    color: Colours.displayHazard
                                    font.pixelSize: Tokens.font.tiny
                                    wrapMode: Text.WrapAnywhere
                                    maximumLineCount: 3
                                    elide: Text.ElideRight
                                }
                            }

                            Coast {
                                target: changes
                            }
                        }
                    }
                    Txt {
                        visible: goBack.why !== ""
                        width: parent.width
                        text: "Nothing was changed: " + goBack.why + "."
                        color: Colours.accent
                        font.pixelSize: Tokens.font.small
                        wrapMode: Text.Wrap
                    }
                    Row {
                        anchors.right: parent.right
                        spacing: Tokens.t(8)

                        SetButton {
                            text: "Cancel"
                            onClicked: goBack.close()
                        }
                        SetButton {
                            objectName: "goBackDo"
                            text: "Go back"
                            glyph: "history"
                            tone: Colours.accent
                            enabled: goBack.differs.length > 0 && !book.readOnly
                            onClicked: {
                                goBack.why = book.goBack(goBack.name);
                                if (goBack.why === "")
                                    goBack.close();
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
                        text: "Every key of shell.json. A change is written to the file at once and the shell follows it live; a key the file doesn't hold reads as its default.\n\nAn amber diamond marks a setting that is off its default. Right-click one for its menu; point at its name to read what it does.\n\nA teal HOST tag marks one this machine has a value of its own for; the tag is a key, on the setting under the pointer."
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

    // the tag on details that are held, and the key that lets them go
    component LetGo: T.Button {
        id: tag

        implicitWidth: said.implicitWidth + Tokens.t(12)
        implicitHeight: said.implicitHeight + Tokens.t(4)
        text: "Held  ×"
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        onPressed: Sounds.play("key-down")

        HoverHandler {
            cursorShape: Qt.PointingHandCursor
        }
        SetTip {
            want: tag.hovered && !tag.down
            text: "Let go: the details follow the pointer again (Escape)"
        }

        background: Rectangle {
            radius: Tokens.t(2)
            color: tag.down || tag.hovered ? Colours.surface1 : Colours.alpha(Colours.coolant, 0.12)
            border.width: 1
            border.color: Colours.coolant

            FocusRing {
                on: tag.visualFocus
            }
        }
        contentItem: Txt {
            id: said

            text: tag.text
            label: true
            color: Colours.coolant
            font.pixelSize: Tokens.font.tiny
            font.weight: Font.Bold
            horizontalAlignment: Text.AlignHCenter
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

        // over the middle of the tablet
        parent: T.Overlay.overlay
        x: Math.round((plate.x + plate.width / 2) * win.appZoom - width / 2)
        y: Math.round((plate.y + plate.height / 2) * win.appZoom - height / 2)
        width: Tokens.t(420)
        padding: Tokens.t(18)
        modal: true
        focus: true
        closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside

        // (the tablet and its panels alone go dim, not the clear room round
        // them)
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
