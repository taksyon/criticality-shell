// modules/pdf/PdfPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// RECORDS ROOM: a PDF on a light table, its pages one under another
// (services/PdfReader).
//   - Only the pages in view (and a little either side) are made, each at
//     the size it is shown, by pdftocairo; a page waiting shows its number
//     on a dark sheet. A zoom keeps the old picture, stretched, until the
//     new one is drawn.
//   - The reading mode (NORMAL, DARK, SEPIA, BLACK ON WHITE, WHITE ON
//     BLACK) is a shader over the pictures: changing it draws nothing
//     again. M steps through them.
//   - PAGE takes a number (Enter goes there); PgUp, PgDn, Space, Home and
//     End move; Ctrl+plus and Ctrl+minus (or Ctrl and the wheel) zoom,
//     Ctrl+0 fits the width; FIT WIDTH and FIT PAGE. A pinch zooms the
//     pages about the pointer.
//   - SEARCH (Ctrl+F) finds words in the text pdftotext reads; Enter and F3
//     go to the next page that has them, Shift for the one before.
//   - OTHER FILE asks the file picker for another document; Ctrl+O, or
//     OPEN with nothing open, takes a path.
//   crit-shell ipc call pdf toggle | open <path> | close
Item {
    id: pane

    Component.onCompleted: PdfReader.pane = pane
    Component.onDestruction: {
        if (PdfReader.pane === pane)
            PdfReader.pane = null;
    }

    // points to logical px: fitted to the width, to the page, or as zoomed
    property string fit: "width"
    property real zoomed: 1
    readonly property real gap: Tokens.t(14)
    readonly property real side: Tokens.t(24)
    readonly property real maxW: PdfReader.sizes.reduce((m, s) => Math.max(m, s.w), 1)
    readonly property var here: PdfReader.sizes[Math.max(0, current - 1)] ?? {
        w: 612,
        h: 792
    }
    readonly property real fitWidth: Math.max(0.05, (view.width - side * 2) / maxW)
    readonly property real fitPage: Math.max(0.05, Math.min((view.width - side * 2) / here.w, (view.height - gap * 2) / here.h))
    readonly property real ppt: fit === "width" ? fitWidth : fit === "page" ? fitPage : zoomed
    // 100% is the page at its printed size on a 96 dpi screen
    readonly property int percent: Math.round(ppt * 75)
    // the page at the top third of the view
    readonly property int current: {
        view.contentY;
        const i = view.indexAt(view.width / 2, view.contentY + view.height / 3);
        return i < 0 ? (PdfReader.pages > 0 ? 1 : 0) : i + 1;
    }
    // the open line (a path to read), shown with nothing open or on Ctrl+O
    property bool asking: false
    // which hit Enter went to last
    property int hit: -1

    readonly property var modeNames: ({
            normal: "NORMAL",
            dark: "DARK",
            sepia: "SEPIA",
            black: "BLACK ON WHITE",
            white: "WHITE ON BLACK"
        })
    readonly property real modeIndex: PdfReader.modes.indexOf(PdfReader.mode)

    // `by` times larger, what is at `spot` (in the view; its middle) staying
    // there
    function zoom(by: real, spot = Qt.point(view.width / 2, view.height / 2)): void {
        const was = ppt, now = Math.max(0.2, Math.min(6, was * by));
        const y = view.contentY + spot.y, x = view.contentX + spot.x;
        const i = view.indexAt(view.width / 2, y);
        const it = i < 0 ? null : view.itemAtIndex(i);
        const into = it ? (y - it.y - gap / 2) / was : 0;
        const across = it ? (x - it.children[0].x) / was : 0;
        wanted = null;
        zoomed = now;
        fit = "free";
        if (!it)
            return;
        // (the pages laid out at the new size now, not at the next frame,
        // which would move them from under it)
        view.forceLayout();
        const after = view.itemAtIndex(i);
        if (!after)
            return;
        const top = after.y + gap / 2 + into * now - spot.y;
        view.contentY = Math.max(view.originY, Math.min(top, view.originY + view.contentHeight - view.height));
        view.contentX = Math.max(0, Math.min(after.children[0].x + across * now - spot.x, view.contentWidth - view.width));
    }
    function fitTo(how: string): void {
        const at = current;
        fit = how;
        Qt.callLater(() => go(at));
    }
    function go(page: int): void {
        if (PdfReader.pages === 0)
            return;
        view.positionViewAtIndex(Math.max(0, Math.min(PdfReader.pages - 1, page - 1)), ListView.Beginning);
    }
    // what comes back with the window after a restart (AppWindow.shows):
    // the page at the top and how far into it, and how the pages are
    // fitted. Given back once the pages are read, and again while the
    // window finds its size, until you scroll.
    property var wanted: null
    readonly property var topAt: {
        view.contentY;
        const i = view.indexAt(view.width / 2, view.contentY + 1);
        const it = i < 0 ? null : view.itemAtIndex(i);
        return {
            page: i + 1,
            into: it && it.height > 0 ? Math.round((view.contentY - it.y) / it.height * 1000) / 1000 : 0
        };
    }
    function leaves(): var {
        return wanted ?? {
            page: topAt.page,
            into: topAt.into,
            fit: fit,
            zoomed: zoomed
        };
    }
    function takes(c: var): void {
        if (PdfReader.path === "")
            return;
        wanted = c;
        if (["width", "page", "free"].includes(c.fit))
            fit = c.fit;
        if (c.zoomed >= 0.2 && c.zoomed <= 6)
            zoomed = c.zoomed;
        Qt.callLater(land);
    }
    function land(): void {
        if (!wanted || PdfReader.phase !== "ready")
            return;
        const page = Math.max(1, Math.min(PdfReader.pages, Number(wanted.page) || 1));
        const into = Math.max(0, Math.min(1, Number(wanted.into) || 0));
        // (the pages laid out at the size they have now, not at the next
        // frame, which would move them from under it)
        view.forceLayout();
        go(page);
        view.forceLayout();
        const it = view.itemAtIndex(page - 1);
        if (it)
            view.contentY = Math.max(view.originY, Math.min(it.y + into * it.height, view.originY + view.contentHeight - view.height));
        landed.looks = 0;
        landed.restart();
    }
    // It holds for a second; moved from under it meanwhile (the list
    // guesses at the pages it has not made), it is put there again.
    Timer {
        id: landed

        property int looks: 0

        interval: 100
        repeat: true
        onTriggered: {
            looks++;
            if (!pane.wanted || looks > 10) {
                pane.wanted = null;
                stop();
            } else if (pane.topAt.page !== pane.wanted.page && view.contentY < view.originY + view.contentHeight - view.height - 1) {
                const was = looks;
                pane.land();
                looks = was;
            }
        }
    }
    Connections {
        target: pane.wanted ? view : null

        function onWidthChanged(): void {
            Qt.callLater(pane.land);
        }
        function onHeightChanged(): void {
            Qt.callLater(pane.land);
        }
        function onMovementStarted(): void {
            pane.wanted = null;
        }
    }

    function nextHit(by: int): void {
        const hs = PdfReader.hits;
        if (hs.length === 0)
            return;
        // the next page with the words after the one on view
        let i = -1;
        for (let k = 0; k < hs.length; k++)
            if (by > 0 ? (i < 0 && hs[k].page > current) : hs[k].page < current)
                i = k;
        if (hit >= 0 && hs[hit] && hs[hit].page === current)
            i = (hit + by + hs.length) % hs.length;
        if (i < 0)
            i = by > 0 ? 0 : hs.length - 1;
        hit = i;
        go(hs[i].page);
    }
    function stepMode(): void {
        const ms = PdfReader.modes;
        PdfReader.mode = ms[(ms.indexOf(PdfReader.mode) + 1) % ms.length];
    }
    // where a page's picture lies in the window, [x, y, w, h] ([] when it
    // is not made: out of view); for the rig
    function paperRect(page: int): var {
        const it = view.itemAtIndex(page - 1);
        if (!it)
            return [];
        const p = it.children[0];
        const at = p.mapToItem(null, 0, 0);
        return [at.x, at.y, p.width, p.height];
    }
    function back(): void {
        keys.forceActiveFocus();
    }
    // another document, from the file picker (it opens where this one is)
    function browse(): void {
        FilePicker.ask({
            caller: "pdf",
            owner: pane,
            title: "Open a document",
            folder: PdfReader.phase === "ready" ? PdfReader.path.slice(0, PdfReader.path.lastIndexOf("/")) || "/" : "",
            kinds: ["pdf"],
            kindsName: "PDF documents"
        }, answer => {
            if (answer.ok)
                PdfReader.load(answer.path);
        });
    }

    // A pinch zooms the pages about the pointer, wherever on the window it
    // is (never the window: AppWindow.pinchable). (On the pages alone it
    // reached the window's own handler as well, which magnified it all.)
    readonly property PinchHandler pinch: pincher
    PinchHandler {
        id: pincher

        target: null
        enabled: PdfReader.phase === "ready"
        onScaleChanged: delta => {
            const at = view.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y);
            pane.zoom(delta, view.contains(at) ? at : undefined);
        }
    }

    Connections {
        target: PdfReader

        function onPathChanged(): void {
            pane.asking = false;
            pane.hit = -1;
            view.contentY = 0;
            view.contentX = 0;
            pane.back();
        }
        // (the same path opened again changes no path, but reads again:
        // the open line goes either way)
        function onPhaseChanged(): void {
            if (PdfReader.phase === "reading")
                pane.asking = false;
            else if (PdfReader.phase === "ready")
                Qt.callLater(pane.land);
            else
                pane.wanted = null;
        }
        function onHitsChanged(): void {
            pane.hit = -1;
        }
    }

    Item {
        id: keys

        anchors.fill: parent
        focus: true
        Keys.onPressed: e => {
            const ctrl = e.modifiers & Qt.ControlModifier;
            if (ctrl && (e.key === Qt.Key_Plus || e.key === Qt.Key_Equal)) {
                pane.zoom(1.2);
            } else if (ctrl && e.key === Qt.Key_Minus) {
                pane.zoom(1 / 1.2);
            } else if (ctrl && e.key === Qt.Key_0) {
                pane.fitTo("width");
            } else if (ctrl && e.key === Qt.Key_F) {
                search.forceActiveFocus();
                search.selectAll();
            } else if (ctrl && e.key === Qt.Key_O) {
                pane.asking = true;
                Qt.callLater(() => openLine.forceActiveFocus());
            } else if (e.key === Qt.Key_F3) {
                pane.nextHit(e.modifiers & Qt.ShiftModifier ? -1 : 1);
            } else if (e.key === Qt.Key_PageDown || e.key === Qt.Key_Space) {
                view.contentY = Math.min(view.contentHeight - view.height + view.originY, view.contentY + view.height * 0.9);
            } else if (e.key === Qt.Key_PageUp) {
                view.contentY = Math.max(view.originY, view.contentY - view.height * 0.9);
            } else if (e.key === Qt.Key_Down) {
                view.contentY = Math.min(view.contentHeight - view.height + view.originY, view.contentY + Tokens.t(60));
            } else if (e.key === Qt.Key_Up) {
                view.contentY = Math.max(view.originY, view.contentY - Tokens.t(60));
            } else if (e.key === Qt.Key_Home) {
                pane.go(1);
            } else if (e.key === Qt.Key_End) {
                pane.go(PdfReader.pages);
            } else if (e.key === Qt.Key_M && !ctrl) {
                pane.stepMode();
            } else {
                return;
            }
            e.accepted = true;
        }
    }

    // ---- header ----------------------------------------------------------
    Item {
        id: header

        x: Tokens.t(20)
        y: Tokens.t(16)
        width: parent.width - Tokens.t(40)
        height: Tokens.t(44)

        Rectangle {
            width: Tokens.t(4)
            height: parent.height
            color: PdfReader.phase === "error" || PdfReader.toolsMissing ? Colours.hazard : PdfReader.phase === "reading" || PdfReader.queue.length > 0 ? Colours.ion : Colours.coolant
        }
        Column {
            x: Tokens.t(14)
            width: modes.x - x - Tokens.t(16)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.t(3)

            Txt {
                width: parent.width
                text: PdfReader.phase === "ready" ? PdfReader.title : "RECORDS ROOM"
                elide: Text.ElideMiddle
                color: Colours.bright
                font.pixelSize: Tokens.font.large
                font.weight: Font.Bold
                font.letterSpacing: PdfReader.phase === "ready" ? 0 : Tokens.font.trackingWide
            }
            Txt {
                width: parent.width
                elide: Text.ElideRight
                text: PdfReader.phase === "error" ? PdfReader.error : PdfReader.phase === "reading" ? "READING…" : PdfReader.phase === "ready" ? ["RECORDS ROOM", PdfReader.pages + (PdfReader.allPages > PdfReader.pages ? " OF " + PdfReader.allPages : "") + " PAGES", pane.modeNames[PdfReader.mode]].join("  ·  ") : "NO DOCUMENT OPEN"
                label: true
                color: PdfReader.phase === "error" ? Colours.hazard : Colours.coolant
                font.pixelSize: Tokens.font.tiny
            }
        }
        // the reading modes, latched as a selector is
        Row {
            id: modes

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.t(6)

            Repeater {
                model: PdfReader.modes

                Key {
                    required property string modelData

                    text: pane.modeNames[modelData]
                    latch: true
                    led: true
                    lit: PdfReader.mode === modelData
                    lamp: Colours.coolant
                    onClicked: {
                        Sounds.play("tab");
                        PdfReader.mode = modelData;
                        pane.back();
                    }
                }
            }
        }
    }

    // ---- the controls ----------------------------------------------------
    Item {
        id: bar

        x: Tokens.t(20)
        anchors.top: header.bottom
        anchors.topMargin: Tokens.t(14)
        // (in a narrow window the search goes under the page keys: side by
        // side its field lay over FIT WIDTH)
        readonly property bool stacked: width < nav.width + Tokens.t(330)

        width: parent.width - Tokens.t(40)
        height: stacked ? Tokens.t(72) : Tokens.t(32)
        enabled: PdfReader.phase === "ready"
        opacity: enabled ? 1 : 0.45

        Row {
            id: nav

            objectName: "pdfNav"
            height: Tokens.t(32)
            spacing: Tokens.t(6)

            Key {
                objectName: "pdfOther"
                anchors.verticalCenter: parent.verticalCenter
                text: "OTHER FILE"
                onClicked: pane.browse()
            }
            Item {
                width: Tokens.t(10)
                height: 1
            }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: "PAGE"
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }
            SetField {
                id: pageField

                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.t(64)
                scratch: true
                horizontalAlignment: TextInput.AlignRight
                validator: IntValidator {
                    bottom: 1
                    top: Math.max(1, PdfReader.pages)
                }
                // what is on view, while nobody types
                readonly property string shown: pane.current > 0 ? String(pane.current) : ""
                Component.onCompleted: text = shown
                onShownChanged: if (!activeFocus)
                    text = shown
                onActiveFocusChanged: if (!activeFocus)
                    text = shown
                onAccepted: {
                    pane.go(Number(text));
                    pane.back();
                }
            }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: "/ " + PdfReader.pages
                color: Colours.text
                font.pixelSize: Tokens.font.small
            }
            Key {
                anchors.verticalCenter: parent.verticalCenter
                icon: "keyboard_arrow_up"
                tip: "The page before"
                onClicked: pane.go(pane.current - 1)
            }
            Key {
                anchors.verticalCenter: parent.verticalCenter
                icon: "keyboard_arrow_down"
                tip: "The next page"
                onClicked: pane.go(pane.current + 1)
            }
            Item {
                width: Tokens.t(10)
                height: 1
            }
            Key {
                anchors.verticalCenter: parent.verticalCenter
                icon: "zoom_out"
                tip: "Smaller (Ctrl+-)"
                onClicked: pane.zoom(1 / 1.2)
            }
            Txt {
                id: percentText

                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.t(48)
                horizontalAlignment: Text.AlignHCenter
                text: PdfReader.phase === "ready" ? pane.percent + "%" : ""
                color: Colours.text
                font.pixelSize: Tokens.font.small
            }
            Key {
                anchors.verticalCenter: parent.verticalCenter
                icon: "zoom_in"
                tip: "Larger (Ctrl++)"
                onClicked: pane.zoom(1.2)
            }
            Key {
                anchors.verticalCenter: parent.verticalCenter
                text: "FIT WIDTH"
                latch: true
                lit: pane.fit === "width"
                onClicked: pane.fitTo("width")
            }
            Key {
                anchors.verticalCenter: parent.verticalCenter
                text: "FIT PAGE"
                latch: true
                lit: pane.fit === "page"
                onClicked: pane.fitTo("page")
            }
        }
        Row {
            objectName: "pdfSearchRow"
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: Tokens.t(32)
            spacing: Tokens.t(6)

            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: PdfReader.textReading ? "READING TEXT…" : PdfReader.query === "" ? "" : PdfReader.hits.length === 0 ? "NOT FOUND" : (pane.hit >= 0 ? (pane.hit + 1) + " / " : "") + PdfReader.hits.length + (PdfReader.hits.length === 1 ? " PAGE" : " PAGES")
                label: true
                color: PdfReader.query !== "" && PdfReader.hits.length === 0 && !PdfReader.textReading ? Colours.hazard : Colours.label
                font.pixelSize: Tokens.font.tiny
            }
            SetField {
                id: search

                anchors.verticalCenter: parent.verticalCenter
                // (as wide as the row leaves it, within reason)
                width: Math.max(Tokens.t(120), Math.min(Tokens.t(260), bar.width - (bar.stacked ? 0 : nav.width) - Tokens.t(200)))
                scratch: true
                hint: "search"
                onTextChanged: searchLater.restart()
                Keys.onReturnPressed: e => {
                    PdfReader.search(text);
                    pane.nextHit(e.modifiers & Qt.ShiftModifier ? -1 : 1);
                }
                Keys.onEnterPressed: e => {
                    PdfReader.search(text);
                    pane.nextHit(e.modifiers & Qt.ShiftModifier ? -1 : 1);
                }
                Keys.onPressed: e => {
                    if (e.key === Qt.Key_F3) {
                        pane.nextHit(e.modifiers & Qt.ShiftModifier ? -1 : 1);
                        e.accepted = true;
                    }
                }
                Timer {
                    id: searchLater

                    interval: Tokens.anim.normal
                    onTriggered: PdfReader.search(search.text)
                }
            }
            Key {
                anchors.verticalCenter: parent.verticalCenter
                icon: "keyboard_arrow_up"
                tip: "The match before (Shift+F3)"
                enabled: PdfReader.hits.length > 0
                onClicked: pane.nextHit(-1)
            }
            Key {
                anchors.verticalCenter: parent.verticalCenter
                icon: "keyboard_arrow_down"
                tip: "The next match (F3)"
                enabled: PdfReader.hits.length > 0
                onClicked: pane.nextHit(1)
            }
        }
    }

    // ---- the light table -------------------------------------------------
    Rectangle {
        id: table

        anchors.top: bar.bottom
        anchors.topMargin: Tokens.t(12)
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        color: Colours.mantle

        // the table's rule along its top, lit while pages are being drawn
        Rectangle {
            width: parent.width
            height: Tokens.t(2)
            color: PdfReader.queue.length > 0 || PdfReader.workers.some(w => w.running) ? Colours.ion : Colours.edge
        }

        ListView {
            id: view

            objectName: "pdfPages"
            anchors.fill: parent
            anchors.topMargin: Tokens.t(2)
            clip: true
            model: PdfReader.phase === "ready" ? PdfReader.pages : 0
            spacing: 0
            // a page either side made ahead of the scroll
            cacheBuffer: Math.round(height)
            contentWidth: Math.max(width, pane.maxW * pane.ppt + pane.side * 2)
            flickableDirection: Flickable.AutoFlickIfNeeded
            boundsBehavior: Flickable.StopAtBounds

            Coast {
                target: view
            }
            // Ctrl and the wheel zoom (and a pinch: `pincher`)
            WheelHandler {
                acceptedModifiers: Qt.ControlModifier
                onWheel: e => pane.zoom(e.angleDelta.y > 0 ? 1.1 : 1 / 1.1)
            }

            delegate: Item {
                id: sheet

                required property int index
                readonly property int page: index + 1
                readonly property var size: PdfReader.sizes[index] ?? {
                    w: 612,
                    h: 792
                }
                readonly property real pw: Math.round(size.w * pane.ppt)
                readonly property real ph: Math.round(size.h * pane.ppt)
                // the width it is drawn at, in device px
                readonly property int px: PdfReader.widthFor(page, pw * Screen.devicePixelRatio)
                readonly property string want: PdfReader.picture(page, px, PdfReader.renders)
                // the last picture drawn: kept while a new size is made
                property string have: ""
                onWantChanged: if (want !== "")
                    have = want
                onPxChanged: if (pxWas > 0 && pxWas !== px)
                    PdfReader.forget(page, pxWas)
                property int pxWas: 0
                Component.onCompleted: pxWas = px
                Component.onDestruction: PdfReader.forget(page, px)

                width: view.contentWidth
                height: ph + pane.gap

                Item {
                    id: paper

                    x: Math.max(pane.side, (view.width - sheet.pw) / 2)
                    y: pane.gap / 2
                    width: sheet.pw
                    height: sheet.ph

                    // the sheet waiting for its picture
                    Rectangle {
                        anchors.fill: parent
                        visible: pic.status !== Image.Ready
                        color: Colours.display
                        border.width: 1
                        border.color: Colours.edge

                        Txt {
                            anchors.centerIn: parent
                            text: PdfReader.broken(sheet.page, sheet.px, PdfReader.renders) ? "PAGE " + sheet.page + "  ·  COULD NOT BE DRAWN" : "PAGE " + sheet.page
                            label: true
                            color: PdfReader.broken(sheet.page, sheet.px, PdfReader.renders) ? Colours.hazard : Colours.displayLabel
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    Image {
                        id: pic

                        anchors.fill: parent
                        source: sheet.have
                        asynchronous: true
                        // (the pictures are on disk: memory holds only the
                        // pages in view)
                        cache: false
                        smooth: true
                        mipmap: true
                        visible: false
                    }
                    ShaderEffect {
                        anchors.fill: parent
                        visible: pic.status === Image.Ready
                        property variant source: pic
                        property real mode: pane.modeIndex
                        // dark mode's paper and ink: the scheme's darkest
                        // and its text, whichever way round the scheme is
                        property color paper: Colours.isLight ? Colours.text : Colours.mantle
                        property color ink: Colours.isLight ? Colours.crust : Colours.text
                        fragmentShader: Assets.url("shaders/ink.frag.qsb")
                    }
                    // a hairline round the sheet: in a dark mode the page is
                    // as dark as the table, and would have no edge
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -1
                        color: "transparent"
                        border.width: 1
                        border.color: Colours.edge
                    }
                    // the page in view, marked at the table's edge
                    Rectangle {
                        x: -Tokens.t(10)
                        width: Tokens.t(3)
                        height: parent.height
                        visible: sheet.page === pane.current
                        color: Colours.coolant
                    }
                }
            }
        }

        // nothing open, the tools missing, or Ctrl+O (over the pages: the
        // table dimmed under it)
        Rectangle {
            anchors.fill: parent
            visible: asker.visible && PdfReader.phase === "ready"
            color: Colours.alpha(Colours.crust, 0.75)

            MouseArea {
                anchors.fill: parent
                onClicked: {
                    pane.asking = false;
                    pane.back();
                }
            }
        }
        Column {
            id: asker

            anchors.centerIn: parent
            width: Math.min(parent.width - Tokens.t(80), Tokens.t(560))
            spacing: Tokens.t(10)
            visible: pane.asking || PdfReader.phase !== "ready" || PdfReader.toolsMissing

            Txt {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: PdfReader.toolsMissing ? "POPPLER IS NOT INSTALLED" : PdfReader.phase === "reading" ? "READING…" : PdfReader.phase === "error" ? "THIS DOCUMENT CANNOT BE SHOWN" : "OPEN A PDF"
                label: true
                color: PdfReader.toolsMissing || PdfReader.phase === "error" ? Colours.hazard : Colours.bright
                font.pixelSize: Tokens.font.small
                font.letterSpacing: Tokens.font.trackingWide
            }
            Txt {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: PdfReader.toolsMissing ? "The PDF reader draws pages with poppler's pdfinfo, pdftocairo and pdftotext, and none of them is on PATH. Install poppler (poppler-utils) and open the document again." : PdfReader.phase === "error" ? PdfReader.error : "Type a path here, BROWSE for one, open a .pdf from FUEL HANDLING (Shift+Enter, then Records room), or crit-shell ipc call pdf open <path>."
                color: Colours.text
                font.pixelSize: Tokens.font.small
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Tokens.t(8)
                visible: !PdfReader.toolsMissing

                SetField {
                    id: openLine

                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.t(400)
                    scratch: true
                    hint: "~/path/to/document.pdf"
                    Keys.onReturnPressed: PdfReader.load(text)
                    Keys.onEnterPressed: PdfReader.load(text)
                }
                Key {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "OPEN"
                    onClicked: PdfReader.load(openLine.text)
                }
                Key {
                    objectName: "pdfBrowse"
                    anchors.verticalCenter: parent.verticalCenter
                    text: "BROWSE"
                    onClicked: pane.browse()
                }
            }
        }
    }
}
