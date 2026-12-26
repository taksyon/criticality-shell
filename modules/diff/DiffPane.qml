// modules/diff/DiffPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// THE CHANNEL CHECK: two files side by side, as two redundant channels are
// read against each other, the lines that disagree lit and the words that
// changed inside them lit brighter (services/ChannelCheck, DiffModel).
//   - CHANNEL A and CHANNEL B are the two paths; leave B empty to read A
//     against git (REVISION, HEAD when empty).
//   - One list holds both sides, so they scroll together. Shift+wheel,
//     Left and Right move along long lines.
//   - NEXT and PREV (n and N, F7 and Shift+F7, Alt+Down and Alt+Up) go
//     from change to change; the strip at the right shows where they all
//     are, and a click on it goes there.
//   - UNIFIED (u) puts the two in one column, removed lines over added.
//   - F5 compares again. Nothing is ever written to either file.
Item {
    id: pane

    readonly property var model: ChannelCheck.model
    readonly property bool hasRows: model.rows > 0
    // the first row in view, and the change it is in or after
    readonly property int topRow: Math.max(0, view.indexAt(Tokens.t(4), view.contentY + Tokens.t(4)))
    readonly property int here: {
        model.rows;
        return model.changeAt(topRow + 3);
    }
    // how far long lines are moved along, in pixels
    property real hx: 0
    readonly property real charWidth: metrics.advanceWidth("M")
    readonly property real lineHeight: Math.ceil(metrics.height) + Tokens.t(3)
    readonly property real gutter: charWidth * Math.max(3, String(Math.max(1, model.rows)).length) + Tokens.t(12)

    component Channel: Column {
        property alias label: tag.text
        property string value: ""
        property string hint: ""
        // a path: a key beside it asks the file picker
        property bool path: false
        signal picked(string text)

        spacing: Tokens.t(4)

        Txt {
            id: tag

            label: true
            font.pixelSize: Tokens.font.tiny
        }
        Row {
            id: line

            width: parent.width
            spacing: Tokens.t(6)

            SetField {
                width: line.width - (browse.visible ? browse.width + line.spacing : 0)
                value: line.parent.value
                hint: line.parent.hint
                onPicked: t => line.parent.picked(t)
            }
            BrowseKey {
                id: browse

                objectName: "browse " + line.parent.label
                visible: line.parent.path
                want: ({
                        caller: "diff",
                        title: "A file for " + line.parent.label.toLowerCase(),
                        path: line.parent.value
                    })
                onGot: answer => line.parent.picked(answer.path)
            }
        }
    }

    FontMetrics {
        id: metrics

        font.family: Tokens.font.fixed
        font.pixelSize: Tokens.font.small
    }

    function go(direction: int): void {
        const r = model.nextChange(topRow + 3, direction);
        if (r < 0)
            return;
        Sounds.play("tick");
        view.positionViewAtIndex(Math.max(0, r - 3), ListView.Beginning);
    }
    function along(by: real): void {
        hx = Math.max(0, hx + by);
    }
    // what comes back with the window after a restart (AppWindow.shows)
    function leaves(): var {
        return {
            down: downAt.at,
            along: hx
        };
    }
    function takes(c: var): void {
        downAt.go(Number(c.down));
        hx = Math.max(0, Number(c.along) || 0);
    }
    ScrollBack {
        id: downAt

        target: view
    }

    function focusView(): void {
        keys.forceActiveFocus();
    }

    Item {
        id: keys

        anchors.fill: parent
        focus: true
        Keys.onPressed: e => {
            const alt = e.modifiers & Qt.AltModifier;
            const shift = e.modifiers & Qt.ShiftModifier;
            if (e.key === Qt.Key_F5) {
                ChannelCheck.reload();
            } else if (e.key === Qt.Key_F7) {
                pane.go(shift ? -1 : 1);
            } else if (e.key === Qt.Key_N) {
                pane.go(shift ? -1 : 1);
            } else if (alt && e.key === Qt.Key_Down) {
                pane.go(1);
            } else if (alt && e.key === Qt.Key_Up) {
                pane.go(-1);
            } else if (e.key === Qt.Key_U) {
                ChannelCheck.unified = !ChannelCheck.unified;
            } else if (e.key === Qt.Key_Down) {
                view.contentY = Math.min(Math.max(0, view.contentHeight - view.height), view.contentY + pane.lineHeight);
            } else if (e.key === Qt.Key_Up) {
                view.contentY = Math.max(0, view.contentY - pane.lineHeight);
            } else if (e.key === Qt.Key_PageDown) {
                view.contentY = Math.min(Math.max(0, view.contentHeight - view.height), view.contentY + view.height * 0.9);
            } else if (e.key === Qt.Key_PageUp) {
                view.contentY = Math.max(0, view.contentY - view.height * 0.9);
            } else if (e.key === Qt.Key_Home) {
                view.positionViewAtBeginning();
            } else if (e.key === Qt.Key_End) {
                view.positionViewAtEnd();
            } else if (e.key === Qt.Key_Right) {
                pane.along(pane.charWidth * 8);
            } else if (e.key === Qt.Key_Left) {
                pane.along(-pane.charWidth * 8);
            } else {
                return;
            }
            e.accepted = true;
        }

        // ---- header ------------------------------------------------------
        Item {
            id: header

            x: Tokens.t(20)
            y: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            height: Tokens.t(44)

            Rectangle {
                width: Tokens.t(4)
                height: parent.height
                color: pane.model.status === "error" ? Colours.accent : pane.model.status === "working" ? Colours.hazard : Colours.ion
            }
            Column {
                x: Tokens.t(14)
                width: buttons.x - x - Tokens.t(12)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(3)

                Txt {
                    text: "CHANNEL CHECK"
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    width: parent.width
                    elide: Text.ElideRight
                    label: true
                    font.pixelSize: Tokens.font.tiny
                    color: pane.model.status === "error" ? Colours.accent : pane.model.status === "same" ? Colours.uranium : Colours.ion
                    text: {
                        const m = pane.model;
                        if (ChannelCheck.held !== "")
                            return "REPOSITORY HELD: " + ChannelCheck.held;
                        if (m.status === "error")
                            return m.error;
                        if (m.status === "working")
                            return "READING THE CHANNELS…";
                        if (m.status === "same")
                            return "CHANNELS AGREE  ·  " + m.rows + " LINES";
                        if (m.status === "ready")
                            return ["+" + m.added + "  −" + m.removed, m.changeCount + (m.changeCount === 1 ? " CHANGE" : " CHANGES"), m.changeCount > 0 && pane.here >= 0 ? "AT " + (pane.here + 1) + " OF " + m.changeCount : ""].filter(s => s).join("  ·  ");
                        return "NO CHANNELS SET";
                    }
                }
            }
            Row {
                id: buttons

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(8)

                Key {
                    width: Tokens.t(76)
                    height: Tokens.t(36)
                    text: "PREV"
                    enabled: pane.model.changeCount > 0
                    onClicked: pane.go(-1)
                }
                Key {
                    width: Tokens.t(76)
                    height: Tokens.t(36)
                    text: "NEXT"
                    enabled: pane.model.changeCount > 0
                    onClicked: pane.go(1)
                }
                Key {
                    width: Tokens.t(96)
                    height: Tokens.t(36)
                    text: "UNIFIED"
                    latch: true
                    led: true
                    lit: ChannelCheck.unified
                    lamp: Colours.ion
                    onClicked: {
                        Sounds.play("tab");
                        ChannelCheck.unified = !ChannelCheck.unified;
                    }
                }
                Key {
                    width: Tokens.t(96)
                    height: Tokens.t(36)
                    text: "RELOAD"
                    led: true
                    lit: pane.model.status === "working"
                    lamp: Colours.hazard
                    onClicked: {
                        Sounds.play("tab");
                        ChannelCheck.reload();
                    }
                }
            }
        }

        // ---- the channels --------------------------------------------------
        Row {
            id: fields

            x: Tokens.t(20)
            anchors.top: header.bottom
            anchors.topMargin: Tokens.t(14)
            width: parent.width - Tokens.t(40)
            spacing: Tokens.t(12)

            readonly property real fieldWidth: (width - revField.width - spacing * 2) / 2

            Channel {
                width: fields.fieldWidth
                label: "CHANNEL A"
                path: true
                value: ChannelCheck.left
                hint: "a file or folder"
                onPicked: t => ChannelCheck.left = ChannelCheck.plain(t)
            }
            Channel {
                width: fields.fieldWidth
                label: "CHANNEL B"
                path: true
                value: ChannelCheck.right
                hint: "a second one, or empty to read A against git"
                onPicked: t => ChannelCheck.right = ChannelCheck.plain(t)
            }
            Channel {
                id: revField

                width: Tokens.t(150)
                label: "REVISION"
                enabled: ChannelCheck.right === ""
                opacity: enabled ? 1 : 0.4
                value: ChannelCheck.revision
                hint: "HEAD"
                onPicked: t => ChannelCheck.revision = t.trim()
            }
        }

        // ---- column titles ---------------------------------------------------
        Item {
            id: titles

            x: Tokens.t(20)
            anchors.top: fields.bottom
            anchors.topMargin: Tokens.t(14)
            width: view.width
            height: Tokens.t(26)

            Repeater {
                model: ChannelCheck.unified ? 1 : 2

                Item {
                    id: title

                    required property int index
                    readonly property bool isA: index === 0

                    x: isA ? 0 : titles.width / 2
                    width: ChannelCheck.unified ? titles.width : titles.width / 2
                    height: titles.height

                    CutBox {
                        anchors.fill: parent
                        anchors.rightMargin: title.isA && !ChannelCheck.unified ? Tokens.t(2) : 0
                        tr: Tokens.t(8)
                        color: Colours.plate
                        borderColor: title.isA ? Colours.alpha(Colours.accent, 0.6) : Colours.alpha(Colours.uranium, 0.6)
                    }
                    Txt {
                        x: Tokens.t(10)
                        width: parent.width - Tokens.t(20)
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideMiddle
                        font.pixelSize: Tokens.font.tiny
                        color: Colours.bright
                        text: ChannelCheck.unified ? "A  " + (pane.model.leftTitle || "NONE") + "   →   B  " + (pane.model.rightTitle || "NONE") : (title.isA ? "A  " + (pane.model.leftTitle || "NONE") : "B  " + (pane.model.rightTitle || "NONE"))
                    }
                }
            }
        }

        // ---- the rows --------------------------------------------------------
        ListView {
            id: view

            objectName: "diffRows"
            x: Tokens.t(20)
            anchors.top: titles.bottom
            anchors.topMargin: Tokens.t(4)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Tokens.t(16)
            width: parent.width - Tokens.t(40) - strip.width - Tokens.t(8)
            clip: true
            model: pane.model
            boundsBehavior: Flickable.StopAtBounds
            reuseItems: true
            cacheBuffer: 0
            T.ScrollBar.vertical: SetScrollBar {}

            Coast {
                target: view
            }
            WheelHandler {
                acceptedModifiers: Qt.ShiftModifier
                onWheel: e => pane.along(-(e.angleDelta.y || e.angleDelta.x) / 120 * pane.charWidth * 6)
            }
            TapHandler {
                onTapped: pane.focusView()
            }

            delegate: DiffRow {
                width: view.width
                height: pane.lineHeight
                gutter: pane.gutter
                charWidth: pane.charWidth
                hx: pane.hx
                unified: ChannelCheck.unified
            }
        }

        // where the changes are, the whole file's length
        Rectangle {
            id: strip

            anchors.right: parent.right
            anchors.rightMargin: Tokens.t(20)
            anchors.top: view.top
            anchors.bottom: view.bottom
            width: Tokens.t(14)
            color: Colours.display
            border.width: 1
            border.color: Colours.displayEdge

            Repeater {
                model: pane.model.overview

                Rectangle {
                    required property var modelData

                    x: 1
                    width: strip.width - 2
                    y: 1 + modelData.at * (strip.height - 2)
                    height: Math.max(Tokens.t(2), modelData.len * (strip.height - 2))
                    color: modelData.kind === "add" ? Colours.uranium : modelData.kind === "del" ? Colours.accent : Colours.hazard
                }
            }
            // what is in view
            Rectangle {
                visible: pane.hasRows
                x: 0
                width: strip.width
                y: view.contentHeight > 0 ? view.contentY / view.contentHeight * strip.height : 0
                height: view.contentHeight > 0 ? Math.max(Tokens.t(6), Math.min(1, view.height / view.contentHeight) * strip.height) : 0
                color: Colours.alpha(Colours.coolant, 0.15)
                border.width: 1
                border.color: Colours.coolant
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: m => {
                    Sounds.play("tick");
                    const row = Math.floor(m.y / strip.height * pane.model.rows);
                    view.positionViewAtIndex(Math.max(0, Math.min(pane.model.rows - 1, row - 3)), ListView.Beginning);
                    pane.focusView();
                }
            }
        }

        // nothing to show: what to do
        Column {
            anchors.centerIn: view
            visible: !pane.hasRows && pane.model.status !== "working"
            spacing: Tokens.t(8)

            Txt {
                anchors.horizontalCenter: parent.horizontalCenter
                text: ChannelCheck.held !== "" ? "REPOSITORY HELD" : pane.model.status === "error" ? "CHANNEL FAULT" : "NO SIGNAL"
                color: ChannelCheck.held !== "" ? Colours.hazard : pane.model.status === "error" ? Colours.accent : Colours.label
                font.pixelSize: Tokens.font.large
                font.letterSpacing: Tokens.font.trackingWide
            }
            Txt {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, view.width - Tokens.t(40))
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                color: Colours.label
                font.pixelSize: Tokens.font.small
                // (held: the repository names programs of its own, which git
                // would run to compare; services/GitTrust)
                text: ChannelCheck.held !== "" ? ChannelCheck.held + " runs programs of its own, which git would start to compare. Nothing has run. Trust it in CONFIGURATION CONTROL to compare it." : pane.model.status === "error" ? pane.model.error : "Put a file on channel A, and a second on channel B or nothing to read it against git. Two files picked in FUEL HANDLING go here with Compare."
            }
            Key {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: ChannelCheck.held !== ""
                width: Tokens.t(330)
                height: Tokens.t(40)
                icon: "verified_user"
                text: "OPEN IN CONFIGURATION CONTROL"
                onClicked: GitConsole.show(ChannelCheck.held)
            }
        }
    }
}
