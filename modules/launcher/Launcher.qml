pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.services
import qs.components

// Launch control: a plate driven up out of the bottom of the frame with a
// search line and the installed applications. Type to search; arrows, Tab
// or Ctrl+J/K pick; Enter launches; Escape (or a click elsewhere) puts it
// away. The apps launched most come first. Opened with the global shortcut
// criticality:launcher, `ipc call launcher toggle`, or from the lit slot in
// the bottom frame below it: click it, or take hold and drag the plate up.
Item {
    id: root

    required property real leftEdge
    required property real thickness

    property bool isOpen: false
    readonly property alias hitbox: clipper
    readonly property alias handle: handle
    readonly property real gusset: Math.max(8, Config.border.rounding)
    readonly property real gap: 14
    readonly property real frameEdge: height - thickness
    // centred on the screen, not on the room right of the bar; kept clear
    // of the bar should the screen be too narrow for that
    readonly property real centreX: Math.round(Math.max(width / 2, leftEdge + bodyWidth / 2 + gusset + 2))

    // 0 in the frame .. 1 out; driven by `drive`, never bound
    property real reveal: 0
    readonly property real bodyWidth: console_.width + gap * 2
    readonly property real bodyHeight: console_.height + gap * 2

    readonly property int rowHeight: 46
    readonly property int shown: Math.max(3, Config.launcher.shown)

    property var results: []
    // a line starting with ":" is a command (CommandDeck)
    readonly property bool commanding: search.text.startsWith(":")

    function open(): void {
        if (!Config.launcher.enabled)
            return;
        prepare();
        isOpen = true;
        search.forceActiveFocus();
        strike.restart();
    }

    // open on a given command line (`ipc call launcher command wallpaper`)
    function openWith(text: string): void {
        if (!isOpen)
            open();
        search.text = text;
        search.cursorPosition = text.length;
    }

    // a fresh search, ready to come out
    function prepare(): void {
        search.text = "";
        refresh();
        pointerAt = null;
    }

    // Where the pointer was last seen over the list, on screen. Qt sends
    // hover moves when the plate slides under a pointer that's standing
    // still; only a real move should pick a row.
    property var pointerAt: null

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
        driver.drive();
        if (out)
            search.forceActiveFocus();
    }

    function close(): void {
        isOpen = false;
    }

    function toggle(): void {
        if (isOpen)
            close();
        else
            open();
    }

    function refresh(): void {
        if (commanding) {
            results = [];
            return;
        }
        results = Apps.query(search.text);
        list.currentIndex = results.length > 0 ? 0 : -1;
        list.positionViewAtBeginning();
    }

    function launch(index: int): void {
        if (commanding) {
            deck.activate(-1);
            return;
        }
        const e = results[index];
        if (!e)
            return;
        close();
        Apps.launch(e);
    }

    function move(by: int): void {
        if (commanding) {
            deck.move(0, by);
            return;
        }
        if (results.length === 0)
            return;
        list.currentIndex = Math.max(0, Math.min(results.length - 1, list.currentIndex + by));
    }

    // the catalogue changes when apps are installed
    Connections {
        target: Apps

        function onEntriesChanged(): void {
            if (root.isOpen)
                root.refresh();
        }
    }

    Drive {
        id: driver

        target: root
        open: root.isOpen
        stroke: Tokens.anim.launcherStroke
        kick: kick
        axis: "y"
        outward: -1
    }

    // The slot in the bottom frame: a lit strip with a glow above it, slowly
    // breathing, brighter under the pointer. Click to open or shut; press and
    // drag up to pull the plate out by hand.
    Item {
        id: handle

        readonly property bool on: Config.launcher.enabled && Config.launcher.handle && root.thickness > 0
        // breathes like a standby lamp, on the shared ambient tick (Pulse);
        // a touch, a hover or the open plate holds it at a fixed level. Only
        // the hand-over between the two eases: an animation fed by the
        // breath itself would never settle, and redraw every frame.
        readonly property real breath: on && !root.isOpen && Pulse.running ? Pulse.wave(3.5, 0.4, 0.75) : 0.55
        readonly property bool holding: grip.pressed || root.dragging || grip.containsMouse || root.isOpen
        property real level: grip.pressed || root.dragging ? 1 : grip.containsMouse ? 0.85 : 0.55
        property real hold: holding ? 1 : 0
        readonly property real glow: !on ? 0 : hold * level + (1 - hold) * breath

        Behavior on level {
            NumberAnimation { duration: 160 }
        }
        Behavior on hold {
            NumberAnimation { duration: 160 }
        }

        x: root.centreX - width / 2
        y: root.frameEdge
        // zero-sized when off, so the input mask lets the edge through
        width: on ? 240 : 0
        height: on ? root.thickness : 0

        // the glow, cast up over the screen above the slot: a radial fade
        // in a half disc, squashed flat along the edge
        Shape {
            id: glowShape

            readonly property real reach: 40

            visible: handle.on
            x: -50
            y: -height
            width: handle.width + 100
            height: width / 2
            opacity: handle.glow
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeWidth: -1
                fillGradient: RadialGradient {
                    centerX: glowShape.width / 2
                    centerY: glowShape.height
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
            transform: Scale {
                origin.y: glowShape.height
                yScale: glowShape.reach / glowShape.height * (0.6 + 0.4 * handle.glow)
            }
        }

        // the slot machined into the frame, and the strip lit in it
        Rectangle {
            visible: handle.on
            anchors.centerIn: parent
            width: parent.width - 40
            height: Math.min(4, parent.height - 2)
            color: Colours.surface0
            border.color: Colours.edge
            border.width: 1

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                color: Colours.accent
                opacity: 0.25 + 0.75 * handle.glow
            }
        }
        // end stops either side of the slot
        Repeater {
            model: handle.on ? 2 : 0

            Rectangle {
                required property int index

                x: index === 0 ? 12 : handle.width - 16
                anchors.verticalCenter: parent.verticalCenter
                width: 4
                height: 4
                rotation: 45
                color: Colours.surface1
                border.color: Colours.overlay0
                border.width: 0.6
            }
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
            // a bit taller than the frame, up into the glow
            anchors.topMargin: -4
            enabled: handle.on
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
                else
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

        Item {
            id: drawer

            x: 1
            // its frame side stays on the frame edge; the rest rises out
            y: root.frameEdge - root.bodyHeight * root.reveal - clipper.y
            width: root.bodyWidth + root.gusset * 2
            height: root.bodyHeight

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the plate joins it
            Rectangle {
                y: root.bodyHeight - 0.25
                width: parent.width
                height: 1.5
                color: Colours.frame
            }
            // and keeps the frame's own row the frame's colour while the
            // plate moves: its knock at the end stop would otherwise push
            // the plate's edge into the frame for an instant (a grey strip)
            Rectangle {
                z: 10
                y: root.frameEdge - clipper.y - drawer.y - kick.y
                width: parent.width
                height: 1
                color: Colours.frame
            }

            MachinedPlate {
                edge: "bottom"
                along: root.bodyWidth
                out: root.bodyHeight
                gusset: root.gusset
                cutStart: 26
                cutEnd: 12
                notchAt: 0.78
                accent: Colours.accent
            }

            Item {
                id: console_

                x: root.gusset + root.gap
                y: root.gap
                width: 640
                height: header.height + field.height + listBox.height + footer.height + 30

                PowerOn {
                    id: strike

                    target: console_
                }

                // LAUNCH CONTROL ......................... 142 PROGRAMS
                Item {
                    id: header

                    width: parent.width
                    height: 20

                    Rectangle {
                        width: 3
                        height: parent.height
                        color: root.commanding ? Colours.hazard : Colours.accent
                    }
                    Txt {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.commanding ? deck.title : "LAUNCH CONTROL"
                        color: Colours.text
                        font.pixelSize: Tokens.font.body
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Txt {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.commanding ? deck.tally : Apps.entries.length + " PROGRAMS"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                // the command line
                Item {
                    id: field

                    y: header.height + 10
                    width: parent.width
                    height: 38

                    CutBox {
                        anchors.fill: parent
                        tl: 8
                        br: 8
                        color: Colours.frame
                        borderColor: search.activeFocus ? Colours.alpha(root.commanding ? Colours.hazard : Colours.accent, 0.6) : Colours.edgeStrong
                    }

                    Txt {
                        id: prompt

                        x: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: ">"
                        color: root.commanding ? Colours.hazard : Colours.accent
                        font.pixelSize: Tokens.font.large
                        font.weight: Font.Bold
                    }

                    TextInput {
                        id: search

                        anchors.left: prompt.right
                        anchors.leftMargin: 10
                        anchors.right: count.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        color: Colours.bright
                        selectionColor: Colours.alpha(Colours.accent, 0.4)
                        selectedTextColor: Colours.bright
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.large
                        clip: true
                        // a block cursor that blinks like a terminal's
                        cursorDelegate: Rectangle {
                            width: 9
                            color: Colours.accent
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
                            if (event.key === Qt.Key_Escape)
                                root.close();
                            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                root.launch(list.currentIndex);
                            else if (root.commanding && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab))
                                deck.move(event.key === Qt.Key_Tab ? 1 : -1, 0);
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

                        Txt {
                            visible: search.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: "ENTER PROGRAM DESIGNATION"
                            label: true
                            font.pixelSize: Tokens.font.small
                            color: Colours.engraving
                        }
                    }

                    Txt {
                        id: count

                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        // empty, it says how to reach the commands
                        text: search.text.length === 0 ? "TYPE : FOR COMMANDS" : root.commanding ? "" : root.results.length === 0 ? "NO MATCH" : root.results.length + " FOUND"
                        label: true
                        color: search.text.length === 0 ? Colours.alpha(Colours.engraving, 0.75) : root.results.length === 0 ? Colours.accent : Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                Item {
                    id: listBox

                    y: field.y + field.height + 10
                    width: parent.width
                    height: root.rowHeight * root.shown

                    CommandDeck {
                        id: deck

                        anchors.fill: parent
                        visible: root.commanding
                        query: root.commanding ? search.text : ""
                        rowHeight: root.rowHeight
                        onComplete: t => {
                            search.text = t;
                            search.cursorPosition = t.length;
                        }
                    }

                    ListView {
                        id: list

                        anchors.fill: parent
                        visible: !root.commanding
                        clip: true
                        model: root.results
                        boundsBehavior: Flickable.StopAtBounds
                        // keyboard moves keep the current row on screen
                        onCurrentIndexChanged: if (currentIndex >= 0)
                            positionViewAtIndex(currentIndex, ListView.Contain)

                        delegate: Row_ {}
                    }

                    // a rod at the right edge: how far down the list you are
                    Rectangle {
                        visible: !root.commanding && list.contentHeight > list.height
                        x: parent.width - 2
                        y: list.visibleArea.yPosition * parent.height
                        width: 2
                        height: Math.max(12, list.visibleArea.heightRatio * parent.height)
                        color: Colours.alpha(Colours.accent, 0.6)
                    }

                    Txt {
                        anchors.centerIn: parent
                        visible: !root.commanding && root.results.length === 0
                        text: "NO PROGRAM ON FILE"
                        label: true
                        font.pixelSize: Tokens.font.small
                        color: Colours.engraving
                    }
                }

                Item {
                    id: footer

                    y: listBox.y + listBox.height + 10
                    width: parent.width
                    height: 14

                    Rectangle {
                        y: -5
                        width: parent.width
                        height: 1
                        color: Colours.edge
                    }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.commanding ? deck.keys : "↑↓ SELECT   ↵ LAUNCH   ESC ABORT"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    Txt {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        readonly property int at: root.commanding ? (deck.count > 0 ? deck.currentIndex : -1) : list.currentIndex
                        text: (root.commanding ? "SLOT " : "ROUTE ") + (at + 1).toString().padStart(2, "0")
                        visible: at >= 0
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }
        }
    }

    component Row_: Item {
        id: row

        required property DesktopEntry modelData
        required property int index
        readonly property bool current: ListView.isCurrentItem
        readonly property string iconPath: Quickshell.iconPath(modelData?.icon ?? "", true)

        width: ListView.view.width
        height: root.rowHeight

        Rectangle {
            anchors.fill: parent
            anchors.rightMargin: 6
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

            x: 12
            anchors.verticalCenter: parent.verticalCenter
            text: (row.index + 1).toString().padStart(2, "0")
            color: row.current ? Colours.accent : Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }

        Item {
            id: iconBox

            x: 38
            anchors.verticalCenter: parent.verticalCenter
            width: 28
            height: 28

            IconImage {
                anchors.fill: parent
                visible: row.iconPath.length > 0
                source: row.iconPath
                asynchronous: true
            }
            Icon {
                anchors.centerIn: parent
                visible: row.iconPath.length === 0
                text: "apps"
                size: 22
                color: Colours.label
            }
        }

        Column {
            anchors.left: iconBox.right
            anchors.leftMargin: 12
            anchors.right: tags.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Txt {
                width: parent.width
                text: row.modelData?.name ?? ""
                elide: Text.ElideRight
                font.family: Tokens.font.sans
                font.weight: Font.Normal
                font.pixelSize: Tokens.font.px(15)
                color: row.current ? Colours.bright : Colours.text
            }
            Txt {
                width: parent.width
                visible: text.length > 0
                text: row.modelData?.genericName || row.modelData?.comment || ""
                elide: Text.ElideRight
                label: true
                font.pixelSize: Tokens.font.tiny
                color: row.current ? Colours.alpha(Colours.accent, 0.9) : Colours.engraving
            }
        }

        Row {
            id: tags

            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Txt {
                visible: row.modelData?.runInTerminal ?? false
                text: "TERM"
                label: true
                font.pixelSize: Tokens.font.tiny
                color: Colours.coolant
            }
            Txt {
                visible: row.current
                text: "EXEC ↵"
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
                if (root.pointerMoved(mapToItem(root, m.x, m.y)))
                    list.currentIndex = row.index;
            }
            onClicked: root.launch(row.index)
        }
    }
}
