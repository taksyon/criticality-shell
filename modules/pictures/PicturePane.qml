// modules/pictures/PicturePane.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// RADIOGRAPHY: a picture on a viewing glass (services/PictureViewer).
//   - It fits the window to begin with (never larger than its own pixels,
//     but for an SVG). The wheel and a pinch zoom it about the pointer, a
//     press and a drag move it, with no mode to turn on; two fingers on
//     the touchpad move it too. + and - zoom, 0 fits it again, 1 shows it
//     pixel for pixel, a double click goes between those two, B puts a
//     light ground under one that is see-through.
//   - Left and Right (or Page Up and Page Down) go to the picture before
//     and after it in its folder, Home and End to the first and last.
//     Ctrl+O asks the file picker for another.
//   - A still one is decoded off the GUI thread. A picture larger than
//     the screen is decoded at no more than the screen's long side until
//     it is zoomed past what that shows, and only then whole. A GIF or an
//     animated WebP plays, while the window is seen.
//   - It is read again when the file changes.
//   crit-shell ipc call pictures toggle | open <path> | next | previous | close
Item {
    id: pane

    Component.onCompleted: {
        PictureViewer.pane = pane;
        take();
    }
    Component.onDestruction: {
        if (PictureViewer.pane === pane)
            PictureViewer.pane = null;
    }

    readonly property real margin: Tokens.t(14)

    // ---- the file --------------------------------------------------------------
    // What the viewer knows of the picture, taken all at once when its
    // answer is in (take(), below), never a fact at a time as the viewer
    // sets them: the new picture's facts against the old one's address
    // would have the old one decoded again, and on the GUI thread if the
    // new one plays.
    // the picture drawn: the one its head has been read of
    property string path: ""
    property bool gone: false
    // its size by its head (0: the head did not say)
    property size head: Qt.size(0, 0)
    // it plays (a GIF's head unread, it is taken for one that does)
    property bool moving: false
    readonly property bool missing: path !== "" && gone
    // drawn from lines, so sharp at any size
    readonly property bool vector: /\.svgz?$/i.test(path)
    // the head said how large it is
    readonly property bool headed: head.width > 0 && head.height > 0
    // its size in its own pixels, once it is on the glass (0 until then),
    // and for an SVG the size it is drawn at now (0: its own)
    property size natural: Qt.size(0, 0)
    property size drawn: Qt.size(0, 0)
    readonly property bool there: natural.width > 0 && natural.height > 0
    readonly property Item picture: holder.item
    readonly property bool failed: missing || (picture?.status ?? Image.Null) === Image.Error
    readonly property bool reading: path !== "" && !failed && (picture?.status ?? Image.Null) === Image.Loading

    // ---- how much of it is decoded ---------------------------------------------
    // The most px of its long side asked of the decoder while it is no
    // larger than that on the glass: the screen's long side. Decoded whole
    // (`whole`) once it is zoomed past what that holds, and for good: it
    // is not decoded again for a zoom back out. One too large to decode
    // whole (Qt refuses it) stays as it was, soft.
    readonly property real dpr: pane.QsWindow.window?.devicePixelRatio ?? 1
    readonly property int bound: {
        const s = pane.QsWindow.window?.screen;
        return Math.max(1024, Math.round(Math.max(s?.width ?? 0, s?.height ?? 0) * dpr));
    }
    readonly property bool large: headed && !vector && !moving && Math.max(head.width, head.height) > bound
    property bool whole: false
    property bool wholeFailed: false
    readonly property bool bounded: large && !(whole && !wholeFailed)
    // device pixels it holds to one of its own
    readonly property real held: bounded ? bound / Math.max(head.width, head.height) : 1

    // the answer this picture is drawn from: a new one is a new address
    // (the file changed, or it is another file)
    property int serial: 0
    property int arrived: -1
    property string arrivedPath: ""

    // What the decoder is asked for: the picture's address and the box it
    // is to fit in (0: as it is). Only aim() sets them, and in the order
    // that keeps what is asked in between small: a picture is never asked
    // for whole on the way to or from a box.
    property string address: ""
    property size box: Qt.size(0, 0)
    property bool taking: false
    // the last things the decoders were handed, "still|film <box>
    // <address>" each, said by the two of them themselves (the rig reads it)
    property var asked: []
    function note(film: bool, source: url): void {
        if (String(source) !== "")
            asked = asked.slice(-11).concat([(film ? "film 0 " : "still " + box.width + " ") + source]);
    }
    onBoxChanged: if (!moving)
        note(false, address)
    function aim(): void {
        if (taking)
            return;
        const to = path !== "" && !missing ? "file://" + path.split("/").map(encodeURIComponent).join("/") + "#" + serial : "";
        const fit = moving ? Qt.size(0, 0) : vector ? drawn : bounded ? Qt.size(bound, bound) : Qt.size(0, 0);
        const boxed = fit.width !== box.width || fit.height !== box.height;
        if (to === address) {
            if (boxed)
                box = fit;
            return;
        }
        // (into a box: the box first, so the new one is never asked for
        // whole; out of one: the picture first, so the old one is not)
        const first = boxed && fit.width > 0;
        if (first)
            box = fit;
        address = to;
        if (boxed && !first)
            box = fit;
    }
    onBoundedChanged: aim()
    onDrawnChanged: aim()
    onBoundChanged: aim()

    function take(): void {
        const v = PictureViewer;
        const film = v.moving || (v.natural.width === 0 && /\.gif$/i.test(v.shown));
        taking = true;
        if (film !== moving) {
            // (the other kind of picture: the one before leaves the glass
            // before its holder is changed, or the new holder would read it)
            address = "";
            moving = film;
        }
        path = v.shown;
        gone = v.gone;
        head = v.natural;
        serial = v.serial;
        whole = false;
        wholeFailed = false;
        drawn = Qt.size(0, 0);
        if (path === "" || missing)
            natural = Qt.size(0, 0);
        taking = false;
        aim();
    }
    Connections {
        target: PictureViewer
        function onSerialChanged(): void {
            pane.take();
        }
    }

    // the decoder has something to say of the picture `it`
    function told(it: Item): void {
        if (it.status === Image.Error && whole && !wholeFailed) {
            wholeFailed = true;
            return;
        }
        if (it.status !== Image.Ready)
            return;
        const first = arrived !== serial;
        arrived = serial;
        // (an SVG drawn again at the size it is seen at, or a large one
        // decoded whole: the same picture)
        if (!first)
            return;
        natural = headed ? head : Qt.size(it.implicitWidth, it.implicitHeight);
        if (arrivedPath !== path) {
            arrivedPath = path;
            fitted = true;
            view.contentX = 0;
            view.contentY = 0;
            if (wanted) {
                const c = wanted;
                wanted = null;
                if (c.fitted === false && Number(c.zoom) > 0)
                    zoomTo(Number(c.zoom));
            }
        }
        if (vector)
            sharpen.restart();
    }

    FileView {
        path: PictureViewer.path
        preload: false
        printErrors: false
        watchChanges: true
        onFileChanged: settle.restart()
    }
    // (a program writing it says so many times over)
    Timer {
        id: settle

        interval: 200
        onTriggered: if (PictureViewer.path !== "")
            PictureViewer.load(PictureViewer.path)
    }

    // ---- the zoom --------------------------------------------------------------
    // device pixels to one of the picture's own
    property bool fitted: true
    property real zoom: 1
    readonly property real fitZoom: {
        if (!there || view.width <= 0 || view.height <= 0)
            return 1;
        const most = Math.min(view.width * dpr / natural.width, view.height * dpr / natural.height);
        return vector ? most : Math.min(1, most);
    }
    readonly property real shown: fitted ? fitZoom : zoom

    function fit(): void {
        fitted = true;
        view.contentX = 0;
        view.contentY = 0;
    }
    // to so many times its size, the place under `spot` (in the view) kept there
    function zoomTo(to: real, spot = Qt.point(view.width / 2, view.height / 2)): void {
        if (!there)
            return;
        const was = shown, now = Math.max(Math.min(fitZoom, 0.1), Math.min(Math.max(32, fitZoom * 4), to));
        const x = (view.contentX + spot.x - sheet.x) / was, y = (view.contentY + spot.y - sheet.y) / was;
        zoom = now;
        fitted = false;
        // (more of it than the decoder was asked for: all of it, now)
        if (bounded && now > held * 1.001)
            whole = true;
        view.contentX = Math.max(0, Math.min(view.contentWidth - view.width, sheet.x + x * now - spot.x));
        view.contentY = Math.max(0, Math.min(view.contentHeight - view.height, sheet.y + y * now - spot.y));
    }
    function pan(x: real, y: real): void {
        view.contentX = Math.max(0, Math.min(view.contentWidth - view.width, view.contentX + x));
        view.contentY = Math.max(0, Math.min(view.contentHeight - view.height, view.contentY + y));
    }

    // an SVG is drawn anew at the size it is seen at, once that has settled
    onShownChanged: if (vector)
        sharpen.restart()
    Timer {
        id: sharpen

        interval: 120
        onTriggered: {
            if (!pane.there || !pane.vector)
                return;
            const by = Math.min(pane.shown, 4096 / Math.max(pane.natural.width, pane.natural.height));
            pane.drawn = Qt.size(Math.max(1, Math.round(pane.natural.width * by)), Math.max(1, Math.round(pane.natural.height * by)));
        }
    }

    // a light ground under it, for dark ink on nothing
    property bool light: false

    // what comes back with the window after a restart (AppWindow.shows):
    // how it is zoomed. Given back once the picture is on the glass.
    property var wanted: null
    function leaves(): var {
        return wanted ?? {
            fitted: fitted,
            zoom: zoom
        };
    }
    function takes(c: var): void {
        wanted = c;
    }

    function back(): void {
        keys.forceActiveFocus();
    }
    // another picture, from the file picker (it opens where this one is)
    function browse(): void {
        FilePicker.ask({
            caller: "pictures",
            owner: pane,
            title: "Open a picture",
            folder: PictureViewer.folder,
            kinds: PictureViewer.kinds,
            kindsName: "Pictures"
        }, answer => {
            if (answer.ok)
                PictureViewer.load(answer.path);
            pane.back();
        });
    }

    // ---- the keys --------------------------------------------------------------
    Item {
        id: keys

        objectName: "pictureKeys"
        anchors.fill: parent
        focus: true
        Keys.onPressed: e => {
            const ctrl = e.modifiers & Qt.ControlModifier;
            if (ctrl && e.key === Qt.Key_O) {
                pane.browse();
                e.accepted = true;
                return;
            }
            // (Ctrl and plus, minus or 0 are the window's own zoom)
            if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                return;
            const k = e.key;
            const step = Tokens.t(60);
            const shift = e.modifiers & Qt.ShiftModifier;
            if (k === Qt.Key_Plus || k === Qt.Key_Equal)
                pane.zoomTo(pane.shown * 1.25);
            else if (k === Qt.Key_Minus || k === Qt.Key_Underscore)
                pane.zoomTo(pane.shown / 1.25);
            else if (k === Qt.Key_0)
                pane.fit();
            else if (k === Qt.Key_1)
                pane.zoomTo(1);
            else if (k === Qt.Key_B)
                pane.light = !pane.light;
            else if (shift && k === Qt.Key_Left)
                pane.pan(-step, 0);
            else if (shift && k === Qt.Key_Right)
                pane.pan(step, 0);
            else if (k === Qt.Key_Up)
                pane.pan(0, -step);
            else if (k === Qt.Key_Down)
                pane.pan(0, step);
            else if (k === Qt.Key_Left || k === Qt.Key_PageUp || k === Qt.Key_Backspace)
                PictureViewer.step(-1);
            else if (k === Qt.Key_Right || k === Qt.Key_PageDown || k === Qt.Key_Space)
                PictureViewer.step(1);
            else if (k === Qt.Key_Home)
                PictureViewer.step(-PictureViewer.names.length);
            else if (k === Qt.Key_End)
                PictureViewer.step(PictureViewer.names.length);
            else
                return;
            e.accepted = true;
        }
    }

    // ---- the header ------------------------------------------------------------
    component Menu: SetMenu {
        glyphs: true
        onTaken: pane.menuOut = false
        // the keys back to the picture as it goes
        onClosed: Qt.callLater(pane.back)
    }
    // the menu bar out beside the menu key
    property alias menuOut: header.menuOut

    // (the parts are PaneHeader's: the name, the file, and at the right
    // its size in its own pixels, how far it is zoomed and which of the
    // folder's pictures it is)
    PaneHeader {
        id: header

        x: pane.margin
        y: pane.margin
        width: parent.width - pane.margin * 2
        height: implicitHeight
        keyName: "pictureMenuKey"
        title: "RADIOGRAPHY"
        context: PictureViewer.path !== "" ? Format.tilde(PictureViewer.path) : ""
        quiet: !pane.failed
        lineTone: Colours.hazard
        line: {
            if (PictureViewer.path === "")
                return "";
            if (pane.missing)
                return "GONE FROM DISK";
            if (pane.failed)
                return "CAN'T BE READ";
            const said = [];
            if (pane.there)
                said.push(pane.natural.width + " × " + pane.natural.height, Math.round(pane.shown * 100) + "%");
            if (PictureViewer.index >= 0 && PictureViewer.names.length > 1)
                said.push((PictureViewer.index + 1) + " OF " + PictureViewer.names.length);
            return said.join("  ·  ");
        }

        SetMenuBar {
            id: menuBar

            objectName: "pictureMenuBar"
            width: implicitWidth
            background: null

            Menu {
                title: "File"

                Act {
                    text: "Open a picture…"
                    keys: "Ctrl+O"
                    glyph: "file_open"
                    onTriggered: pane.browse()
                }
                Act {
                    text: "Show in the file manager"
                    glyph: "folder_open"
                    enabled: PictureViewer.path !== ""
                    onTriggered: Files.reveal(PictureViewer.path)
                }
                SetMenuSeparator {}
                Act {
                    text: "The one before"
                    keys: "←"
                    glyph: "chevron_left"
                    enabled: PictureViewer.index > 0
                    onTriggered: PictureViewer.step(-1)
                }
                Act {
                    text: "The next one"
                    keys: "→"
                    glyph: "chevron_right"
                    enabled: PictureViewer.index >= 0 && PictureViewer.index < PictureViewer.names.length - 1
                    onTriggered: PictureViewer.step(1)
                }
            }
            Menu {
                title: "View"

                Act {
                    text: "Larger"
                    keys: "+"
                    glyph: "zoom_in"
                    enabled: pane.there
                    onTriggered: pane.zoomTo(pane.shown * 1.25)
                }
                Act {
                    text: "Smaller"
                    keys: "-"
                    glyph: "zoom_out"
                    enabled: pane.there
                    onTriggered: pane.zoomTo(pane.shown / 1.25)
                }
                Act {
                    text: "All of it"
                    keys: "0"
                    glyph: "fit_screen"
                    enabled: pane.there
                    onTriggered: pane.fit()
                }
                Act {
                    text: "Pixel for pixel"
                    keys: "1"
                    glyph: "crop_free"
                    enabled: pane.there
                    onTriggered: pane.zoomTo(1)
                }
                SetMenuSeparator {}
                Act {
                    text: "A light ground under it"
                    keys: "B"
                    glyph: "contrast"
                    checkable: true
                    checked: pane.light
                    onTriggered: {
                        pane.light = !pane.light;
                        checked = Qt.binding(() => pane.light);
                    }
                }
            }
        }
    }

    // ---- the glass -------------------------------------------------------------
    Rectangle {
        id: glass

        objectName: "pictureGlass"
        x: pane.margin
        y: header.y + header.height + Tokens.t(10)
        width: parent.width - pane.margin * 2
        height: parent.height - y - pane.margin
        color: Colours.display
        border.color: Colours.displayEdge
        border.width: 1

        Flickable {
            id: view

            objectName: "pictureView"
            anchors.fill: parent
            anchors.margins: 1
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: Math.max(width, sheet.width)
            contentHeight: Math.max(height, sheet.height)

            Coast {
                target: view
                // the wheel zooms, about the pointer (Coast lies over the
                // view: its places are the view's); two fingers on the
                // touchpad are Coast's, and move the picture
                mouseWheel: w => {
                    if (w.angleDelta.y === 0)
                        return false;
                    pane.zoomTo(pane.shown * Math.pow(1.15, w.angleDelta.y / 120), Qt.point(w.x, w.y));
                    return true;
                }
            }
            TapHandler {
                onTapped: pane.back()
                onDoubleTapped: pane.fitted ? pane.zoomTo(1) : pane.fit()
            }
            Rectangle {
                anchors.fill: sheet
                visible: pane.light && sheet.visible
                color: Colours.displayText
            }
            Item {
                id: sheet

                objectName: "pictureSheet"
                x: Math.max(0, (view.width - width) / 2)
                y: Math.max(0, (view.height - height) / 2)
                width: pane.natural.width * pane.shown / pane.dpr
                height: pane.natural.height * pane.shown / pane.dpr
                visible: pane.there && !pane.failed

                Loader {
                    id: holder

                    anchors.fill: parent
                    sourceComponent: pane.moving ? film : still
                }
            }
        }
        Component {
            id: still

            Image {
                objectName: "pictureImage"
                asynchronous: true
                cache: false
                autoTransform: true
                retainWhileLoading: true
                mipmap: true
                // (its pixels, not a blur, once they are large)
                smooth: pane.vector || pane.shown < 3
                // a box the decoder fits it in, keeping its shape (it
                // only ever makes a picture smaller); an SVG, the very
                // size it is drawn at
                sourceSize: pane.box.width > 0 ? pane.box : undefined
                source: pane.address
                onSourceChanged: pane.note(false, source)
                Component.onCompleted: pane.note(false, source)
                onStatusChanged: pane.told(this)
            }
        }
        Component {
            id: film

            AnimatedImage {
                objectName: "pictureImage"
                cache: false
                smooth: pane.shown < 3
                source: pane.address
                // (no frame is made for a window nobody sees)
                playing: pane.visible && (pane.QsWindow.window?.backingWindowVisible ?? true)
                onSourceChanged: pane.note(true, source)
                Component.onCompleted: pane.note(true, source)
                onStatusChanged: pane.told(this)
            }
        }
        SetScrollBar {
            orientation: Qt.Vertical
            anchors.right: parent.right
            y: view.y
            height: view.height
            size: view.visibleArea.heightRatio
            position: view.visibleArea.yPosition
            onPositionChanged: if (pressed)
                view.contentY = position * view.contentHeight
        }
        SetScrollBar {
            orientation: Qt.Horizontal
            x: view.x
            anchors.bottom: parent.bottom
            width: view.width
            size: view.visibleArea.widthRatio
            position: view.visibleArea.xPosition
            onPositionChanged: if (pressed)
                view.contentX = position * view.contentWidth
        }
        Column {
            anchors.centerIn: parent
            spacing: Tokens.t(12)
            visible: says.text !== ""

            Txt {
                id: says

                objectName: "pictureSays"
                anchors.horizontalCenter: parent.horizontalCenter
                label: true
                color: Colours.displayLabel
                text: PictureViewer.path === "" ? "NO PICTURE ON THE GLASS" : pane.missing ? "GONE FROM DISK" : pane.failed ? "THIS PICTURE CAN'T BE READ" : ""
            }
            SetButton {
                objectName: "pictureOpen"
                anchors.horizontalCenter: parent.horizontalCenter
                visible: PictureViewer.path === ""
                glyph: "file_open"
                text: "OPEN"
                tip: "Open a picture (Ctrl+O)"
                onClicked: pane.browse()
            }
        }
        // A pinch zooms the picture about the pointer (never the window:
        // AppWindow.pinchable).
        OwnPinch {
            enabled: pane.there
            onZoomed: (by, at) => pane.zoomTo(pane.shown * by, view.mapFromItem(glass, at))
        }
        HoverFocus {
            onEntered: pane.back()
        }
        FocusEdge {
            on: keys.activeFocus
            tone: Colours.displayCoolant
        }
    }
}
