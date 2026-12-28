// modules/emoji/EmojiPicker.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The glyph register: an emoji and Unicode symbol picker on a plate driven
// up out of the bottom frame, where the launcher comes out. EMOJI / SYMBOLS
// (or Ctrl+Tab) switch tables; it opens on the one used last. Type to search
// (names and CLDR keywords), arrows pick, Enter puts it in the window you
// were typing in (and on the clipboard), Shift+Enter only copies; Escape or
// a click elsewhere puts it away. The keys along the top jump to a group,
// the clock key to the recent ones (where it opens); the swatches set the
// skin tone. Opened with criticality:emoji / criticality:symbols or
// `ipc call emoji toggle` / `ipc call emoji symbols`.
Item {
    id: root

    required property real leftEdge
    required property real thickness

    property bool isOpen: false
    // the table on show: "emoji", "symbols" or "nerd" (Nerd Fonts' glyphs)
    readonly property string mode: Emoji.mode
    // not emoji: one colour, drawn in a text face, groups keyed by a glyph
    readonly property bool symbols: mode !== "emoji"
    readonly property bool nerd: mode === "nerd"
    readonly property string face: nerd ? Emoji.nerdFamily : symbols ? Tokens.font.sans : Emoji.fontFamily
    readonly property var reg: Emoji.register(mode)
    onIsOpenChanged: if (isOpen)
        Emoji.want(mode)
    onModeChanged: if (isOpen)
        Emoji.want(mode)
    readonly property alias hitbox: clipper
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    readonly property real frameEdge: height - thickness
    readonly property real homeX: Math.round(Math.max(width / 2, leftEdge + bodyWidth / 2 + gusset + 2))
    // as far left and right as its middle can be dragged: clear of the
    // frame's cut corners, unless its own place is not
    readonly property real endGap: PlateSizes.endGap(width - leftEdge - thickness - bodyWidth - gusset * 2, 2)
    readonly property real leastX: Math.min(homeX, leftEdge + bodyWidth / 2 + gusset + endGap)
    readonly property real mostX: Math.max(homeX, width - thickness - bodyWidth / 2 - gusset - endGap)
    // where the operator dragged it along the frame, if they did (the
    // frame's mover, through its `placing`; kept in PlateSizes)
    readonly property real centreX: PlateSizes.place("emoji", "x", leastX, mostX, homeX)
    readonly property var placing: {
        const half = bodyWidth / 2 + gusset + 1;
        return {
            axis: "x",
            edge: "bottom",
            at: centreX - half,
            from: leastX - half,
            to: mostX - half,
            home: homeX - half
        };
    }

    // 0 in the frame .. 1 out; driven by `Drive`, never bound
    property real reveal: 0
    // past its stop (a stroke that overshoots: the rail it runs on now
    // doesn't): the plate is that much taller for the moment, so it stays
    // joined to the frame while its top (and what's on it) overshoots
    readonly property real past: Math.max(0, reveal - 1) * bodyHeight
    readonly property real bodyWidth: console_.width + gap * 2
    readonly property real bodyHeight: console_.height + gap * 2

    // emoji.columns across and emoji.rows high, unless the operator
    // dragged its sides or its top (the frame's grips, through its
    // `sizing`; kept in PlateSizes): 8 to 28 glyphs across and 3 to 14
    // rows, in whole cells, and no more than the screen has room for
    readonly property int mostColumns: Math.max(8, Math.min(28, Math.floor((width - leftEdge - thickness - gusset * 2 - gap * 2 - Tokens.s(8)) / cell)))
    readonly property int mostRows: Math.max(3, Math.min(14, Math.floor((height - thickness * 2 - Tokens.s(24) - gap * 2 - gridBox.y - footer.height - Tokens.s(10)) / cell)))
    readonly property int columns: Math.max(8, Math.min(mostColumns, Math.round(PlateSizes.width("emoji", cell * Math.max(8, Math.min(28, Config.emoji.columns))) / cell)))
    readonly property int rows: Math.max(3, Math.min(mostRows, Math.round(PlateSizes.height("emoji", cell * Math.max(3, Math.min(14, Config.emoji.rows))) / cell)))
    // whole px, so the glyphs sit on the pixel grid at any UI scale
    readonly property real cell: Tokens.s(46)
    // the groups start a row each: padded again for the new width, on
    // the glyph that was picked
    onColumnsChanged: {
        if (!isOpen || searching)
            return;
        const was = results[grid.currentIndex] ?? null;
        refresh();
        const i = was ? results.indexOf(was) : -1;
        if (i >= 0)
            grid.currentIndex = i;
    }
    // A size set in the settings after one was dragged is the newer word:
    // the dragged one is let go, or the setting would do nothing
    Connections {
        target: Config.emoji

        function onColumnsChanged(): void {
            PlateSizes.reset("emoji", "w");
        }
        function onRowsChanged(): void {
            PlateSizes.reset("emoji", "h");
        }
    }
    // for the frame's grips (its `sizing` in ShellPlates): the sides give
    // the glyphs across (both move, as it stays centred), the top the rows.
    // The body lies between the gussets that brace it into the frame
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
            width: cell * columns,
            height: cell * rows,
            least: [cell * 8, cell * 3],
            most: [cell * mostColumns, cell * mostRows]
        })

    // what the grid shows: the search's results, or the recent ones and
    // then the whole table
    // (browsing, each group starts a row of its own: the rest of the row
    // before it is padded with nulls, so a jump puts the group's first cell
    // top left, and the top row says which group is on show)
    property var results: []
    property int recentCount: 0
    // where each group starts in `results`
    property var groupIndex: []
    readonly property bool searching: search.text.trim().length > 0

    readonly property var groupIcons: ({
            "Smileys": "mood",
            "People": "emoji_people",
            "Nature": "pets",
            "Food": "restaurant",
            "Travel": "flight",
            "Activities": "sports_soccer",
            "Objects": "lightbulb",
            "Symbols": "emoji_symbols",
            "Flags": "flag"
        })
    // the group the top of the grid is in (-1 the recent ones)
    readonly property int groupAtTop: {
        if (searching || grid.count === 0)
            return -2;
        const i = grid.indexAt(4, grid.contentY + 4);
        if (i < 0)
            return -2;
        if (i < recentCount)
            return -1;
        return results[i]?.group ?? -2;
    }

    // the group whose key is lit: the one last jumped to, until the grid is
    // scrolled (a group near the end can't scroll to the top, so the top
    // row alone would light the one before it), then the one at the top
    property int jumpedTo: -2
    property bool jumping: false
    readonly property int litGroup: jumpedTo > -2 ? jumpedTo : groupAtTop

    // `m`: the table to open on; "" keeps the last one
    function open(m: string): void {
        if (m)
            Emoji.setMode(m);
        search.text = "";
        refresh();
        isOpen = true;
        Stacking.raise("emoji");
        search.forceActiveFocus();
        strike.restart();
    }

    function close(): void {
        isOpen = false;
    }

    // `m` as for open; asked for the other table while open, it switches
    function toggle(m: string): void {
        if (isOpen && (!m || m === mode))
            close();
        else if (isOpen)
            setMode(m);
        else
            open(m);
    }

    function setMode(m: string): void {
        Emoji.setMode(m);
        refresh();
        search.forceActiveFocus();
    }

    function refresh(): void {
        if (searching) {
            recentCount = 0;
            results = reg.query(search.text);
        } else {
            const out = [];
            const pad = () => {
                while (out.length % root.columns !== 0)
                    out.push(null);
            };
            for (const e of reg.recentEntries())
                out.push(e);
            pad();
            recentCount = out.length;
            const starts = [];
            const all = reg.entries;
            for (let g = 0; g < reg.groups.length; g++) {
                starts.push(out.length);
                const end = reg.groupStart[g + 1] ?? all.length;
                for (let i = reg.groupStart[g]; i < end; i++)
                    out.push(all[i]);
                pad();
            }
            groupIndex = starts;
            results = out;
        }
        grid.currentIndex = results.length > 0 ? 0 : -1;
        grid.positionViewAtBeginning();
        jumpedTo = -2;
    }

    function pick(index: int, insert: bool): void {
        const e = results[index];
        if (!e)
            return;
        close();
        Emoji.pick(e, insert);
    }

    // by cells; the padding at the end of a group's last row is passed over
    function move(by: int): void {
        if (results.length === 0)
            return;
        let i = Math.max(0, Math.min(results.length - 1, grid.currentIndex + by));
        if (!results[i]) {
            let j = i;
            if (by === 1)
                while (j < results.length && !results[j])
                    j++;
            if (by !== 1 || j >= results.length)
                for (j = i; j > 0 && !results[j]; j--) {}
            i = j;
        }
        grid.currentIndex = i;
    }

    function jump(group: int): void {
        if (searching)
            search.text = "";
        const i = group < 0 ? 0 : groupIndex[group] ?? 0;
        jumping = true;
        grid.positionViewAtIndex(i, GridView.Beginning);
        grid.currentIndex = i;
        jumping = false;
        jumpedTo = group;
    }

    Connections {
        target: root.reg

        function onEntriesChanged(): void {
            if (root.isOpen)
                root.refresh();
        }
    }

    Drive {
        target: root
        open: root.isOpen
        stroke: Tokens.anim.launcherStroke
        kick: kick
        axis: "y"
        outward: -1
        onLanded: lock.hit()
        onReleased: lock.release()
    }

    Item {
        id: clipper

        x: root.centreX - root.bodyWidth / 2 - root.gusset - 1
        y: root.frameEdge + 1 - height
        width: root.bodyWidth + root.gusset * 2 + 2
        height: (root.bodyHeight + 2) * root.reveal
        clip: true
        visible: root.reveal > 0

        Item {
            id: drawer

            x: 1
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
                y: root.bodyHeight + root.past - 0.25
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
                cutStart: Tokens.s(12)
                cutEnd: Tokens.s(26)
                notchAt: 0.22
                accent: Colours.uranium
            }

            Item {
                id: console_

                x: root.gusset + root.gap
                y: root.gap
                width: root.cell * root.columns
                height: footer.y + footer.height

                PowerOn {
                    id: strike

                    target: console_
                }

                // GLYPH REGISTER ......................... 1,900 GLYPHS
                Item {
                    id: header

                    width: parent.width
                    height: Tokens.s(26)

                    Rectangle {
                        width: Tokens.s(3)
                        height: Tokens.s(20)
                        anchors.verticalCenter: parent.verticalCenter
                        color: Colours.uranium
                    }
                    Txt {
                        x: Tokens.s(12)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "GLYPH REGISTER"
                        color: Colours.text
                        font.pixelSize: Tokens.font.body
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.s(6)

                        Txt {
                            anchors.verticalCenter: parent.verticalCenter
                            rightPadding: Tokens.s(6)
                            text: root.reg.entries.length + " GLYPHS"
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                        Key {
                            width: Tokens.s(84)
                            height: Tokens.s(26)
                            text: "EMOJI"
                            fontSize: Tokens.font.tiny
                            latch: true
                            lit: root.mode === "emoji"
                            lamp: Colours.uranium
                            onClicked: root.setMode("emoji")
                        }
                        Key {
                            width: Tokens.s(84)
                            height: Tokens.s(26)
                            text: "SYMBOLS"
                            fontSize: Tokens.font.tiny
                            latch: true
                            lit: root.mode === "symbols"
                            lamp: Colours.uranium
                            onClicked: root.setMode("symbols")
                        }
                        Key {
                            width: Tokens.s(44)
                            height: Tokens.s(26)
                            text: "NF"
                            fontSize: Tokens.font.tiny
                            latch: true
                            lit: root.nerd
                            lamp: Colours.uranium
                            onClicked: root.setMode("nerd")
                        }
                    }
                }

                // the search line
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
                        borderColor: search.activeFocus ? Colours.alpha(Colours.uranium, 0.6) : Colours.edgeStrong
                    }

                    TextReach {
                        field: search
                    }
                    Txt {
                        id: prompt

                        x: Tokens.s(14)
                        anchors.verticalCenter: parent.verticalCenter
                        text: ">"
                        color: Colours.uranium
                        font.pixelSize: Tokens.font.large
                        font.weight: Font.Bold
                    }

                    TextInput {
                        id: search
                        TextScroll {}

                        Keys.forwardTo: [searchVim]

                        VimField {
                            id: searchVim

                            out: root.isOpen
                        }

                        anchors.left: prompt.right
                        anchors.leftMargin: Tokens.s(10)
                        anchors.right: count.left
                        anchors.rightMargin: Tokens.s(10)
                        anchors.verticalCenter: parent.verticalCenter
                        color: Colours.bright
                        selectionColor: Colours.alpha(Colours.uranium, 0.4)
                        selectedTextColor: Colours.bright
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.large
                        clip: true
                        cursorDelegate: Rectangle {
                            width: Tokens.s(9)
                            color: Colours.uranium
                            opacity: blink.on ? 0.85 : 0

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
                            const ctrl = event.modifiers & Qt.ControlModifier;
                            const shift = event.modifiers & Qt.ShiftModifier;
                            if (event.key === Qt.Key_Escape)
                                root.close();
                            else if (ctrl && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab))
                                root.setMode(Emoji.modes[(Emoji.modes.indexOf(root.mode) + (shift ? Emoji.modes.length - 1 : 1)) % Emoji.modes.length]);
                            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                root.pick(grid.currentIndex, !shift);
                            else if (event.key === Qt.Key_Right || (ctrl && event.key === Qt.Key_L))
                                root.move(1);
                            else if (event.key === Qt.Key_Left && search.cursorPosition === 0 || (ctrl && event.key === Qt.Key_H))
                                root.move(-1);
                            else if (event.key === Qt.Key_Down || (ctrl && (event.key === Qt.Key_J || event.key === Qt.Key_N)))
                                root.move(root.columns);
                            else if (event.key === Qt.Key_Up || (ctrl && (event.key === Qt.Key_K || event.key === Qt.Key_P)))
                                root.move(-root.columns);
                            else if (event.key === Qt.Key_Tab)
                                root.jump(Math.min(root.reg.groups.length - 1, Math.max(-1, root.litGroup) + 1));
                            else if (event.key === Qt.Key_Backtab)
                                root.jump(Math.max(root.recentCount > 0 ? -1 : 0, root.litGroup - 1));
                            else if (event.key === Qt.Key_PageDown)
                                root.move(root.columns * root.rows);
                            else if (event.key === Qt.Key_PageUp)
                                root.move(-root.columns * root.rows);
                            else
                                return;
                            event.accepted = true;
                        }

                        Txt {
                            visible: search.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: "SEARCH THE REGISTER"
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
                        text: !root.searching ? "" : root.results.length === 0 ? "NO MATCH" : root.results.length + " FOUND"
                        label: true
                        color: root.results.length === 0 ? Colours.accent : Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                // the group keys, and the skin tone swatches
                Item {
                    id: selectors

                    y: field.y + field.height + Tokens.s(10)
                    width: parent.width
                    height: Tokens.s(34)

                    Row {
                        spacing: Tokens.s(4)

                        // the recent ones: where the register opens
                        Key {
                            enabled: root.reg.recent.length > 0
                            width: Tokens.s(38)
                            height: Tokens.s(34)
                            icon: "history"
                            tip: "Used lately"
                            iconSize: 17
                            latch: true
                            lit: root.litGroup === -1
                            lamp: Colours.uranium
                            onClicked: root.jump(-1)
                        }
                        Repeater {
                            model: root.reg.groups

                            // emoji groups by an icon, symbol groups by one
                            // of their own
                            Key {
                                required property string modelData
                                required property int index

                                width: Tokens.s(38)
                                height: Tokens.s(34)
                                icon: root.symbols ? "" : root.groupIcons[modelData] ?? "category"
                                tip: modelData
                                text: root.symbols ? root.reg.legends[index] ?? "" : ""
                                fontSize: Tokens.font.px(16)
                                iconSize: 17
                                latch: true
                                lit: root.litGroup === index
                                lamp: Colours.uranium
                                onClicked: root.jump(index)
                            }
                        }
                    }

                    Row {
                        visible: !root.symbols
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.s(4)

                        Repeater {
                            // none, then light .. dark (Fitzpatrick 1-2 .. 6)
                            model: ["#f4c430", "#f7dece", "#f3d2a2", "#d5ab88", "#af7e57", "#7c533e"]

                            Rectangle {
                                id: swatch

                                required property string modelData
                                required property int index
                                readonly property bool on: Emoji.tone === index

                                width: Tokens.s(16)
                                height: Tokens.s(16)
                                rotation: 45
                                color: modelData
                                border.color: on ? Colours.bright : swatchMouse.containsMouse ? Colours.overlay1 : Colours.crust
                                border.width: on ? 2 : 1
                                scale: on ? 1 : 0.8

                                Behavior on scale {
                                    Anim {
                                        duration: Tokens.anim.fast
                                    }
                                }

                                MouseArea {
                                    id: swatchMouse

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Sounds.play("tick");
                                        Emoji.setTone(swatch.index);
                                    }
                                }
                            }
                        }
                    }
                }

                Item {
                    id: gridBox

                    y: selectors.y + selectors.height + Tokens.s(8)
                    width: parent.width
                    height: root.cell * root.rows

                    Rectangle {
                        anchors.fill: parent
                        color: Colours.alpha(Colours.crust, 0.5)
                        border.color: Colours.edge
                        border.width: 1
                    }

                    GridView {
                        id: grid

                        anchors.fill: parent
                        clip: true
                        model: root.results
                        cellWidth: root.cell
                        cellHeight: root.cell
                        boundsBehavior: Flickable.StopAtBounds
                        // no sliding highlight; the cell lights itself
                        highlightFollowsCurrentItem: false
                        cacheBuffer: root.cell * 4
                        onCurrentIndexChanged: if (currentIndex >= 0)
                            positionViewAtIndex(currentIndex, GridView.Contain)
                        onContentYChanged: if (!root.jumping)
                            root.jumpedTo = -2

                        delegate: Cell {}

                        Coast {
                            target: grid
                        }
                    }

                    // how far down the register you are
                    Rectangle {
                        visible: grid.contentHeight > grid.height
                        x: parent.width - 2
                        y: grid.visibleArea.yPosition * parent.height
                        width: 2
                        height: Math.max(Tokens.s(12), grid.visibleArea.heightRatio * parent.height)
                        color: Colours.alpha(Colours.uranium, 0.6)
                    }

                    Txt {
                        anchors.centerIn: parent
                        visible: root.results.length === 0
                        text: root.reg.loaded ? "NO GLYPH ON FILE" : "REGISTER UNAVAILABLE"
                        label: true
                        font.pixelSize: Tokens.font.small
                        color: Colours.engraving
                    }
                }

                // the one picked, by name and code point
                Item {
                    id: footer

                    readonly property var current: root.results[grid.currentIndex] ?? null

                    y: gridBox.y + gridBox.height + Tokens.s(10)
                    width: parent.width
                    height: Tokens.s(34)

                    Text {
                        id: big

                        textFormat: Text.PlainText
                        anchors.verticalCenter: parent.verticalCenter
                        width: Tokens.s(34)
                        horizontalAlignment: Text.AlignHCenter
                        text: footer.current ? Emoji.shown(footer.current) : ""
                        font.family: root.face
                        // (with the box, as the glyphs in the cells go with theirs)
                        font.pixelSize: Tokens.s(26)
                        color: Colours.bright
                    }
                    Column {
                        x: big.width + Tokens.s(10)
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x - hints.width - Tokens.s(16)
                        spacing: 2

                        Txt {
                            width: parent.width
                            text: footer.current?.name ?? ""
                            label: true
                            elide: Text.ElideRight
                            color: Colours.text
                            font.pixelSize: Tokens.font.tiny
                        }
                        Txt {
                            width: parent.width
                            text: {
                                if (!footer.current)
                                    return "";
                                const s = Emoji.shown(footer.current);
                                const cps = [];
                                for (const ch of s) {
                                    const cp = ch.codePointAt(0);
                                    if (cp !== 0xfe0f && cp !== 0x200d)
                                        cps.push("U+" + cp.toString(16).toUpperCase().padStart(4, "0"));
                                }
                                return cps.join(" ");
                            }
                            elide: Text.ElideRight
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    Txt {
                        id: hints

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: Config.emoji.type ? "↵ INSERT   ⇧↵ COPY   ESC ABORT" : "↵ COPY   ESC ABORT"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }

            RailLock {
                id: lock

                x: root.gusset
                width: root.bodyWidth
                height: drawer.height
                plate: slab
                tone: Colours.uranium
                fade: drawer
            }
        }
    }

    component Cell: Item {
        id: cellItem

        required property var modelData
        required property int index
        readonly property bool current: GridView.isCurrentItem

        width: root.cell
        height: root.cell

        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            color: cellItem.current ? Colours.alpha(Colours.uranium, 0.14) : mouse.containsMouse ? Colours.alpha(Colours.overlay0, 0.25) : "transparent"
            border.color: cellItem.current ? Colours.alpha(Colours.uranium, 0.6) : "transparent"
            border.width: 1
        }
        // the recent ones are marked off from the table
        Rectangle {
            visible: cellItem.index < root.recentCount && !!cellItem.modelData
            x: Tokens.s(3)
            y: Tokens.s(3)
            width: Tokens.s(4)
            height: Tokens.s(4)
            color: Colours.uranium
            opacity: 0.6
        }
        Text {
            anchors.centerIn: parent
            text: cellItem.modelData ? Emoji.shown(cellItem.modelData) : ""
            textFormat: Text.PlainText
            font.family: root.face
            font.pixelSize: Math.round(root.cell * (root.symbols ? 0.5 : 0.56))
            color: cellItem.current ? Colours.bright : Colours.text
        }
        MouseArea {
            id: mouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            enabled: !!cellItem.modelData
            onClicked: m => root.pick(cellItem.index, !(m.modifiers & Qt.ShiftModifier))
        }
    }
}
