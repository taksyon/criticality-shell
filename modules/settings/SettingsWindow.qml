// modules/settings/SettingsWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQml
import QtQuick.Templates as T
import Quickshell
import qs.config
import qs.services
import qs.components

// SETTINGS: every key of shell.json in a window of its own (a normal window,
// which the compositor tiles or floats as it does any other). A tab down
// the left to each part of the shell, the controls for it in the middle,
// and at the right what the control under the pointer does, over the file
// as a tree. A change is written to shell.json at once and the shell
// follows it live; Ctrl+Z takes it back.
//
//   criticality-shell ipc call settings toggle | open [section] | close
//
// What it shows comes from Schema.qml; the file is Store.qml's.
AppWindow {
    id: win

    app: "settings"
    shows: desk
    minimumSize: Qt.size(Tokens.t(720), Tokens.t(380))

    Schema {
        id: plan
    }
    Store {
        id: book

        schema: plan
    }

    Connections {
        target: ShellState

        function onSettingsSectionRequested(name: string): void {
            desk.go(name);
        }
    }
    Component.onCompleted: if (ShellState.settingsSection)
        desk.go(ShellState.settingsSection)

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
        readonly property string custom: all || searching ? "" : here.pages[Math.min(page, here.pages.length - 1)].custom ?? ""
        // a page that is another window's pane (the network settings, the
        // displays, ...): it has the whole width, with no details beside it
        readonly property var panes: ({
                network: "../radios/NetworkPane.qml",
                bluetooth: "../radios/BluetoothPane.qml",
                displays: "../displays/DisplaysPane.qml",
                plant: "../plantroom/PlantPane.qml"
            })
        readonly property bool paned: custom in panes
        property bool details: true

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
            if (all)
                return [];
            if (!searching)
                return here.pages[Math.min(page, here.pages.length - 1)].groups;
            const q = query.trim().toLowerCase();
            const out = [];
            for (const sec of plan.sections) {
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
            return plan.fields.filter(fd => fd.section === i);
        }

        // what comes back with the window after a restart (AppWindow.shows):
        // the page and how far down it is, by the section's name, as a new
        // build may have others, and whether the details are out
        function leaves(): var {
            return {
                section: all ? "all" : here.id,
                page: page,
                query: query,
                details: details,
                down: downAt.at
            };
        }
        function takes(c: var): void {
            go(String(c.section ?? ""));
            page = all ? 0 : Math.max(0, Math.min(here.pages.length - 1, Number(c.page) || 0));
            search.text = String(c.query ?? "");
            details = c.details !== false;
            downAt.go(Number(c.down));
        }
        ScrollBack {
            id: downAt

            target: pane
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
            search.text = "";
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
                enabled: desk.details
                onTriggered: tree.reveal(fieldMenu.fd.k)
            }
        }

        // ---- menu bar ------------------------------------------------
        SetMenuBar {
            id: menuBar

            width: parent.width

            SetMenu {
                title: "File"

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
                    onTriggered: {
                        if (desk.all)
                            desk.section = 0;
                        search.forceActiveFocus();
                        search.selectAll();
                    }
                }
            }
            SetMenu {
                title: "View"

                T.Action {
                    id: detailsAction

                    text: "Details and outline"
                    shortcut: "F9"
                    checkable: true
                    checked: desk.details
                    // (a checkable action unbinds its own `checked`)
                    onTriggered: {
                        desk.details = checked;
                        checked = Qt.binding(() => desk.details);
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
                                desk.section = index;
                                desk.page = 0;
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

                T.Action {
                    text: "About these settings"
                    onTriggered: about.open()
                }
            }
        }

        // ---- toolbar -------------------------------------------------
        T.ToolBar {
            id: toolBar

            y: menuBar.height
            width: parent.width
            implicitHeight: Tokens.t(36)
            leftPadding: Tokens.t(8)
            rightPadding: Tokens.t(8)

            background: Rectangle {
                color: Colours.mantle

                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 1
                    color: Colours.edge
                }
            }

            contentItem: Item {
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.t(2)

                    SetToolButton {
                        glyph: "undo"
                        tip: "Undo (Ctrl+Z)"
                        action: undoAction
                    }
                    SetToolButton {
                        glyph: "redo"
                        tip: "Redo (Ctrl+Shift+Z)"
                        action: redoAction
                    }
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
                    SetToolButton {
                        glyph: "table_rows"
                        tip: "Every setting in one table (Ctrl+L)"
                        // (lit from the state; the click sets that)
                        checked: desk.all
                        onClicked: desk.section = desk.all ? 0 : plan.sections.length
                    }
                    SetToolButton {
                        glyph: "right_panel_open"
                        tip: "Details and outline (F9)"
                        // (lit from the state; the click sets that)
                        checked: desk.details
                        onClicked: desk.details = !desk.details
                    }
                }

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.t(4)

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "search"
                        size: Tokens.ti(17)
                        color: desk.query ? Colours.coolant : Colours.label
                    }
                    SetField {
                        id: search

                        width: Tokens.t(240)
                        scratch: true
                        hint: "find a setting  (Ctrl+F)"
                        onTextChanged: desk.query = text
                        Keys.onEscapePressed: text = ""
                    }
                    SetToolButton {
                        glyph: "close"
                        tip: "Clear the search"
                        enabled: search.text !== ""
                        onClicked: search.text = ""
                    }
                }
            }
        }

        // ---- the panes -----------------------------------------------
        SetSplit {
            id: split

            anchors.top: toolBar.bottom
            anchors.bottom: statusBar.top
            width: parent.width
            orientation: Qt.Horizontal

            // the sections: tabs down the side
            Rectangle {
                T.SplitView.preferredWidth: Tokens.t(196)
                T.SplitView.minimumWidth: Tokens.t(150)
                T.SplitView.maximumWidth: Tokens.t(300)
                color: Colours.mantle

                SetTabBar {
                    id: tabs

                    anchors.fill: parent
                    anchors.topMargin: Tokens.t(8)
                    anchors.bottomMargin: Tokens.t(8)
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
                            onClicked: {
                                desk.section = index;
                                desk.page = 0;
                            }
                        }
                    }
                    SetTabButton {
                        onClicked: desk.section = plan.sections.length
                        width: tabs.width
                        vertical: true
                        text: "All settings"
                        glyph: "table_rows"
                        tone: Colours.hazard
                        note: book.changed > 0 ? String(book.changed) : ""
                    }
                }
            }

            // the controls
            Item {
                T.SplitView.fillWidth: true
                T.SplitView.minimumWidth: Tokens.t(360)

                // can't be written: say so, over stripes
                Item {
                    id: banner

                    readonly property bool on: book.readOnly || book.broken !== ""

                    visible: on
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

                Item {
                    id: heading

                    // too narrow for the title and the page tabs side by
                    // side: the tabs go on a row of their own under it
                    readonly property bool stacked: pages.visible && headline.x + headline.implicitWidth + Tokens.t(12) + pages.natural + Tokens.t(16) > width
                    // the same for the table's tick and its filter, which
                    // then take a row each where one has no room for both
                    readonly property bool toolsUnder: desk.all && counted.x + counted.implicitWidth + Tokens.t(16) + tools.natural + Tokens.t(16) > width

                    y: banner.height
                    width: parent.width
                    height: Tokens.t(44) + (stacked ? pages.height + Tokens.t(4) : toolsUnder ? tools.height + Tokens.t(10) : 0)

                    Txt {
                        id: headline

                        x: Tokens.t(18)
                        height: Tokens.t(44)
                        width: Math.min(implicitWidth, parent.width - x - Tokens.t(16))
                        elide: Text.ElideRight
                        text: desk.all ? "All settings" : desk.searching ? "Found" : desk.here.title
                        label: true
                        color: Colours.bright
                        font.pixelSize: Tokens.font.body
                        font.weight: Font.Bold
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Txt {
                        id: counted

                        objectName: "tableCount"
                        anchors.left: headline.right
                        anchors.leftMargin: Tokens.t(14)
                        height: headline.height
                        visible: desk.searching || desk.all
                        text: desk.all ? table.rows.length + " of " + plan.fields.length : desk.groups.reduce((n, g) => n + g.fields.length, 0) + " for \"" + desk.query.trim() + "\""
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                    }
                    // the pages of a section: tabs across the top
                    SetTabBar {
                        id: pages

                        visible: !desk.all && !desk.searching && desk.here.pages.length > 1
                        // (stacked, under the title's left edge)
                        x: heading.stacked ? Tokens.t(8) : parent.width - width - Tokens.t(16)
                        anchors.bottom: parent.bottom
                        // all the tabs side by side (worked out from the
                        // titles: the template's own content width follows
                        // the width the bar is given)
                        readonly property real natural: desk.all ? 0 : desk.here.pages.reduce((w, p) => w + Math.ceil(tabFace.advanceWidth(p.title.toUpperCase()) + 1.3 * p.title.length) + Tokens.t(14) * 2 + 2, 0)

                        // on a row of their own, as wide as the row: more
                        // tabs than fit scroll sideways (the bar's list
                        // clips, and brings the lit tab into view)
                        width: heading.stacked ? Math.min(natural, heading.width - x - Tokens.t(16)) : natural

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
                            model: desk.all ? [] : desk.here.pages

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
                    // the table's own filter: at the right of the title,
                    // or under it from its left edge, the field then as
                    // wide as is left (or under the tick, too narrow even
                    // for that)
                    Item {
                        id: tools

                        readonly property real gap: Tokens.t(12)
                        readonly property real natural: changedOnly.implicitWidth + gap + Tokens.t(180)
                        readonly property bool twoRows: heading.toolsUnder && width < changedOnly.implicitWidth + gap + Tokens.t(110)

                        visible: desk.all
                        x: heading.toolsUnder ? headline.x : parent.width - width - Tokens.t(16)
                        y: heading.toolsUnder ? headline.height : Math.round((headline.height - height) / 2)
                        width: heading.toolsUnder ? parent.width - x - Tokens.t(16) : natural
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
                            width: !heading.toolsUnder ? Tokens.t(180) : tools.twoRows ? parent.width : parent.width - changedOnly.width - tools.gap
                            scratch: true
                            hint: "filter"
                            Keys.onEscapePressed: text = ""
                        }
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 1
                        color: Colours.edge
                    }
                }

                AllTable {
                    id: table

                    visible: desk.all
                    anchors.top: heading.bottom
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
                    anchors.top: heading.bottom
                    anchors.bottom: parent.bottom
                    width: parent.width

                    sourceComponent: SchemeEditor {}
                }

                Loader {
                    active: desk.custom === "soundmap"
                    visible: active
                    anchors.top: heading.bottom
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
                    anchors.top: heading.bottom
                    anchors.bottom: parent.bottom
                    width: parent.width
                    clip: true
                    source: desk.paned ? Qt.resolvedUrl(desk.panes[desk.custom]) : ""
                }

                Flickable {
                    id: pane

                    visible: !desk.all && !desk.custom
                    anchors.top: heading.bottom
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

            // what a setting does, over the file as a tree
            SetSplit {
                visible: desk.details && !desk.paned
                T.SplitView.preferredWidth: Tokens.t(290)
                T.SplitView.minimumWidth: Tokens.t(210)
                orientation: Qt.Vertical

                Rectangle {
                    T.SplitView.preferredHeight: Tokens.t(250)
                    T.SplitView.minimumHeight: Tokens.t(120)
                    color: Colours.mantle
                    clip: true

                    Column {
                        id: sheet

                        readonly property var fd: desk.shownField
                        readonly property bool hosted: !!fd && book.hosted(fd.k)

                        x: Tokens.t(14)
                        y: Tokens.t(12)
                        width: parent.width - x * 2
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
                    T.SplitView.minimumHeight: Tokens.t(100)
                    color: Colours.mantle

                    Txt {
                        id: treeTitle

                        x: Tokens.t(14)
                        y: Tokens.t(8)
                        text: "shell.json"
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                        font.weight: Font.Bold
                        font.letterSpacing: Tokens.font.tracking
                    }
                    OutlineTree {
                        id: tree

                        anchors.fill: parent
                        anchors.margins: Tokens.t(10)
                        anchors.topMargin: Tokens.t(30)
                        store: book
                        schema: plan
                        onChosen: key => desk.reveal(key)
                    }
                }
            }
        }

        // ---- status bar ----------------------------------------------
        Rectangle {
            id: statusBar

            anchors.bottom: parent.bottom
            width: parent.width
            height: Tokens.t(26)
            color: Colours.crust

            Rectangle {
                width: parent.width
                height: 1
                color: Colours.edge
            }
            Rectangle {
                id: lamp

                x: Tokens.t(12)
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.t(7)
                height: Tokens.t(7)
                radius: width / 2
                color: book.broken ? Colours.accent : book.readOnly ? Colours.hazard : book.pending ? Colours.coolant : Colours.uranium
            }
            Txt {
                anchors.left: lamp.right
                anchors.leftMargin: Tokens.t(8)
                anchors.right: tally.left
                anchors.rightMargin: Tokens.t(12)
                height: parent.height
                text: (book.broken ? "NOT JSON" : book.readOnly ? "READ ONLY" : book.pending ? "WRITING" : book.savedAt > 0 ? "SAVED " + Qt.formatTime(new Date(book.savedAt), "hh:mm:ss") : "LIVE") + "  ·  " + Config.path
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: 0.6
                elide: Text.ElideMiddle
            }
            Row {
                id: tally

                anchors.right: parent.right
                anchors.rightMargin: Tokens.t(12)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(8)

                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    text: book.changed + " OF " + plan.fields.length + " OFF DEFAULT"
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: 0.6
                }
                SetProgress {
                    anchors.verticalCenter: parent.verticalCenter
                    tone: Colours.hazard
                    value: book.changed / Math.max(1, plan.fields.length)
                }
            }
        }

        // ---- dialogs -------------------------------------------------
        component Sheet: T.Popup {
            id: dialog

            parent: T.Overlay.overlay
            anchors.centerIn: parent
            width: Tokens.t(420)
            padding: Tokens.t(18)
            modal: true
            focus: true
            closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside

            T.Overlay.modal: Rectangle {
                color: Qt.rgba(0, 0, 0, 0.55)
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
}
