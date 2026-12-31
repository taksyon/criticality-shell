// modules/popouts/BarEdit.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import qs.config
import qs.services
import qs.components

// EDIT BAR, the second page of the bar's menu (BarMenu.qml), in four
// leaves picked by the chips at its head. BAR: the size across its edge,
// the edge it stands on, its switches, the workspace cells, the clock and
// the screens that have a bar. ENTRIES: what stands on it and in what
// order, for every screen or this one alone. LAMPS: the status lamps.
// TRAY: the tray items left out. Each change shows on the bar at once and
// is written to shell.json (services/BarLayout.qml); the settings
// window's Bar tab has the rest. Over the chips, the profile in force
// (bar.profiles): its key turns the page to a fifth leaf, PROFILES, where
// the bar as it stands is saved under a name, and a saved one is put back
// on, renamed, removed, or tied to the screens connected. Under every
// leaf, the keys that take changes back.
ColumnLayout {
    id: root

    // the bar went to another edge: the menu's place on it means nothing
    // there, so the plate shuts
    signal moved

    // the screen whose bar the page came out of
    property string screen
    // the leaf up: "bar", "entries", "lamps" or "tray"
    property string leaf: "bar"
    // the list this screen's bar shows, as written
    readonly property var listed: BarLayout.entries(screen)

    readonly property bool upright: Config.bar.side !== "top" && Config.bar.side !== "bottom"
    // the size across the edge: `width` up a side, `height` lying
    readonly property string dim: upright ? "width" : "height"
    readonly property int least: 40
    readonly property int most: upright ? 160 : 120
    // The size asked for and not yet taken, or -1. The bar takes it once
    // the hand is off the track, or a moment after the last press or
    // wheel step: the plate stands against the bar and moves with its
    // edge, so a bar that followed at once would pull the track out from
    // under the pointer.
    property int pending: -1
    readonly property int size: pending >= 0 ? pending : Config.bar[dim]

    // every entry there is, in the order one that is off is listed
    readonly property var names: ({
            logo: "CORE",
            workspaces: "WORKSPACES",
            activeWindow: "WINDOW NAME",
            spacer: "POCKET",
            tray: "TRAY",
            status: "STATUS LAMPS",
            output: "WATTMETER",
            clock: "CLOCK",
            power: "SCRAM"
        })
    // the list as written, less the two names kept from older files
    // ("launcher", "dashboard": Bar.qml), then those that are off
    readonly property var rows: {
        const on = listed.filter(e => names[e] !== undefined);
        return on.concat(Object.keys(names).filter(e => !on.includes(e)));
    }

    function put(key: string, value: var): void {
        BarLayout.put(key, value);
    }

    // the bar is not the shell's own
    readonly property bool offDefaults: BarLayout.differs(BarLayout.shellsOwn())

    // ---- profiles ----

    // the profile in force, if there still is one by that name
    readonly property string profile: BarLayout.profiles[Config.bar.profile] !== undefined ? Config.bar.profile : ""
    // the bar has been changed since it was put on
    readonly property bool strayed: profile !== "" && BarLayout.strayed(profile)
    // the profile the name field is renaming, or "" (it names a new one)
    property string renaming: ""
    // why the name typed was not taken, or ""
    property string said: ""

    function applyProfile(name: string): void {
        take();
        BarLayout.applyProfile(name);
    }
    // the name typed, taken: the bar saved under it, or a profile renamed
    function nameGiven(text: string): bool {
        take();
        said = renaming !== "" ? BarLayout.renameProfile(renaming, text) : BarLayout.saveProfile(text);
        if (said !== "")
            return false;
        renaming = "";
        return true;
    }

    function ask(to: int): void {
        pending = Math.max(least, Math.min(most, to));
    }
    function take(): void {
        takeSoon.stop();
        const to = pending;
        pending = -1;
        if (to >= 0 && to !== Config.bar[dim])
            put(dim, to);
    }
    function nudge(by: int): void {
        ask(size + by);
        takeSoon.restart();
    }

    function setSide(side: string): void {
        if (side === Config.bar.side)
            return;
        take();
        put("side", side);
    }

    // The last change taken back (the UNDO key, and Ctrl+Z while the page
    // is up); a size still waiting to be taken is taken first, and is the
    // one that goes.
    function undo(): void {
        take();
        BarLayout.undo();
    }
    function reset(): void {
        take();
        BarLayout.reset();
    }
    function defaults(): void {
        take();
        BarLayout.toDefaults();
    }

    // an entry put on the bar (at the end) or taken off it
    function toggle(name: string): void {
        const list = Array.from(listed);
        const at = list.indexOf(name);
        if (at >= 0)
            list.splice(at, 1);
        else
            list.push(name);
        BarLayout.setEntries(screen, list);
    }
    // an entry a place towards the start (-1) or the end (1), past the
    // names the page does not show
    function shift(name: string, by: int): void {
        const list = Array.from(listed);
        const at = list.indexOf(name);
        let to = at + by;
        while (to >= 0 && to < list.length && names[list[to]] === undefined)
            to += by;
        if (at < 0 || to < 0 || to >= list.length)
            return;
        list[at] = list[to];
        list[to] = name;
        BarLayout.setEntries(screen, list);
    }

    // the status lamps (bar.status), as the bar lays them
    readonly property var lamps: [["alarms", "MASTER ALARM"], ["lockKeys", "LOCK KEYS"], ["audio", "AUDIO"], ["microphone", "MIC MUTE"], ["kbLayout", "KEYBOARD LAYOUT"], ["submap", "SUBMAP"], ["network", "NETWORK"], ["vpn", "VPN"], ["bluetooth", "BLUETOOTH"], ["battery", "BATTERY"], ["notifications", "NOTIFICATIONS"], ["updates", "UPDATES"], ["drives", "DRIVES"], ["lamps", "SCRIPT LAMPS"]]

    // The tray: what is in it now, shown or left out (bar.tray.hidden names
    // a part of an item's id or title), then the names left out that
    // nothing in it answers to just now (a program not running).
    readonly property var hidden: Array.from(Config.bar.tray.hidden).filter(h => h.length > 0)
    function hides(h: string, item: var): bool {
        const part = h.toLowerCase();
        return (item.id ?? "").toLowerCase().includes(part) || (item.title ?? "").toLowerCase().includes(part);
    }
    readonly property var tray: {
        const items = SystemTray.items.values;
        const out = items.map(i => ({
                    name: i.id || i.title || "",
                    text: i.title || i.id || "",
                    here: true,
                    on: !hidden.some(h => root.hides(h, i))
                })).filter(r => r.name !== "");
        for (const h of hidden)
            if (!items.some(i => root.hides(h, i)))
                out.push({
                    name: h,
                    text: h + " (not running)",
                    here: false,
                    on: false
                });
        return out;
    }
    // an item left out or put back; a name nothing answers to is dropped
    function trayToggle(row: var): void {
        let list = Array.from(Config.bar.tray.hidden);
        if (!row.here)
            list = list.filter(h => h !== row.name);
        else if (row.on)
            list.push(row.name.toLowerCase());
        else {
            const item = SystemTray.items.values.find(i => (i.id || i.title || "") === row.name);
            list = list.filter(h => h.length > 0 && !(item && hides(h, item)));
        }
        put("tray.hidden", list);
    }

    // the screens there are, and whether each has a bar
    readonly property var screens: Quickshell.screens.map(s => s.name)
    function barred(name: string): bool {
        return !Config.bar.excludedScreens.includes(name);
    }
    // (never the last bar there is: the menu to bring one back is on it)
    function mayUnbar(name: string): bool {
        return screens.some(s => s !== name && barred(s));
    }
    function setBarred(name: string, on: bool): void {
        if (on === barred(name) || (!on && !mayUnbar(name)))
            return;
        const list = Array.from(Config.bar.excludedScreens).filter(s => s !== name);
        if (!on)
            list.push(name);
        put("excludedScreens", list);
    }

    function setCells(to: int): void {
        put("workspaces.shown", Math.max(1, Math.min(20, to)));
    }

    // a row of a list of things that are on or off: a lamp, lit while it
    // is on, and its name; a click on the row flips it
    component LampRow: Item {
        id: lampRow

        property bool lit: false
        property string text
        default property alias extra: tail.data

        signal picked

        Layout.fillWidth: true
        implicitHeight: Tokens.s(26)

        Rectangle {
            anchors.fill: parent
            color: pick.containsMouse ? Colours.plateRaised : "transparent"
            border.color: pick.containsMouse ? Colours.edgeStrong : "transparent"
        }
        MouseArea {
            id: pick

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                Sounds.play("tick");
                lampRow.picked();
            }
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Tokens.s(8)
            anchors.rightMargin: Tokens.s(4)
            spacing: Tokens.s(8)

            Rectangle {
                Layout.preferredWidth: Tokens.s(8)
                Layout.preferredHeight: Tokens.s(8)
                color: lampRow.lit ? Colours.hazard : Colours.crust
                border.width: 1
                border.color: lampRow.lit ? Colours.hazard : Colours.edgeStrong
            }
            Txt {
                Layout.fillWidth: true
                text: lampRow.text
                elide: Text.ElideRight
                color: lampRow.lit ? Colours.text : Colours.engraving
            }
            RowLayout {
                id: tail

                Layout.fillHeight: true
                spacing: 0
            }
        }
    }
    // a small key at the end of a row: a symbol, and what it does in a tip
    component RowKey: Item {
        id: rowKey

        property string glyph
        property string tip
        property bool lit: false

        signal pressed

        Layout.preferredWidth: Tokens.s(22)
        Layout.fillHeight: true

        Icon {
            anchors.centerIn: parent
            text: rowKey.glyph
            size: 16
            color: rowKeyArea.containsMouse ? Colours.bright : rowKey.lit ? Colours.hazard : Colours.label
        }
        MouseArea {
            id: rowKeyArea

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                Sounds.play("tick");
                rowKey.pressed();
            }
        }
        SetTip {
            want: rowKeyArea.containsMouse && !rowKeyArea.pressed
            text: rowKey.tip
        }
    }
    // a switch with what it switches written before it
    component FlagRow: RowLayout {
        id: flagRow

        property string text
        property alias checked: flagKey.checked
        property alias name: flagKey.objectName

        signal flipped(bool on)

        Layout.fillWidth: true
        spacing: Tokens.s(8)

        Txt {
            Layout.fillWidth: true
            text: flagRow.text
            label: true
            elide: Text.ElideRight
            color: Colours.label
        }
        KeySwitch {
            id: flagKey

            colour: Colours.hazard
            onToggled: c => flagRow.flipped(c)
        }
    }

    objectName: "barEdit-page"
    width: Tokens.s(280)
    spacing: Tokens.s(8)

    Timer {
        id: takeSoon

        interval: 400
        onTriggered: root.take()
    }
    // (the page put away within that moment: the size is still taken)
    Component.onDestruction: take()
    Component.onCompleted: BarLayout.begin()

    // The bar went to another edge, by a side chip or a step back to
    // one: the plate shuts (`moved`), and the page opened again is the
    // same sitting, its steps kept.
    Connections {
        target: Config.bar

        function onSideChanged(): void {
            BarLayout.leftAt = Date.now();
            root.moved();
        }
    }
    Shortcut {
        sequence: "Ctrl+Z"
        onActivated: {
            if (BarLayout.steps.length > 0)
                Sounds.play("tick");
            root.undo();
        }
    }

    // ---- the profile in force: its key is the way to the fifth leaf ----
    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.s(8)

        Txt {
            text: "PROFILE"
            label: true
            color: Colours.label
        }
        ChipKey {
            objectName: "barEdit-leaf-profiles"
            Layout.fillWidth: true
            text: root.profile === "" ? "NONE" : root.profile + (root.strayed ? " · CHANGED" : "")
            on: root.leaf === "profiles"
            sound: "tab"
            word.width: Math.min(word.implicitWidth, width - Tokens.s(12))
            word.elide: Text.ElideRight
            onClicked: root.leaf = root.leaf === "profiles" ? "bar" : "profiles"
        }
    }

    // ---- the leaves ----
    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.s(4)

        Repeater {
            model: ["bar", "entries", "lamps", "tray"]

            ChipKey {
                required property string modelData

                objectName: "barEdit-leaf-" + modelData
                Layout.fillWidth: true
                text: modelData.toUpperCase()
                on: root.leaf === modelData
                sound: "tab"
                onClicked: root.leaf = modelData
            }
        }
    }
    Divider {
        Layout.fillWidth: true
    }

    // ======== BAR ========
    ColumnLayout {
        visible: root.leaf === "bar"
        Layout.fillWidth: true
        spacing: root.spacing

        // ---- the size ----
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.s(8)

            Txt {
                text: root.upright ? "WIDTH" : "HEIGHT"
                label: true
                color: Colours.label
            }
            Item {
                Layout.fillWidth: true
            }
            Txt {
                objectName: "barEdit-size"
                text: root.size + " PX"
                // amber while the bar has not taken it yet
                color: root.pending >= 0 ? Colours.hazard : Colours.text
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.s(6)

            ChipKey {
                objectName: "barEdit-less"
                text: "−"
                onClicked: root.nudge(-1)
            }
            RodBar {
                id: track

                objectName: "barEdit-track"
                Layout.fillWidth: true
                // (as long as the row leaves it: its own length is not asked for)
                implicitWidth: 1
                implicitHeight: Tokens.s(14)
                cells: 24
                marker: true
                colour: Colours.hazard
                value: (root.size - root.least) / (root.most - root.least)

                // the bar's own, not RodBar's: it has to know when the hand
                // lets go
                MouseArea {
                    id: hand

                    property real owed: 0

                    function sizeAt(m): int {
                        const f = Math.max(0, Math.min(1, m.x / track.width));
                        return Math.round(root.least + f * (root.most - root.least));
                    }

                    anchors.fill: parent
                    anchors.topMargin: -Tokens.s(6)
                    anchors.bottomMargin: -Tokens.s(6)
                    cursorShape: Qt.PointingHandCursor
                    onPressed: m => {
                        takeSoon.stop();
                        root.ask(sizeAt(m));
                    }
                    onPositionChanged: m => {
                        if (pressed) {
                            const was = root.size;
                            root.ask(sizeAt(m));
                            if (Math.round(was / 6) !== Math.round(root.size / 6))
                                Sounds.play("tick");
                        }
                    }
                    onReleased: root.take()
                    onCanceled: root.take()
                    onWheel: w => {
                        const n = Scroll.notches(hand, w, false);
                        if (n !== 0)
                            root.nudge(n * 2);
                    }
                }
            }
            ChipKey {
                objectName: "barEdit-more"
                text: "+"
                onClicked: root.nudge(1)
            }
        }

        // ---- the edge ----
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.s(4)

            Txt {
                Layout.fillWidth: true
                text: "SIDE"
                label: true
                color: Colours.label
            }
            Repeater {
                model: ["left", "top", "bottom", "right"]

                ChipKey {
                    required property string modelData

                    objectName: "barEdit-side-" + modelData
                    text: modelData.toUpperCase()
                    on: Config.bar.side === modelData
                    word.font.pixelSize: Tokens.font.tiny
                    onClicked: root.setSide(modelData)
                }
            }
        }

        Divider {
            Layout.fillWidth: true
        }

        // ---- the switches ----
        FlagRow {
            name: "barEdit-persistent"
            text: "ALWAYS SHOWN"
            checked: Config.bar.persistent
            onFlipped: on => root.put("persistent", on)
        }
        FlagRow {
            name: "barEdit-clickToOpen"
            text: "CLICK TO OPEN"
            checked: Config.bar.clickToOpen
            onFlipped: on => root.put("clickToOpen", on)
        }

        Divider {
            Layout.fillWidth: true
        }

        // ---- the workspace cells ----
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.s(6)

            Txt {
                Layout.fillWidth: true
                text: "WORKSPACE CELLS"
                label: true
                elide: Text.ElideRight
                color: Colours.label
            }
            ChipKey {
                objectName: "barEdit-cells-less"
                text: "−"
                onClicked: root.setCells(Config.bar.workspaces.shown - 1)
            }
            Txt {
                objectName: "barEdit-cells"
                Layout.minimumWidth: Tokens.s(20)
                horizontalAlignment: Text.AlignHCenter
                text: Config.bar.workspaces.shown
                color: Colours.text
            }
            ChipKey {
                objectName: "barEdit-cells-more"
                text: "+"
                onClicked: root.setCells(Config.bar.workspaces.shown + 1)
            }
        }
        FlagRow {
            name: "barEdit-showEmpty"
            text: "EMPTY CELLS"
            checked: Config.bar.workspaces.showEmpty
            onFlipped: on => root.put("workspaces.showEmpty", on)
        }

        Divider {
            Layout.fillWidth: true
        }

        // ---- the clock ----
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.s(4)

            Txt {
                Layout.fillWidth: true
                text: "CLOCK"
                label: true
                color: Colours.label
            }
            Repeater {
                model: [
                    {
                        key: "twentyFourHour",
                        text: "24 H"
                    },
                    {
                        key: "showSeconds",
                        text: "SECONDS"
                    },
                    {
                        key: "showDate",
                        text: "DATE"
                    }
                ]

                ChipKey {
                    required property var modelData

                    objectName: "barEdit-clock-" + modelData.key
                    text: modelData.text
                    on: Config.bar.clock[modelData.key]
                    word.font.pixelSize: Tokens.font.tiny
                    onClicked: root.put("clock." + modelData.key, !Config.bar.clock[modelData.key])
                }
            }
        }

        // ---- the screens with a bar (where there is more than one) ----
        Divider {
            visible: root.screens.length > 1
            Layout.fillWidth: true
        }
        Txt {
            visible: root.screens.length > 1
            text: "A BAR ON"
            label: true
            color: Colours.label
        }
        Flow {
            visible: root.screens.length > 1
            Layout.fillWidth: true
            spacing: Tokens.s(4)

            Repeater {
                model: root.screens

                ChipKey {
                    required property string modelData

                    objectName: "barEdit-screen-" + modelData
                    text: modelData
                    on: root.barred(modelData)
                    word.font.pixelSize: Tokens.font.tiny
                    onClicked: root.setBarred(modelData, !root.barred(modelData))
                }
            }
        }
    }

    // ======== ENTRIES ========
    ColumnLayout {
        visible: root.leaf === "entries"
        Layout.fillWidth: true
        spacing: root.spacing

        FlagRow {
            name: "barEdit-own"
            visible: root.screen !== ""
            text: "OWN LIST"
            checked: BarLayout.own(root.screen)
            onFlipped: on => BarLayout.setOwn(root.screen, on)
        }

        // ---- what stands on it ----
        Txt {
            text: root.upright ? "ENTRIES, TOP TO BOTTOM" : "ENTRIES, LEFT TO RIGHT"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1

            Repeater {
                model: root.rows

                Item {
                    id: entry

                    required property string modelData
                    required property int index
                    readonly property bool on: root.listed.includes(modelData)
                    readonly property int count: root.rows.filter(e => root.listed.includes(e)).length

                    objectName: "barEdit-entry-" + modelData
                    Layout.fillWidth: true
                    implicitHeight: Tokens.s(26)

                    Rectangle {
                        anchors.fill: parent
                        color: pick.containsMouse ? Colours.plateRaised : "transparent"
                        border.color: pick.containsMouse ? Colours.edgeStrong : "transparent"
                    }
                    MouseArea {
                        id: pick

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Sounds.play("tick");
                            root.toggle(entry.modelData);
                        }
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Tokens.s(8)
                        anchors.rightMargin: Tokens.s(4)
                        spacing: Tokens.s(8)

                        // a lamp: lit while the entry is on the bar
                        Rectangle {
                            Layout.preferredWidth: Tokens.s(8)
                            Layout.preferredHeight: Tokens.s(8)
                            color: entry.on ? Colours.hazard : Colours.crust
                            border.width: 1
                            border.color: entry.on ? Colours.hazard : Colours.edgeStrong
                        }
                        Txt {
                            Layout.fillWidth: true
                            text: root.names[entry.modelData]
                            elide: Text.ElideRight
                            color: entry.on ? Colours.text : Colours.engraving
                        }
                        Repeater {
                            model: [-1, 1]

                            Item {
                                id: arrow

                                required property int modelData
                                readonly property bool can: entry.on && (modelData < 0 ? entry.index > 0 : entry.index < entry.count - 1)

                                objectName: "barEdit-" + (modelData < 0 ? "up-" : "down-") + entry.modelData
                                visible: entry.on
                                Layout.preferredWidth: Tokens.s(22)
                                Layout.fillHeight: true

                                Icon {
                                    anchors.centerIn: parent
                                    text: arrow.modelData < 0 ? "keyboard_arrow_up" : "keyboard_arrow_down"
                                    size: 18
                                    color: !arrow.can ? Colours.edgeStrong : step.containsMouse ? Colours.bright : Colours.label
                                }
                                MouseArea {
                                    id: step

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: arrow.can
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Sounds.play("tick");
                                        root.shift(entry.modelData, arrow.modelData);
                                    }
                                }
                                SetTip {
                                    want: step.containsMouse && !step.pressed
                                    text: arrow.modelData < 0 ? "A place towards the start of the bar" : "A place towards the end of the bar"
                                }
                            }
                        }
                    }
                }
            }
        }

        Txt {
            Layout.fillWidth: true
            // (as wide as the leaf, on as many lines as that takes)
            Layout.preferredWidth: 1
            text: (BarLayout.own(root.screen) ? root.screen + " has a list of its own." : "Every screen shows this list.") + " Drag the entries along the bar itself too, while this page is up."
            wrapMode: Text.WordWrap
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
    }

    // ======== LAMPS ========
    ColumnLayout {
        visible: root.leaf === "lamps"
        Layout.fillWidth: true
        spacing: 1

        Repeater {
            model: root.lamps

            LampRow {
                required property var modelData

                objectName: "barEdit-lamp-" + modelData[0]
                text: modelData[1]
                lit: Config.bar.status[modelData[0]]
                onPicked: root.put("status." + modelData[0], !Config.bar.status[modelData[0]])
            }
        }
    }

    // ======== TRAY ========
    ColumnLayout {
        visible: root.leaf === "tray"
        Layout.fillWidth: true
        spacing: 1

        Txt {
            visible: root.tray.length === 0
            text: "NOTHING IN THE TRAY"
            label: true
            color: Colours.engraving
        }
        Repeater {
            model: root.tray

            LampRow {
                required property var modelData

                objectName: "barEdit-tray-" + modelData.name
                text: modelData.text
                lit: modelData.on
                onPicked: root.trayToggle(modelData)
            }
        }
    }

    // ======== PROFILES ========
    ColumnLayout {
        visible: root.leaf === "profiles"
        Layout.fillWidth: true
        spacing: root.spacing

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1

            Txt {
                visible: BarLayout.profileNames.length === 0
                text: "NO PROFILES YET"
                label: true
                color: Colours.engraving
            }
            Repeater {
                model: BarLayout.profileNames

                LampRow {
                    id: saved

                    required property string modelData
                    readonly property bool inForce: root.profile === modelData
                    readonly property var outputs: BarLayout.outputsOf(modelData)

                    objectName: "barEdit-profile-" + modelData
                    text: modelData + (inForce && root.strayed ? " · CHANGED" : "")
                    lit: inForce
                    onPicked: root.applyProfile(modelData)

                    RowKey {
                        objectName: "barEdit-profile-save-" + saved.modelData
                        glyph: "save"
                        tip: "Keep the bar as it stands now under this name"
                        onPressed: {
                            root.take();
                            BarLayout.saveProfile(saved.modelData);
                        }
                    }
                    RowKey {
                        objectName: "barEdit-profile-outputs-" + saved.modelData
                        glyph: "monitor"
                        lit: saved.outputs.length > 0
                        tip: lit ? "Put on by itself with " + saved.outputs.join(" and ") + ". A click stops that" : "Put this on by itself whenever the screens connected are the ones now"
                        onPressed: BarLayout.setOutputs(saved.modelData, !lit)
                    }
                    RowKey {
                        objectName: "barEdit-profile-rename-" + saved.modelData
                        glyph: "edit"
                        lit: root.renaming === saved.modelData
                        tip: "Rename"
                        onPressed: {
                            root.renaming = lit ? "" : saved.modelData;
                            root.said = "";
                            profileName.text = root.renaming;
                            profileName.forceActiveFocus();
                        }
                    }
                    RowKey {
                        objectName: "barEdit-profile-remove-" + saved.modelData
                        glyph: "delete"
                        tip: "Remove this profile (UNDO brings it back)"
                        onPressed: {
                            if (root.renaming === saved.modelData)
                                root.renaming = "";
                            BarLayout.removeProfile(saved.modelData);
                        }
                    }
                }
            }
        }

        // ---- a name: for the bar as it stands, or a new one for a profile ----
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.s(6)

            Display {
                id: nameGlass

                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.s(28)
                padY: 0
                field: profileName

                Item {
                    width: nameGlass.width - nameGlass.padX * 2
                    height: Tokens.s(28)

                    TextInput {
                        id: profileName

                        Keys.forwardTo: [profileVim]

                        TextScroll {}
                        VimField {
                            id: profileVim
                        }

                        function go(): void {
                            if (root.nameGiven(text))
                                text = "";
                        }

                        objectName: "barEdit-profile-name"
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        color: Colours.displayText
                        selectionColor: Colours.alpha(Colours.coolant, 0.4)
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.small
                        clip: true
                        onAccepted: go()
                        onTextEdited: root.said = ""

                        Txt {
                            visible: profileName.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.renaming !== "" ? "NEW NAME" : "NAME"
                            color: Colours.displayLabel
                            font.pixelSize: Tokens.font.tiny
                            font.letterSpacing: Tokens.font.tracking
                        }
                    }
                }
            }
            ChipKey {
                objectName: "barEdit-profile-go"
                text: root.renaming !== "" ? "RENAME" : "SAVE AS"
                onClicked: profileName.go()
            }
        }
        Txt {
            Layout.fillWidth: true
            // (as wide as the leaf, on as many lines as that takes)
            Layout.preferredWidth: 1
            text: root.said !== "" ? root.said : "A profile keeps the bar's side, size, entries and lamps. A click on one puts it on the bar; the screen key has it put on by itself for the screens connected now."
            wrapMode: Text.WordWrap
            color: root.said !== "" ? Colours.accent : Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
    }

    // ---- steps back: under every leaf ----
    Divider {
        Layout.fillWidth: true
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.s(4)

        Repeater {
            model: [
                {
                    name: "undo",
                    text: "UNDO",
                    tip: "Take the last change back (Ctrl+Z)"
                },
                {
                    name: "reset",
                    text: "RESET",
                    tip: "The bar as it was when this page opened"
                },
                {
                    name: "defaults",
                    text: "DEFAULTS",
                    tip: "The shell's own bar. UNDO takes this back too"
                }
            ]

            ChipKey {
                id: back

                required property var modelData
                // something to take back, to go back to, or to change
                readonly property bool can: modelData.name === "undo" ? BarLayout.steps.length > 0 || root.pending >= 0 : modelData.name === "reset" ? BarLayout.differs(BarLayout.opened) : root.offDefaults

                objectName: "barEdit-" + modelData.name
                Layout.fillWidth: true
                text: modelData.text
                enabled: can
                opacity: can ? 1 : 0.4
                onClicked: {
                    if (modelData.name === "undo")
                        root.undo();
                    else if (modelData.name === "reset")
                        root.reset();
                    else
                        root.defaults();
                }

                SetTip {
                    want: back.hovered
                    text: back.modelData.tip
                }
            }
        }
    }
}
