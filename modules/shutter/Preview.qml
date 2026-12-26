// modules/shutter/Preview.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import QtQuick.Templates as T
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The darkroom: a shot just taken, held up on a plate before anything is
// done with it. A window like the shell's others (it floats, centred, on
// the workspace it was taken on, and stays there), not an overlay. Nothing is on disk yet (unless screenshot.autoSave is on);
// the shot sits in the runtime directory, in memory, until it's saved here
// or the preview closes.
//   C copy   S save   Shift+S save as   E edit   Shift+W to a work order
//   Enter copy and close   Esc, or the window closed: close
// WORK ORDER (Shift+W) hands the shot as it is on show, marks and all, to the
// shift log, which comes up with it in hand for a card or a new order to
// take (services/ShiftLog.qml). The darkroom stays as it is behind the log,
// marks and all, to save or go on with; the key's lamp says the shot as
// it stands has gone over.
//
// E brings out the retouching desk: a tray of tools slides out of the
// plate's left side and one of colours and weights out of its right, the
// way the terminal's does from under the dashboard, and the shot can be
// drawn on (Retouch, in the plugin). The tools stand in groups: picking
// (select, crop, the colour picker), drawing, shapes, text, covering up,
// and erasing with undo; the screen ruler's key is at the head of the tray. Copy and save then take the shot with
// its marks. Shift+E hands it to screenshot.editor instead, if one is set
// (none is by default).
//
// SAVE AS (Shift+S) asks where first: a card over the shot with the
// folders to go through, from screenshot.directory (or the last one saved
// to by it), and the name to give it; nothing is written over.
//
// The ink is one of the scheme's ten colours, one mixed on the wheel, or
// one picked off the shot; six of your own are kept between sessions in
// $XDG_STATE_HOME/criticality/inks.json. With a mark picked up (the select
// tool) a colour, a weight or FILL goes to that mark too, one change each
// for undo (Retouch's tint(), weigh() and refill()). A right click on a
// mark opens the house context menu (a SetMenu) on it: duplicate, copy,
// paste, straighten (a pen stroke as the shape it looks like) and delete.
Scope {
    id: root

    required property var shutter

    property bool showing: false
    // the file on show: the scratch copy, or the saved file with autoSave
    property string path: ""
    // where the shot as taken is on disk, once it is
    property string plainPath: ""
    // where the shot with its marks was saved, and which marks those were
    property string markedPath: ""
    property int markedRevision: -1
    property bool saveFailed: false
    // WORK ORDER couldn't copy the shot to the shift log's pictures
    property bool orderFailed: false
    // the revision that went to the shift log last (-1: none yet)
    property int orderedRevision: -1
    property bool copied: false
    // handed to the editor, which may still be reading it
    property bool handedOff: false
    property var screen: null

    // the retouching desk: out, and whether it has ever been (the shot is
    // shown by it from then on)
    property bool editing: false
    property bool touched: false
    // the Retouch item, while the window is up
    property var desk: null
    // the window, while it is up (the test rig reads its outline)
    property var window: null
    property string tool: "pen"
    // the one to go back to after the picker
    property string lastTool: "pen"
    // fine to start with
    property int weight: 1
    property bool fill: false
    // the colour in hand, and where the wheel stands (which a grey's hue
    // and black's saturation can't be read back from)
    property color ink: "#ff474c"
    property real hue: 0
    property real sat: 1
    property real val: 1
    // the six kept colours, "#rrggbb" each; "" for a place not yet filled
    property var inks: ["", "", "", "", "", ""]

    // in the tray's groups, in order
    readonly property var groups: [
        {
            title: "PICK",
            tools: [
                {
                    name: "select",
                    icon: "arrow_selector_tool",
                    key: "V",
                    tip: "Select"
                },
                {
                    name: "crop",
                    icon: "crop",
                    key: "X",
                    tip: "Crop"
                },
                {
                    name: "picker",
                    label: "pick colour",
                    icon: "colorize",
                    key: "I",
                    tip: "Colour picker"
                }
            ]
        },
        {
            title: "DRAW",
            tools: [
                {
                    name: "pen",
                    icon: "draw",
                    key: "P",
                    tip: "Pen"
                },
                {
                    name: "highlight",
                    icon: "format_ink_highlighter",
                    key: "H",
                    tip: "Highlighter"
                },
                {
                    name: "line",
                    icon: "horizontal_rule",
                    key: "L",
                    tip: "Line"
                },
                {
                    name: "dashed",
                    icon: "line_style",
                    key: "K",
                    tip: "Dashed line"
                },
                {
                    name: "dotted",
                    icon: "more_horiz",
                    key: "J",
                    tip: "Dotted line"
                },
                {
                    name: "arrow",
                    icon: "north_east",
                    key: "A",
                    tip: "Arrow"
                }
            ]
        },
        {
            title: "SHAPE",
            tools: [
                {
                    name: "rect",
                    icon: "crop_square",
                    key: "R",
                    tip: "Rectangle"
                },
                {
                    name: "ellipse",
                    icon: "circle",
                    key: "O",
                    tip: "Ellipse"
                },
                {
                    name: "triangle",
                    icon: "change_history",
                    key: "Y",
                    tip: "Triangle"
                },
                {
                    name: "pentagon",
                    icon: "pentagon",
                    key: "U",
                    tip: "Pentagon"
                },
                {
                    name: "hexagon",
                    icon: "hexagon",
                    key: "Q",
                    tip: "Hexagon"
                }
            ]
        },
        {
            title: "TEXT",
            tools: [
                {
                    name: "text",
                    icon: "title",
                    key: "T",
                    tip: "Text"
                },
                {
                    name: "marker",
                    label: "number",
                    icon: "counter_1",
                    key: "N",
                    tip: "Number"
                }
            ]
        },
        {
            title: "COVER",
            tools: [
                {
                    name: "blur",
                    icon: "blur_on",
                    key: "B",
                    tip: "Blur"
                },
                {
                    name: "pixelate",
                    icon: "grid_on",
                    key: "M",
                    tip: "Pixelate"
                },
                {
                    name: "spotlight",
                    icon: "flashlight_on",
                    key: "D",
                    tip: "Spotlight"
                }
            ]
        },
        {
            title: "ERASE",
            tools: [
                {
                    name: "eraser",
                    icon: "ink_eraser",
                    key: "W",
                    tip: "Eraser: wipe marks off"
                }
            ]
        }
    ]
    readonly property var tools: groups.reduce((all, g) => all.concat(g.tools), [])
    // every key the preview takes, for the KEYS chip's card: the desk's
    // while it is out (a tool each, then the rest), else the preview's own
    readonly property var keyList: editing ? tools.map(t => ({
                key: t.key,
                does: (t.label ?? t.name).toUpperCase()
            })).concat([
        {
            key: "G",
            does: "RULER"
        },
        {
            key: "F",
            does: "FILL"
        },
        {
            key: "[ ]",
            does: "WEIGHT"
        },
        {
            key: "1–0",
            does: "COLOUR"
        },
        {
            key: "SHIFT",
            does: "STRAIGHT / SQUARE"
        },
        {
            key: "DEL",
            does: "REMOVES"
        },
        {
            key: "CTRL+D",
            does: "DUPLICATES"
        },
        {
            key: "CTRL+⇧C",
            does: "COPIES THE MARK"
        },
        {
            key: "CTRL+V",
            does: "PASTES IT"
        },
        {
            key: "RIGHT CLICK",
            does: "MARK MENU"
        },
        {
            key: "↵",
            does: "EDITS TEXT"
        },
        {
            key: "+ −",
            does: "ZOOM"
        },
        {
            key: "CTRL+0",
            does: "FIT"
        },
        {
            key: "CTRL+1",
            does: "ACTUAL SIZE"
        },
        {
            key: "WHEEL",
            does: "PAN · CTRL ZOOMS"
        },
        {
            key: "CTRL+Z",
            does: "UNDO"
        },
        {
            key: "CTRL+Y",
            does: "REDO"
        },
        {
            key: "E",
            does: "DONE"
        }
    ]) : [
        {
            key: "C",
            does: "COPY"
        },
        {
            key: "S",
            does: "SAVE"
        },
        {
            key: "⇧S",
            does: "SAVE AS"
        },
        {
            key: "E",
            does: "EDIT"
        }
    ].concat(canHandOff ? [
        {
            key: "⇧E",
            does: editorName
        }
    ] : [], [
        {
            key: "⇧W",
            does: "WORK ORDER"
        },
        {
            key: "↵",
            does: "COPY AND CLOSE"
        },
        {
            key: "ESC",
            does: "CLOSE"
        }
    ])
    // the scheme's colours, then paper and ink; keys 1 to 9 and 0
    readonly property var palette: [Colours.red, Colours.peach, Colours.yellow, Colours.green, Colours.teal, Colours.blue, Colours.mauve, Colours.pink, "#ffffff", "#000000"]

    readonly property bool edited: !!desk && desk.edited
    readonly property int revision: desk ? desk.revision : 0
    // where what is on show is saved; "" if it isn't
    readonly property string savedPath: edited ? (markedRevision === revision ? markedPath : "") : plainPath
    readonly property bool saved: savedPath !== ""
    readonly property bool canHandOff: Config.screenshot.editor.length > 0
    readonly property string editorName: canHandOff ? Config.screenshot.editor[0].split("/").pop().toUpperCase() : ""

    function open(file: string, kept: bool, screen: var): void {
        close();
        path = file;
        plainPath = kept ? file : "";
        markedPath = "";
        markedRevision = -1;
        orderedRevision = -1;
        saveFailed = orderFailed = copied = handedOff = editing = touched = asking = false;
        root.screen = screen ?? Quickshell.screens[0] ?? null;
        showing = true;
    }

    function close(): void {
        if (!showing)
            return;
        showing = false;
        editing = false;
        asking = false;
        if (path !== plainPath && !handedOff)
            files.discard(path);
        path = plainPath = markedPath = "";
    }

    // the shot as it is on show: the file itself, or a scratch copy with
    // the marks on it ("" if that couldn't be written)
    function marked(): string {
        if (!edited)
            return path;
        const file = files.scratchPath();
        return desk.save(file) ? file : "";
    }

    function copy(): void {
        const file = marked();
        if (file === "")
            return;
        shutter.copy(file, file !== path);
        Sounds.play("copy");
        copied = true;
        copiedLamp.restart();
    }

    function save(): void {
        if (desk)
            desk.commit();
        if (saved)
            return;
        if (edited) {
            const to = files.newPath(Config.screenshot.directory);
            saveFailed = !desk.save(to);
            if (!saveFailed) {
                markedPath = to;
                markedRevision = revision;
            }
            return;
        }
        const kept = files.keep(path, Config.screenshot.directory);
        saveFailed = kept === "";
        if (kept !== "")
            plainPath = kept;
    }

    // SAVE AS: the card up (`asking`), at the folder saved to by it last
    // or screenshot.directory, the name a new one's
    property bool asking: false
    property string askDir: ""
    property var askFolders: []
    property string askSaid: ""
    property string lastAskDir: ""
    property string askName: ""

    function saveAs(): void {
        if (desk)
            desk.commit();
        askSaid = "";
        askName = files.newPath(Config.screenshot.directory).split("/").pop();
        browse(lastAskDir !== "" && files.exists(lastAskDir) ? lastAskDir : files.directory(Config.screenshot.directory));
        asking = true;
    }
    function browse(dir: string): void {
        askDir = dir.replace(/\/+$/, "") || "/";
        askFolders = files.folders(askDir);
    }
    // the shot as it is on show to the folder on show under `name` (".png"
    // added unless it ends with it); a name with a / in it is a path, from the
    // folder on show or, from / or ~, from there. false, and said on the
    // card, if it is not written
    function saveTo(name: string): bool {
        name = name.trim();
        if (name === "" || name.endsWith("/")) {
            askSaid = "NAME IT FIRST";
            return false;
        }
        const home = Quickshell.env("HOME");
        let to = name.startsWith("/") ? name : name === "~" || name.startsWith("~/") ? home + name.slice(1) : askDir.replace(/\/$/, "") + "/" + name;
        // (a PNG is what is written, whatever ending is typed)
        if (!/\.png$/i.test(to))
            to += ".png";
        if (files.exists(to)) {
            askSaid = "THERE IS A FILE OF THAT NAME";
            return false;
        }
        let ok = false;
        if (edited) {
            ok = desk.save(to);
            if (ok) {
                markedPath = to;
                markedRevision = revision;
            }
        } else {
            const kept = files.keepAs(plainPath || path, to);
            ok = kept !== "";
            if (ok)
                plainPath = kept;
        }
        if (!ok) {
            askSaid = "COULDN'T SAVE THERE";
            return false;
        }
        saveFailed = false;
        lastAskDir = to.replace(/\/[^\/]*$/, "") || "/";
        asking = false;
        return true;
    }

    // The shot as it is on show onto a work order: a copy of it among the
    // shift log's pictures, and the log up with it in hand. The darkroom
    // stays open: what was marked on the shot may still want saving. (Sent
    // again after more marks, the new copy takes the place of one still in
    // hand.)
    function toOrder(): void {
        if (desk)
            desk.commit();
        let file = "";
        if (edited) {
            const to = files.newPath(ShiftLog.shotDir);
            file = desk.save(to) ? to : "";
        } else
            file = files.keep(plainPath || path, ShiftLog.shotDir);
        orderFailed = file === "";
        if (orderFailed)
            return;
        Sounds.play("copy");
        orderedRevision = revision;
        ShiftLog.offer(file.split("/").pop());
    }

    function setEditing(on: bool): void {
        if (on === editing)
            return;
        if (on)
            touched = true;
        else
            // (the zoom's keys and wheel are the desk's: without it the
            // preview would be left showing a part of the shot)
            zoomFit();
        editing = on;
        Sounds.move(on ? "tray-out" : "tray-in");
    }

    function pick(name: string): void {
        if (name === "picker" && tool !== "picker")
            lastTool = tool;
        tool = name;
        Sounds.play("tab");
    }

    // a colour into hand, the wheel turned to it; a mark picked up takes
    // it too (even the colour in hand already, which the desk's own
    // binding would not pass on)
    function setInk(c: color): void {
        ink = c;
        if (ink.hsvSaturation > 0 && ink.hsvValue > 0 && ink.hsvHue >= 0)
            hue = ink.hsvHue;
        if (ink.hsvValue > 0)
            sat = ink.hsvSaturation;
        val = ink.hsvValue;
        if (desk)
            desk.tint();
    }

    // a weight into hand (1 to 3), and to a mark picked up, the same way
    function setWeight(w: int): void {
        weight = Math.max(1, Math.min(3, w));
        if (desk)
            desk.weigh();
    }

    // F and the FILL key: with a rectangle, polygon or ellipse picked up,
    // its own fill flipped and taken into hand (the fill in hand can
    // differ from the mark's, and flipping that alone would often leave
    // the mark as it is); else the fill in hand flipped
    function flipFill(): void {
        const own = desk ? desk.markFill() : -1;
        fill = own < 0 ? !fill : own === 0;
        if (desk)
            desk.refill();
    }

    // the wheel turned: the colour it now stands at into hand
    function turn(h: real, s: real, v: real): void {
        hue = h;
        sat = s;
        val = v;
        ink = Qt.hsva(h, s, v, 1);
    }

    // the wheel or its bar held, or let go: while held, what it does to a
    // mark picked up is one change for undo, however far it turns (set
    // before the press's own colour, which is part of it)
    function holdWheel(on: bool): void {
        if (desk)
            desk.tinting = on;
    }

    // the colour in hand kept in place `i` of the six
    function keepInk(i: int): void {
        const kept = inks.slice();
        kept[i] = ink.toString().toLowerCase();
        inks = kept;
        inkStore.save({
            inks: kept
        });
    }

    // to screenshot.editor, with whatever marks it has
    function handOff(): void {
        if (!canHandOff)
            return;
        const file = edited ? marked() : (plainPath || path);
        if (file === "")
            return;
        handedOff = true;
        const cmd = Config.screenshot.editor.slice();
        if (cmd.some(a => a.includes("{dir}")))
            files.ensureDirectory(Config.screenshot.directory);
        const dir = files.directory(Config.screenshot.directory);
        const args = cmd.map(a => a.replace(/\{file\}/g, file).replace(/\{dir\}/g, dir));
        if (!cmd.some(a => a.includes("{file}")))
            args.push(file);
        Quickshell.execDetached(args);
        close();
    }

    // The desk's zoom: by a factor about a point of it (item coordinates;
    // below 0 the pointer if it is on the desk, else the middle), back to
    // the whole shot, or to one pixel of it to one of the screen's
    function zoomBy(factor: real, x: real, y: real): void {
        if (!desk)
            return;
        if (x < 0 || y < 0) {
            x = desk.pointerIn ? desk.pointerAt.x : desk.width / 2;
            y = desk.pointerIn ? desk.pointerAt.y : desk.height / 2;
        }
        desk.zoomAt(desk.zoom * factor, x, y);
    }
    // the mark held put on the shot (the select tool taken up, the mark
    // picked up): at (x, y) on the desk, below 0 at the pointer if it is
    // on it, else beside where it was copied from
    function pasteMark(x: real, y: real): void {
        if (!desk || !desk.canPaste())
            return;
        if ((x < 0 || y < 0) && desk.pointerIn) {
            x = desk.pointerAt.x;
            y = desk.pointerAt.y;
        }
        if (tool !== "select")
            pick("select");
        desk.paste(x, y);
    }

    function zoomFit(): void {
        if (desk)
            desk.zoomAt(1, desk.width / 2, desk.height / 2);
    }
    function zoomActual(): void {
        if (desk)
            zoomBy(desk.actualZoom / desk.zoom, -1, -1);
    }

    // the screen ruler, over everything (this window included)
    function ruler(): void {
        ShellState.toolRunRequested("ruler", 0);
    }

    function tilde(p: string): string {
        const home = Quickshell.env("HOME");
        return home && p.startsWith(home + "/") ? "~" + p.slice(home.length) : p;
    }

    // file handling only (keep, discard); this one never grabs
    Snapshot {
        id: files
    }

    StateFile {
        id: inkStore

        name: "inks.json"
        tag: "shutter"
        onTaken: value => {
            const kept = value?.inks;
            if (Array.isArray(kept))
                root.inks = root.inks.map((none, i) => typeof kept[i] === "string" && /^#[0-9a-f]{6}$/i.test(kept[i]) ? kept[i].toLowerCase() : "");
        }
    }

    Component.onCompleted: setInk(palette[0])

    Timer {
        id: copiedLamp

        interval: 1400
        onTriggered: root.copied = false
    }

    LazyLoader {
        active: root.showing

        // A window of its own: on the workspace it was taken on, under
        // other windows when they are raised over it. The shell's windows
        // float, centred (criticality.lua). Its size has room for both
        // trays out from the start, so bringing them out never resizes it.
        FloatingWindow {
            id: win

            screen: root.screen
            title: "Exposure"
            // see-through round the plates in every scheme: the window has
            // room for both trays from the start, which would otherwise
            // stand as a slab of the scheme's crust round the shot
            // (criticality.lua leaves its border and blur off too)
            color: "transparent"

            readonly property real dpr: screen?.devicePixelRatio || 1
            // the screen's room, which the shot is fitted to
            readonly property real screenW: screen?.width ?? 1600
            readonly property real screenH: screen?.height ?? 900
            readonly property real margin: Tokens.s(16)
            // the trays' room either side of the plate
            readonly property real toolRoom: toolTray.width - rim
            readonly property real inkRoom: inkTray.width - rim

            // (from the size the plate asks for, not the one it has: tiled,
            // the window is the size it is given and the plate fits it)
            implicitWidth: Math.ceil(toolRoom + plate.askWidth + inkRoom + margin * 2)
            implicitHeight: Math.ceil(plate.askHeight + margin * 2)

            // closed by the window manager (its close key): put away
            onClosed: root.close()

            // Its shape, for the window manager: the plate, the trays as
            // far as they are out and the key's name when it shows. The
            // pointer goes through the rest to whatever is underneath
            // (with criticality.lua's shape rule and the scram plugin) and
            // nothing is drawn or blurred there. The edges stay the
            // plates' own; this only says where they are.
            readonly property bool shaped: (Config.windows.shapes?.enabled ?? true) && (Config.windows.shapes?.darkroom ?? true)

            mask: shaped ? outline : null
            HyprlandWindow.visibleMask: shaped ? outline : null

            Component.onCompleted: {
                root.window = win;
                plate.forceActiveFocus();
            }
            Component.onDestruction: {
                if (root.window === win)
                    root.window = null;
            }

            // ---- the retouching desk's trays ------------------------
            // Each is a plate of its own that slides out from under the
            // main one's side, far end first, and is clipped where it
            // meets it (they overlap by the rim).
            property real trayOut: root.editing ? 1 : 0
            readonly property real rim: Tokens.s(8)
            // a tray's margin round its keys, and how far down the plate's
            // side it comes out
            readonly property real trayPad: Tokens.s(14)
            readonly property real trayDrop: Tokens.s(34)
            // Where the trays hang: that far down the plate's side, or
            // higher in a window too short for it (tiled), as far as its
            // top: a tray's foot (CLEAR, FILL) stays in the window wherever
            // the window is as tall as the tray.
            readonly property real trayY: Math.max(Tokens.s(4), Math.min(plate.y + trayDrop, height - toolTray.height - Tokens.s(4)))

            Behavior on trayOut {
                Anim {
                    duration: Tokens.anim.normal
                }
            }

            // both the same height: that of whichever holds more
            readonly property real trayAlong: Math.max(toolColumn.height + trayPad + toolActions.height, inkColumn.height) + trayPad * 2

            // ---- what the key under the pointer is ------------------
            // (shown by `tip`, below, a moment after the pointer stops on
            // one; at once when it comes from another). `side` is the
            // tray the key is on: -1 the tools', 1 the inks'.
            property Item tipItem: null
            property string tipText: ""
            property string tipKey: ""
            property int tipSide: 0
            property bool tipShown: false
            property real tipX: 0
            property real tipY: 0
            property real tipMidY: 0

            function hint(item: Item, text: string, key: string, side: int, on: bool): void {
                if (on) {
                    const at = item.mapToItem(tip.parent, item.width / 2, item.height);
                    tipX = at.x;
                    tipY = at.y + Tokens.s(5);
                    tipMidY = at.y - item.height / 2;
                    tipText = text;
                    tipKey = key;
                    tipSide = side;
                    tipItem = item;
                    tipOff.stop();
                    if (!tipShown)
                        tipOn.restart();
                } else if (tipItem === item) {
                    tipItem = null;
                    tipOn.stop();
                    tipOff.restart();
                }
            }

            Timer {
                id: tipOn

                interval: 450
                onTriggered: win.tipShown = true
            }
            Timer {
                id: tipOff

                interval: 250
                onTriggered: win.tipShown = false
            }

            // the shape's twins of the plates (Twin, at the foot)
            Twin {
                id: plateHit

                of: plate
                shown: true
                spread: arrive.active ? arrive.step : 0
                foot: win.height
            }
            Twin {
                id: toolHit

                of: toolClip
            }
            Twin {
                id: inkHit

                of: inkClip
            }
            Twin {
                id: tipHit

                of: tip
            }
            Twin {
                id: keysHit

                of: keysCard
            }
            // (the mark menu, which opens at the pointer and can run past
            // the plate and under a tray's foot: its popup, in the window)
            Twin {
                id: menuHit

                objectName: "menuHit"
                of: markMenu.contentItem?.parent ?? null
            }
            Region {
                id: outline

                Region {
                    item: plateHit
                }
                Region {
                    item: toolHit
                }
                Region {
                    item: inkHit
                }
                Region {
                    item: tipHit
                }
                Region {
                    item: keysHit
                }
                Region {
                    item: menuHit
                }
            }

            // ---- the outline Hyprland draws (shapes.darkroomBorder) ----
            // With the border on, the plugin is sent the plates' own edges
            // as one polygon instead of the boxes above: the plate with its
            // cut corners, and each tray as far as it is out, with its
            // gussets, cut ends and notch (Geom.plate, as MachinedPlate
            // draws it), so the border runs along the plates' lines with no
            // gap. The key's name, the keys card and the menu, where they
            // stand clear of the plates, are rectangles of their own; one
            // that overlaps them (or the plate while it arrives, with its
            // glitch bands) has the window take its input region for that
            // moment. Off, the window keeps criticality.lua's rule ("input
            // nodraw") and the plates only their own lines.
            readonly property bool outlined: shaped && (Config.windows.shapes?.darkroomBorder ?? false) && Hypr.shapeLoaded
            readonly property HyprlandToplevel toplevel: outlined ? Hypr.shellToplevel(title) : null
            readonly property string address: {
                const a = toplevel ? String(toplevel.address) : "";
                return !a || a.startsWith("0x") ? a : "0x" + a;
            }
            // everything the outline is made from, so it is made again
            // when any of it moves (at most every 30 ms while trays slide)
            readonly property var outlineFrom: [plate.x, plate.y, plate.width, plate.height, height, trayY, toolClip.x, toolClip.width, toolTray.width, toolTray.height, inkClip.x, inkClip.width, inkTray.width, inkTray.height, arrive.active, plateFace.tl, plateFace.tr, plateFace.br, plateFace.bl, tipHit.x, tipHit.y, tipHit.width, tipHit.height, keysHit.x, keysHit.y, keysHit.width, keysHit.height, menuHit.x, menuHit.y, menuHit.width, menuHit.height]
            // what it is made from, for the test rig (ids are not properties)
            readonly property var outlineParts: ({
                    plate: plate,
                    face: plateFace,
                    boxes: [plateHit, toolHit, inkHit]
                })
            // what was last sent: the address, the spec and the plugin's round
            property string outlineSent: ""
            property string outlineAddress: ""

            onOutlineFromChanged: {
                if (outlined && !outlineLater.running)
                    outlineLater.start();
            }
            onOutlinedChanged: outlineLater.restart()
            onAddressChanged: outlineLater.restart()

            Timer {
                id: outlineLater

                interval: 30
                onTriggered: win.sendOutline()
            }
            Connections {
                target: Hypr

                function onShapeRoundChanged(): void {
                    outlineLater.restart();
                }
            }

            function sendOutline(): void {
                const on = outlined && address !== "";
                const spec = on ? outlineSpec() : "";
                const want = on ? [address, spec, Hypr.shapeRound].join("\n") : "";
                if (want === outlineSent)
                    return;
                if (on)
                    Hypr.setPlateShape(address, spec);
                else if (outlineAddress)
                    Hypr.clearPlateShape(outlineAddress);
                outlineSent = want;
                outlineAddress = on ? address : "";
            }

            // The part of a tray's outline outside the plate's side: its
            // points from the frame out and back (a chain, without the
            // closing edge along the frame, which is inside the plate), cut
            // where it crosses the side. `out(p)` is how far a point is
            // past the side; a tray half out can cross it more than once
            // (at its notch), so the parts come back in order, each from
            // the side and back to it.
            function trayRuns(chain: var, out: var): var {
                const runs = [];
                let run = null;
                for (let i = 0; i < chain.length; i++) {
                    const p = chain[i], d = out(p);
                    if (i > 0) {
                        const q = chain[i - 1], e = out(q);
                        if ((e > 0) !== (d > 0)) {
                            const t = e / (e - d);
                            const x = Qt.point(q.x + (p.x - q.x) * t, q.y + (p.y - q.y) * t);
                            if (run) {
                                run.push(x);
                                runs.push(run);
                                run = null;
                            } else {
                                run = [x];
                            }
                        }
                    }
                    if (d > 0) {
                        if (!run)
                            run = [];
                        run.push(p);
                    }
                }
                if (run)
                    runs.push(run);
                return runs;
            }

            // the plugin's spec for the plates and what stands clear of them
            function outlineSpec(): string {
                const fallback = "input";
                const px = plate.x, py = plate.y, pw = plate.width;
                const ph = Math.min(plate.height, height - plate.y);
                if (arrive.active || pw <= 0 || ph <= 0)
                    return fallback;
                const tl = plateFace.tl, tr = plateFace.tr, br = plateFace.br, bl = plateFace.bl;

                // each tray's outline in the window: the tool tray is drawn
                // mirrored (its frame on its right), the ink tray as it is
                const chain = (tray, clip, flip) => {
                    const pts = tray.geo.outline.slice(0, -1);
                    return pts.map(p => Qt.point(clip.x + tray.x + (flip ? tray.width - p.x : p.x), clip.y + tray.y + p.y));
                };
                const inkRuns = trayOut > 0 ? trayRuns(chain(inkTray, inkClip, false), p => p.x - (px + pw)) : [];
                const toolRuns = trayOut > 0 ? trayRuns(chain(toolTray, toolClip, true), p => px - p.x) : [];
                // a tray must meet the plate along its straight side, past
                // the corners' cuts (a window too short for it can hang one
                // above the plate)
                const onSide = (runs, from, to) => runs.every(r => r[0].y >= from && r[r.length - 1].y <= to && r[r.length - 1].y >= from && r[0].y <= to);
                if (!onSide(inkRuns, py + tr, py + ph - br) || !onSide(toolRuns, py + tl, py + ph - bl))
                    return fallback;

                // clockwise from the top left corner
                const pts = [];
                const add = p => pts.push(p);
                if (tl > 0) {
                    add(Qt.point(px, py + tl));
                    add(Qt.point(px + tl, py));
                } else {
                    add(Qt.point(px, py));
                }
                if (tr > 0) {
                    add(Qt.point(px + pw - tr, py));
                    add(Qt.point(px + pw, py + tr));
                } else {
                    add(Qt.point(px + pw, py));
                }
                for (const r of inkRuns)
                    r.forEach(add);
                if (br > 0) {
                    add(Qt.point(px + pw, py + ph - br));
                    add(Qt.point(px + pw - br, py + ph));
                } else {
                    add(Qt.point(px + pw, py + ph));
                }
                if (bl > 0) {
                    add(Qt.point(px + bl, py + ph));
                    add(Qt.point(px, py + ph - bl));
                } else {
                    add(Qt.point(px, py + ph));
                }
                // up the left side: the tool tray's runs the other way
                for (const r of toolRuns.slice().reverse())
                    r.slice().reverse().forEach(add);
                if (pts.length > 64)
                    return fallback;

                // the key's name, the keys card and the menu: inside the
                // plate they need nothing; clear of the polygon's bounds a
                // rectangle each (the plugin keeps a polygon's bounds clear
                // of other parts); otherwise the input region it is
                const xs = pts.map(p => p.x), ys = pts.map(p => p.y);
                const minX = Math.min(...xs), maxX = Math.max(...xs), minY = Math.min(...ys), maxY = Math.max(...ys);
                const n = v => String(Math.round(v * 100) / 100);
                const rects = [];
                for (const h of [tipHit, keysHit, menuHit]) {
                    if (h.width <= 0 || h.height <= 0)
                        continue;
                    if (h.x >= px && h.y >= py && h.x + h.width <= px + pw && h.y + h.height <= py + ph)
                        continue;
                    if (h.x <= maxX + 1 && minX - 1 <= h.x + h.width && h.y <= maxY + 1 && minY - 1 <= h.y + h.height)
                        return fallback;
                    rects.push([h.x, h.y, h.width, h.height].map(n).join(","));
                }
                return "poly:" + pts.map(p => n(p.x) + " " + n(p.y)).join(",") + (rects.length ? " | rects:" + rects.join(";") : "");
            }

            Item {
                id: toolClip

                x: plate.x + win.rim - width
                y: win.trayY
                width: toolTray.width * win.trayOut
                height: toolTray.height
                clip: true
                visible: win.trayOut > 0

                MachinedPlate {
                    id: toolTray

                    edge: "right"
                    gusset: Tokens.s(10)
                    cutStart: Tokens.s(14)
                    cutEnd: Tokens.s(8)
                    notchAt: 0.8
                    along: win.trayAlong
                    out: toolColumn.width + win.trayPad * 2 + win.rim
                    accent: Colours.accent

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                    }

                    // the ruler, then the tools in their groups: a legend
                    // over each, its keys three to a row
                    Column {
                        id: toolColumn

                        readonly property real keyWidth: Tokens.s(48)
                        readonly property real gap: Tokens.s(6)

                        x: win.trayPad
                        y: toolTray.gusset + win.trayPad
                        width: keyWidth * 3 + gap * 2
                        spacing: Tokens.s(8)

                        Key {
                            id: rulerKey

                            width: parent.width
                            icon: "straighten"
                            text: "RULER"
                            iconSize: 16
                            onClicked: root.ruler()
                            onHoveredChanged: win.hint(rulerKey, "Measure the screen", "G", -1, hovered)
                        }

                        Repeater {
                            model: root.groups

                            Column {
                                id: group

                                required property var modelData

                                spacing: Tokens.s(4)

                                // GROUP ─────
                                Item {
                                    width: toolColumn.width
                                    height: legend.implicitHeight

                                    Txt {
                                        id: legend

                                        text: group.modelData.title
                                        label: true
                                        color: Colours.engraving
                                        font.pixelSize: Tokens.font.tiny
                                    }
                                    Rectangle {
                                        anchors.left: legend.right
                                        anchors.leftMargin: Tokens.s(6)
                                        anchors.right: parent.right
                                        anchors.verticalCenter: legend.verticalCenter
                                        height: 1
                                        color: Colours.edge
                                    }
                                }
                                Grid {
                                    columns: 3
                                    spacing: toolColumn.gap

                                    Repeater {
                                        model: group.modelData.tools

                                        Key {
                                            id: toolKey

                                            required property var modelData

                                            width: toolColumn.keyWidth
                                            icon: modelData.icon
                                            latch: true
                                            lit: root.tool === modelData.name
                                            lamp: Colours.accent
                                            onClicked: root.pick(modelData.name)
                                            onHoveredChanged: win.hint(toolKey, modelData.tip, modelData.key, -1, hovered)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // what was done, taken back: at the tray's foot
                    Column {
                        id: toolActions

                        x: win.trayPad
                        y: toolTray.gusset + win.trayAlong - win.trayPad - height
                        width: toolColumn.width
                        spacing: Tokens.s(6)

                        // the zoom: out, in, the whole shot, actual size
                        Row {
                            readonly property real keyWidth: (toolColumn.width - spacing * 3) / 4

                            spacing: Tokens.s(6)

                            Key {
                                id: zoomOutKey

                                objectName: "zoomOut"
                                width: parent.keyWidth
                                icon: "zoom_out"
                                iconSize: 16
                                enabled: !!root.desk && root.desk.zoom > 1.001
                                onClicked: root.zoomBy(1 / 1.5, -1, -1)
                                onHoveredChanged: win.hint(zoomOutKey, "Zoom out", "−", -1, hovered)
                            }
                            Key {
                                id: zoomInKey

                                objectName: "zoomIn"
                                width: parent.keyWidth
                                icon: "zoom_in"
                                iconSize: 16
                                enabled: !!root.desk && root.desk.zoom < root.desk.maxZoom - 0.001
                                onClicked: root.zoomBy(1.5, -1, -1)
                                onHoveredChanged: win.hint(zoomInKey, "Zoom in", "+", -1, hovered)
                            }
                            Key {
                                id: zoomFitKey

                                objectName: "zoomFit"
                                width: parent.keyWidth
                                icon: "fit_screen"
                                iconSize: 16
                                enabled: !!root.desk && root.desk.zoom > 1.001
                                onClicked: root.zoomFit()
                                onHoveredChanged: win.hint(zoomFitKey, "The whole shot", "Ctrl+0", -1, hovered)
                            }
                            Key {
                                id: zoomActualKey

                                objectName: "zoomActual"
                                width: parent.keyWidth
                                text: "1:1"
                                fontSize: Tokens.font.tiny
                                onClicked: root.zoomActual()
                                onHoveredChanged: win.hint(zoomActualKey, "Actual size: a pixel of the shot to one of the screen", "Ctrl+1", -1, hovered)
                            }
                        }

                        Row {
                            spacing: Tokens.s(6)

                            Key {
                                id: undoKey

                                icon: "undo"
                                enabled: !!root.desk && (root.desk.canUndo || root.desk.typing)
                                onClicked: root.desk.undo()
                                onHoveredChanged: win.hint(undoKey, "Undo", "Ctrl+Z", -1, hovered)
                            }
                            Key {
                                id: redoKey

                                icon: "redo"
                                enabled: !!root.desk && root.desk.canRedo
                                onClicked: root.desk.redo()
                                onHoveredChanged: win.hint(redoKey, "Redo", "Ctrl+Y", -1, hovered)
                            }
                        }

                        Key {
                            id: clearKey

                            width: parent.width
                            text: "CLEAR"
                            enabled: root.edited
                            onClicked: root.desk.reset()
                            onHoveredChanged: win.hint(clearKey, "Every mark off", "", -1, hovered)
                        }
                    }
                }
            }

            Item {
                id: inkClip

                x: plate.x + plate.width - win.rim
                y: win.trayY
                width: inkTray.width * win.trayOut
                height: inkTray.height
                clip: true
                visible: win.trayOut > 0

                MachinedPlate {
                    id: inkTray

                    x: inkClip.width - width
                    edge: "left"
                    gusset: Tokens.s(10)
                    cutStart: Tokens.s(14)
                    cutEnd: Tokens.s(8)
                    notchAt: 0.8
                    along: win.trayAlong
                    out: inkColumn.width + win.trayPad * 2 + win.rim
                    accent: root.ink

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                    }

                    Column {
                        id: inkColumn

                        // three keys across, and the gaps between
                        readonly property real gap: Tokens.s(6)
                        readonly property real keyWidth: Tokens.s(30)

                        x: win.rim + win.trayPad
                        y: inkTray.gusset + win.trayPad
                        width: keyWidth * 3 + gap * 2
                        spacing: Tokens.s(10)

                        // the scheme's colours
                        Grid {
                            columns: 2
                            spacing: Tokens.s(6)

                            Repeater {
                                model: root.palette

                                Item {
                                    id: swatch

                                    required property var modelData
                                    required property int index
                                    readonly property bool chosen: Qt.colorEqual(root.ink, modelData)

                                    objectName: "swatch" + index
                                    width: Math.floor((inkColumn.width - inkColumn.gap) / 2)
                                    height: Tokens.s(24)

                                    CutBox {
                                        anchors.fill: parent
                                        tl: Tokens.s(5)
                                        br: Tokens.s(5)
                                        color: swatch.modelData
                                        borderColor: swatch.chosen ? Colours.bright : Colours.edgeStrong
                                        borderWidth: swatch.chosen ? 2 : 1
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.setInk(swatch.modelData);
                                            Sounds.play("tab");
                                        }
                                        onContainsMouseChanged: win.hint(swatch, "Colour", String((swatch.index + 1) % 10), 1, containsMouse)
                                    }
                                }
                            }
                        }

                        // one of your own: hue round the wheel, paler
                        // towards its middle
                        Item {
                            id: wheel

                            readonly property real r: width / 2

                            objectName: "inkWheel"
                            width: parent.width
                            height: width

                            Shape {
                                anchors.fill: parent

                                ShapePath {
                                    strokeWidth: -1
                                    fillGradient: ConicalGradient {
                                        centerX: wheel.r
                                        centerY: wheel.r
                                        angle: 0

                                        GradientStop {
                                            position: 0
                                            color: "#ff0000"
                                        }
                                        GradientStop {
                                            position: 1 / 6
                                            color: "#ffff00"
                                        }
                                        GradientStop {
                                            position: 2 / 6
                                            color: "#00ff00"
                                        }
                                        GradientStop {
                                            position: 3 / 6
                                            color: "#00ffff"
                                        }
                                        GradientStop {
                                            position: 4 / 6
                                            color: "#0000ff"
                                        }
                                        GradientStop {
                                            position: 5 / 6
                                            color: "#ff00ff"
                                        }
                                        GradientStop {
                                            position: 1
                                            color: "#ff0000"
                                        }
                                    }

                                    PathAngleArc {
                                        centerX: wheel.r
                                        centerY: wheel.r
                                        radiusX: wheel.r
                                        radiusY: wheel.r
                                        startAngle: 0
                                        sweepAngle: 360
                                    }
                                }
                                ShapePath {
                                    strokeWidth: -1
                                    fillGradient: RadialGradient {
                                        centerX: wheel.r
                                        centerY: wheel.r
                                        focalX: wheel.r
                                        focalY: wheel.r
                                        centerRadius: wheel.r
                                        focalRadius: 0

                                        GradientStop {
                                            position: 0
                                            color: "#ffffffff"
                                        }
                                        GradientStop {
                                            position: 1
                                            color: "#00ffffff"
                                        }
                                    }

                                    PathAngleArc {
                                        centerX: wheel.r
                                        centerY: wheel.r
                                        radiusX: wheel.r
                                        radiusY: wheel.r
                                        startAngle: 0
                                        sweepAngle: 360
                                    }
                                }
                            }
                            // as dark as the bar below it stands
                            Rectangle {
                                anchors.fill: parent
                                radius: wheel.r
                                color: "black"
                                opacity: 1 - root.val
                            }
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -1
                                radius: width / 2
                                color: "transparent"
                                border.width: 2
                                border.color: Colours.edgeStrong
                            }
                            // where it stands
                            Rectangle {
                                x: wheel.r + Math.cos(root.hue * 2 * Math.PI) * root.sat * wheel.r - width / 2
                                y: wheel.r - Math.sin(root.hue * 2 * Math.PI) * root.sat * wheel.r - height / 2
                                width: Tokens.s(6) * 2
                                height: width
                                radius: width / 2
                                color: root.ink
                                border.width: 2
                                border.color: "white"

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: -1
                                    radius: width / 2
                                    color: "transparent"
                                    border.width: 1
                                    border.color: "black"
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                preventStealing: true
                                cursorShape: Qt.CrossCursor

                                function turnTo(mx: real, my: real): void {
                                    const dx = mx - wheel.r, dy = wheel.r - my;
                                    const turns = Math.atan2(dy, dx) / (2 * Math.PI);
                                    root.turn((turns + 1) % 1, Math.min(1, Math.hypot(dx, dy) / wheel.r), root.val);
                                }

                                onPressed: mouse => {
                                    Sounds.play("tick");
                                    root.holdWheel(true);
                                    turnTo(mouse.x, mouse.y);
                                }
                                onPositionChanged: mouse => turnTo(mouse.x, mouse.y)
                                onReleased: root.holdWheel(false)
                                onCanceled: root.holdWheel(false)
                            }
                        }

                        // and how bright
                        Item {
                            id: valueBar

                            width: parent.width
                            height: Tokens.s(14)

                            Rectangle {
                                anchors.fill: parent
                                border.width: 1
                                border.color: Colours.edgeStrong
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal

                                    GradientStop {
                                        position: 0
                                        color: "black"
                                    }
                                    GradientStop {
                                        position: 1
                                        color: Qt.hsva(root.hue, root.sat, 1, 1)
                                    }
                                }
                            }
                            Rectangle {
                                x: Math.round(root.val * (parent.width - width))
                                y: -2
                                width: Tokens.s(5)
                                height: parent.height + 4
                                color: "white"
                                border.width: 1
                                border.color: "black"
                            }
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -Tokens.s(3)
                                preventStealing: true
                                cursorShape: Qt.SizeHorCursor

                                function setTo(mx: real): void {
                                    // from the handle's middle, past this area's margin
                                    const handle = Tokens.s(5);
                                    root.turn(root.hue, root.sat, Math.max(0, Math.min(1, (mx - Tokens.s(3) - Math.floor(handle / 2)) / (valueBar.width - handle))));
                                }

                                onPressed: mouse => {
                                    Sounds.play("tick");
                                    root.holdWheel(true);
                                    setTo(mouse.x);
                                }
                                onPositionChanged: mouse => setTo(mouse.x)
                                onReleased: root.holdWheel(false)
                                onCanceled: root.holdWheel(false)
                            }
                        }

                        // six kept: a click takes one into hand (or fills
                        // an empty place); a right click, or a held press,
                        // keeps the colour in hand there
                        Grid {
                            columns: 3
                            spacing: Tokens.s(6)

                            Repeater {
                                model: 6

                                Item {
                                    id: slot

                                    required property int index
                                    readonly property string held: root.inks[index]
                                    readonly property bool chosen: held !== "" && Qt.colorEqual(root.ink, held)

                                    width: inkColumn.keyWidth
                                    height: Tokens.s(22)

                                    CutBox {
                                        anchors.fill: parent
                                        tl: Tokens.s(5)
                                        br: Tokens.s(5)
                                        color: slot.held !== "" ? slot.held : Colours.crust
                                        borderColor: slot.chosen ? Colours.bright : Colours.edgeStrong
                                        borderWidth: slot.chosen ? 2 : 1
                                    }
                                    Icon {
                                        anchors.centerIn: parent
                                        visible: slot.held === ""
                                        text: "add"
                                        size: 14
                                        color: Colours.engraving
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: mouse => {
                                            if (mouse.wasHeld)
                                                return;
                                            if (mouse.button === Qt.RightButton || slot.held === "")
                                                root.keepInk(slot.index);
                                            else
                                                root.setInk(slot.held);
                                            Sounds.play("tab");
                                        }
                                        onPressAndHold: {
                                            root.keepInk(slot.index);
                                            Sounds.play("tab");
                                        }
                                        onContainsMouseChanged: win.hint(slot, slot.held === "" ? "Keep this colour" : "Kept colour", slot.held === "" ? "" : "Hold: replace", 1, containsMouse)
                                    }
                                }
                            }
                        }

                        // the weight: fine, medium, heavy
                        Row {
                            spacing: Tokens.s(6)

                            Repeater {
                                model: 3

                                Key {
                                    id: weightKey

                                    required property int index

                                    objectName: "weight" + (index + 1)
                                    width: inkColumn.keyWidth
                                    latch: true
                                    lit: root.weight === index + 1
                                    lamp: Colours.coolant
                                    onClicked: root.setWeight(index + 1)
                                    onHoveredChanged: win.hint(weightKey, ["Fine", "Medium", "Heavy"][index], "[ ]", 1, hovered)

                                    Rectangle {
                                        anchors.centerIn: parent
                                        anchors.verticalCenterOffset: weightKey.travel - 1
                                        width: Tokens.s(4 + weightKey.index * 4)
                                        height: width
                                        radius: width / 2
                                        color: weightKey.lit ? Colours.coolant : Colours.text
                                    }
                                }
                            }
                        }

                        Key {
                            id: fillKey

                            objectName: "fillKey"
                            width: parent.width
                            text: "FILL"
                            led: true
                            latch: true
                            lit: root.fill
                            lamp: Colours.coolant
                            onClicked: root.flipFill()
                            onHoveredChanged: win.hint(fillKey, "Shapes filled", "F", 1, hovered)
                        }
                    }
                }
            }

            Item {
                id: plate

                readonly property real pad: Tokens.s(20)
                // the shot as it stands (cropped, once it has been) at its
                // own size on this screen, but no more than most of it
                readonly property size pixels: root.touched && retouch.imageSize.width > 0 ? retouch.imageSize : shot.sourceSize
                readonly property real natW: pixels.width / win.dpr
                readonly property real natH: pixels.height / win.dpr
                readonly property real fit: natW > 0 && natH > 0 ? Math.min(1, win.screenW * 0.6 / natW, win.screenH * 0.6 / natH) : 1
                // the size it asks for, the window floating
                readonly property real askShotW: Math.max(1, Math.round(natW * fit))
                readonly property real askShotH: Math.max(1, Math.round(natH * fit))
                readonly property real askWidth: Math.max(Math.max(askShotW, Tokens.s(160)), keysWide, deskWidth) + pad * 2
                readonly property real askHeight: chrome + Math.max(askShotH, trayStage)
                // The room the window gives it, which is less than it asked
                // for when it is tiled: the shot is scaled down further to
                // fit, and the keys wrap (the trays' room either side is
                // kept, so the desk still comes out inside the window)
                readonly property real roomW: Math.max(Tokens.s(240), win.width - win.toolRoom - win.inkRoom - win.margin * 2)
                readonly property real roomH: win.height - win.margin * 2
                readonly property real shown: natW > 0 && natH > 0 ? Math.min(fit, (width - pad * 2) / natW, Math.max(Tokens.s(80), roomH - chrome) / natH) : 1
                readonly property real shotW: Math.max(1, Math.round(natW * shown))
                readonly property real shotH: Math.max(1, Math.round(natH * shown))
                // the keys in one row
                readonly property real keysWide: Tokens.s(108) * 4 + saveAsKey.width + orderKey.width + keyRow.spacing * 5
                // the least the stage is, for the trays to come out of
                readonly property real trayStage: toolTray.height + win.trayDrop + Tokens.s(14) - chrome

                // centred in the window (with room for the trays), should
                // it be bigger than it asked for (tiled)
                x: Math.round(Math.max(win.margin, (win.width - win.toolRoom - width - win.inkRoom) / 2) + win.toolRoom)
                y: Math.round(Math.max(win.margin, (win.height - height) / 2))
                // everything on it but the shot
                readonly property real chrome: header.height + keyRow.height + pad * 2 - Tokens.s(4) + Tokens.s(12) + Tokens.s(18) + 2

                // The desk's least width grows with the UI only as far as the
                // screen leaves room for a tray either side: the UI's cap
                // allows for the dashboard, which is narrower than this.
                readonly property real deskRoom: win.screenW * 0.9 - toolTray.width - inkTray.width + win.rim * 2 - pad * 2 - Tokens.s(8) * 2
                readonly property real deskWidth: Math.min(Tokens.s(880), Math.max(880, deskRoom))

                // always the desk's width: the window never resizes for it
                width: Math.min(askWidth, roomW)
                height: chrome + stage.height
                focus: true

                Keys.onPressed: event => {
                    const k = event.key;
                    const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                    const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
                    // SAVE AS is up: the keys are its name's. One that comes
                    // here all the same (the field did not take it, Ctrl+0
                    // say) does nothing to the shot behind the card; Esc
                    // puts the card away, never the preview with it.
                    if (root.asking) {
                        if (k === Qt.Key_Escape)
                            root.asking = false;
                        else
                            nameField.forceActiveFocus();
                        event.accepted = true;
                        return;
                    }
                    // a text being typed takes the keys first
                    if (root.desk && root.desk.typing && root.desk.type(k, event.text, event.modifiers)) {
                        event.accepted = true;
                        return;
                    }
                    if (ctrl) {
                        if (root.editing && root.desk && k === Qt.Key_D)
                            root.desk.duplicate();
                        else if (root.editing && root.desk && k === Qt.Key_C && shift)
                            root.desk.copyMark();
                        else if (root.editing && root.desk && k === Qt.Key_V)
                            root.pasteMark(-1, -1);
                        else if (k === Qt.Key_Z && root.desk)
                            shift ? root.desk.redo() : root.desk.undo();
                        else if (k === Qt.Key_Y && root.desk)
                            root.desk.redo();
                        else if (k === Qt.Key_C)
                            root.copy();
                        else if (k === Qt.Key_S)
                            shift ? root.saveAs() : root.save();
                        else if (root.editing && (k === Qt.Key_Plus || k === Qt.Key_Equal))
                            root.zoomBy(1.5, -1, -1);
                        else if (root.editing && k === Qt.Key_Minus)
                            root.zoomBy(1 / 1.5, -1, -1);
                        else if (root.editing && k === Qt.Key_0)
                            root.zoomFit();
                        else if (root.editing && k === Qt.Key_1)
                            root.zoomActual();
                        else
                            return;
                    } else if (k === Qt.Key_Escape) {
                        // the desk away first, then the preview
                        if (root.editing)
                            root.setEditing(false);
                        else
                            root.close();
                    } else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && root.editing && root.desk && root.desk.selected && root.desk.edit()) {
                        // a text picked up: typed on again (edit() did it)
                        event.accepted = true;
                    } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                        root.copy();
                        root.close();
                    } else if (k === Qt.Key_C) {
                        root.copy();
                    } else if (k === Qt.Key_S) {
                        shift ? root.saveAs() : root.save();
                    } else if (k === Qt.Key_W && shift) {
                        // (plain W is a tool's, F the fill's)
                        root.toOrder();
                    } else if (k === Qt.Key_E) {
                        if (shift)
                            root.handOff();
                        else
                            root.setEditing(!root.editing);
                    } else if (root.editing) {
                        const t = root.tools.find(t => t.key === event.text.toUpperCase());
                        if (t)
                            root.pick(t.name);
                        else if ((k === Qt.Key_Delete || k === Qt.Key_Backspace) && root.desk && root.desk.selected)
                            root.desk.remove();
                        else if (k === Qt.Key_F)
                            root.flipFill();
                        else if (k === Qt.Key_Plus || k === Qt.Key_Equal)
                            root.zoomBy(1.5, -1, -1);
                        else if (k === Qt.Key_Minus || k === Qt.Key_Underscore)
                            root.zoomBy(1 / 1.5, -1, -1);
                        else if (k === Qt.Key_G)
                            root.ruler();
                        else if (k === Qt.Key_BracketLeft)
                            root.setWeight(root.weight - 1);
                        else if (k === Qt.Key_BracketRight)
                            root.setWeight(root.weight + 1);
                        else if (k >= Qt.Key_0 && k <= Qt.Key_9)
                            root.setInk(root.palette[(k - Qt.Key_0 + 9) % 10]);
                        else
                            return;
                    } else {
                        return;
                    }
                    event.accepted = true;
                }

                // clicks on the plate stay on it
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                }

                // outlined like a window (Hyprland's active border is the
                // accent at 90%), but finer: one device pixel
                CutBox {
                    id: plateFace

                    anchors.fill: parent
                    tl: Tokens.s(12)
                    br: Tokens.s(12)
                    color: Colours.alpha(Colours.plate, 0.97)
                    borderColor: Colours.alpha(Colours.accent, 0.9)
                    borderWidth: 1 / win.dpr
                }

                // ---- header: what it is, how big, and where it is ------
                Item {
                    id: header

                    x: plate.pad
                    y: plate.pad - Tokens.s(4)
                    width: parent.width - plate.pad * 2
                    height: Tokens.s(40)

                    Rectangle {
                        width: Tokens.s(3)
                        height: Tokens.s(18)
                        y: 2
                        color: Colours.accent
                    }
                    Txt {
                        id: title

                        x: Tokens.s(14)
                        text: "EXPOSURE"
                        label: true
                        color: Colours.bright
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Txt {
                        anchors.right: parent.right
                        anchors.baseline: title.baseline
                        text: plate.pixels.width + " × " + plate.pixels.height + " PX"
                        color: Colours.text
                        font.pixelSize: Tokens.font.small
                    }
                    // KEYS: the pointer on it brings up a card of every
                    // key the preview takes (they were a block of small
                    // print along the plate's foot, four lines of it with
                    // the desk out)
                    Item {
                        id: keysChip

                        objectName: "keysChip"
                        readonly property bool on: keysHover.hovered

                        // at the header's right end, or at the window's
                        // edge where the window is narrower than the plate
                        // (tiled into a narrow column): never out of reach
                        x: Math.max(0, Math.min(parent.width, win.width - Tokens.s(8) - plate.x - header.x) - width)
                        y: title.height + Tokens.s(1)
                        width: keysFace.width + Tokens.s(14)
                        height: Tokens.s(18)

                        CutBox {
                            anchors.fill: parent
                            tl: Tokens.s(4)
                            br: Tokens.s(4)
                            color: keysChip.on ? Colours.alpha(Colours.accent, 0.2) : Colours.crust
                            borderColor: keysChip.on ? Colours.accent : Colours.edge
                        }
                        Row {
                            id: keysFace

                            anchors.centerIn: parent
                            spacing: Tokens.s(5)

                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "keyboard"
                                size: 12
                                color: keysChip.on ? Colours.bright : Colours.label
                            }
                            Txt {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "KEYS"
                                label: true
                                color: keysChip.on ? Colours.bright : Colours.label
                                font.pixelSize: Tokens.font.tiny
                            }
                        }
                        HoverHandler {
                            id: keysHover
                        }
                    }
                    Txt {
                        x: Tokens.s(14)
                        y: title.height + Tokens.s(4)
                        width: keysChip.x - Tokens.s(10) - x
                        elide: Text.ElideMiddle
                        text: root.orderFailed ? "COULDN'T COPY IT TO THE SHIFT LOG'S PICTURES" : root.saveFailed ? "COULDN'T SAVE TO " + root.tilde(files.directory(Config.screenshot.directory)) : root.saved ? "SAVED  " + root.tilde(root.savedPath) : "NOT SAVED · HELD IN MEMORY"
                        label: !root.saved || root.saveFailed
                        color: root.saveFailed || root.orderFailed ? Colours.error : root.saved ? Colours.coolant : Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                // ---- the shot ----------------------------------------
                // (the stage is the room it has: more than a small shot
                // needs, so the plate is tall enough for the trays to come
                // out of)
                Item {
                    id: stage

                    anchors.horizontalCenter: parent.horizontalCenter
                    y: header.y + header.height + Tokens.s(12)
                    width: Math.max(plate.shotW, Tokens.s(160))
                    // (no taller for the trays than the window has room
                    // for: the keys under it stay in view)
                    height: Math.max(plate.shotH, Math.min(plate.trayStage, plate.roomH - plate.chrome))
                }
                Item {
                    id: frame

                    anchors.centerIn: stage
                    width: plate.shotW
                    height: plate.shotH

                    Image {
                        id: shot

                        anchors.fill: parent
                        visible: !root.touched
                        source: root.path ? "file://" + root.path : ""
                        cache: false
                        smooth: true
                        mipmap: true
                    }
                    // the same shot on the retouching desk, once that has
                    // been out: it draws the marks and takes the pointer
                    Retouch {
                        id: retouch

                        anchors.fill: parent
                        visible: root.touched
                        source: root.touched ? root.path : ""
                        tool: root.editing ? root.tool : ""
                        colour: root.ink
                        weight: root.weight
                        fill: root.fill
                        density: win.dpr
                        fontFamily: Tokens.font.mono
                        smart: Config.screenshot.smartShapes
                        onShapeSnapped: Sounds.play("tick")
                        // the picker: the colour into hand, then back to
                        // the tool it was taken up from
                        onPicked: colour => root.setInk(colour)
                        onPickEnded: root.tool = root.lastTool

                        // where the pointer is on it, for the zoom keys
                        readonly property bool pointerIn: deskHover.hovered
                        readonly property point pointerAt: deskHover.point.position

                        HoverHandler {
                            id: deskHover
                        }
                        // The wheel: Ctrl zooms about the pointer, else a
                        // shot zoomed in is panned (Shift: across). Two
                        // fingers on a touchpad (a scroll with a phase to
                        // it; a wheel's notch has none) say how far they
                        // went, in pixels, and the shot goes as far: their
                        // angle is twelve times that, and by it the shot
                        // ran away from under them. A wheel's notch is 60.
                        // `across` is the sideways turn, which pans and
                        // never zooms.
                        function wheeled(event: var, across: bool): void {
                            const fingers = event.phase !== Qt.NoScrollPhase;
                            const dx = fingers ? event.pixelDelta.x : event.angleDelta.x / 2;
                            const dy = fingers ? event.pixelDelta.y : event.angleDelta.y / 2;
                            if (event.modifiers & Qt.ControlModifier) {
                                if (!across)
                                    root.zoomBy(Math.pow(1.25, dy / 60), event.x, event.y);
                            } else if (across) {
                                retouch.panBy(dx, 0);
                            } else if (event.modifiers & Qt.ShiftModifier) {
                                retouch.panBy(dy, 0);
                            } else {
                                retouch.panBy(0, dy);
                            }
                        }

                        // (a WheelHandler takes one way of turning only, so
                        // one each; any device: a touchpad, and a virtual
                        // pointer's wheel too)
                        WheelHandler {
                            enabled: root.editing
                            acceptedDevices: PointerDevice.AllDevices
                            onWheel: event => retouch.wheeled(event, false)
                        }
                        WheelHandler {
                            enabled: root.editing
                            orientation: Qt.Horizontal
                            acceptedDevices: PointerDevice.AllDevices
                            onWheel: event => retouch.wheeled(event, true)
                        }
                        // a right click: the mark under it picked up (with
                        // the select tool), and the mark menu at the pointer
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            enabled: root.editing
                            onTapped: point => {
                                const p = point.position;
                                if (retouch.pickUp(p.x, p.y) && root.tool !== "select") {
                                    root.pick("select");
                                    retouch.pickUp(p.x, p.y);
                                }
                                markMenu.atX = p.x;
                                markMenu.atY = p.y;
                                markMenu.holding = retouch.canPaste();
                                markMenu.straight = retouch.canStraighten();
                                markMenu.popup(retouch, p.x, p.y);
                            }
                        }
                        // the middle button drags the shot about, whatever
                        // the tool
                        DragHandler {
                            id: panDrag

                            property point last

                            target: null
                            enabled: root.editing
                            acceptedButtons: Qt.MiddleButton
                            onActiveChanged: last = Qt.point(0, 0)
                            onTranslationChanged: {
                                retouch.panBy(translation.x - last.x, translation.y - last.y);
                                last = Qt.point(translation.x, translation.y);
                            }
                        }

                        Component.onCompleted: root.desk = retouch
                        // (only if it is still this one: when a new shot
                        // takes an open preview's place, the old window
                        // goes after the new one has come, and would leave
                        // the new desk unknown: no typing, no undo)
                        Component.onDestruction: {
                            if (root.desk === retouch)
                                root.desk = null;
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -1
                        color: "transparent"
                        border.width: 1
                        border.color: Colours.edge
                    }
                    // the zoom, while there is one: a reading at the
                    // shot's top right corner, like a scope's
                    Item {
                        objectName: "zoomReading"
                        visible: root.touched && retouch.zoom > 1.001
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Tokens.s(8)
                        width: zoomText.implicitWidth + Tokens.s(16)
                        height: Tokens.s(20)

                        CutBox {
                            anchors.fill: parent
                            tl: Tokens.s(5)
                            br: Tokens.s(5)
                            color: Colours.alpha(Colours.crust, 0.88)
                            borderColor: Colours.accent
                        }
                        Txt {
                            id: zoomText

                            anchors.centerIn: parent
                            text: "MAG " + Math.round(retouch.zoom / Math.max(0.01, retouch.actualZoom) * 100) + "%"
                            label: true
                            color: Colours.bright
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    Repeater {
                        model: 4

                        Item {
                            id: corner

                            required property int index
                            readonly property bool atRight: index % 2 === 1
                            readonly property bool atBottom: index >= 2

                            x: atRight ? frame.width - Tokens.s(12) + Tokens.s(3) : -Tokens.s(3)
                            y: atBottom ? frame.height - Tokens.s(12) + Tokens.s(3) : -Tokens.s(3)
                            width: Tokens.s(12)
                            height: Tokens.s(12)

                            Rectangle {
                                y: corner.atBottom ? parent.height - height : 0
                                width: parent.width
                                height: 2
                                color: Colours.accent
                            }
                            Rectangle {
                                x: corner.atRight ? parent.width - width : 0
                                width: 2
                                height: parent.height
                                color: Colours.accent
                            }
                        }
                    }
                }

                // ---- the keys ----------------------------------------
                // (in rows, centred, where the plate is too narrow for
                // one: tiled into a narrow column)
                Flow {
                    id: keyRow

                    objectName: "keyRow"
                    x: Math.round((parent.width - width) / 2)
                    y: stage.y + stage.height + Tokens.s(18)
                    width: Math.min(plate.keysWide, plate.width - plate.pad * 2)
                    spacing: Tokens.s(10)

                    Key {
                        width: Tokens.s(108)
                        text: root.copied ? "COPIED" : "COPY"
                        led: true
                        lit: root.copied
                        lamp: Colours.coolant
                        onClicked: root.copy()
                    }
                    Key {
                        width: Tokens.s(108)
                        text: root.saved ? "SAVED" : "SAVE"
                        led: true
                        lit: root.saved
                        lamp: Colours.coolant
                        enabled: !root.saved
                        onClicked: root.save()
                    }
                    Key {
                        id: saveAsKey

                        objectName: "saveAsKey"
                        width: Math.max(Tokens.s(108), implicitWidth)
                        text: "SAVE AS"
                        led: true
                        latch: true
                        lit: root.asking
                        onClicked: root.asking ? root.asking = false : root.saveAs()
                    }
                    Key {
                        width: Tokens.s(108)
                        text: "EDIT"
                        led: true
                        latch: true
                        lit: root.editing
                        onClicked: root.setEditing(!root.editing)
                    }
                    // onto a work order: the shift log takes it from here
                    Key {
                        id: orderKey

                        width: Math.max(Tokens.s(124), implicitWidth)
                        text: "WORK ORDER"
                        led: true
                        lit: root.orderFailed || root.orderedRevision === root.revision
                        lamp: root.orderFailed ? Colours.error : Colours.coolant
                        onClicked: root.toOrder()
                    }
                    Key {
                        width: Tokens.s(108)
                        text: "CLOSE"
                        led: true
                        onClicked: root.close()
                    }
                }

                // ---- SAVE AS: where, and under what name ----------------
                // A card over the shot: the folder on show and the
                // folders in it to go into (.. up), the name, SAVE HERE.
                // Enter saves, Esc puts the card away (the preview stays).
                // The shot is out of reach meanwhile, and dimmed to say so:
                // a drag beside the card would draw on it, and a right
                // click bring up the mark menu, which takes the keys.
                MouseArea {
                    objectName: "saveAsScrim"
                    visible: root.asking
                    x: frame.x
                    y: frame.y
                    width: frame.width
                    height: frame.height
                    acceptedButtons: Qt.AllButtons
                    // (and the pointer no tool's cross over it)
                    hoverEnabled: true
                    onWheel: wheel => wheel.accepted = true

                    Rectangle {
                        anchors.fill: parent
                        color: Colours.alpha(Colours.crust, 0.6)
                    }
                }
                Item {
                    id: askCard

                    objectName: "saveAsCard"
                    visible: root.asking
                    x: Math.round((plate.width - width) / 2)
                    y: Math.round(stage.y)
                    width: Math.min(plate.width - plate.pad * 2, Tokens.s(560))
                    height: Math.max(Tokens.s(260), Math.min(stage.height, Tokens.s(440)))
                    onVisibleChanged: {
                        if (visible) {
                            nameField.text = root.askName;
                            nameField.select(0, nameField.text.replace(/\.png$/, "").length);
                            nameField.forceActiveFocus();
                        } else {
                            plate.forceActiveFocus();
                        }
                    }

                    // clicks on the card stay on it, off the shot
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                    }
                    CutBox {
                        anchors.fill: parent
                        tl: Tokens.s(10)
                        br: Tokens.s(10)
                        color: Colours.alpha(Colours.crust, 0.97)
                        borderColor: Colours.accent
                    }
                    // a scan line down its left edge, lit
                    Rectangle {
                        x: Tokens.s(10)
                        y: Tokens.s(14)
                        width: Tokens.s(3)
                        height: Tokens.s(18)
                        color: Colours.accent
                    }
                    Txt {
                        id: askTitle

                        x: Tokens.s(22)
                        y: Tokens.s(14)
                        text: "SAVE AS"
                        label: true
                        color: Colours.bright
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Txt {
                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.s(16)
                        anchors.left: askTitle.right
                        anchors.leftMargin: Tokens.s(14)
                        anchors.baseline: askTitle.baseline
                        horizontalAlignment: Text.AlignRight
                        // a long path cut from the left keeps its end
                        elide: Text.ElideLeft
                        text: root.tilde(root.askDir)
                        color: Colours.coolant
                        font.pixelSize: Tokens.font.small
                    }

                    ListView {
                        id: askList

                        objectName: "saveAsFolders"
                        x: Tokens.s(14)
                        y: askTitle.y + askTitle.height + Tokens.s(10)
                        width: parent.width - Tokens.s(28)
                        height: nameBox.y - y - Tokens.s(10)
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: (root.askDir === "/" ? [] : [".."]).concat(root.askFolders)

                        delegate: ListRow {
                            required property string modelData

                            objectName: "folder:" + modelData
                            width: askList.width
                            icon: modelData === ".." ? "arrow_upward" : "folder"
                            text: modelData
                            accent: Colours.accent
                            onClicked: root.browse(modelData === ".." ? (root.askDir.replace(/\/[^\/]*$/, "") || "/") : (root.askDir === "/" ? "" : root.askDir) + "/" + modelData)
                        }

                        Coast {
                            target: askList
                        }
                    }

                    // the name: typed, Enter saves
                    Item {
                        id: nameBox

                        x: Tokens.s(14)
                        y: askKeys.y - height - Tokens.s(8)
                        width: parent.width - Tokens.s(28)
                        height: Tokens.s(34)

                        CutBox {
                            anchors.fill: parent
                            tl: Tokens.s(5)
                            br: Tokens.s(5)
                            color: Colours.plate
                            borderColor: nameField.activeFocus ? Colours.accent : Colours.edge
                        }
                        Txt {
                            id: nameLabel

                            x: Tokens.s(10)
                            anchors.verticalCenter: parent.verticalCenter
                            text: "NAME"
                            label: true
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                        TextInput {
                            id: nameField

                            objectName: "saveAsName"

                            Keys.forwardTo: [nameFieldVim]

                            VimField {
                                id: nameFieldVim
                            }

                            anchors.left: nameLabel.right
                            anchors.leftMargin: Tokens.s(10)
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.s(10)
                            anchors.verticalCenter: parent.verticalCenter
                            color: Colours.bright
                            selectionColor: Colours.alpha(Colours.accent, 0.4)
                            selectedTextColor: Colours.bright
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.body
                            clip: true
                            selectByMouse: true
                            onTextEdited: root.askSaid = ""
                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    root.saveTo(text);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Escape) {
                                    root.asking = false;
                                    event.accepted = true;
                                }
                            }
                        }
                    }

                    Row {
                        id: askKeys

                        x: Tokens.s(14)
                        y: parent.height - height - Tokens.s(14)
                        spacing: Tokens.s(10)

                        Key {
                            objectName: "saveHere"
                            width: Math.max(Tokens.s(124), implicitWidth)
                            text: "SAVE HERE"
                            led: true
                            lamp: Colours.coolant
                            onClicked: root.saveTo(nameField.text)
                        }
                        Key {
                            width: Math.max(Tokens.s(108), implicitWidth)
                            text: "CANCEL"
                            onClicked: root.asking = false
                        }
                    }
                    Txt {
                        anchors.left: askKeys.right
                        anchors.leftMargin: Tokens.s(12)
                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.s(14)
                        anchors.verticalCenter: askKeys.verticalCenter
                        elide: Text.ElideRight
                        text: root.askSaid
                        label: true
                        color: Colours.error
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                // it arrives the way the bar's drawers do
                GlitchHit {
                    id: arrive

                    tone: Colours.accent
                }

                Component.onCompleted: arrive.hit()
            }

            // the name of the key under the pointer: beside its tray,
            // where it covers no other key, or just below the key where
            // the screen has no room for that
            Item {
                id: tip

                readonly property real beside: win.tipSide < 0 ? toolClip.x - width - Tokens.s(6) : inkClip.x + inkClip.width + Tokens.s(6)
                readonly property bool fits: win.tipSide !== 0 && beside >= Tokens.s(8) && beside + width <= win.width - Tokens.s(8)

                visible: win.tipShown && win.tipItem !== null && root.editing
                x: Math.round(fits ? beside : Math.max(Tokens.s(8), Math.min(win.width - width - Tokens.s(8), win.tipX - width / 2)))
                y: Math.round(fits ? win.tipMidY - height / 2 : win.tipY)
                width: tipRow.width + Tokens.s(20)
                height: Tokens.s(26)

                CutBox {
                    anchors.fill: parent
                    tl: Tokens.s(5)
                    br: Tokens.s(5)
                    color: Colours.crust
                    borderColor: Colours.edgeStrong
                }
                Row {
                    id: tipRow

                    anchors.centerIn: parent
                    spacing: Tokens.s(8)

                    Txt {
                        text: win.tipText
                        label: true
                        color: Colours.bright
                        font.pixelSize: Tokens.font.tiny
                    }
                    Txt {
                        visible: win.tipKey !== ""
                        text: win.tipKey
                        label: true
                        color: Colours.accent
                        font.pixelSize: Tokens.font.tiny
                        font.weight: Font.Bold
                    }
                }
            }

            // The mark menu, on a right click on the desk: what can be done
            // with the mark picked up, and PASTE (at the click) with one
            // held. Its rows say their keys.
            SetMenu {
                id: markMenu

                objectName: "markMenu"
                // where it was opened, on the desk
                property real atX: 0
                property real atY: 0
                // read as it opens (the desk's are calls, not properties)
                property bool holding: false
                property bool straight: false
                readonly property bool marked: !!root.desk && root.desk.selected

                rowHeight: Tokens.t(30)
                glyphs: true
                implicitWidth: Tokens.t(260)
                modal: false
                focus: true
                closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside
                onClosed: plate.forceActiveFocus()

                MarkAct {
                    text: "Duplicate"
                    keys: "Ctrl+D"
                    glyph: "library_add"
                    enabled: markMenu.marked
                    onTriggered: root.desk.duplicate()
                }
                MarkAct {
                    text: "Copy"
                    keys: "Ctrl+Shift+C"
                    glyph: "content_copy"
                    enabled: markMenu.marked
                    onTriggered: root.desk.copyMark()
                }
                MarkAct {
                    text: "Paste"
                    keys: "Ctrl+V"
                    glyph: "content_paste"
                    enabled: markMenu.holding
                    onTriggered: root.pasteMark(markMenu.atX, markMenu.atY)
                }
                MarkAct {
                    text: "Straighten"
                    glyph: "auto_fix_high"
                    enabled: markMenu.straight
                    onTriggered: root.desk.straighten()
                }
                SetMenuSeparator {}
                MarkAct {
                    text: "Delete"
                    keys: "Del"
                    glyph: "delete"
                    tone: Colours.hazard
                    enabled: markMenu.marked
                    onTriggered: root.desk.remove()
                }
            }

            // Every key, on a card under the KEYS chip while the pointer
            // is on it: a key in the accent, what it does beside it, in
            // columns (three with the desk out). Over the shot, and over
            // the plate's foot if the shot is a small one: it has a twin
            // in the shape.
            Item {
                id: keysCard

                objectName: "keysCard"
                readonly property point at: {
                    // (mapToItem follows nothing: read where the chip and
                    // all it stands in are, so this is made again when
                    // any of them moves)
                    for (let i = keysChip; i && i !== keysCard.parent; i = i.parent) {
                        i.x;
                        i.y;
                    }
                    return keysChip.mapToItem(keysCard.parent, keysChip.width, keysChip.height);
                }

                visible: keysChip.on && root.showing
                x: Math.round(Math.max(Tokens.s(8), Math.min(win.width - width - Tokens.s(8), at.x - width)))
                y: Math.round(at.y + Tokens.s(6))
                width: keysGrid.width + Tokens.s(14) * 2
                height: keysGrid.height + Tokens.s(10) * 2

                CutBox {
                    anchors.fill: parent
                    tl: Tokens.s(6)
                    br: Tokens.s(6)
                    color: Colours.crust
                    borderColor: Colours.alpha(Colours.accent, 0.9)
                }
                Grid {
                    id: keysGrid

                    objectName: "keysGrid"
                    anchors.centerIn: parent
                    flow: Grid.TopToBottom
                    columns: root.editing ? 3 : 1
                    rows: Math.ceil(root.keyList.length / columns)
                    columnSpacing: Tokens.s(22)
                    rowSpacing: Tokens.s(5)

                    Repeater {
                        model: root.keyList

                        Row {
                            id: keyLine

                            required property var modelData

                            spacing: Tokens.s(8)

                            Txt {
                                width: Tokens.s(46)
                                horizontalAlignment: Text.AlignRight
                                text: keyLine.modelData.key
                                label: true
                                color: Colours.accent
                                font.pixelSize: Tokens.font.tiny
                                font.weight: Font.Bold
                            }
                            Txt {
                                text: keyLine.modelData.does
                                label: true
                                color: Colours.bright
                                font.pixelSize: Tokens.font.tiny
                            }
                        }
                    }
                }
            }
        }
    }

    // a row of the mark menu: the key it says and its icon (no shortcut,
    // which would be live while the menu is: the plate takes the keys)
    component MarkAct: T.Action {
        property string keys: ""
        property string glyph: ""
        property var tone: undefined
    }

    // Twins of the plates for the shape: a Region follows only
    // its item's own place and size (not `visible`, not a parent's
    // move), and takes whole pixels by cutting the start and
    // rounding the size, so these stand at whole pixels already,
    // a pixel round each plate (for the soft edge of its hairline)
    // and nothing when it is away. The plate's twin stops at the
    // window's foot (the plate can outgrow a window that cannot
    // resize while shown) and widens while it arrives, for the
    // glitch's offset bands.
    component Twin: Item {
        property Item of
        property bool shown: of?.visible ?? false
        property real spread: 0
        property real foot: Infinity

        x: of ? Math.floor(of.x - spread) - 1 : 0
        y: of ? Math.floor(of.y) - 1 : 0
        width: shown ? Math.ceil(of.x + of.width + spread) + 1 - x : 0
        height: shown ? Math.max(0, Math.ceil(Math.min(of.y + of.height, foot)) + 1 - y) : 0
    }
}
