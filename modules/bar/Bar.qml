// modules/bar/Bar.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Criticality
import qs.config
import qs.services
import qs.components

// The bar. Entries come from Config.bar.entries (or the screen's own list,
// bar.screens: services/BarLayout.qml), top to bottom; "spacer"
// takes up the slack. Each entry reports hover to the popouts with the name
// of the panel it opens (or "" for none). Along the top or bottom of the
// screen (`horizontal`, bar.side) the same entries run left to right, each
// in a form that lies along the bar (handed `horizontal` and `side` as it
// is `wide`), fitted along its length the same way.
Item {
    id: root

    required property ShellScreen screen
    required property HyprlandMonitor monitor
    required property Item popouts
    // lying along the top or bottom of the screen (bar.side), its entries
    // left to right, rather than standing up a side
    property bool horizontal: false
    // the edge it stands on: "left", "right", "top" or "bottom"
    property string side: "left"
    // its size across its edge, in px: this screen's own where it has one
    // (bar.screens), handed on to every entry that has an `across`
    property int across: Tokens.bar.widthOf(horizontal)
    // the active window's legend is only as long as its name, right after
    // what comes before it (the workspaces), and the spacer fills: it
    // still gives way first when the bar is short, down to nothing. The
    // bar's pocket is cut there (and the legend stands in it, like a tab,
    // along the top or bottom and up a wide bar: see `legendInPocket`).
    // A wide bar (bar.width): once half the plate is as wide as a lamp on
    // the usual bar, the status lamps and workspace cells go two abreast,
    // the tray lies in one row and the battery on its side. Then hovering
    // those entries opens nothing: a click does, so the pointer can cross
    // the bar to a panel without tripping the items it passes. Handed to
    // every entry that has a `wide` property.
    // (never lying along the top or bottom: there the bar is only as tall
    // as a lamp)
    readonly property bool wide: !horizontal && (across - Tokens.s(6) * 2 - Tokens.s(3) * 3) / 2 >= Tokens.s(34)
    // the entries' panels open on a click, not on hover: on a wide bar, or
    // everywhere with bar.clickToOpen. Handed to every entry that has a
    // `clicks` property.
    readonly property bool clicks: wide || Config.bar.clickToOpen
    // what stands on it. The launcher and the dashboard have no keys on
    // it: they come out of the frame, or of the bar's pocket (see
    // `pocketFrom`). Up a side the "launcher" entry says where the core
    // logo goes, where the launcher's key used to be; "dashboard" is
    // passed over (both were keys once). Up a side the core never stands
    // right over the workspaces but right under them: they are at the
    // corner then, where the wheel turns them (`cornerCells`).
    // the list as written, for this screen
    readonly property var listed: BarLayout.entries(screen?.name ?? "")
    readonly property var shown: {
        const all = listed.filter(e => e !== "dashboard");
        const out = all.filter(e => e !== "launcher");
        if (horizontal)
            return out;
        const at = all.indexOf("launcher");
        if (at >= 0 && out.includes("logo")) {
            out.splice(out.indexOf("logo"), 1);
            out.splice(at, 0, "logo");
        }
        const core = out.indexOf("logo");
        if (core >= 0 && out[core + 1] === "workspaces")
            out.splice(core, 2, "workspaces", "logo");
        return out;
    }

    // The workspaces when they stand at the bar's first corner, by
    // themselves or with the core alone before them. The pointer thrown
    // into that corner of the screen, or anywhere on the bar from there to
    // the last cell, turns them with the wheel.
    readonly property Item cornerCells: {
        const at = shown.indexOf("workspaces");
        if (at < 0 || at > 1 || (at === 1 && shown[0] !== "logo"))
            return null;
        const it = entries.count > at ? entries.itemAt(at) : null;
        return it?.fitted ? it : null;
    }
    MouseArea {
        objectName: "barCorner"
        // under the entries: one that takes the wheel itself has it first
        z: -1
        width: !root.cornerCells ? 0 : root.horizontal ? grid.x + root.cornerCells.x + root.cornerCells.width : root.width
        height: !root.cornerCells ? 0 : root.horizontal ? root.height : grid.y + root.cornerCells.y + root.cornerCells.height
        acceptedButtons: Qt.NoButton
        cursorShape: undefined
        onWheel: w => root.cornerCells?.item?.wheel(w)
    }

    // Where the spacer lies, along the bar, from the end of what comes
    // before it (the active window's name) to the start of what comes
    // after (the tray), in the bar's own coordinates; the window cuts the
    // bar's pocket there (Frame). Both 0 with no spacer.
    property Item spacerItem: null
    readonly property real pocketFrom: spacerItem?.visible ? gapFrom : 0
    readonly property real pocketTo: spacerItem?.visible ? gapTo : 0
    // the same with the bar tucked away too, where a drawer out of the bare
    // frame comes out (ContentWindow's drawerAt): the row is laid out
    // whether it is drawn or not
    readonly property real gapFrom: !spacerItem?.parent ? 0 : horizontal ? spacerItem.parent.x + grid.x : spacerItem.parent.y + grid.y
    readonly property real gapTo: !spacerItem?.parent ? 0 : gapFrom + (horizontal ? spacerItem.parent.width : spacerItem.parent.height)

    // what the active window's legend leaves the spacer, so a short screen
    // keeps its pocket: ContentWindow cuts one into a spacer with a floor
    // 160 px long between its slants along the bar, and into any 64 px of
    // spacer up a side (the slants made shallower to fit)
    readonly property real pocketRoom: !listed.includes("spacer") ? 0 : horizontal ? Tokens.s(160) + 2 * across : Tokens.s(64)

    // The pocket as the window cuts it (ContentWindow, Frame), handed in:
    // whether there is one, how far it has closed over for the drawer
    // coming out of it (0 open .. 1 shut), and how its sides run (along
    // the bar per pixel deep, and the ledge halfway down). The carried
    // bar's ghost has none.
    property bool pocketed: false
    property real pocketShut: 0
    property real pocketRun: 1
    property real pocketStep: Tokens.s(10)
    // How deep the cut is from the bar's inner edge: ContentWindow's
    // pocketReach, taken at the bar's full width so this doesn't change as
    // the bar slides out (and at this bar's own width, lying along or
    // upright: the ghost stands as it will on its new edge). Along the top
    // or bottom it runs to the frame; up a side it is only a channel.
    readonly property real recess: horizontal ? across - Tokens.border.thickness : Math.min(across - Tokens.border.thickness, Tokens.s(32))
    // the least floor the frame leaves a short pocket, making its slants
    // shallower to fit (ContentWindow hands it to Frame)
    readonly property real pocketFloorMin: Tokens.s(24)
    // The cut as Frame makes it at this length (its pocketGeom): as deep
    // as the recess, or shallower where the mouth is too short for two
    // full slants and the least floor, with a ledge no longer than it is
    // deep; and the length of its floor, between the slants.
    readonly property real pocketDepth: {
        const room = pocketTo - pocketFrom - pocketFloorMin;
        const run = Math.max(0, pocketRun);
        return Math.max(0, run > 0.001 ? Math.min(recess, room / (2 * run)) : recess);
    }
    readonly property real pocketFloor: {
        const length = Math.max(0, pocketTo - pocketFrom);
        const run = Math.max(0, pocketRun);
        const ledge = Math.max(0, Math.min(pocketStep, pocketDepth, (length - pocketFloorMin - 2 * pocketDepth * run) / 2));
        return Math.max(0, length - 2 * (pocketDepth * run + ledge));
    }

    // The active window's legend stands in the pocket like a tab (its own
    // entry left out of the row, so the spacer and the pocket run on from
    // what comes before it), in a Loader of its own (ActiveWindow's
    // `pocket`). Along the top or bottom it lies flat, centred on the
    // pocket, in the recess between the frame and the bar's edge; with no
    // pocket cut (a short bar) it lies over the spacer where it would have
    // stood, after the entry before it. Up a wide bar it stands across the
    // middle of the channel, if the channel is as deep as its line is
    // tall. On the narrow bar it keeps its place under the workspaces.
    FontMetrics {
        id: nameLine

        font.family: Tokens.font.mono
        font.pixelSize: Tokens.font.small
        font.weight: Font.Bold
    }
    readonly property bool legendInPocket: listed.includes("spacer") && listed.includes("activeWindow") && (horizontal || (wide && recess >= nameLine.height + Tokens.s(4)))
    // how long the legend is, hanging in the pocket along the top or bottom
    readonly property real legendLength: horizontal && legendInPocket ? pocketLegend.item?.anchor?.width ?? 0 : 0
    // and up a side, whether it is drawn there now (a short pocket may
    // leave it no room): the frame then moves the vent off the floor into
    // the bar beside it
    readonly property bool legendStands: legendInPocket && !horizontal && (pocketLegend.item?.standing ?? false)

    // the item a popout should line up with, for popouts opened over IPC
    function anchorFor(name: string): Item {
        if (pocketLegend.item?.popoutName === name)
            return pocketLegend.item.anchor;
        for (let i = 0; i < entries.count; i++) {
            const loader = entries.itemAt(i);
            const it = loader?.item;
            if (!it)
                continue;
            if (it.popoutName === name)
                return it;
            const sub = it.anchorFor?.(name);
            if (sub)
                return sub;
        }
        return null;
    }

    // A bar with more on it than the screen is long (large text, or a
    // drawer of special workspaces out on a small screen) closes its gaps
    // up first; then the entries that can do with less are told to (`tight`:
    // the clock gives up its date).
    readonly property int gap: Tokens.spacing.m
    readonly property int minGap: Math.min(gap, Tokens.s(4))
    readonly property real room: (horizontal ? width : height) - (Tokens.border.thickness + Tokens.bar.padding) * 2
    // what the entries take: as they stand, or all at their full length
    // (which is what `tight` goes by, so it can't undo itself)
    function taken(loose: bool): real {
        let length = 0;
        for (let i = 0; i < entries.count; i++) {
            const e = entries.itemAt(i);
            if (e?.fitted)
                length += e.fills ? e.reserve : loose ? e.looseLength : e.length;
        }
        return length;
    }
    readonly property int gaps: {
        let n = 0;
        for (let i = 0; i < entries.count; i++)
            if (entries.itemAt(i)?.fitted)
                n++;
        return Math.max(0, n - 1);
    }
    readonly property bool tight: room > 0 && taken(true) + gaps * minGap > room
    readonly property real over: taken(false) + gaps * gap - room
    // Then the entries that can be drawn smaller (`maxLength`: the SCRAM
    // button) are given what the rest leave, at the least gaps: so the
    // spacer goes first, then the gaps, then the clock's date, then these.
    // What they take themselves is left out, so it can't chase itself.
    function lengthFor(skip: Item): real {
        let length = 0;
        for (let i = 0; i < entries.count; i++) {
            const e = entries.itemAt(i);
            if (e && e !== skip && e.fitted)
                length += e.fills ? e.reserve : e.length;
        }
        return room - length - gaps * minGap;
    }

    // a column down the bar, or a row along it: one cell per entry
    GridLayout {
        id: grid

        readonly property real spacing: root.over > 0 && root.gaps > 0 ? Math.max(root.minGap, Math.floor(root.gap - root.over / root.gaps)) : root.gap

        anchors.fill: parent
        anchors.topMargin: root.horizontal ? 0 : Tokens.border.thickness + Tokens.bar.padding
        anchors.bottomMargin: root.horizontal ? 0 : Tokens.border.thickness + Tokens.bar.padding
        anchors.leftMargin: root.horizontal ? Tokens.border.thickness + Tokens.bar.padding : 0
        anchors.rightMargin: root.horizontal ? Tokens.border.thickness + Tokens.bar.padding : 0
        flow: root.horizontal ? GridLayout.LeftToRight : GridLayout.TopToBottom
        rows: root.horizontal ? 1 : -1
        columns: root.horizontal ? -1 : 1
        rowSpacing: spacing
        columnSpacing: spacing

        Repeater {
            id: entries

            model: root.shown

            Loader {
                id: entry

                required property string modelData

                Layout.alignment: root.horizontal ? Qt.AlignVCenter : Qt.AlignHCenter
                readonly property bool fills: modelData === "spacer"
                // the active window's legend standing in the pocket instead
                readonly property bool inPocket: modelData === "activeWindow" && root.legendInPocket

                active: !inPocket
                // an idle spacer is dropped, so it adds no gap either
                readonly property bool fitted: !inPocket && (item?.shown ?? true) && (modelData !== "spacer" || fills)
                readonly property real length: (root.horizontal ? item?.implicitWidth : item?.implicitHeight) ?? 0
                readonly property real looseLength: (root.horizontal ? item?.looseWidth : item?.looseHeight) ?? length
                readonly property real across: (root.horizontal ? item?.implicitHeight : item?.implicitWidth) ?? 0
                // on the wide bar the active window's two-line legend needs
                // its full height: it is never squeezed into the plates
                // beside it
                readonly property real reserve: root.wide && modelData === "activeWindow" && (item?.flat ?? false) ? length : 0

                // (lying along the bar, the spacer spans it across too, so
                // its hover covers the empty bar)
                Layout.fillHeight: root.horizontal ? modelData === "spacer" : fills
                Layout.fillWidth: root.horizontal && fills
                Layout.minimumHeight: root.horizontal ? -1 : reserve
                Layout.minimumWidth: root.horizontal ? reserve : -1
                // the legend is its own length and no more, nor past what
                // the other entries leave it and the pocket (`pocketRoom`)
                Layout.maximumWidth: root.horizontal && modelData === "activeWindow" ? Math.max(0, Math.min(length, root.lengthFor(entry) - root.pocketRoom)) : Number.POSITIVE_INFINITY
                Layout.maximumHeight: !root.horizontal && modelData === "activeWindow" ? Math.max(reserve, Math.min(length, root.lengthFor(entry) - root.pocketRoom)) : Number.POSITIVE_INFINITY
                Layout.preferredWidth: root.horizontal ? (modelData === "spacer" ? -1 : length) : across
                Layout.preferredHeight: root.horizontal ? across : (modelData === "spacer" ? -1 : length)
                visible: fitted

                Binding {
                    when: entry.item?.clicks !== undefined
                    target: entry.item
                    property: "clicks"
                    value: root.clicks
                }

                Binding {
                    when: entry.item?.tight !== undefined
                    target: entry.item
                    property: "tight"
                    value: root.tight
                }

                Binding {
                    when: entry.item?.across !== undefined
                    target: entry.item
                    property: "across"
                    value: root.across
                }

                Binding {
                    when: entry.item?.horizontal !== undefined
                    target: entry.item
                    property: "horizontal"
                    value: root.horizontal
                }

                Binding {
                    when: entry.item?.side !== undefined
                    target: entry.item
                    property: "side"
                    value: root.side
                }

                Binding {
                    when: entry.modelData === "power" && root.room > 0
                    target: entry.item
                    property: "maxLength"
                    value: root.lengthFor(entry)
                }

                Binding {
                    when: entry.item?.wide !== undefined
                    target: entry.item
                    property: "wide"
                    value: root.wide
                }

                sourceComponent: {
                    switch (modelData) {
                    case "logo":
                        return logo;
                    case "workspaces":
                        return workspaces;
                    case "activeWindow":
                        return activeWindow;
                    case "tray":
                        return tray;
                    case "output":
                        return output;
                    case "status":
                        return status;
                    case "clock":
                        return clock;
                    case "power":
                        return power;
                    case "spacer":
                        return spacer;
                    }
                    Logger.warn("bar", "unknown entry in bar.entries: " + modelData);
                    return null;
                }
            }
        }
    }

    // The active window's legend in the pocket (`legendInPocket`): over
    // the pocket's length, across the cut, the bar's inner edge to the
    // floor (the frame, along the top or bottom; shallower as the pocket
    // closes over, and faded out before it has, so it never lies over the
    // drawer coming out; up a side, shallower in a short pocket). With no
    // cut along the top or bottom, the spacer's cell, the bar's height.
    Loader {
        id: pocketLegend

        objectName: "pocketLegend"

        readonly property bool cut: !root.horizontal || root.pocketed
        readonly property real deep: root.pocketDepth * (1 - root.pocketShut)

        // kept while the bar is tucked away too, so a panel opened over
        // IPC then still has it to line up with
        active: root.legendInPocket && root.spacerItem !== null
        opacity: root.horizontal && cut ? Math.max(0, 1 - 2 * root.pocketShut) : 1
        visible: (item?.shown ?? false) && opacity > 0
        x: root.horizontal ? root.pocketFrom : root.side === "right" ? 0 : root.width - deep
        y: !root.horizontal ? root.pocketFrom : !cut || root.side === "bottom" ? 0 : root.height - deep
        width: root.horizontal ? Math.max(0, root.pocketTo - root.pocketFrom) : deep
        height: !root.horizontal ? Math.max(0, root.pocketTo - root.pocketFrom) : cut ? deep : root.height

        sourceComponent: ActiveWindow {
            monitor: root.monitor
            popouts: root.popouts
            pocket: pocketLegend.cut
            floor: root.pocketFloor
            // with no cut, where the entry before it ends: the bar's gap
            // back
            lead: grid.spacing
            horizontal: root.horizontal
            side: root.side
            wide: root.wide
            clicks: root.clicks
        }
    }

    // EDIT BAR is up on this screen (the bar's menu, BarEdit.qml): every
    // entry wears an outline, and one taken hold of is dragged along the
    // bar to its new place, marked by a line as it goes; let go, the list
    // is written. Over the entries, so none of them takes the press, nor
    // opens a panel in the page's place under the pointer.
    readonly property bool editing: enabled && BarLayout.editing !== "" && BarLayout.editing === (screen?.name ?? "")

    Item {
        id: hold

        // the entry in hand (its name), and the entry it would stand
        // before ("" for the end of the bar)
        property string held: ""
        property string before: ""
        property bool moved: false

        // the entries that are drawn, in order: name, start and end along
        // the bar
        function spots(): var {
            const out = [];
            for (let i = 0; i < entries.count; i++) {
                const e = entries.itemAt(i);
                if (e?.fitted)
                    out.push({
                        name: e.modelData,
                        from: root.horizontal ? e.x : e.y,
                        to: root.horizontal ? e.x + e.width : e.y + e.height
                    });
            }
            return out;
        }
        function at(along: real): string {
            return spots().find(s => along >= s.from && along <= s.to)?.name ?? "";
        }
        function aim(along: real): void {
            const rest = spots().filter(s => s.name !== held);
            const next = rest.find(s => along < (s.from + s.to) / 2)?.name ?? "";
            if (next !== before) {
                before = next;
                Sounds.play("tick");
            }
            moved = true;
        }
        // where the line stands, along the bar: in the gap before `before`
        readonly property real mark: {
            if (held === "")
                return 0;
            const all = spots();
            const rest = all.filter(s => s.name !== held);
            const half = grid.spacing / 2;
            if (rest.length === 0)
                return 0;
            if (before === "")
                return rest[rest.length - 1].to + half;
            return rest.find(s => s.name === before).from - half;
        }
        function drop(): void {
            const name = held;
            held = "";
            if (!moved || name === "")
                return;
            // what is drawn, with the one in hand at its new place
            const order = root.shown.filter(e => e !== name);
            const to = before === "" ? -1 : order.indexOf(before);
            // (the end of the drawn ones: after the last of them, before
            // any that is not drawn just now)
            const last = spots().filter(s => s.name !== name).pop()?.name ?? "";
            order.splice(to >= 0 ? to : order.indexOf(last) + 1, 0, name);
            if (order.join() === root.shown.join())
                return;
            // Up a side the core is drawn under the workspaces it is
            // written before (`shown`): written back as it was, unless one
            // of the two was the one moved.
            const core = order.indexOf("logo");
            if (!root.horizontal && name !== "logo" && name !== "workspaces" && core > 0 && order[core - 1] === "workspaces" && root.listed.indexOf("logo") < root.listed.indexOf("workspaces"))
                order.splice(core - 1, 2, "logo", "workspaces");
            Sounds.play("key-down", 0.7);
            BarLayout.setEntries(root.screen?.name ?? "", order);
        }

        anchors.fill: grid
        visible: root.editing
        z: 5

        Repeater {
            model: root.editing ? root.shown : []

            Rectangle {
                id: ring

                required property string modelData
                required property int index
                // (looked up again as the entries are made)
                readonly property Item of: entries.count > index ? entries.itemAt(index) : null

                objectName: "barHold-" + modelData
                visible: !!of?.fitted
                x: (of?.x ?? 0) - Tokens.s(2)
                y: (of?.y ?? 0) - Tokens.s(2)
                width: (of?.width ?? 0) + Tokens.s(4)
                height: (of?.height ?? 0) + Tokens.s(4)
                color: hold.held === modelData ? Colours.alpha(Colours.hazard, 0.18) : "transparent"
                border.width: 1
                border.color: hold.held === modelData ? Colours.hazard : Colours.alpha(Colours.hazard, 0.45)
            }
        }
        Rectangle {
            objectName: "barHoldMark"
            visible: hold.held !== "" && hold.moved
            color: Colours.bright
            x: root.horizontal ? Math.round(hold.mark) - 1 : 0
            y: root.horizontal ? 0 : Math.round(hold.mark) - 1
            width: root.horizontal ? 2 : parent.width
            height: root.horizontal ? parent.height : 2
        }
        MouseArea {
            anchors.fill: parent
            enabled: root.editing
            acceptedButtons: Qt.LeftButton
            cursorShape: hold.held !== "" ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            onPressed: m => {
                hold.moved = false;
                hold.before = "";
                hold.held = hold.at(root.horizontal ? m.x : m.y);
            }
            onPositionChanged: m => {
                if (pressed && hold.held !== "")
                    hold.aim(root.horizontal ? m.x : m.y);
            }
            onReleased: hold.drop()
            onCanceled: hold.held = ""
        }
    }

    // A right click on the bar, anywhere but on a tray item or a status
    // lamp (those take the right button themselves, for a menu or a
    // switch of their own): the bar's menu (modules/popouts/BarMenu.qml),
    // at the pointer. Under the entries, so theirs come first; a second
    // one puts the menu away, from where it is (the anchor stays).
    Item {
        id: menuAt

        width: 1
        height: 1
    }
    MouseArea {
        objectName: "barMenuArea"
        anchors.fill: parent
        z: -1
        acceptedButtons: Qt.RightButton
        onClicked: m => {
            if (root.popouts.current !== "barmenu") {
                menuAt.x = m.x;
                menuAt.y = m.y;
            }
            Sounds.play("key-down", 0.7);
            root.popouts.openPinned("barmenu", menuAt);
        }
    }

    Component {
        id: spacer

        Item {
            id: gap

            Component.onCompleted: root.spacerItem = gap
            Component.onDestruction: if (root.spacerItem === gap)
                root.spacerItem = null

            // the pointer crossing empty bar closes hover popouts
            HoverHandler {
                onHoveredChanged: if (hovered)
                    root.popouts.hoverOpen("", null)
            }
        }
    }
    Component {
        id: logo

        CoreLogo {
            popouts: root.popouts
        }
    }
    Component {
        id: workspaces

        Workspaces {
            monitor: root.monitor
            popouts: root.popouts
        }
    }
    Component {
        id: activeWindow

        ActiveWindow {
            monitor: root.monitor
            popouts: root.popouts
        }
    }
    Component {
        id: tray

        Tray {
            popouts: root.popouts
        }
    }
    Component {
        id: output

        OutputMeter {
            popouts: root.popouts
        }
    }
    Component {
        id: status

        StatusLamps {
            popouts: root.popouts
        }
    }
    Component {
        id: clock

        Clock {
            popouts: root.popouts
        }
    }
    Component {
        id: power

        Scram {
            popouts: root.popouts
        }
    }
}
