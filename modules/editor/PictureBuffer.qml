// modules/editor/PictureBuffer.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// A tab with a picture in it: a file of the folder that is an image, on the
// display glass where the text would be, looked at and never changed. It fits
// the page to begin with (never larger than its own pixels, but for an SVG);
// a pinch, Ctrl and the wheel, + and - zoom it, 0 fits it again, 1 shows it
// pixel for pixel, a drag or two fingers move it, and B puts a light ground
// under one that is see-through. It is read again when the file changes, and
// held in memory only while its tab is the one shown.
//
// For the pane it is one of the tabs that hold no text (EditorPane.terms, as
// TermBuffer is): the first properties here are what it reads of those.
Item {
    id: pb

    property var pane: null
    property string path: ""

    readonly property bool external: true
    readonly property string kind: "picture"
    // (an SVG's text may have a tab beside it, with the image's)
    readonly property string glyph: written ? "visibility" : "image"
    readonly property string name: path.slice(path.lastIndexOf("/") + 1)
    readonly property bool over: false
    readonly property bool dirty: false
    readonly property int modified: 0
    readonly property var files: []
    readonly property var doc: ({
            missing: missing,
            readOnly: false,
            recovered: false
        })
    readonly property alias screen: glass
    readonly property alias hoverFocus: hoverFocus
    // an SVG: its text can be shown in its place
    readonly property bool written: path.toLowerCase().endsWith(".svg")

    // (never emitted by itself: the tab goes when it is closed)
    signal ended(int status)

    function focusText(): void {
        glass.forceActiveFocus();
    }
    function close(force: bool): void {
        ended(0);
    }

    // ---- the file --------------------------------------------------------------
    // drawn from lines, so sharp at any size
    readonly property bool vector: /\.svgz?$/i.test(path)
    property bool missing: false
    property real bytes: 0
    // counted up when the file has changed: a new address, so it is read again
    property int reading: 0
    // its size in its own pixels (0 until it has been read), and for an SVG
    // the size it is drawn at now (0: its own)
    property size natural: Qt.size(0, 0)
    property size drawn: Qt.size(0, 0)
    readonly property bool there: natural.width > 0 && natural.height > 0
    readonly property bool failed: missing || picture.status === Image.Error

    function look(): void {
        const info = CodeFiles.probe(path);
        // (a pipe or a device put in its place is never read)
        missing = info.exists !== true || info.dir === true || info.reason === "special" || info.reason === "unreadable";
        bytes = info.size;
    }
    onPathChanged: look()

    FileView {
        path: pb.path
        preload: false
        printErrors: false
        watchChanges: true
        onFileChanged: settle.restart()
    }
    // (a program writing it says so many times over)
    Timer {
        id: settle

        interval: 200
        onTriggered: {
            pb.look();
            pb.drawn = Qt.size(0, 0);
            pb.reading++;
        }
    }

    // ---- the zoom --------------------------------------------------------------
    // device pixels to one of the picture's own
    property bool fitted: true
    property real zoom: 1
    readonly property real dpr: pb.QsWindow.window?.devicePixelRatio ?? 1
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
        const x = (view.contentX + spot.x - picture.x) / was, y = (view.contentY + spot.y - picture.y) / was;
        zoom = now;
        fitted = false;
        view.contentX = Math.max(0, Math.min(view.contentWidth - view.width, picture.x + x * now - spot.x));
        view.contentY = Math.max(0, Math.min(view.contentHeight - view.height, picture.y + y * now - spot.y));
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
            if (!pb.there || !pb.vector)
                return;
            const by = Math.min(pb.shown, 4096 / Math.max(pb.natural.width, pb.natural.height));
            pb.drawn = Qt.size(Math.max(1, Math.round(pb.natural.width * by)), Math.max(1, Math.round(pb.natural.height * by)));
        }
    }

    // ---- the glass -------------------------------------------------------------
    // a light ground under it, for dark ink on nothing
    property bool light: false

    Display {
        anchors.fill: parent
        padding: 1

        Item {
            id: glass

            objectName: "editorPicture"
            width: pb.width - 2
            height: pb.height - 2

            Keys.onPressed: event => {
                if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                    return;
                const k = event.key;
                const step = Tokens.t(60);
                if (k === Qt.Key_Plus || k === Qt.Key_Equal)
                    pb.zoomTo(pb.shown * 1.25);
                else if (k === Qt.Key_Minus || k === Qt.Key_Underscore)
                    pb.zoomTo(pb.shown / 1.25);
                else if (k === Qt.Key_0)
                    pb.fit();
                else if (k === Qt.Key_1)
                    pb.zoomTo(1);
                else if (k === Qt.Key_B)
                    pb.light = !pb.light;
                else if (k === Qt.Key_Left)
                    pb.pan(-step, 0);
                else if (k === Qt.Key_Right)
                    pb.pan(step, 0);
                else if (k === Qt.Key_Up)
                    pb.pan(0, -step);
                else if (k === Qt.Key_Down)
                    pb.pan(0, step);
                else
                    return;
                event.accepted = true;
            }
            onActiveFocusChanged: if (activeFocus && pb.pane)
                pb.pane.showTerm(pb)

            Flickable {
                id: view

                x: Tokens.t(8)
                y: Tokens.t(8)
                width: parent.width - Tokens.t(16)
                height: parent.height - foot.height - Tokens.t(16)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                contentWidth: Math.max(width, picture.width)
                contentHeight: Math.max(height, picture.height)

                Coast {
                    target: view
                    // Ctrl and the wheel zoom, about the pointer (Coast lies
                    // over the view: its places are the view's)
                    mouseWheel: w => {
                        if (!(w.modifiers & Qt.ControlModifier) || w.angleDelta.y === 0)
                            return false;
                        pb.zoomTo(pb.shown * (w.angleDelta.y > 0 ? 1.1 : 1 / 1.1), Qt.point(w.x, w.y));
                        return true;
                    }
                }
                TapHandler {
                    onTapped: glass.forceActiveFocus()
                    onDoubleTapped: pb.fitted ? pb.zoomTo(1) : pb.fit()
                }
                Rectangle {
                    anchors.fill: picture
                    visible: pb.light && picture.visible
                    color: Colours.displayText
                }
                Image {
                    id: picture

                    objectName: "editorPictureImage"
                    x: Math.max(0, (view.width - width) / 2)
                    y: Math.max(0, (view.height - height) / 2)
                    width: pb.natural.width * pb.shown / pb.dpr
                    height: pb.natural.height * pb.shown / pb.dpr
                    visible: pb.there && !pb.failed
                    asynchronous: true
                    cache: false
                    autoTransform: true
                    retainWhileLoading: true
                    mipmap: true
                    // (its pixels, not a blur, once they are large)
                    smooth: pb.vector || pb.shown < 3
                    sourceSize: pb.drawn.width > 0 ? pb.drawn : undefined
                    source: pb.visible && pb.path !== "" && !pb.missing ? "file://" + pb.path.split("/").map(encodeURIComponent).join("/") + (pb.reading > 0 ? "#" + pb.reading : "") : ""
                    onStatusChanged: {
                        if (status !== Image.Ready || pb.drawn.width > 0)
                            return;
                        pb.natural = Qt.size(implicitWidth, implicitHeight);
                        if (pb.vector)
                            sharpen.restart();
                    }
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
                y: view.y + view.height
                width: view.width
                size: view.visibleArea.widthRatio
                position: view.visibleArea.xPosition
                onPositionChanged: if (pressed)
                    view.contentX = position * view.contentWidth
            }
            Txt {
                objectName: "editorPictureSays"
                anchors.centerIn: view
                visible: text !== ""
                label: true
                color: Colours.displayLabel
                text: pb.missing ? "GONE FROM DISK" : pb.failed ? "THIS PICTURE CAN'T BE READ" : ""
            }
            OwnPinch {
                enabled: pb.there
                onZoomed: (by, at) => {
                    const on = view.mapFromItem(glass, at);
                    pb.zoomTo(pb.shown * by, on);
                }
            }

            // ---- its foot: what it is, and the zoom's keys --------------------
            Rectangle {
                id: foot

                y: parent.height - height
                width: parent.width
                height: keys.height + Tokens.t(8)
                color: Colours.surface0

                Txt {
                    objectName: "editorPictureFacts"
                    anchors.left: parent.left
                    anchors.leftMargin: Tokens.t(8)
                    anchors.right: keys.left
                    anchors.rightMargin: Tokens.t(12)
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    label: true
                    font.pixelSize: Tokens.font.tiny
                    text: (pb.there ? [pb.natural.width + " × " + pb.natural.height, Math.round(pb.shown * 100) + "%", Files.size(pb.bytes)] : [pb.name]).join("  ·  ")
                }
                Row {
                    id: keys

                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.t(6)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.t(4)

                    SideCell {
                        glyph: "contrast"
                        lit: pb.light
                        tip: "A light ground under it (B)"
                        onClicked: {
                            Sounds.play("tick");
                            pb.light = !pb.light;
                        }
                    }
                    SideCell {
                        glyph: "zoom_out"
                        tip: "Smaller (-)"
                        onClicked: {
                            Sounds.play("tick");
                            pb.zoomTo(pb.shown / 1.25);
                        }
                    }
                    SideCell {
                        glyph: "zoom_in"
                        tip: "Larger (+)"
                        onClicked: {
                            Sounds.play("tick");
                            pb.zoomTo(pb.shown * 1.25);
                        }
                    }
                    SideCell {
                        objectName: "editorPictureFit"
                        glyph: "fit_screen"
                        lit: pb.fitted
                        tip: "All of it (0)"
                        onClicked: {
                            Sounds.play("tick");
                            pb.fit();
                        }
                    }
                    SideCell {
                        objectName: "editorPictureFull"
                        glyph: "crop_free"
                        lit: !pb.fitted && pb.zoom === 1
                        tip: "Pixel for pixel (1)"
                        onClicked: {
                            Sounds.play("tick");
                            pb.zoomTo(1);
                        }
                    }
                }
            }
        }
    }
    HoverFocus {
        id: hoverFocus

        when: !!pb.pane && !pb.pane.keysHeld
        onEntered: pb.focusText()
        onHoveredChanged: pb.pane?.crossed(pb, hovered)
    }
    FocusEdge {
        objectName: "editorTextEdge"
        on: glass.activeFocus
        tone: Colours.displayCoolant
    }
}
