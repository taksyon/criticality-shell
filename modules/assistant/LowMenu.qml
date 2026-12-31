// modules/assistant/LowMenu.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// A low pane's keys (PaneState `low`): the bank's, by their words and what
// each is at, left to right on a plate that rises over the conversation
// from the key by the box, so that they cost no row of their own. A key
// with something to choose from turns the plate into that: its choices as
// keys, the agents, or the files to attach, with BACK at the top left. The
// key by the box, Escape on the first page, or a press anywhere else puts
// it down.
// From the box, the arrows and Tab go from key to key, Enter presses the
// one ringed, Escape goes back a page.
Item {
    id: lowMenu

    required property PaneState pane
    // the key it rises from, and the composer that is in, whose place
    // follows what is typed
    required property Item key
    required property Item composer
    // where the conversation starts: the header stays in sight over it
    property real ceiling: 0

    readonly property string page: lowMenu.pane.keysPage
    readonly property bool first: page === ""
    // (a list, read or picked from; the rest are keys)
    // (a Sheet, or the files' picker, which takes the keys the same way)
    readonly property Item list: page === "files" ? files : page === "agents" ? agents : null
    // the keys of the page, and the one the keyboard is on
    readonly property var entries: lowMenu.visible && list === null ? (first ? firstPage() : options.itemsOf(page)) : []
    property int current: 0

    function firstPage(): var {
        const talk = lowMenu.pane.talk;
        const running = talk.agentsRunning;
        return [
            {
                page: "files",
                label: "attach"
            },
            {
                page: "commands",
                label: "commands",
                enabled: talk.hasCommands
            },
            {
                page: "agents",
                label: running > 0 ? "agents " + running : "agents",
                enabled: talk.hasAgents,
                hue: running > 0 ? Colours.hazard : undefined
            },
            {
                page: "model",
                label: "model · " + (lowMenu.pane.ultraOn ? "ultra " : "") + (talk.modelName || "default")
            },
            {
                page: "effort",
                label: "effort · " + (talk.effort || "default"),
                enabled: talk.efforts.length > 1
            },
            {
                page: "mode",
                label: "mode · " + (talk.tools ? talk.mode : "no tools"),
                enabled: talk.tools,
                hue: talk.tools && talk.mode !== "manual" ? lowMenu.pane.modeHue(talk.mode) : undefined,
                lit: talk.tools && talk.mode !== "manual"
            },
            {
                dictate: true,
                label: Assistant.dictating === "rec" ? "stop dictating" : Assistant.dictating === "work" ? "writing it out" : "dictate",
                enabled: Assistant.dictating !== "work",
                hue: Assistant.dictating === "rec" ? Colours.accent : Colours.hazard,
                lit: Assistant.dictating !== ""
            }
        ];
    }
    function usable(i: int): bool {
        const it = entries[i];
        return !!it && !it.head && it.enabled !== false;
    }
    // to the next one that can be pressed, round from the last to the first
    function step(by: int): void {
        const n = entries.length;
        for (let k = 1, i = current; k <= n; k++) {
            i = (i + by + n) % n;
            if (usable(i)) {
                current = i;
                show();
                return;
            }
        }
    }
    // to the nearest key of the line over or under
    function line(by: int): void {
        const at = keys.itemAt(current);
        let best = -1, how = Infinity;
        for (let i = 0; at && i < entries.length; i++) {
            const it = keys.itemAt(i);
            const down = (it.y - at.y) * by;
            if (!usable(i) || down <= 1)
                continue;
            const far = down * 1000 + Math.abs(it.x + it.width / 2 - at.x - at.width / 2);
            if (far < how) {
                how = far;
                best = i;
            }
        }
        if (best >= 0)
            current = best;
        show();
    }
    function show(): void {
        const it = keys.itemAt(current);
        if (it)
            view.contentY = Math.max(0, Math.min(it.y, Math.max(view.contentY, it.y + it.height - view.height)));
    }
    // a page opened: at what is chosen now, or the first there is; the
    // first page again, at the key come back from
    property string from: ""
    onPageChanged: {
        const back = from;
        from = page;
        // (`first` may not know yet)
        Qt.callLater(home, page === "" ? back : "");
    }
    onVisibleChanged: if (visible)
        Qt.callLater(home, "")
    function home(back: string): void {
        if (!visible)
            return;
        if (list !== null) {
            list.current = -1;
            list.step(1);
            return;
        }
        view.contentY = 0;
        const at = entries.findIndex(it => first ? back !== "" && it.page === back : !it.head && it.lit && !it.aside);
        current = usable(at) ? at : -1;
        if (current < 0)
            step(1);
        show();
    }
    function press(i: int): void {
        const it = entries[i];
        if (!usable(i))
            return;
        if (it.dictate) {
            Assistant.dictate();
            lowMenu.pane.engage();
        } else if (it.page === "files") {
            lowMenu.pane.toggleSheet("files");
        } else if (it.page === "agents") {
            lowMenu.pane.toggleAgents();
        } else if (it.page) {
            lowMenu.pane.toggleMenu(it.page);
        } else if (it.command !== undefined || it.ultra !== undefined) {
            // (a command goes on being typed, and ultracode may ask first)
            lowMenu.pane.shutKeys();
            options.take(it);
            if (it.ultra === undefined)
                lowMenu.pane.engage();
        } else {
            // back to the keys, which say what is chosen now
            options.take(it);
            lowMenu.pane.backKeys();
            lowMenu.pane.engage();
        }
    }
    function keyPressed(event: var): bool {
        if (!visible || (event.modifiers & (Qt.ControlModifier | Qt.AltModifier)))
            return false;
        const shift = event.modifiers & Qt.ShiftModifier;
        switch (event.key) {
        case Qt.Key_Escape:
            if (first)
                lowMenu.pane.shutKeys();
            else
                lowMenu.pane.backKeys();
            return true;
        case Qt.Key_Up:
        case Qt.Key_Down:
            if (list !== null)
                list.step(event.key === Qt.Key_Up ? -1 : 1);
            else
                line(event.key === Qt.Key_Up ? -1 : 1);
            return true;
        case Qt.Key_Left:
        case Qt.Key_Right:
        case Qt.Key_Tab:
        case Qt.Key_Backtab:
            const by = event.key === Qt.Key_Left || event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && shift) ? -1 : 1;
            if (list !== null)
                list.step(by);
            else
                step(by);
            return true;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (shift)
                return false;
            if (list !== null) {
                list.enter();
            } else {
                Sounds.play("key-down", 0.7);
                press(current);
            }
            return true;
        }
        return false;
    }

    anchors.fill: parent
    visible: lowMenu.pane.keysUp && lowMenu.pane.shown
    z: 20

    BankOptions {
        id: options

        pane: lowMenu.pane
    }

    // a press anywhere but on the plate puts it down (the key by the box
    // too, which is under this)
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: {
            lowMenu.pane.shutKeys();
            lowMenu.pane.engage();
        }
        onWheel: wheel => wheel.accepted = true
    }

    Item {
        id: plate

        objectName: "lowMenu"
        // where its key is, in the pane (read again as either moves)
        readonly property point at: {
            lowMenu.visible;
            lowMenu.width;
            lowMenu.height;
            lowMenu.composer.height;
            lowMenu.key.y;
            return lowMenu.key.mapToItem(lowMenu, 0, 0);
        }
        readonly property real pad: Tokens.s(8)
        readonly property real gap: Tokens.s(6)
        readonly property real most: Math.max(Math.min(at.y - gap, Tokens.s(150)), at.y - gap - lowMenu.ceiling)
        readonly property real headed: head.visible ? head.height + Tokens.s(6) : 0
        readonly property real wanted: lowMenu.list !== null ? lowMenu.list.fullHeight : flow.height

        // as wide as its keys in one line, and on a page as wide as a list
        // and a choice's word on itself want, if the pane is
        width: Math.min(parent.width, Math.max(lowMenu.list !== null ? 0 : measure.width + pad * 2, lowMenu.first ? 0 : Tokens.s(560)))
        height: Math.min(most, wanted + headed + pad * 2 + Tokens.s(3))
        // (over its key; on a desk that is in the middle column)
        x: Math.max(0, Math.min(at.x, parent.width - width))
        y: at.y - gap - height

        // (its own presses stop here)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }
        CutBox {
            anchors.fill: parent
            tl: Tokens.s(8)
            br: Tokens.s(8)
            color: Colours.plateRaised
            borderColor: Colours.alpha(Colours.peach, 0.55)
        }
        // the lit strip along the top, and a tick at the foot over the key
        // it rose from
        Rectangle {
            x: Tokens.s(10)
            y: 1
            width: parent.width - Tokens.s(20)
            height: Tokens.s(2)
            color: Colours.peach
        }
        Rectangle {
            x: plate.at.x - plate.x + lowMenu.key.width / 2 - width / 2
            y: parent.height - height - 1
            width: Tokens.s(18)
            height: Tokens.s(2)
            color: Colours.alpha(Colours.peach, 0.7)
        }

        // a page's way back to the keys, and what it is
        Item {
            id: head

            readonly property real least: back.width + Tokens.s(10) + title.implicitWidth

            visible: !lowMenu.first
            x: plate.pad
            y: plate.pad + Tokens.s(3)
            width: parent.width - plate.pad * 2
            height: back.height

            Key {
                id: back

                objectName: "lowMenuBack"
                height: Tokens.s(26)
                cut: Tokens.s(4)
                strong: true
                icon: "arrow_back"
                iconSize: 14
                text: "BACK"
                fontSize: Tokens.font.tiny
                onClicked: {
                    lowMenu.pane.backKeys();
                    lowMenu.pane.engage();
                }
            }
            Txt {
                id: title

                x: back.width + Tokens.s(10)
                width: Math.max(0, parent.width - x)
                anchors.verticalCenter: back.verticalCenter
                text: lowMenu.list?.title ?? options.titleOf(lowMenu.page)
                label: true
                // (a path in it stays as it is spelt)
                font.capitalization: Font.MixedCase
                elide: lowMenu.list !== null ? Text.ElideLeft : Text.ElideRight
                color: Colours.peach
                font.pixelSize: Tokens.font.tiny
            }
        }

        Flickable {
            id: view

            visible: lowMenu.list === null
            x: plate.pad
            y: plate.pad + Tokens.s(3) + plate.headed
            width: parent.width - plate.pad * 2
            height: parent.height - y - plate.pad
            clip: true
            contentWidth: width
            contentHeight: flow.height
            boundsBehavior: Flickable.StopAtBounds

            Flow {
                id: flow

                width: view.width
                spacing: Tokens.s(6)

                Repeater {
                    id: keys

                    model: lowMenu.entries

                    Item {
                        id: slot

                        required property var modelData
                        required property int index
                        readonly property bool heading: !!modelData.head
                        readonly property bool ringed: lowMenu.current === index && lowMenu.usable(index)

                        // (a heading has a line to itself)
                        width: heading ? flow.width : Math.min(cap.implicitWidth, flow.width)
                        height: heading ? word.implicitHeight + Tokens.s(4) : cap.height

                        Txt {
                            id: word

                            visible: slot.heading
                            anchors.bottom: parent.bottom
                            text: slot.heading ? slot.modelData.label : ""
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                        Key {
                            id: cap

                            objectName: "lowMenuKey"
                            visible: !slot.heading
                            width: parent.width
                            height: Tokens.s(30)
                            cut: Tokens.s(4)
                            strong: true
                            text: slot.heading ? "" : slot.modelData.label
                            asWritten: slot.modelData.command !== undefined
                            fontSize: Tokens.font.small
                            enabled: slot.modelData.enabled !== false
                            latch: true
                            led: slot.modelData.hue !== undefined
                            ledLit: led
                            lit: !!slot.modelData.lit
                            lamp: slot.modelData.hue ?? Colours.peach
                            onHoveredChanged: if (hovered)
                                lowMenu.current = slot.index
                            onClicked: lowMenu.press(slot.index)
                        }
                        // the key the keyboard is on
                        Rectangle {
                            visible: slot.ringed
                            anchors.fill: parent
                            color: "transparent"
                            border.width: 1
                            border.color: Colours.peach
                        }
                    }
                }
            }
            Coast {
                target: view
            }
        }
        // what the ringed choice does, on the title's line
        Txt {
            id: hint

            readonly property var it: lowMenu.entries[lowMenu.current] ?? null

            objectName: "lowMenuHint"
            visible: head.visible && text !== "" && width > Tokens.s(40)
            x: head.x + head.least + Tokens.s(14)
            width: plate.width - x - plate.pad
            y: head.y + (head.height - height) / 2
            text: it?.detail ?? ""
            label: true
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignRight
            color: Colours.label
            font.pixelSize: Tokens.font.tiny
        }

        FileSheet {
            id: files

            pane: lowMenu.pane
            visible: lowMenu.page === "files"
            bare: true
            anchors.fill: view
        }
        AgentList {
            id: agents

            pane: lowMenu.pane
            visible: lowMenu.page === "agents"
            live: visible && lowMenu.visible
            bare: true
            anchors.fill: view
        }
    }

    // the keys in one line, to be as wide as
    Row {
        id: measure

        visible: false
        spacing: Tokens.s(6)

        Repeater {
            model: lowMenu.entries

            Key {
                required property var modelData

                visible: !modelData.head
                text: modelData.head ? "" : modelData.label
                asWritten: modelData.command !== undefined
                fontSize: Tokens.font.small
            }
        }
    }
}
