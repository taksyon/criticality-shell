// modules/widgets/PendantStation.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Hyprland
import Criticality
import qs.config
import qs.services
import qs.components

// PENDANT STATION, a desk widget: a tabbed plate of keys that start what
// you pick for them. Three tabs stand out of its top edge, one a bank of
// six keys: DESK and PLANT are the shell's own apps (services/
// ShellApps.qml), USED the six desktop apps started most (the launcher's
// counts, services/Apps.qml). Under the tabs a header with the shift clock
// behind glass, the date and one dim line; then the keys, numbered 01 to
// 06, each with a lamp down its left edge that is lit while its app is
// open or has a window.
//
// The tab of the bank that is up stands 14 px taller than the other two,
// so the outline changes with the bank: the body and the window's shape
// follow at once. The bank is kept (`bank` in the widget's state: 0, 1 or
// 2), which is also how the rig turns it:
// Widgets.setState("pendant", "bank", 2). The checks of every widget's
// frame (tools/rig/checks/check_widgets.py) use this as their example of
// an outline that follows a kept state: `bank` and its three outlines stay.
//
// A shell key opens its app as the app's key on the apparatus rack does,
// and shuts it too: an app that opens by itself is opened, brought here
// from another workspace, or shut when it is here; a tool goes by the
// frame. A USED key goes to the app's window when it has one and starts
// the app when it has none. The USED bank is ranked as the widget is put
// out and each time its tab is asked for, never while it stands, so no key
// moves under the hand.
//
// Nothing here ticks. The readings (the time, the lamps, the windows on
// the desk) are taken as they change while the widget can be seen, and
// once more when it is seen again.
WidgetWindow {
    id: widget

    key: "pendant"
    designWidth: 400
    designHeight: 420
    // a cut edge of bare steel: the plate is told by its outline, and the
    // red is kept for what is lit
    tone: Colours.overlay1
    pieces: [
        {
            material: "plate",
            points: [[0, 50], [10, 40]].concat(tab(0, bank === 0), tab(1, bank === 1), tab(2, bank === 2), [[350, 40], [372, 62], [372, 150], [400, 178], [400, 242], [372, 270], [372, 398], [361, 409], [357, 409], [346, 420], [152, 420], [147, 415], [113, 415], [108, 420], [10, 420], [0, 410]])
        }
    ]

    // the one colour of its lights: the shell's own red, as the bar's clock
    readonly property color accent: Colours.accent

    // ---- the banks ----
    // DESK and PLANT: keys of ShellApps, each with the line that stands
    // under its name (what the plant calls it, or what it is). USED has
    // none of its own: `used` below.
    readonly property var banks: [
        {
            name: "DESK",
            title: "DESK BANK",
            keys: [["files", "fuel handling"], ["editor", "text and code"], ["term", "dashboard tray"], ["assistant", "claude"], ["calc", "quick sums"], ["calendar", "shift calendar"]]
        },
        {
            name: "PLANT",
            title: "PLANT BANK",
            keys: [["plant", "system updates"], ["mimic", "every workspace"], ["processes", "what is running"], ["netmon", "network monitor"], ["storage", "spent fuel pool"], ["alarms", "alarm history"]]
        },
        {
            name: "USED",
            title: "MOST USED",
            keys: []
        }
    ]
    // the bank whose tab is up
    readonly property int bank: Math.max(0, Math.min(2, Math.round(Number(store.bank) || 0)))
    // where its hex bolts are, in design px: the foot, the top right corner
    // under its cut, and the lug
    readonly property var bolts: [[15, 404.5], [358, 56], [384, 182], [384, 238]]
    // each tab across, in design px: foot, shoulder, shoulder, foot
    readonly property var tabs: [[16, 24, 100, 108], [120, 128, 204, 212], [224, 232, 308, 316]]

    // a tab's outline, its top cut at both corners, up or down
    function tab(n: int, up: bool): var {
        const [a, b, c, d] = tabs[n];
        const top = up ? 0 : 14;
        return [[a, 40], [a, top + 8], [b, top], [c, top], [d, top + 8], [d, 40]];
    }
    // A bank asked for by the hand: it comes up and is kept.
    function pick(n: int): void {
        const to = Math.max(0, Math.min(banks.length - 1, n));
        if (to !== bank && keep("bank", to))
            Sounds.play("tab");
    }
    // A tab clicked: its bank comes up. USED, up already, is ranked again,
    // and its keys tear to say that it was.
    function tabbed(n: int): void {
        if (n !== bank) {
            pick(n);
            return;
        }
        if (n !== 2)
            return;
        rank();
        Sounds.play("tab");
        if (live)
            tear.restart();
    }
    onBankChanged: {
        // (USED is ranked as it comes up, however it was asked for)
        if (bank === 2)
            rank();
        // the keys change all at once: one short tear, no easing
        if (live)
            tear.restart();
    }

    // ---- the readings ----
    // Each is a plain property bound to the service that has it. (Not
    // readonly: the rig gives the widget readings of its own.)
    // the time as the bar's clock shows it, and am or pm on a twelve-hour one
    property string clock: Time.hours + ":" + Time.minutes
    property string meridiem: Time.twentyFour ? "" : Time.amPm
    // the date as the bar writes it. (Worked out as the minute changes:
    // Time.now itself changes every second.)
    property string day: {
        Time.minutes;
        return Qt.formatDateTime(new Date(), "ddd dd MMM").toUpperCase();
    }
    // the annunciator's lamp test: every lamp is lit while it is held
    property bool lampTest: Alarms.lampTest
    // the shell's own keys that are open now, and those whose part of the
    // shell is turned off
    readonly property var shellKeys: banks[0].keys.concat(banks[1].keys).map(k => k[0])
    property var opened: shellKeys.filter(k => {
        const app = ShellApps.find(k);
        return !!app && app.openable && app.isOpen;
    })
    property var off: shellKeys.filter(k => !(ShellApps.find(k)?.on ?? false))
    // the launcher's catalogue, and how often each app was started
    property var catalogue: Apps.entries
    property var counts: Apps.counts
    // The windows on the desk as Hyprland lists them, a line each: its
    // address, a space, its class. Read only while the USED bank can be
    // seen; and a text, so that it changes when a window comes or goes
    // and not each time Hyprland lists them over again.
    property string clients: live && bank === 2 ? Hyprland.toplevels.values.map(t => t.address + " " + (t.lastIpcObject?.class ?? "")).join("\n") : ""

    // The desktop apps that have a window, by desktop id: the address of
    // the first window of each. A window is its app's when its class is
    // the app's id, or when Quickshell finds that app for the class (as
    // the window switcher finds a window's icon).
    function standing(): var {
        const at = Object.create(null);
        const known = Object.create(null);
        for (const line of clients.split("\n")) {
            const cut = line.indexOf(" ");
            const cls = cut < 0 ? "" : line.slice(cut + 1);
            // (the shell's own windows are no app's)
            if (cls === "" || cls === "org.quickshell")
                continue;
            if (known[cls] === undefined)
                known[cls] = DesktopEntries.heuristicLookup(cls)?.id ?? "";
            for (const id of [cls, known[cls]])
                if (id !== "" && at[id] === undefined)
                    at[id] = line.slice(0, cut);
        }
        return at;
    }

    // ---- what is shown ----
    // The readings as last taken: while the widget can be seen, and once
    // as it is seen again. Unseen, a reading that changes is left alone.
    property var seen: ({
            clock: "",
            meridiem: "",
            day: "",
            test: false,
            opened: [],
            off: [],
            running: ({})
        })
    function take(): void {
        seen = {
            clock: clock,
            meridiem: meridiem,
            day: day,
            test: lampTest,
            opened: opened ?? [],
            off: off ?? [],
            running: standing()
        };
    }
    readonly property var readings: [clock, meridiem, day, lampTest, opened, off, clients]
    onReadingsChanged: if (live)
        take()
    onLiveChanged: {
        if (live)
            take();
        else
            tear.clear();
    }

    // The USED bank: the six apps of the catalogue started most, the most
    // first, as [{ id, name, line, count }]. Ranked by rank() and then
    // left alone: the counts go up as you work, and a key that changed
    // places by itself would be pressed by mistake.
    property var used: []
    // Whether it was ranked from lists that had something in them. At the
    // shell's start the widget may be out before the catalogue and the
    // counts are read: until both are, each change of them ranks again.
    property bool ranked: false
    function rank(): void {
        const all = [...(catalogue ?? [])];
        const n = counts ?? {};
        const times = e => Number(n[e.id]) || 0;
        used = all.filter(e => !!e && times(e) > 0).sort((a, b) => times(b) - times(a) || String(a.name).localeCompare(String(b.name))).slice(0, 6).map(e => ({
                    id: e.id,
                    name: e.name,
                    line: String(e.genericName || e.id).toLowerCase(),
                    count: times(e)
                }));
        ranked = all.length > 0 && Object.keys(n).length > 0;
    }
    onCatalogueChanged: if (!ranked)
        rank()
    onCountsChanged: if (!ranked)
        rank()
    Component.onCompleted: {
        rank();
        // (made where it can be seen at once, no change of `live` comes)
        if (live)
            take();
    }

    // The six keys of the bank that is up, as they are shown: [{ id, name,
    // line, state, word, count }]. `state` is "idle", "lit" (open, or it
    // has a window), "off" (its part of the shell is turned off) or
    // "spare" (USED has fewer than six apps to show).
    readonly property var faces: {
        const shown = seen;
        const list = [];
        for (let i = 0; i < 6; i++) {
            if (bank < 2) {
                const [id, line] = banks[bank].keys[i];
                const app = ShellApps.find(id);
                const state = !app || shown.off.includes(id) ? "off" : shown.opened.includes(id) ? "lit" : "idle";
                list.push({
                    id: id,
                    name: app?.name ?? id,
                    line: line,
                    state: state,
                    word: state === "off" ? "OFF" : state === "lit" ? "OPEN" : "",
                    count: 0
                });
                continue;
            }
            const app = used[i];
            const lit = !!app && shown.running[app.id] !== undefined;
            list.push({
                id: app?.id ?? "",
                name: app?.name ?? "SPARE",
                line: app?.line ?? "",
                state: !app ? "spare" : lit ? "lit" : "idle",
                word: lit ? "RUNNING" : "",
                count: app?.count ?? 0
            });
        }
        return list;
    }

    // ---- the hand ----
    // the key the pointer is on (-1: none)
    property int pointing: -1
    // how many times the keys have torn (for the rig)
    readonly property int tears: tear.runs
    // What the header's dim line says, as a name and a note: the key under
    // the pointer and how it stands, else the bank that is up and how
    // many of its keys are lit.
    readonly property var readout: {
        const face = pointing >= 0 ? faces[pointing] : null;
        if (face) {
            if (face.state === "spare")
                return ["SPARE", ""];
            return [face.name, face.word !== "" ? face.word : face.count > 0 ? face.count + (face.count === 1 ? " START" : " STARTS") : ""];
        }
        const lit = faces.filter(f => f.state === "lit").length;
        if (bank === 2 && used.length === 0)
            return [banks[bank].title, "NONE YET"];
        return [banks[bank].title, lit > 0 ? lit + (bank === 2 ? " RUNNING" : " OPEN") : ""];
    }

    // A key pressed. One of the shell's own is a toggle where the app
    // opens by itself (shut, it opens; open elsewhere, it comes here;
    // here, it shuts), and is asked of the frame where it is a tool. The
    // apparatus rack (modules/apps/AppRack.qml) only ever opens, and
    // waits for itself to go first: here nothing has to go, so there is
    // no wait. A start is counted for the rack's MOST USED. A USED key
    // goes to the app's window, or starts the app through the launcher,
    // which counts it.
    function press(n: int): void {
        const face = faces[n];
        if (!face || face.state === "spare" || face.state === "off")
            return;
        if (bank < 2) {
            const app = ShellApps.find(face.id);
            if (!app?.on)
                return;
            if (!app.openable || !app.isOpen)
                RackState.used(app.key);
            if (app.openable)
                app.toggle();
            else
                ShellState.toolRunRequested(app.key, 0);
            return;
        }
        const address = standing()[face.id];
        if (address !== undefined) {
            Hypr.focusWindow(address);
            return;
        }
        // (a made-up entry of the rig's has nothing to run)
        const entry = (catalogue ?? []).find(e => e?.id === face.id);
        if (entry && typeof entry.execute === "function")
            Apps.launch(entry);
    }

    // Where the header's two lines and the name end, in window px: the
    // last letter of each at x 346 of the design, where the top right
    // corner's cut begins. (Label capitals are tracked after the last
    // letter too.)
    readonly property real edge: Math.round(346 * unit + Tokens.font.tracking)

    // a place of the design in whole px of the window, across and down:
    // what stands on them is drawn sharp at any scale
    function across(n: real): real {
        return Math.round(n * unit);
    }
    function down(n: real): real {
        return Math.round(n * unitY);
    }

    // One key: a cut-corner cap with its number, its name and the line
    // under it, and down its left edge the lamp.
    component Tile: Item {
        id: tile

        required property int index
        readonly property var face: widget.faces[index] ?? null
        readonly property string standing: face?.state ?? "spare"
        readonly property bool spare: standing === "spare"
        readonly property bool dead: spare || standing === "off"
        readonly property bool lit: standing === "lit"
        // (the lamp test lights every lamp, a dead key's too)
        readonly property bool lamp: lit || widget.seen.test
        readonly property bool hot: hit.containsMouse && !dead
        readonly property real inset: Tokens.s(14)

        objectName: "tile-" + (index + 1)

        CutBox {
            anchors.fill: parent
            br: Tokens.s(10)
            color: tile.dead || hit.pressed ? Colours.crust : Colours.surfaceContainer
            borderColor: tile.dead ? Colours.alpha(Colours.edge, 0.6) : tile.hot ? Colours.overlay0 : tile.lit ? Colours.mix(Colours.edge, widget.accent, 0.5) : Colours.edge
        }
        Rectangle {
            objectName: tile.objectName + "-lamp"
            width: Tokens.s(3)
            height: parent.height
            color: tile.lamp ? widget.accent : tile.dead ? Colours.alpha(Colours.edge, 0.6) : Colours.edgeStrong

            Behavior on color {
                enabled: widget.live

                CAnim {
                    duration: Tokens.anim.fast
                }
            }
        }
        Item {
            // (pressed, the cap goes down a px)
            y: hit.pressed && !tile.dead ? 1 : 0
            width: parent.width
            height: parent.height

            Txt {
                objectName: tile.objectName + "-number"
                x: tile.inset
                y: Math.round(21 * widget.unitY - height / 2)
                text: String(tile.index + 1).padStart(2, "0")
                color: tile.dead ? Colours.engraving : tile.lit || tile.hot ? widget.accent : Colours.accentDim
                font.pixelSize: Tokens.font.tiny
                font.weight: Font.Bold
            }
            Txt {
                objectName: tile.objectName + "-word"
                // (label capitals are tracked after the last letter too)
                x: parent.width - width - Tokens.s(14) + Tokens.font.tracking
                y: Math.round(21 * widget.unitY - height / 2)
                text: tile.face?.word ?? ""
                label: true
                color: tile.dead ? Colours.engraving : widget.accent
                font.pixelSize: Tokens.font.tiny
            }
            Txt {
                objectName: tile.objectName + "-name"
                x: tile.inset
                y: Math.round(46 * widget.unitY - height / 2)
                width: parent.width - tile.inset - Tokens.s(10)
                text: tile.face?.name ?? ""
                color: tile.dead ? Colours.engraving : tile.lit || tile.hot ? Colours.bright : Colours.text
                font.pixelSize: Tokens.font.large
                font.weight: Font.Bold
                font.capitalization: Font.AllUppercase
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Tokens.font.small
                elide: Text.ElideRight
            }
            Txt {
                objectName: tile.objectName + "-line"
                visible: !tile.dead
                x: tile.inset
                y: Math.round(67 * widget.unitY - height / 2)
                width: parent.width - tile.inset - Tokens.s(14) - (starts.visible ? starts.width + Tokens.s(8) : 0)
                text: tile.face?.line ?? ""
                color: Colours.overlay1
                font.pixelSize: Tokens.font.tiny
                elide: Text.ElideRight
            }
            // how often a USED key's app was started, as it was ranked
            Txt {
                id: starts

                objectName: tile.objectName + "-starts"
                visible: !tile.dead && (tile.face?.count ?? 0) > 0
                x: parent.width - width - Tokens.s(14)
                y: Math.round(67 * widget.unitY - height / 2)
                text: "×" + (tile.face?.count ?? 0)
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
        }
        MouseArea {
            id: hit

            anchors.fill: parent
            hoverEnabled: true
            // the cut bottom-right corner is plate, not key: neither
            // pointed at nor pressed there
            containmentMask: QtObject {
                function contains(p: point): bool {
                    return p.x >= 0 && p.y >= 0 && p.x <= hit.width && p.y <= hit.height && p.x + p.y <= hit.width + hit.height - Tokens.s(10);
                }
            }
            cursorShape: tile.dead ? Qt.ArrowCursor : Qt.PointingHandCursor
            onContainsMouseChanged: {
                if (containsMouse)
                    widget.pointing = tile.index;
                else if (widget.pointing === tile.index)
                    widget.pointing = -1;
            }
            // (a dead key is plate: the widget is held and dragged by it)
            onPressed: mouse => {
                if (tile.dead)
                    mouse.accepted = false;
                else
                    Sounds.play("key-down");
            }
            onClicked: widget.press(tile.index)
        }
    }

    // ---- the tabs ----
    Item {
        id: tabRow

        x: widget.tabs[0][0] * widget.unit
        width: (widget.tabs[2][3] - widget.tabs[0][0]) * widget.unit
        height: 40 * widget.unitY

        // the wheel over the tabs: a bank a notch, down for the next
        WheelHandler {
            id: tabWheel

            // (what Scroll.notches has left over between two events)
            property real owed: 0

            // any device: a touchpad's scroll too, not a mouse's wheel alone
            acceptedDevices: PointerDevice.AllDevices
            onWheel: event => {
                const n = Scroll.notches(tabWheel, event, true);
                if (n !== 0)
                    widget.pick(widget.bank - n);
            }
        }
        Repeater {
            model: widget.banks.length

            Item {
                id: tabItem

                required property int index
                readonly property bool up: widget.bank === index
                readonly property real head: up ? 0 : 14

                objectName: "tab-" + index
                x: (widget.tabs[index][0] - widget.tabs[0][0]) * widget.unit
                y: head * widget.unitY
                width: (widget.tabs[index][3] - widget.tabs[index][0]) * widget.unit
                height: (40 - head) * widget.unitY

                Txt {
                    objectName: tabItem.objectName + "-legend"
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.horizontalCenterOffset: Tokens.font.tracking / 2
                    y: Math.round(17 * widget.unitY - height / 2)
                    text: widget.banks[tabItem.index].name
                    label: true
                    color: tabItem.up ? Colours.bright : tabHit.containsMouse ? Colours.label : Colours.engraving
                    font.pixelSize: Tokens.font.small
                }
                MouseArea {
                    id: tabHit

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    // (the cut shoulders are not the tab)
                    onPressed: mouse => {
                        if (!widget.contains(tabRow.x + tabItem.x + mouse.x, tabItem.y + mouse.y))
                            mouse.accepted = false;
                    }
                    onClicked: widget.tabbed(tabItem.index)
                }
            }
        }
    }

    // ---- the header ----
    Display {
        id: glass

        x: widget.across(12)
        y: widget.down(52)
        height: widget.down(98) - y
        padX: Tokens.s(7)
        padY: 0

        Row {
            height: parent.height
            spacing: Tokens.s(4)

            SevenSegment {
                id: digits

                objectName: "clock"
                anchors.verticalCenter: parent.verticalCenter
                height: Math.round(widget.px(34))
                width: implicitWidth
                text: widget.seen.test ? "88:88" : widget.seen.clock || "--:--"
                color: Colours.displayAccent
                glow: Tokens.sf(7) * height / Tokens.s(27)
            }
            Txt {
                objectName: "meridiem"
                visible: text !== ""
                anchors.bottom: digits.bottom
                anchors.bottomMargin: digits.glow / 2
                text: widget.seen.meridiem
                label: true
                color: Colours.displayHazard
                font.pixelSize: Tokens.font.tiny
            }
        }
    }
    Txt {
        id: date

        objectName: "date"
        x: widget.edge - width
        y: Math.round(63 * widget.unitY - height / 2)
        text: widget.seen.day
        label: true
        color: Colours.text
        font.pixelSize: Tokens.font.small
    }
    Row {
        id: line

        readonly property string text: widget.readout[1] === "" ? widget.readout[0] : widget.readout[0] + " · " + widget.readout[1]
        // (from the rule's start: the glass is wider with am or pm on it)
        readonly property real room: widget.edge - rule.x

        objectName: "readout"
        x: widget.edge - width
        y: Math.round(88 * widget.unitY - height / 2)

        Txt {
            width: Math.min(implicitWidth, line.room - note.width)
            text: widget.readout[0]
            label: true
            color: widget.pointing >= 0 ? Colours.label : Colours.engraving
            font.pixelSize: Tokens.font.tiny
            elide: Text.ElideRight
        }
        Txt {
            id: note

            visible: widget.readout[1] !== ""
            text: " · " + widget.readout[1]
            label: true
            color: widget.pointing >= 0 ? Colours.label : Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
    }

    // ---- the keys ----
    Item {
        id: grid

        readonly property real keyWidth: widget.across(180) - widget.across(12)
        readonly property real keyHeight: widget.down(198) - widget.down(110)

        x: widget.across(12)
        y: widget.down(110)
        width: widget.across(360) - x
        height: widget.down(394) - y

        Repeater {
            model: 6

            Tile {
                x: index % 2 === 0 ? 0 : grid.width - width
                y: widget.down(110 + 98 * Math.floor(index / 2)) - grid.y
                width: grid.keyWidth
                height: grid.keyHeight
            }
        }
    }
    Tear {
        id: tear

        target: grid
        tone: widget.accent
        crossTone: Colours.edgeStrong
    }

    // ---- the plate's own marks ----
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        // the light of that lamp on the tab's own face
        ShapePath {
            strokeWidth: -1
            fillGradient: LinearGradient {
                x1: 0
                y1: 0
                x2: 0
                y2: 18 * widget.unitY

                GradientStop {
                    position: 0
                    color: Colours.alpha(widget.accent, 0.22)
                }
                GradientStop {
                    position: 1
                    color: Colours.alpha(widget.accent, 0)
                }
            }

            PathPolyline {
                path: {
                    const [a, b, c, d] = widget.tabs[widget.bank];
                    return [[b, 0], [c, 0], [d, 8], [d, 18], [a, 18], [a, 8], [b, 0]].map(p => Qt.point(p[0] * widget.unit, p[1] * widget.unitY));
                }
            }
        }
        // The lamp of the tab that is up: the top of the tab itself, lit
        // from shoulder to shoulder. (All three under the lamp test.)
        ShapePath {
            strokeWidth: -1
            fillColor: widget.accent

            PathMultiline {
                paths: widget.tabs.map((t, n) => {
                    if (n !== widget.bank && !widget.seen.test)
                        return [];
                    const top = (n === widget.bank ? 0 : 14) * widget.unitY;
                    const deep = Tokens.s(3);
                    return [Qt.point(t[1] * widget.unit, top), Qt.point(t[2] * widget.unit, top), Qt.point(t[2] * widget.unit + deep, top + deep), Qt.point(t[1] * widget.unit - deep, top + deep), Qt.point(t[1] * widget.unit, top)];
                })
            }
        }
        // hex bolts, each with its socket: two corners of the plate, and the lug's two
        ShapePath {
            fillColor: Colours.surface1
            strokeColor: Colours.overlay0
            strokeWidth: 0.8

            PathMultiline {
                paths: widget.bolts.map(p => Geom.hex(p[0] * widget.unit, p[1] * widget.unitY, Tokens.sf(3.3)))
            }
        }
        ShapePath {
            strokeWidth: -1
            fillColor: Colours.crust

            PathMultiline {
                paths: widget.bolts.map(p => Geom.hex(p[0] * widget.unit, p[1] * widget.unitY, Tokens.sf(1.3)))
            }
        }
    }
    // the header's rule, from the glass to the end of its two lines, lit
    // at the clock's end
    Rectangle {
        id: rule

        x: glass.x + glass.width + Tokens.s(10)
        y: widget.down(75)
        width: widget.across(346) - x
        height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal

            GradientStop {
                position: 0
                color: Colours.alpha(widget.accent, 0.8)
            }
            GradientStop {
                position: 0.45
                color: Colours.edgeStrong
            }
            GradientStop {
                position: 1
                color: Colours.edge
            }
        }
    }
    // the lug's three grip lines
    Repeater {
        model: 3

        Rectangle {
            required property int index

            x: widget.across(376)
            y: widget.down(201 + 8 * index)
            width: widget.across(392) - x
            height: Tokens.s(2)
            color: Colours.edgeStrong
        }
    }
    WidgetLegend {
        x: widget.edge - width
        y: Math.round(404.5 * widget.unitY - height / 2)
        text: widget.legend
        tone: widget.accent
    }
}
