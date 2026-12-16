pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Criticality
import qs.config
import qs.services
import qs.components

// The darkroom: a shot just taken, held up on a plate before anything is
// done with it. Nothing is on disk yet (unless screenshot.autoSave is on);
// the shot sits in the runtime directory, in memory, until it's saved here
// or the preview closes.
//   C copy   S save   E edit   Enter copy and close
//   Esc, or a click outside: close
//
// E brings out the retouching desk: a tray of tools slides out of the
// plate's left side and one of colours and weights out of its right, the
// way the terminal's does from under the dashboard, and the shot can be
// drawn on (Retouch, in the plugin). Copy and save then take the shot with
// its marks. Shift+E hands it to screenshot.editor instead, if one is set
// (none is by default).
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
    property string tool: "pen"
    property int colourIndex: 0
    property int weight: 2
    property bool fill: false

    readonly property var tools: [
        { name: "pen", icon: "draw", key: "P" },
        { name: "line", icon: "horizontal_rule", key: "L" },
        { name: "arrow", icon: "north_east", key: "A" },
        { name: "rect", icon: "crop_square", key: "R" },
        { name: "ellipse", icon: "circle", key: "O" },
        { name: "text", icon: "title", key: "T" },
        { name: "marker", label: "number", icon: "counter_1", key: "N" },
        { name: "highlight", icon: "format_ink_highlighter", key: "H" },
        { name: "blur", icon: "blur_on", key: "B" },
        { name: "crop", icon: "crop", key: "X" },
        { name: "select", icon: "arrow_selector_tool", key: "V" }
    ]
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
        saveFailed = copied = handedOff = editing = touched = false;
        root.screen = screen ?? Quickshell.screens[0] ?? null;
        showing = true;
    }

    function close(): void {
        if (!showing)
            return;
        showing = false;
        editing = false;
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

    function setEditing(on: bool): void {
        if (on === editing)
            return;
        if (on)
            touched = true;
        editing = on;
        Sounds.move(on ? "tray-out" : "tray-in");
    }

    function pick(name: string): void {
        tool = name;
        Sounds.play("tab");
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

    function tilde(p: string): string {
        const home = Quickshell.env("HOME");
        return home && p.startsWith(home + "/") ? "~" + p.slice(home.length) : p;
    }

    // file handling only (keep, discard); this one never grabs
    Snapshot {
        id: files
    }

    Timer {
        id: copiedLamp

        interval: 1400
        onTriggered: root.copied = false
    }

    LazyLoader {
        active: root.showing

        PanelWindow {
            id: win

            screen: root.screen
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            anchors {
                left: true
                right: true
                top: true
                bottom: true
            }

            WlrLayershell.namespace: "criticality-preview"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            readonly property real dpr: screen?.devicePixelRatio || 1

            // the room round it dims; a click there puts it away
            Rectangle {
                anchors.fill: parent
                color: Colours.alpha(Colours.shadow, 0.55)
            }
            // (not with marks on the shot: they would go with it)
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: if (!root.editing && !root.edited)
                    root.close()
            }

            // ---- the retouching desk's trays ------------------------
            // Each is a plate of its own that slides out from under the
            // main one's side, far end first, and is clipped where it
            // meets it (they overlap by the rim).
            property real trayOut: root.editing ? 1 : 0
            readonly property real rim: 8

            Behavior on trayOut {
                Anim {
                    duration: Tokens.anim.normal
                }
            }

            Item {
                id: toolClip

                x: plate.x + win.rim - width
                y: plate.y + 34
                width: toolTray.width * win.trayOut
                height: toolTray.height
                clip: true
                visible: win.trayOut > 0

                MachinedPlate {
                    id: toolTray

                    edge: "right"
                    gusset: 10
                    cutStart: 14
                    cutEnd: 8
                    notchAt: 0.8
                    along: toolGrid.height + 28
                    out: toolGrid.width + 28 + win.rim
                    accent: Colours.accent

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                    }

                    Grid {
                        id: toolGrid

                        x: 14
                        y: toolTray.gusset + 14
                        columns: 2
                        spacing: 6

                        Repeater {
                            model: root.tools

                            Key {
                                required property var modelData

                                icon: modelData.icon
                                latch: true
                                lit: root.tool === modelData.name
                                lamp: Colours.accent
                                onClicked: root.pick(modelData.name)
                            }
                        }
                    }
                }
            }

            Item {
                id: inkClip

                x: plate.x + plate.width - win.rim
                y: plate.y + 34
                width: inkTray.width * win.trayOut
                height: inkTray.height
                clip: true
                visible: win.trayOut > 0

                MachinedPlate {
                    id: inkTray

                    x: inkClip.width - width
                    edge: "left"
                    gusset: 10
                    cutStart: 14
                    cutEnd: 8
                    notchAt: 0.8
                    along: inkColumn.height + 28
                    out: inkColumn.width + 28 + win.rim
                    accent: root.palette[root.colourIndex]

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                    }

                    Column {
                        id: inkColumn

                        x: win.rim + 14
                        y: inkTray.gusset + 14
                        width: 102
                        spacing: 10

                        // the colours
                        Grid {
                            columns: 2
                            spacing: 6

                            Repeater {
                                model: root.palette

                                Item {
                                    id: swatch

                                    required property var modelData
                                    required property int index
                                    readonly property bool chosen: root.colourIndex === index

                                    width: 48
                                    height: 24

                                    CutBox {
                                        anchors.fill: parent
                                        tl: 5
                                        br: 5
                                        color: swatch.modelData
                                        borderColor: swatch.chosen ? Colours.bright : Colours.edgeStrong
                                        borderWidth: swatch.chosen ? 2 : 1
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.colourIndex = swatch.index;
                                            Sounds.play("tab");
                                        }
                                    }
                                }
                            }
                        }

                        // the weight: fine, medium, heavy
                        Row {
                            spacing: 6

                            Repeater {
                                model: 3

                                Key {
                                    id: weightKey

                                    required property int index

                                    width: 30
                                    latch: true
                                    lit: root.weight === index + 1
                                    lamp: Colours.coolant
                                    onClicked: root.weight = index + 1

                                    Rectangle {
                                        anchors.centerIn: parent
                                        anchors.verticalCenterOffset: weightKey.travel - 1
                                        width: 4 + weightKey.index * 4
                                        height: width
                                        radius: width / 2
                                        color: weightKey.lit ? Colours.coolant : Colours.text
                                    }
                                }
                            }
                        }

                        Key {
                            width: parent.width
                            text: "FILL"
                            led: true
                            latch: true
                            lit: root.fill
                            lamp: Colours.coolant
                            onClicked: root.fill = !root.fill
                        }

                        Row {
                            spacing: 6

                            Key {
                                icon: "undo"
                                enabled: !!root.desk && (root.desk.canUndo || root.desk.typing)
                                onClicked: root.desk.undo()
                            }
                            Key {
                                icon: "redo"
                                enabled: !!root.desk && root.desk.canRedo
                                onClicked: root.desk.redo()
                            }
                        }

                        Key {
                            width: parent.width
                            text: "CLEAR"
                            enabled: root.edited
                            onClicked: root.desk.reset()
                        }
                    }
                }
            }

            Item {
                id: plate

                readonly property real pad: 20
                // the shot as it stands (cropped, once it has been) at its
                // own size on this screen, but no more than most of it
                readonly property size pixels: root.touched && retouch.imageSize.width > 0 ? retouch.imageSize : shot.sourceSize
                readonly property real natW: pixels.width / win.dpr
                readonly property real natH: pixels.height / win.dpr
                readonly property real fit: natW > 0 && natH > 0 ? Math.min(1, win.width * 0.66 / natW, win.height * 0.6 / natH) : 1
                readonly property real shotW: Math.max(1, Math.round(natW * fit))
                readonly property real shotH: Math.max(1, Math.round(natH * fit))

                anchors.centerIn: parent
                width: Math.max(stage.width, keyRow.implicitWidth, root.editing ? 880 : 460) + pad * 2
                height: header.height + stage.height + keyRow.height + hints.height + pad * 2 + 40
                focus: true

                Keys.onPressed: event => {
                    const k = event.key;
                    const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                    const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
                    // a text being typed takes the keys first
                    if (root.desk && root.desk.typing && root.desk.type(k, event.text, event.modifiers)) {
                        event.accepted = true;
                        return;
                    }
                    if (ctrl) {
                        if (k === Qt.Key_Z && root.desk)
                            shift ? root.desk.redo() : root.desk.undo();
                        else if (k === Qt.Key_Y && root.desk)
                            root.desk.redo();
                        else if (k === Qt.Key_C)
                            root.copy();
                        else if (k === Qt.Key_S)
                            root.save();
                        else
                            return;
                    } else if (k === Qt.Key_Escape) {
                        // the desk away first, then the preview
                        if (root.editing)
                            root.setEditing(false);
                        else
                            root.close();
                    } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                        root.copy();
                        root.close();
                    } else if (k === Qt.Key_C) {
                        root.copy();
                    } else if (k === Qt.Key_S) {
                        root.save();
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
                            root.fill = !root.fill;
                        else if (k === Qt.Key_BracketLeft)
                            root.weight = Math.max(1, root.weight - 1);
                        else if (k === Qt.Key_BracketRight)
                            root.weight = Math.min(3, root.weight + 1);
                        else if (k >= Qt.Key_0 && k <= Qt.Key_9)
                            root.colourIndex = (k - Qt.Key_0 + 9) % 10;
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
                    anchors.fill: parent
                    tl: 12
                    br: 12
                    color: Colours.alpha(Colours.plate, 0.97)
                    borderColor: Colours.alpha(Colours.accent, 0.9)
                    borderWidth: 1 / win.dpr
                }

                // ---- header: what it is, how big, and where it is ------
                Item {
                    id: header

                    x: plate.pad
                    y: plate.pad - 4
                    width: parent.width - plate.pad * 2
                    height: 40

                    Rectangle {
                        width: 3
                        height: 18
                        y: 2
                        color: Colours.accent
                    }
                    Txt {
                        id: title

                        x: 14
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
                    Txt {
                        x: 14
                        y: title.height + 4
                        width: parent.width - 14
                        elide: Text.ElideMiddle
                        text: root.saveFailed ? "COULDN'T SAVE TO " + root.tilde(files.directory(Config.screenshot.directory)) : root.saved ? "SAVED  " + root.tilde(root.savedPath) : "NOT SAVED · HELD IN MEMORY"
                        label: !root.saved || root.saveFailed
                        color: root.saveFailed ? Colours.error : root.saved ? Colours.coolant : Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                // ---- the shot ----------------------------------------
                // (the stage is the room it has: more than a small shot
                // needs, so the trays have a plate to come out of)
                Item {
                    id: stage

                    anchors.horizontalCenter: parent.horizontalCenter
                    y: header.y + header.height + 12
                    width: Math.max(plate.shotW, 160)
                    height: Math.max(plate.shotH, root.editing ? 340 : 90)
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
                        colour: root.palette[root.colourIndex]
                        weight: root.weight
                        fill: root.fill
                        density: win.dpr
                        fontFamily: Tokens.font.mono

                        Component.onCompleted: root.desk = retouch
                        Component.onDestruction: root.desk = null
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -1
                        color: "transparent"
                        border.width: 1
                        border.color: Colours.edge
                    }
                    Repeater {
                        model: 4

                        Item {
                            id: corner

                            required property int index
                            readonly property bool atRight: index % 2 === 1
                            readonly property bool atBottom: index >= 2

                            x: atRight ? frame.width - 12 + 3 : -3
                            y: atBottom ? frame.height - 12 + 3 : -3
                            width: 12
                            height: 12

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
                Row {
                    id: keyRow

                    anchors.horizontalCenter: parent.horizontalCenter
                    y: stage.y + stage.height + 18
                    height: 40
                    spacing: 10

                    Key {
                        width: 108
                        text: root.copied ? "COPIED" : "COPY"
                        led: true
                        lit: root.copied
                        lamp: Colours.coolant
                        onClicked: root.copy()
                    }
                    Key {
                        width: 108
                        text: root.saved ? "SAVED" : "SAVE"
                        led: true
                        lit: root.saved
                        lamp: Colours.coolant
                        enabled: !root.saved
                        onClicked: root.save()
                    }
                    Key {
                        width: 108
                        text: "EDIT"
                        led: true
                        latch: true
                        lit: root.editing
                        onClicked: root.setEditing(!root.editing)
                    }
                    Key {
                        width: 108
                        text: "CLOSE"
                        led: true
                        onClicked: root.close()
                    }
                }

                Txt {
                    id: hints

                    anchors.horizontalCenter: parent.horizontalCenter
                    y: keyRow.y + keyRow.height + 12
                    width: plate.width - plate.pad * 2
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    lineHeight: 1.35
                    text: root.editing ? root.tools.slice(0, 6).map(t => t.key + " " + (t.label ?? t.name)).join(" · ") + "\n" + root.tools.slice(6).map(t => t.key + " " + (t.label ?? t.name)).join(" · ") + " (DEL REMOVES)\nF FILL · [ ] WEIGHT · 1–0 COLOUR · SHIFT STRAIGHT / SQUARE · CTRL+Z UNDO · E DONE" : "C COPY · S SAVE · E EDIT" + (root.canHandOff ? " · ⇧E " + root.editorName : "") + " · ↵ COPY AND CLOSE · ESC CLOSE"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }

                // it arrives the way the bar's drawers do
                GlitchHit {
                    id: arrive

                    tone: Colours.accent
                }

                Component.onCompleted: arrive.hit()
            }
        }
    }
}
