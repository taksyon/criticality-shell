// modules/launcher/Launcher.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.services
import qs.components
import qs.modules.apps
import Criticality
import "Convert.js" as Convert

// Launch control: a plate driven up out of the bottom of the frame with a
// search line and the installed applications. Type to search; arrows, Tab
// or Ctrl+J/K pick; Enter launches; Escape (or a click elsewhere) puts it
// away. The apps launched most come first. Opened with the global shortcut
// criticality:launcher, `ipc call launcher toggle`, or from the lit slot in
// the bottom frame below it: click it, or take hold and drag the plate up.
// With launcher.showOnHover the pointer on the edge there brings it up too;
// it goes when the pointer leaves, unless a key or a click on the slot
// pinned it. Two-finger scrolling on the list coasts on after the lift.
//
// What was on the line when it went away (Escape, a click elsewhere, its
// shortcut, the pointer leaving) is there again, selected, when it next
// comes out, on the tab it was on: typing replaces it, and Enter and the
// arrows work on its results at once. Something launched, copied or picked
// from it uses the line up, and the next one starts fresh. Kept in memory
// only, for each screen's launcher.
//
// The lock key in the header keeps it up: launching leaves it there with a
// fresh line, for the next one; Escape and a click elsewhere only take the
// keyboard away, and a click on the plate brings it back. Its own shortcut,
// the slot and the compositor's close key still put it away (and unlock it).
//
// With launcher.vimKeys, Escape leaves the line for normal mode instead of
// closing (Escape again closes). There j goes down into the results, from
// the line onto the first; k comes back up, and past the first onto the
// line again; gg and G the first and last, Ctrl+D/U half a list. On the
// line h l w b e 0 ^ $ move, x X D C s S dd cc edit and u undoes (counts
// work: 3j, 2x). i a I A type again, from wherever the cursor is; / starts
// a new search and : a command. Enter launches in either mode.
//
// Besides the apps a search finds (its providers, kinds of row):
//   calc      a sum worked out ("2^10", "15% of 80"); Enter copies it
//   convert   units and currencies ("10 km in mi", "$20 in eur"); Enter
//             copies the answer
//   app       the applications, at most 8 once something is typed
//   window    the open windows with each word in their title, class or
//             workspace; Enter goes to it
//   file      files in your home (launcher.files); Enter opens, Shift+Enter
//             opens its folder
//   web       the words in launcher.webSearch, last
//
// Its second tab, APPARATUS, holds the shell's own apps and instruments as
// the apparatus rack's keys (modules/apps); the line searches those there.
// Ctrl+Tab or a click on a tab's legend changes tab.
Item {
    id: root

    required property real leftEdge
    required property real thickness

    property bool isOpen: false
    // the line was used up (something launched, copied or picked from it):
    // the next opening starts fresh instead of bringing it back
    property bool spent: false
    // border.tools "dark": the pointer is against the bottom frame (the
    // window says), which wakes the slot
    property bool edgeAwake: false
    // opened to stay (shortcut, IPC, a click on the slot, a drag, or typed
    // in), not just brought up by the pointer on the edge
    property bool pinned: false
    // held up by the lock key
    property bool locked: false
    // it has the keyboard: always while unlocked, and while locked until
    // Escape or a click elsewhere lets go of it
    property bool engaged: true
    // asked by a click on the slot before it puts the plate away: says
    // whether the plate was out under another and was brought up instead
    // (the window's `surface`), as every panel's slot does
    property var surfaced: null
    readonly property bool wantsKeyboard: isOpen && (!locked || engaged)
    readonly property alias hitbox: clipper
    readonly property alias handle: handle
    readonly property alias trigger: trigger
    // the list is scrolled to its top: a touch dragged down from there puts
    // the plate away rather than scrolling (the window's TouchSwipe)
    readonly property bool listAtTop: root.commanding || list.atYBeginning
    // the pointer on the bottom edge under it (launcher.showOnHover); its
    // slot doesn't count either while the bar is on its way (`quiet`)
    readonly property bool edgeHovered: Config.launcher.showOnHover && !quiet && (triggerHover.hovered || grip.containsMouse)
    // the pointer is on its slot or hover strip (they take the hover from
    // the window's own strip under them: see EdgeWake there)
    readonly property bool slotHovered: triggerHover.hovered || grip.containsMouse
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    readonly property real frameEdge: height - thickness
    // Over a bottom bar it comes out of the bar's pocket (the window's,
    // see Frame): centred on it (`centreAt`), its slot and hover strip down
    // in the bottom frame there, `slotDrop` below the bar's inner edge the
    // plate rises from, and no wider than the pocket's floor (`slotRoom`).
    // With no pocket there (`slotless`) only the shortcut and a finger
    // bring it up.
    property real centreAt: -1
    property real slotDrop: 0
    property real slotRoom: -1
    property bool slotless: false
    // no hover strip for now (the bar is being carried, or a tucked one is
    // on its way out of the frame or back)
    property bool quiet: false
    // a finger is on its stretch of the edge: the window's touch zone
    // there has it, so the slot doesn't take the touch for a click
    property bool fingered: false
    // by itself, centred on the screen, not on the room right of the bar;
    // kept clear of the bar should the screen be too narrow for that
    readonly property real homeX: Math.round(Math.max(Math.min(centreAt >= 0 ? centreAt : width / 2, width - thickness - bodyWidth / 2 - gusset - 2), leftEdge + bodyWidth / 2 + gusset + 2))
    // as far left and right as its middle can be dragged: clear of the
    // frame's cut corners, unless its own place is not
    readonly property real endGap: PlateSizes.endGap(width - leftEdge - thickness - bodyWidth - gusset * 2, 2)
    readonly property real leastX: Math.min(homeX, leftEdge + bodyWidth / 2 + gusset + endGap)
    readonly property real mostX: Math.max(homeX, width - thickness - bodyWidth / 2 - gusset - endGap)
    // where the operator dragged it along the frame, if they did (the
    // frame's mover, through its `placing`; kept in PlateSizes)
    readonly property real centreX: PlateSizes.place("launcher", "x", leastX, mostX, homeX)
    // its slot and hover strip go with it along the frame, so it still
    // comes up over the pointer that asked for it; in a bar's pocket they
    // stay there
    readonly property real slotCentre: slotRoom >= 0 ? homeX : centreX
    // dragged clear of that pocket: the pointer has further to go to it
    readonly property bool apart: Math.abs(centreX - slotCentre) > bodyWidth / 2
    // The slot's face along the frame (its glow reaches further), and the
    // slot drawn on it: from the outside of one end stop to the outside of
    // the other, `slotEnd` in from each end of the face. That is all that
    // takes the pointer, for a hover and a click alike.
    readonly property real faceWidth: Math.max(0, Math.min(Tokens.s(240), (slotRoom >= 0 ? slotRoom : Number.POSITIVE_INFINITY) - Tokens.s(20)))
    readonly property real slotEnd: Tokens.s(10)
    readonly property real slotWidth: Math.max(0, faceWidth - slotEnd * 2)
    readonly property var placing: {
        const half = bodyWidth / 2 + gusset + 1;
        return {
            axis: "x",
            edge: "bottom",
            at: centreX - half,
            from: leastX - half,
            to: mostX - half,
            home: homeX - half,
            press: () => engage()
        };
    }

    // 0 in the frame .. 1 out; driven by `drive`, never bound
    property real reveal: 0
    // opened by open(), its console's tear still to come: it starts once
    // this much of the plate is out, where there is something to see torn
    property bool tearDue: false
    readonly property real tearFrom: 0.3
    onRevealChanged: if (tearDue && isOpen && reveal >= tearFrom) {
        tearDue = false;
        tear.restart();
    }
    // past its stop (a stroke that overshoots: the rail it runs on now
    // doesn't): the plate is that much taller for the moment, so it stays
    // joined to the frame while its top (and what's on it) overshoots
    readonly property real past: Math.max(0, reveal - 1) * bodyHeight
    readonly property real bodyWidth: console_.width + gap * 2
    readonly property real bodyHeight: console_.height + gap * 2

    readonly property int rowHeight: Tokens.s(46)
    // launcher.width wide with launcher.shown rows, unless the operator
    // dragged its sides or its top (the frame's grips, through its
    // `sizing`; kept in PlateSizes): from 420 units to 1400 or what the
    // screen has room for, and 3 rows to 20 or as many as fit, in whole rows
    readonly property real widest: Math.max(Tokens.s(420), Math.min(Tokens.s(1400), width - leftEdge - thickness - gusset * 2 - gap * 2 - Tokens.s(8)))
    readonly property int mostRows: Math.max(3, Math.min(20, Math.floor((height - thickness * 2 - Tokens.s(24) - gap * 2 - header.height - field.height - footer.height - Tokens.s(10) * 3) / rowHeight)))
    readonly property real consoleWidth: Math.max(Tokens.s(420), Math.min(PlateSizes.width("launcher", Tokens.s(Math.max(420, Config.launcher.width))), widest))
    readonly property int shown: Math.max(3, Math.min(mostRows, Math.round(PlateSizes.height("launcher", rowHeight * Math.max(3, Config.launcher.shown)) / rowHeight)))
    // A size set in the settings after one was dragged is the newer word:
    // the dragged one is let go, or the setting would do nothing
    Connections {
        target: Config.launcher

        function onWidthChanged(): void {
            PlateSizes.reset("launcher", "w");
        }
        function onShownChanged(): void {
            PlateSizes.reset("launcher", "h");
        }
    }
    // for the frame's grips (its `sizing` in ShellPlates): the sides give
    // the width (both move, as it stays centred), the top the rows. The
    // body lies between the gussets that brace it into the frame
    readonly property var sizing: ({
            box: clipper,
            margins: {
                left: gusset + 1,
                top: 1,
                right: gusset + 1,
                bottom: gusset
            },
            edges: {
                left: 2,
                right: 2,
                top: 1
            },
            width: consoleWidth,
            height: rowHeight * shown,
            least: [Tokens.s(420), rowHeight * 3],
            most: [widest, rowHeight * mostRows]
        })

    // the rows, by kind (see above): changed in place as the line is
    // typed, so the list keeps the delegates of the rows a key keeps
    readonly property LauncherModel results: LauncherModel {
        catalogue: Apps.catalogue
    }
    // what Enter does to the row picked, for the footer
    readonly property string action: currentKind === "calc" || currentKind === "convert" ? "↵ COPY" : currentKind === "window" ? "↵ GO TO" : currentKind === "file" ? "↵ OPEN   ⇧↵ FOLDER" : currentKind === "web" ? "↵ SEARCH" : "↵ LAUNCH"
    // what was found, the web search left out
    readonly property int hits: results.hits
    readonly property string currentKind: commanding || results.revision < 0 ? "" : results.kindAt(list.currentIndex)
    // a line starting with ":" is a command (CommandDeck)
    readonly property bool commanding: search.text.startsWith(":")

    // the tab shown: "programs" or "apparatus" (apps.enabled)
    property string tab: "programs"
    readonly property bool hasRack: Config.apps.enabled
    // the apparatus keys stand in the list's place (a command still takes
    // the line over)
    readonly property bool racking: tab === "apparatus" && hasRack && !commanding

    readonly property AppRack rack: AppRack {
        query: root.racking ? search.text : ""
    }

    // the next order round (a refused one is said by StateFile's toast)
    function nextSort(): void {
        const was = Apps.sort;
        Apps.cycleSort();
        if (Apps.sort !== was)
            Sounds.play("tab");
    }

    function setTab(t: string): void {
        if (t === tab || (t === "apparatus" && !hasRack))
            return;
        tab = t;
        Sounds.play("tab");
        keys.current = 0;
        vimInList = false;
        refresh();
        engage();
    }

    // open on a tab: the rack's own shortcut and IPC when it has no plate
    function openOn(t: string): void {
        if (isOpen && tab === t) {
            close(true);
            return;
        }
        if (!isOpen)
            open();
        setTab(t);
    }

    // start one of the rack's keys
    function launchRack(key: string): void {
        if (locked) {
            search.text = "";
            refresh();
        } else {
            finish(true);
        }
        rack.launch(key);
    }

    function open(): void {
        if (!Config.launcher.enabled)
            return;
        closeTimer.stop();
        // (a line brought back keeps the tab it was typed on)
        if (!isOpen && (spent || search.text === ""))
            tab = "programs";
        pinned = true;
        prepare();
        isOpen = true;
        Stacking.raise("launcher");
        engage();
        // (the tear waits for enough of the console to be out to show it)
        if (reveal >= tearFrom)
            tear.restart();
        else
            tearDue = true;
    }

    function engage(): void {
        engaged = true;
        search.forceActiveFocus();
    }

    // open on a given command line (`ipc call launcher command wallpaper`)
    function openWith(text: string): void {
        // (the command takes the place of a kept line, so it opens on
        // PROGRAMS as a fresh line does, not on the kept line's tab)
        if (!isOpen) {
            forget();
            open();
        } else
            Stacking.raise("launcher");
        search.text = text;
        search.cursorPosition = text.length;
    }

    // ready to come out: a fresh search, or the line it went away with,
    // selected so that the first key typed replaces it
    function prepare(): void {
        coast.stop();
        vimReset();
        keys.current = 0;
        keyed = false;
        if (spent)
            search.text = "";
        spent = false;
        refresh();
        search.selectAll();
        pointerAt = null;
    }

    // the next opening starts on an empty line
    function forget(): void {
        spent = true;
    }

    // put away once its line has done its work: the line goes with it (not
    // when locked, which leaves it up on the line it has)
    function finish(force = false): void {
        if (force || !locked)
            spent = true;
        close(force);
    }

    // Where the pointer was last seen over the list, on screen. Qt sends
    // hover moves when the plate slides under a pointer that's standing
    // still; only a real move should pick a row.
    property var pointerAt: null

    // The row the keys had chosen, while the pointer has picked another: the
    // choice goes back to it when the pointer leaves the plate, so a row is
    // lit by the pointer only while the pointer is there. -1: the lit row
    // is the keys' own.
    property int keyRow: -1
    // The picked row is marked only while it is somebody's: the pointer is
    // on the plate, or something was typed, or the keys moved it. A plate
    // just opened with the pointer elsewhere marks nothing (Enter still
    // takes the first row).
    property bool keyed: false
    readonly property bool marked: plateHover.hovered || keyed || search.text.length > 0

    function pointerLeft(): void {
        if (keyRow < 0)
            return;
        if (!commanding && !racking && results.count > 0)
            list.currentIndex = Math.min(keyRow, results.count - 1);
        keyRow = -1;
    }

    function pointerMoved(p: point): bool {
        const was = pointerAt;
        pointerAt = p;
        return was !== null && (Math.abs(p.x - was.x) >= 1 || Math.abs(p.y - was.y) >= 1);
    }

    // Dragged by hand from the slot: the plate follows the pointer, and on
    // letting go it drives the rest of the way out, or back in, whichever is
    // nearer (or wherever it was flung).
    property bool dragging: false

    function beginDrag(): void {
        if (!Config.launcher.enabled)
            return;
        if (!isOpen && reveal < 0.01)
            prepare();
        driver.halt();
        dragging = true;
        Stacking.raise("launcher");
    }

    function dragTo(r: real): void {
        if (dragging)
            reveal = Math.max(0, Math.min(1, r));
    }

    function endDrag(velocity: real): void {
        if (!dragging)
            return;
        dragging = false;
        // velocity in reveal per second, upwards positive
        const out = Math.abs(velocity) > 1.2 ? velocity > 0 : reveal > 0.3;
        isOpen = out;
        pinned = out;
        driver.drive();
        if (out)
            search.forceActiveFocus();
    }

    // brought up by the pointer on the edge: ready to type in, but it goes
    // again when the pointer leaves, until something pins it
    function peek(): void {
        // (already out: it comes up over the other panels all the same)
        if (isOpen)
            Stacking.raise("launcher");
        if (isOpen || dragging)
            return;
        open();
        pinned = false;
    }

    // `force`: close even when locked (its own shortcut, the slot, IPC,
    // fullscreen, a tool that needs the screen clear)
    function close(force = false): void {
        if (locked && !force) {
            engaged = false;
            return;
        }
        closeTimer.stop();
        locked = false;
        pinned = false;
        isOpen = false;
        tearDue = false;
    }

    Timer {
        id: closeTimer

        interval: root.apart ? 900 : 300
        onTriggered: if (!root.pinned && !root.locked && !root.dragging && !root.edgeHovered && !root.pointed && PlateSizes.held !== "launcher")
            root.isOpen = false
    }
    // The pointer is on the plate: on its hitbox, or on one of the grips
    // along its edges, which the frame hangs over the hitbox (they take
    // the hover from it, and it went from under a pointer resting there).
    readonly property bool pointed: plateHover.hovered || PlateSizes.gripped === "launcher"
    onPointedChanged: {
        if (pointed)
            closeTimer.stop();
        else if (!pinned)
            closeTimer.restart();
    }
    // brought up by the pointer and sized or moved: let go of out of it,
    // it goes as if the pointer had just left
    Connections {
        target: PlateSizes

        function onHeldChanged(): void {
            if (PlateSizes.held === "" && root.isOpen && !root.pinned && !root.pointed && !root.edgeHovered)
                closeTimer.restart();
        }
    }

    onEdgeHoveredChanged: {
        if (edgeHovered) {
            closeTimer.stop();
            peek();
        } else if (!pinned) {
            closeTimer.restart();
        }
    }

    function toggle(): void {
        if (isOpen)
            close(true);
        else
            open();
    }

    // a new line: start the file search for it, and list what's found
    function refresh(): void {
        keys.current = 0;
        Finder.findFiles(commanding || racking ? "" : search.text);
        build(false);
    }

    // `keep`: the same line, more come in (files, exchange rates): stay on
    // the row that was picked
    function build(keep: bool): void {
        if (commanding || racking) {
            results.clear();
            return;
        }
        // (picked by hand: the first row stays the first, whatever it is)
        const was = keep && list.currentIndex > 0 ? results.keyAt(list.currentIndex) : "";
        const text = search.text, q = text.trim();
        // what comes before the apps, and after them
        const out = [], tail = [];
        if (q) {
            const c = Convert.convert(q, Finder.rates);
            if (c) {
                out.push({
                    kind: "convert",
                    key: "convert",
                    title: c.text,
                    detail: c.from + " → " + c.to + (c.kind === "currency" && Finder.ratesDate ? "   ECB RATE " + Finder.ratesDate : ""),
                    icon: c.kind === "currency" ? "currency_exchange" : "straighten",
                    copy: c.kind === "currency" ? c.value.toFixed(2) : String(Number(c.value.toPrecision(12)))
                });
            } else if (Config.launcher.currency && Convert.wantsRates(q)) {
                Finder.wantRates();
                out.push({
                    kind: "convert",
                    key: "convert",
                    title: Finder.ratesError ? "NO RATES: " + Finder.ratesError : "FETCHING RATES…",
                    detail: "THE ECB'S REFERENCE RATES, FROM FRANKFURTER.APP",
                    icon: "currency_exchange",
                    copy: ""
                });
            } else {
                const m = Convert.sum(q);
                if (m)
                    out.push({
                        kind: "calc",
                        key: "calc",
                        title: "= " + m.text,
                        detail: q,
                        icon: "calculate",
                        copy: String(Number(m.value.toPrecision(12)))
                    });
            }
        }
        if (q) {
            for (const w of Finder.windows(q))
                tail.push(Object.assign({
                    key: "window:" + w.address,
                    detail: [w.cls, w.ws ? "WORKSPACE " + w.ws : ""].filter(t => t).join(" · ")
                }, w));
            if (Finder.filesFor === q)
                for (const f of Finder.files)
                    tail.push(Object.assign({
                        key: "file:" + f.path,
                        title: f.name,
                        detail: f.dir
                    }, f));
            if (Config.launcher.webSearch)
                tail.push({
                    kind: "web",
                    key: "web",
                    query: q,
                    title: q,
                    detail: "SEARCH " + Finder.webName
                });
        }
        // the apps between, ranked in C++ (at most 8 once something is typed)
        results.show(text, out, tail, q ? 8 : -1);
        keyRow = -1;
        const again = was ? results.indexOf(was) : -1;
        if (again >= 0) {
            list.currentIndex = again;
        } else {
            list.currentIndex = results.count > 0 ? 0 : -1;
            list.positionViewAtBeginning();
        }
    }

    // how: 0 Enter, 1 Shift+Enter, 2 Ctrl+Enter
    function launch(index: int, how: int): void {
        if (commanding) {
            deck.activate(-1, how);
            return;
        }
        if (racking) {
            const k = keys.picked();
            if (k)
                launchRack(k.key);
            return;
        }
        const r = results.get(index);
        // a conversion still waiting on its rates does nothing yet
        if (!r.kind || ((r.kind === "calc" || r.kind === "convert") && !r.copy))
            return;
        Sounds.play("key-down", 0.7);
        if (locked) {
            // stays up, ready for the next
            search.text = "";
            refresh();
        } else {
            finish();
        }
        switch (r.kind) {
        case "app":
            Apps.launch(r.entry);
            break;
        case "calc":
        case "convert":
            Finder.copy(r.copy);
            Toasts.show("Copied", r.title.replace(/^= /, ""), "content_copy", "info", -1);
            break;
        case "window":
            Finder.focus(r.address);
            break;
        case "file":
            Finder.openFile(r.path, how === 1);
            break;
        case "web":
            Finder.web(r.query, how === 2);
            break;
        }
    }
    function how(mods: int): int {
        return (mods & Qt.ShiftModifier) ? 1 : (mods & Qt.ControlModifier) ? 2 : 0;
    }

    function move(by: int): void {
        keyed = true;
        if (commanding) {
            deck.move(0, by);
            return;
        }
        if (racking) {
            keys.move(0, by);
            return;
        }
        if (results.count === 0)
            return;
        coast.stop();
        keyRow = -1;
        list.currentIndex = Math.max(0, Math.min(results.count - 1, list.currentIndex + by));
    }

    // ---- Vim keys (launcher.vimKeys) ----------------------------------
    readonly property bool vimKeys: Config.launcher.vimKeys
    // Escape goes to a normal mode first: these keys', or those of every
    // text field (windows.vimFields)
    readonly property bool escapeNormal: vimKeys || (searchVim.on && searchVim.mode === "insert")
    // normal mode (else insert, typing on the line as usual)
    property bool vimNormal: false
    // normal mode, down in the results rather than on the line
    property bool vimInList: false
    // the first key of gg, dd or cc, and a count typed before a key
    property string vimPending: ""
    property string vimCount: ""
    property var vimUndo: []

    function vimReset(): void {
        vimNormal = false;
        vimInList = false;
        vimPending = "";
        vimCount = "";
        vimUndo = [];
    }

    function row(): int {
        return commanding ? deck.currentIndex : racking ? keys.current : list.currentIndex;
    }
    function rows(): int {
        return commanding ? deck.count : racking ? rack.shown.length : results.count;
    }
    function setRow(i: int): void {
        keyed = true;
        const r = Math.max(0, Math.min(rows() - 1, i));
        if (racking)
            keys.current = r;
        else if (commanding)
            deck.move(0, r - deck.currentIndex);
        else {
            keyRow = -1;
            list.currentIndex = r;
        }
    }

    // in normal mode the cursor sits on a character, not after the last
    function vimClamp(p: int): int {
        return Math.max(0, Math.min(search.text.length - 1, p));
    }

    function vimNormalMode(): void {
        // (read before the mode is set: that makes the line read only, and
        // Qt then puts its cursor at the end of the text)
        const at = search.cursorPosition;
        vimNormal = true;
        vimInList = false;
        vimPending = "";
        vimCount = "";
        search.cursorPosition = vimClamp(at - 1);
    }

    function vimInsert(pos: int): void {
        vimNormal = false;
        vimInList = false;
        vimPending = "";
        vimCount = "";
        search.cursorPosition = Math.max(0, Math.min(search.text.length, pos));
    }

    // change the line, remembering the old one for u
    function vimEdit(text: string, pos: int): void {
        if (text === search.text)
            return;
        vimUndo = vimUndo.concat([
            {
                text: search.text,
                pos: search.cursorPosition
            }
        ]).slice(-50);
        search.text = text;
        search.cursorPosition = vimNormal ? vimClamp(pos) : Math.max(0, Math.min(text.length, pos));
    }

    function vimDown(n: int): void {
        if (rows() === 0)
            return;
        if (!vimInList) {
            // off the line, onto the first result
            vimInList = true;
            setRow(0);
            n--;
        }
        if (n > 0)
            move(n);
    }

    function vimUp(n: int): void {
        if (!vimInList)
            return;
        for (let i = 0; i < n; i++) {
            const was = row();
            move(-1);
            // already at the top: back onto the line
            if (row() === was) {
                vimInList = false;
                return;
            }
        }
    }

    // a character's kind, for word motions: space, word, punctuation
    function charKind(c: string): int {
        return /\s/.test(c) ? 0 : /\w/.test(c) ? 1 : 2;
    }

    // where w, b or e goes from p; w may land past the end (for dw)
    function wordMotion(key: string, p: int): int {
        const s = search.text, n = s.length;
        if (key === "w") {
            const k = charKind(s[p] ?? " ");
            while (p < n && k !== 0 && charKind(s[p]) === k)
                p++;
            while (p < n && charKind(s[p]) === 0)
                p++;
        } else if (key === "b") {
            p--;
            while (p > 0 && charKind(s[p]) === 0)
                p--;
            const k = charKind(s[p] ?? " ");
            while (p > 0 && charKind(s[p - 1]) === k)
                p--;
        } else {
            p++;
            while (p < n - 1 && charKind(s[p]) === 0)
                p++;
            const k = charKind(s[p] ?? " ");
            while (p < n - 1 && charKind(s[p + 1]) === k)
                p++;
        }
        return key === "w" ? p : Math.max(0, p);
    }

    // a key in normal mode; every key is taken, so nothing types
    function vimKey(event: var): void {
        const k = event.key;
        const ctrl = event.modifiers & Qt.ControlModifier;
        const half = Math.max(1, Math.floor(shown / 2));
        if (k === Qt.Key_Escape) {
            if (vimPending || vimCount) {
                vimPending = "";
                vimCount = "";
            } else {
                close();
            }
            return;
        }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            launch(list.currentIndex, how(event.modifiers));
            return;
        }
        if (ctrl) {
            if (k === Qt.Key_D)
                vimDown(half);
            else if (k === Qt.Key_U)
                vimUp(half);
            else if (k === Qt.Key_J || k === Qt.Key_N)
                vimDown(1);
            else if (k === Qt.Key_K || k === Qt.Key_P)
                vimUp(1);
            return;
        }
        const t = k === Qt.Key_Down ? "j" : k === Qt.Key_Up ? "k" : k === Qt.Key_Left ? "h" : k === Qt.Key_Right ? "l" : k === Qt.Key_PageDown ? "pgdn" : k === Qt.Key_PageUp ? "pgup" : event.text;
        if (/^[1-9]$/.test(t) || (t === "0" && vimCount)) {
            vimCount += t;
            return;
        }
        const count = Math.max(1, parseInt(vimCount || "1"));
        const pending = vimPending;
        vimCount = "";
        vimPending = "";

        const s = search.text, p = search.cursorPosition, n = s.length;
        if (pending === "g") {
            if (t === "g" && rows() > 0) {
                vimInList = true;
                setRow(0);
            }
            return;
        }
        if (pending === "d" || pending === "c") {
            if (vimInList)
                return;
            // dd / cc the whole line, d$ / c$ to its end, dw to the next
            // word, de / ce / cw to the end of this one
            let from = p, to = n;
            if (t === pending)
                from = 0;
            else if (t === "w" && pending === "d")
                to = wordMotion("w", p);
            else if (t === "w" || t === "e")
                to = wordMotion("e", p) + 1;
            else if (t !== "$")
                return;
            vimEdit(s.slice(0, from) + s.slice(to), from);
            if (pending === "c")
                vimInsert(from);
            return;
        }

        switch (t) {
        case "j":
            vimDown(count);
            return;
        case "k":
            vimUp(count);
            return;
        case "pgdn":
            vimDown(shown);
            return;
        case "pgup":
            vimUp(shown);
            return;
        case "G":
            if (rows() > 0) {
                vimInList = true;
                setRow(rows() - 1);
            }
            return;
        case "g":
        case "d":
        case "c":
            vimPending = t;
            return;
        case "i":
            vimInsert(p);
            return;
        case "a":
            vimInsert(n === 0 ? 0 : p + 1);
            return;
        case "I":
            vimInsert(0);
            return;
        case "A":
            vimInsert(n);
            return;
        case "/":
            vimEdit("", 0);
            vimInsert(0);
            return;
        case ":":
            vimEdit(":", 1);
            vimInsert(1);
            return;
        case "u":
            if (vimUndo.length) {
                const last = vimUndo[vimUndo.length - 1];
                vimUndo = vimUndo.slice(0, -1);
                search.text = last.text;
                search.cursorPosition = vimClamp(last.pos);
                vimInList = false;
            }
            return;
        }
        // down in a command's results: h and l go sideways through the
        // wallpapers, which are laid out in a grid; in the lists there is
        // no sideways, so l chooses the row, as Return does
        if (vimInList && racking && (t === "h" || t === "l")) {
            keys.move(t === "l" ? count : -count, 0);
            return;
        }
        if (vimInList && commanding && (t === "h" || t === "l")) {
            if (deck.view === "wallpaper")
                deck.move(t === "l" ? count : -count, 0);
            else if (k === Qt.Key_L)
                launch(list.currentIndex, 0);
            return;
        }
        // the rest edit or move on the line
        if (vimInList)
            return;
        switch (t) {
        case "h":
            search.cursorPosition = vimClamp(p - count);
            break;
        case "l":
        case " ":
            search.cursorPosition = vimClamp(p + count);
            break;
        case "0":
            search.cursorPosition = 0;
            break;
        case "^":
            search.cursorPosition = vimClamp(Math.max(0, s.search(/\S/)));
            break;
        case "$":
            search.cursorPosition = vimClamp(n - 1);
            break;
        case "w":
        case "b":
        case "e":
            {
                let q = p;
                for (let i = 0; i < count; i++)
                    q = vimClamp(wordMotion(t, q));
                search.cursorPosition = q;
                break;
            }
        case "x":
            if (n)
                vimEdit(s.slice(0, p) + s.slice(p + count), p);
            break;
        case "X":
            if (p > 0)
                vimEdit(s.slice(0, Math.max(0, p - count)) + s.slice(p), p - count);
            break;
        case "D":
            vimEdit(s.slice(0, p), p - 1);
            break;
        case "C":
            vimEdit(s.slice(0, p), p);
            vimInsert(p);
            break;
        case "s":
            vimEdit(s.slice(0, p) + s.slice(p + count), p);
            vimInsert(p);
            break;
        case "S":
            vimEdit("", 0);
            vimInsert(0);
            break;
        }
    }

    // the catalogue changes when apps are installed (heard from the
    // catalogue itself, which has its new entries by then)
    Connections {
        target: Apps.catalogue

        function onEntriesChanged(): void {
            if (root.isOpen)
                root.build(true);
        }
        // another order: the list from its top
        function onSortChanged(): void {
            if (root.isOpen)
                root.build(false);
        }
    }
    // the files found and the exchange rates come in after the line
    Connections {
        target: Finder

        function onFilesChanged(): void {
            if (root.isOpen)
                root.build(true);
        }
        function onRatesChanged(): void {
            if (root.isOpen)
                root.build(true);
        }
        function onRatesErrorChanged(): void {
            if (root.isOpen)
                root.build(true);
        }
    }

    Drive {
        id: driver

        target: root
        sound: "launcher"
        open: root.isOpen
        stroke: Tokens.anim.launcherStroke
        kick: kick
        axis: "y"
        outward: -1
        onLanded: {
            lock.hit();
            tear.hit();
        }
        onReleased: lock.release()
    }

    // the strip of bottom frame that brings it up (launcher.showOnHover):
    // as wide as the slot drawn there, from end stop to end stop, and no
    // wider, so the pointer beside the slot brings nothing (it was 0.6 of
    // the plate's width, which came up from well outside the slot). The
    // slot sits on top of it and counts as well. Out of a bar's pocket,
    // once it is up the strip reaches up to the plate, over the bar that
    // has closed the pocket.
    Item {
        id: trigger

        readonly property real most: root.slotRoom >= 0 ? root.slotRoom : Number.POSITIVE_INFINITY

        x: root.slotCentre - width / 2
        y: root.frameEdge + (root.isOpen ? 0 : root.slotDrop)
        // zero-sized when off, so the input mask lets the edge through
        width: visible ? root.slotWidth : 0
        height: visible ? root.thickness + (root.isOpen ? root.slotDrop : 0) : 0
        visible: Config.launcher.enabled && Config.launcher.showOnHover && root.thickness > 0 && !root.slotless && !root.quiet

        HoverHandler {
            id: triggerHover
        }
    }

    // The slot's face: the glow along the frame, the slot machined into it,
    // the strip lit in it and its end stops.
    component SlotFace: Item {
        id: face

        property real glow: 0

        // the glow, spread along the frame either side of the slot: a
        // radial fade kept inside the frame, so it never lies over the
        // windows above (a see-through, blurred frame made it a halo there)
        Shape {
            id: glowShape

            x: -Tokens.s(50)
            y: 0
            width: face.width + Tokens.s(50) * 2
            height: face.height
            opacity: face.glow
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeWidth: -1
                fillGradient: RadialGradient {
                    centerX: glowShape.width / 2
                    centerY: glowShape.height / 2
                    centerRadius: glowShape.width / 2
                    focalX: centerX
                    focalY: centerY

                    GradientStop {
                        position: 0
                        color: Colours.alpha(Colours.accent, 0.55)
                    }
                    GradientStop {
                        position: 0.4
                        color: Colours.alpha(Colours.accent, 0.18)
                    }
                    GradientStop {
                        position: 1
                        color: "transparent"
                    }
                }

                PathRectangle {
                    x: 0
                    y: 0
                    width: glowShape.width
                    height: glowShape.height
                }
            }
        }

        // the slot machined into the frame, and the strip lit in it
        Rectangle {
            anchors.centerIn: parent
            width: parent.width - Tokens.s(40)
            height: Math.min(Tokens.s(4), parent.height - 2)
            color: Colours.surface0
            border.color: Colours.edge
            border.width: 1

            // lit from the middle: hot there, falling off to the ends
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                opacity: FrameTools.dark ? Math.min(1, face.glow * 1.6) : 0.4 + 0.6 * face.glow
                gradient: Gradient {
                    orientation: Gradient.Horizontal

                    GradientStop {
                        position: 0
                        color: Colours.alpha(Colours.accent, 0.3)
                    }
                    GradientStop {
                        position: 0.5
                        color: Qt.lighter(Colours.accent, 1.45)
                    }
                    GradientStop {
                        position: 1
                        color: Colours.alpha(Colours.accent, 0.3)
                    }
                }
            }
        }
        // end stops either side of the slot
        Repeater {
            model: 2

            Rectangle {
                required property int index

                x: index === 0 ? Tokens.s(12) : face.width - Tokens.s(12) - width
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.s(4)
                height: Tokens.s(4)
                rotation: 45
                color: Colours.surface1
                border.color: Colours.overlay0
                border.width: 0.6
            }
        }
    }

    // The slot in the bottom frame: a strip lit from its middle, like a lamp
    // behind it, with a glow along the frame; steady at rest, brighter under
    // the pointer. Click to open or shut; press and drag up to pull the
    // plate out by hand.
    Item {
        id: handle

        readonly property bool on: Config.launcher.enabled && Config.launcher.handle && root.thickness > 0 && !root.slotless
        // dark (border.tools): unlit at rest, soft while the pointer is
        // against the bottom frame, lit while the launcher is out
        property real level: grip.pressed || root.dragging ? 1 : grip.containsMouse ? 0.85 : !FrameTools.dark ? 0.55 : root.isOpen ? 0.55 : root.edgeAwake ? 0.4 : 0
        readonly property real glow: on ? level : 0

        Behavior on level {
            NumberAnimation {
                duration: 160
            }
        }

        x: root.slotCentre - width / 2
        y: root.frameEdge + root.slotDrop
        // zero-sized when off, so the input mask lets the edge through
        width: on ? root.faceWidth : 0
        height: on ? root.thickness : 0

        SlotFace {
            anchors.fill: parent
            visible: handle.on
            glow: handle.glow
        }

        MouseArea {
            id: grip

            property real startY
            property real startReveal
            property bool moved: false
            property real lastY
            property real lastT
            property real velocity: 0

            anchors.fill: parent
            // a bit taller than the frame
            anchors.topMargin: -Tokens.s(4)
            // the slot itself, not the frame its glow lies on either side
            anchors.leftMargin: root.slotEnd
            anchors.rightMargin: root.slotEnd
            enabled: handle.on && !root.fingered
            hoverEnabled: true
            cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

            function screenY(m): real {
                return mapToItem(root, m.x, m.y).y;
            }

            onPressed: m => {
                startY = lastY = screenY(m);
                lastT = Date.now();
                startReveal = root.reveal;
                velocity = 0;
                moved = false;
            }
            onPositionChanged: m => {
                if (!pressed)
                    return;
                const y = screenY(m);
                if (!moved && Math.abs(startY - y) < 5)
                    return;
                if (!moved) {
                    moved = true;
                    root.beginDrag();
                }
                const now = Date.now();
                const dt = Math.max(1, now - lastT);
                // smoothed, in reveal per second (up is positive)
                velocity = velocity * 0.4 + 0.6 * ((lastY - y) / root.bodyHeight) / (dt / 1000);
                lastY = y;
                lastT = now;
                root.dragTo(startReveal + (startY - y) / root.bodyHeight);
            }
            onReleased: {
                if (moved)
                    root.endDrag(Date.now() - lastT > 120 ? 0 : velocity);
                else if (root.isOpen && !root.pinned) {
                    // up on hover: a click keeps it up rather than shutting it
                    Sounds.play("tick");
                    root.pinned = true;
                } else if (!root.surfaced?.())
                    root.toggle();
                moved = false;
            }
        }
    }

    // the visible window of the drawer, just inside the bottom frame edge
    Item {
        id: clipper

        x: root.centreX - root.bodyWidth / 2 - root.gusset - 1
        y: root.frameEdge + 1 - height
        width: root.bodyWidth + root.gusset * 2 + 2
        height: (root.bodyHeight + 2) * root.reveal
        clip: true
        visible: root.reveal > 0

        // a click on the plate gives a locked launcher the keyboard back
        MouseArea {
            anchors.fill: parent
            onPressed: root.engage()
        }

        HoverHandler {
            id: plateHover

            // (what puts the plate away goes by `pointed`, grips and all)
            onHoveredChanged: if (!hovered)
                root.pointerLeft()
        }

        Item {
            id: drawer

            x: 1
            // its frame side stays on the frame edge; the rest rises out
            y: root.frameEdge - root.bodyHeight * root.reveal - clipper.y
            width: root.bodyWidth + root.gusset * 2
            height: root.bodyHeight + root.past

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the plate joins it (an
            // opaque frame; a see-through one leaves a gap in the line
            // instead, where this strip would only darken the frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                y: drawer.height - 0.25
                width: parent.width
                height: 1.5
                color: Colours.frame
            }
            // and keeps the frame's own row the frame's colour while the
            // plate moves: its knock at the end stop would otherwise push
            // the plate's edge into the frame for an instant (a grey strip)
            // (only over an opaque frame: on a see-through one it would
            // darken that row for good)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                y: root.frameEdge - clipper.y - drawer.y - kick.y
                width: parent.width
                height: 1
                color: Colours.frame
            }

            MachinedPlate {
                id: slab

                edge: "bottom"
                along: root.bodyWidth
                out: root.bodyHeight + root.past
                gusset: root.gusset
                cutStart: Tokens.s(26)
                cutEnd: Tokens.s(12)
                notchAt: 0.78
                accent: Colours.accent
            }

            Item {
                id: console_

                x: root.gusset + root.gap
                y: root.gap
                width: root.consoleWidth
                height: header.height + field.height + listBox.height + footer.height + Tokens.s(10) * 3

                // LAUNCH CONTROL ......................... 142 PROGRAMS
                Item {
                    id: header

                    width: parent.width
                    height: Tokens.s(20)

                    Rectangle {
                        width: Tokens.s(3)
                        height: parent.height
                        color: root.commanding ? Colours.hazard : Colours.accent
                    }
                    Txt {
                        id: title

                        x: Tokens.s(12)
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.commanding ? deck.title : "LAUNCH CONTROL"
                        color: Colours.text
                        font.pixelSize: Tokens.font.body
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    // the tabs: PROGRAMS | APPARATUS (Ctrl+Tab)
                    Row {
                        id: tabs

                        anchors.left: title.right
                        anchors.leftMargin: Tokens.s(18)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.s(6)
                        visible: root.hasRack && !root.commanding

                        Repeater {
                            model: [["programs", "PROGRAMS"], ["apparatus", "APPARATUS"]]

                            Item {
                                id: tabKey

                                required property var modelData
                                readonly property bool on: root.tab === modelData[0]

                                width: legend.implicitWidth + Tokens.s(16)
                                height: header.height

                                CutBox {
                                    anchors.fill: parent
                                    tl: Tokens.s(5)
                                    br: Tokens.s(5)
                                    color: tabKey.on ? Colours.alpha(Colours.accent, 0.12) : "transparent"
                                    borderColor: tabKey.on ? Colours.alpha(Colours.accent, 0.6) : tabMouse.containsMouse ? Colours.edgeStrong : Colours.edge
                                }
                                Txt {
                                    id: legend

                                    anchors.centerIn: parent
                                    text: tabKey.modelData[1]
                                    label: true
                                    font.pixelSize: Tokens.font.tiny
                                    font.weight: tabKey.on ? Font.Bold : Font.Normal
                                    color: tabKey.on ? Colours.accent : tabMouse.containsMouse ? Colours.bright : Colours.engraving
                                }
                                MouseArea {
                                    id: tabMouse

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.pinned = true;
                                        root.setTab(tabKey.modelData[0]);
                                    }
                                }
                            }
                        }
                    }
                    // the lock: a latching key that keeps the plate up
                    Key {
                        id: lockKey

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: Tokens.s(24)
                        height: Tokens.s(22)
                        cut: Tokens.s(4)
                        latch: true
                        lit: root.locked
                        icon: root.locked ? "lock" : "lock_open"
                        tip: root.locked ? "Let it go away again" : "Keep it out"
                        iconSize: 12
                        onClicked: {
                            root.locked = !root.locked;
                            if (root.locked)
                                root.pinned = true;
                            root.engage();
                        }
                    }
                    Txt {
                        id: tally

                        anchors.right: lockKey.left
                        anchors.rightMargin: Tokens.s(10)
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.commanding ? deck.tally : root.racking ? root.rack.available.length + " UNITS" : Apps.entries.length + " PROGRAMS"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    // the order the programs stand in with nothing typed: a
                    // click (or Ctrl+S) steps to the next. Its legend is
                    // the order's name, its short one where the header is
                    // full (large text), or the arrows alone
                    Item {
                        id: sortKey

                        // what is left between the tabs and the count
                        readonly property real room: tally.x - (tabs.visible ? tabs.x + tabs.width : title.x + title.width) - Tokens.s(10) * 2 - Tokens.s(16)
                        readonly property string legend: sortFull.implicitWidth <= room ? sortFull.text : sortBrief.implicitWidth <= room ? sortBrief.text : "⇅"

                        objectName: "launcherSort"
                        anchors.right: tally.left
                        anchors.rightMargin: Tokens.s(10)
                        width: sortLegend.implicitWidth + Tokens.s(16)
                        height: header.height
                        visible: !root.commanding && !root.racking

                        CutBox {
                            anchors.fill: parent
                            tl: Tokens.s(5)
                            br: Tokens.s(5)
                            color: "transparent"
                            borderColor: sortMouse.containsMouse ? Colours.edgeStrong : Colours.edge
                        }
                        Txt {
                            id: sortLegend

                            anchors.centerIn: parent
                            text: sortKey.legend
                            label: true
                            font.pixelSize: Tokens.font.tiny
                            color: sortMouse.containsMouse ? Colours.bright : Colours.engraving
                        }
                        // (never shown: the two legends, to measure)
                        Txt {
                            id: sortFull

                            visible: false
                            text: "⇅ " + Apps.sortName
                            label: true
                            font.pixelSize: Tokens.font.tiny
                        }
                        Txt {
                            id: sortBrief

                            visible: false
                            text: "⇅ " + Apps.sortBrief
                            label: true
                            font.pixelSize: Tokens.font.tiny
                        }
                        MouseArea {
                            id: sortMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.pinned = true;
                                root.nextSort();
                            }
                        }
                    }
                }

                // the command line
                Item {
                    id: field

                    y: header.height + Tokens.s(10)
                    width: parent.width
                    height: Tokens.s(38)

                    CutBox {
                        anchors.fill: parent
                        tl: Tokens.s(8)
                        br: Tokens.s(8)
                        color: Colours.frame
                        borderColor: search.activeFocus && !root.vimInList ? Colours.alpha(root.vimNormal ? Colours.coolant : root.commanding ? Colours.hazard : Colours.accent, 0.6) : Colours.edgeStrong
                    }

                    TextReach {
                        field: search
                    }
                    Txt {
                        id: prompt

                        x: Tokens.s(14)
                        anchors.verticalCenter: parent.verticalCenter
                        text: ">"
                        color: root.vimNormal ? Colours.coolant : root.commanding ? Colours.hazard : Colours.accent
                        font.pixelSize: Tokens.font.large
                        font.weight: Font.Bold
                    }

                    TextInput {
                        id: search
                        objectName: "launcherLine"
                        TextScroll {}

                        Keys.forwardTo: [searchVim]

                        VimField {
                            id: searchVim

                            // its own Vim keys, when they are on
                            off: root.vimKeys
                            out: root.isOpen
                            // the colour selector's Escape goes back to the plates
                            passEscape: root.commanding && deck.picking
                            // (as any other key in the line: it stays up)
                            onTook: root.pinned = true
                            onOpening: {
                                root.pinned = true;
                                root.engage();
                            }
                        }

                        anchors.left: prompt.right
                        anchors.leftMargin: Tokens.s(10)
                        anchors.right: count.left
                        anchors.rightMargin: Tokens.s(10)
                        anchors.verticalCenter: parent.verticalCenter
                        color: Colours.bright
                        selectionColor: Colours.alpha(Colours.accent, 0.4)
                        selectedTextColor: Colours.bright
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.large
                        clip: true
                        // normal mode doesn't type (the keys are taken first,
                        // and this stops an input method too)
                        readOnly: root.vimNormal
                        // a block cursor that blinks like a terminal's
                        cursorDelegate: Rectangle {
                            width: Tokens.s(9)
                            color: Colours.accent
                            opacity: blink.on && !root.vimNormal ? 0.85 : 0

                            Timer {
                                id: blink

                                property bool on: true

                                running: search.activeFocus
                                interval: 530
                                repeat: true
                                onRunningChanged: on = true
                                onTriggered: on = !on
                            }
                        }

                        onTextChanged: root.refresh()

                        Keys.onPressed: event => {
                            // a key in it keeps it up after the pointer leaves
                            root.pinned = true;
                            coast.stop();
                            const ctrl = event.modifiers & Qt.ControlModifier;
                            // the other tab
                            if (ctrl && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) && root.hasRack && !root.commanding) {
                                root.setTab(root.tab === "programs" ? "apparatus" : "programs");
                                event.accepted = true;
                                return;
                            }
                            // the next order of the programs
                            if (ctrl && event.key === Qt.Key_S && !root.commanding && !root.racking) {
                                root.nextSort();
                                event.accepted = true;
                                return;
                            }
                            // the colour selector's own: the arrows work
                            // it, and Escape goes back to the plates
                            if (root.commanding && deck.pickKey(event.key, event.modifiers, root.vimNormal)) {
                                event.accepted = true;
                                return;
                            }
                            if (root.vimNormal) {
                                root.vimKey(event);
                                event.accepted = true;
                                return;
                            }
                            if (event.key === Qt.Key_Escape && root.vimKeys)
                                root.vimNormalMode();
                            else if (event.key === Qt.Key_Escape)
                                root.close();
                            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                root.launch(list.currentIndex, root.how(event.modifiers));
                            else if (root.commanding && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)) {
                                root.keyed = true;
                                deck.move(event.key === Qt.Key_Tab ? 1 : -1, 0);
                            } else
                            // across the keys: Tab, and the arrows off the
                            // ends of the line
                            if (root.racking && (event.key === Qt.Key_Tab || (event.key === Qt.Key_Right && search.cursorPosition === search.text.length) || (ctrl && event.key === Qt.Key_L)))
                                keys.move(1, 0);
                            else if (root.racking && (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Left && search.cursorPosition === 0) || (ctrl && event.key === Qt.Key_H)))
                                keys.move(-1, 0);
                            else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab || (ctrl && (event.key === Qt.Key_J || event.key === Qt.Key_N)))
                                root.move(1);
                            else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (ctrl && (event.key === Qt.Key_K || event.key === Qt.Key_P)))
                                root.move(-1);
                            else if (event.key === Qt.Key_PageDown)
                                root.move(root.shown);
                            else if (event.key === Qt.Key_PageUp)
                                root.move(-root.shown);
                            else
                                return;
                            event.accepted = true;
                        }

                        // normal mode: a steady block on the character
                        Rectangle {
                            readonly property rect at: {
                                search.text;
                                return search.positionToRectangle(search.cursorPosition);
                            }
                            readonly property real next: search.cursorPosition < search.text.length ? search.positionToRectangle(search.cursorPosition + 1).x : at.x + Tokens.s(9)

                            visible: root.vimNormal && !root.vimInList && search.activeFocus
                            x: at.x
                            y: at.y
                            width: Math.max(2, next - at.x)
                            height: at.height
                            color: Colours.alpha(Colours.coolant, 0.55)
                        }

                        Txt {
                            visible: search.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.racking ? "ENTER APPARATUS DESIGNATION" : "ENTER PROGRAM DESIGNATION"
                            label: true
                            font.pixelSize: Tokens.font.small
                            color: Colours.engraving
                        }
                    }

                    Txt {
                        id: count

                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.s(14)
                        anchors.verticalCenter: parent.verticalCenter
                        // empty, it says how to reach the commands
                        readonly property int found: root.racking ? root.rack.shown.length : root.hits
                        text: search.text.length === 0 ? "TYPE : FOR COMMANDS" : root.commanding ? "" : found === 0 ? (Finder.fileSearching && !root.racking ? "SEARCHING…" : "NO MATCH") : found + " FOUND"
                        label: true
                        color: search.text.length === 0 ? Colours.alpha(Colours.engraving, 0.75) : found === 0 ? Colours.accent : Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                Item {
                    id: listBox

                    y: field.y + field.height + Tokens.s(10)
                    width: parent.width
                    height: root.rowHeight * root.shown

                    CommandDeck {
                        id: deck

                        anchors.fill: parent
                        visible: root.commanding
                        query: root.commanding ? search.text : ""
                        active: root.isOpen
                        marked: root.marked
                        rowHeight: root.rowHeight
                        onComplete: t => {
                            search.text = t;
                            search.cursorPosition = t.length;
                        }
                        // once the launcher is back in the frame: the
                        // shutter and the colour pick look at the screen
                        onTool: key => {
                            root.finish(true);
                            ShellState.toolRunRequested(key, Tokens.anim.retract + 120);
                        }
                        onFinished: root.finish()
                    }

                    ListView {
                        id: list

                        objectName: "launcherList"
                        anchors.fill: parent
                        visible: !root.commanding && !root.racking
                        clip: true
                        model: root.results
                        boundsBehavior: Flickable.StopAtBounds
                        // keyboard moves keep the current row on screen
                        onCurrentIndexChanged: if (currentIndex >= 0)
                            positionViewAtIndex(currentIndex, ListView.Contain)

                        // (a row a keystroke takes out lends its delegate to
                        // one it puts in)
                        reuseItems: true
                        delegate: Row_ {}

                        Coast {
                            id: coast

                            target: list
                        }
                    }

                    // a rod at the right edge: how far down the list you are
                    Rectangle {
                        visible: list.visible && list.contentHeight > list.height
                        x: parent.width - 2
                        y: list.visibleArea.yPosition * parent.height
                        width: 2
                        height: Math.max(Tokens.s(12), list.visibleArea.heightRatio * parent.height)
                        color: Colours.alpha(Colours.accent, 0.6)
                    }

                    // the APPARATUS tab: the rack's keys, as many across
                    // as fit (scrolling when there are more rows than room)
                    RackKeys {
                        id: keys

                        visible: root.racking
                        x: Math.round((parent.width - width) / 2)
                        width: gridWidth
                        height: parent.height
                        rack: root.rack
                        columns: fit(parent.width)
                        showPick: root.marked && (!root.vimNormal || root.vimInList)
                        onLaunched: key => root.launchRack(key)
                    }

                    Txt {
                        anchors.centerIn: parent
                        visible: list.visible && root.results.count === 0
                        text: "NO PROGRAM ON FILE"
                        label: true
                        font.pixelSize: Tokens.font.small
                        color: Colours.engraving
                    }
                }

                Item {
                    id: footer

                    y: listBox.y + listBox.height + Tokens.s(10)
                    width: parent.width
                    height: Tokens.s(14)

                    Rectangle {
                        y: -Tokens.s(5)
                        width: parent.width
                        height: 1
                        color: Colours.edge
                    }
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.s(10)

                        // the mode, where Vim shows it
                        Txt {
                            visible: root.vimKeys
                            text: (root.vimNormal ? "NORMAL" : "INSERT") + (root.vimCount + root.vimPending ? "  " + root.vimCount + root.vimPending : "")
                            label: true
                            color: root.vimNormal ? Colours.coolant : Colours.accent
                            font.pixelSize: Tokens.font.tiny
                            font.weight: Font.Bold
                        }
                        Txt {
                            text: root.racking ? (root.vimNormal ? "H J K L SELECT   I A EDIT   ↵ START   ESC ABORT" : "↑↓←→ SELECT   ↵ START   ^TAB PROGRAMS" + (root.escapeNormal ? "   ESC NORMAL" : "   ESC ABORT")) : root.commanding && deck.picking ? (root.vimNormal ? "H L HUE   J K SAT   ⇧J K LEVEL   ↵ SET   ESC BACK" : deck.keys) : root.vimNormal ? (root.commanding && deck.view === "wallpaper" ? "H J K L SELECT   I A EDIT   ↵ APPLY" : root.commanding ? "J K SELECT   I A EDIT   L ↵ RUN" : "J K SELECT   I A EDIT   " + root.action) + "   ESC ABORT" : root.commanding ? (root.escapeNormal ? deck.keys.replace("ESC ABORT", "ESC NORMAL") : deck.keys) : "↑↓ SELECT   " + root.action + (root.escapeNormal ? "   ESC NORMAL" : "   ESC ABORT")
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    Txt {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        readonly property int at: root.commanding ? (deck.count > 0 ? deck.currentIndex : -1) : root.racking ? (root.rack.shown.length > 0 ? keys.current : -1) : list.currentIndex
                        text: (root.commanding ? "SLOT " : root.racking ? "UNIT " : "ROUTE ") + (at + 1).toString().padStart(2, "0")
                        visible: at >= 0 && root.marked
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }

            // The console coming on: its picture tears for a few frames as
            // it is run out, and once more as it locks. Nothing fades or
            // dims here (no PowerOn, and the lock has no `fade`): a tear
            // says the same and takes nothing away from what is read.
            Tear {
                id: tear

                target: console_
                // (the plate rises out of the frame top first)
                seen: root.bodyHeight * Math.min(1, root.reveal) - root.gap
            }

            RailLock {
                id: lock

                x: root.gusset
                width: root.bodyWidth
                height: drawer.height
                plate: slab
                tone: Colours.accent
            }
        }
    }

    component Row_: Item {
        id: row

        // the row's roles (LauncherModel): an app's entry, or what a
        // provider row shows
        required property string kind
        required property var entry
        required property string title
        required property string detail
        required property string icon
        required property string copy
        required property int index
        readonly property bool current: ListView.isCurrentItem && root.marked
        readonly property DesktopEntry app: row.kind === "app" ? row.entry : null
        // a theme icon: the app's, or the window's app's
        readonly property string iconPath: row.kind === "app" ? Quickshell.iconPath(row.app?.icon ?? "", true) : row.kind === "window" ? Quickshell.iconPath(row.icon, true) : ""
        // else one of the shell's own
        readonly property string glyph: row.kind === "app" ? "apps" : row.kind === "window" ? "select_window" : row.kind === "file" ? "description" : row.kind === "web" ? "travel_explore" : row.icon || "apps"
        readonly property bool answer: row.kind === "calc" || row.kind === "convert"
        // (an app's own, so that a renamed one shows its new name)
        readonly property string shownTitle: row.kind === "app" ? row.app?.name ?? "" : row.title
        readonly property string shownDetail: row.kind === "app" ? row.app?.genericName || row.app?.comment || "" : row.detail
        readonly property string badge: row.kind === "calc" ? "SUM" : row.kind === "convert" ? "CONVERT" : row.kind === "window" ? "WINDOW" : row.kind === "file" ? "FILE" : row.kind === "web" ? "WEB" : (row.app?.runInTerminal ?? false) ? "TERM" : ""
        readonly property string act: row.kind === "app" ? "EXEC ↵" : row.answer ? (row.copy ? "COPY ↵" : "") : row.kind === "window" ? "GO ↵" : row.kind === "file" ? "OPEN ↵" : "SEARCH ↵"
        // set aside for reuse (index -1): the list leaves such a row where
        // it was drawn and on show, so it hides itself until it is lent out
        property bool pooled

        visible: !row.pooled
        width: ListView.view.width
        height: root.rowHeight
        ListView.onPooled: row.pooled = true
        ListView.onReused: row.pooled = false

        Rectangle {
            anchors.fill: parent
            anchors.rightMargin: Tokens.s(6)
            color: row.current ? Colours.alpha(Colours.accent, 0.1) : "transparent"
            border.color: row.current ? Colours.alpha(Colours.accent, 0.45) : "transparent"
            border.width: 1
        }
        Rectangle {
            visible: row.current
            width: 2
            height: parent.height
            color: Colours.accent
        }

        Txt {
            id: number

            x: Tokens.s(12)
            anchors.verticalCenter: parent.verticalCenter
            text: (row.index + 1).toString().padStart(2, "0")
            color: row.current ? Colours.accent : Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }

        Item {
            id: iconBox

            x: Tokens.s(38)
            anchors.verticalCenter: parent.verticalCenter
            width: Tokens.s(28)
            height: Tokens.s(28)

            IconImage {
                anchors.fill: parent
                visible: row.iconPath.length > 0
                source: row.iconPath
                // not asynchronous: an icon-theme lookup off the GUI thread
                // races the platform theme's KIconLoader and crashes the
                // shell (QQuickPixmapReader in KIconThemeDir::iconPath)
                asynchronous: false
            }
            Icon {
                anchors.centerIn: parent
                visible: row.iconPath.length === 0
                text: row.glyph
                size: 22
                color: row.answer ? Colours.uranium : Colours.label
            }
        }

        Column {
            anchors.left: iconBox.right
            anchors.leftMargin: Tokens.s(12)
            anchors.right: tags.left
            anchors.rightMargin: Tokens.s(12)
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Txt {
                width: parent.width
                text: row.shownTitle
                elide: row.kind === "file" ? Text.ElideMiddle : Text.ElideRight
                // an answer in the panel's own digits; the rest in sans
                font.family: row.answer ? Tokens.font.mono : Tokens.font.sans
                font.weight: row.answer ? Font.Bold : Font.Normal
                font.pixelSize: Tokens.font.px(15)
                color: row.answer ? Colours.uranium : row.current ? Colours.bright : Colours.text
            }
            Txt {
                width: parent.width
                visible: text.length > 0
                text: row.shownDetail
                elide: row.kind === "file" ? Text.ElideMiddle : Text.ElideRight
                label: true
                font.pixelSize: Tokens.font.tiny
                color: row.current ? Colours.alpha(Colours.accent, 0.9) : Colours.engraving
            }
        }

        Row {
            id: tags

            anchors.right: parent.right
            anchors.rightMargin: Tokens.s(16)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.s(8)

            Txt {
                visible: text.length > 0
                text: row.badge
                label: true
                font.pixelSize: Tokens.font.tiny
                color: Colours.coolant
            }
            Txt {
                visible: row.current && text.length > 0
                text: row.act
                label: true
                font.pixelSize: Tokens.font.tiny
                color: Colours.accent
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            // only a real move picks the row, so the pointer resting on
            // the list doesn't fight the arrow keys
            onPositionChanged: m => {
                if (root.pointerMoved(mapToItem(root, m.x, m.y)) && list.currentIndex !== row.index) {
                    if (root.keyRow < 0)
                        root.keyRow = list.currentIndex;
                    list.currentIndex = row.index;
                }
            }
            onClicked: m => root.launch(row.index, root.how(m.modifiers))
        }
    }
}
