// modules/files/FileProps.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// PROPERTIES of what is picked (Alt+Enter, i with vim keys): for one thing
// its kind, where a link points, its size (a folder's is counted in the
// background, links not followed, and can be stopped by closing this), its
// dates, owner and mode, which the nine keys change; for several, how many
// and how much. Escape closes it.
Item {
    id: root

    property var paths: []
    property var facts: ({})
    property var sum: null
    property int sumTicket: 0
    property int factTicket: 0
    required property var fmt
    readonly property bool open: paths.length > 0

    signal closed

    visible: open
    function show(ps: var): void {
        stop();
        paths = ps;
        facts = {};
        sum = null;
        if (ps.length === 0)
            return;
        if (ps.length === 1)
            factTicket = Files.ops.describe(ps[0]);
        sumTicket = Files.ops.measure(ps);
        closeKey.forceActiveFocus();
    }
    function stop(): void {
        if (sumTicket !== 0)
            Files.ops.stop(sumTicket);
        if (factTicket !== 0)
            Files.ops.stop(factTicket);
        sumTicket = 0;
        factTicket = 0;
    }
    function close(): void {
        if (!open)
            return;
        stop();
        paths = [];
        closed();
    }
    Connections {
        target: Files.ops

        function onDescribed(ticket: int, facts: var): void {
            if (ticket === root.factTicket) {
                root.factTicket = 0;
                root.facts = facts;
            }
        }
        function onMeasured(ticket: int, sum: var): void {
            if (ticket !== root.sumTicket)
                return;
            root.sum = sum;
            if (sum.done)
                root.sumTicket = 0;
        }
        // a chmod landed: read the mode again
        function onFinished(id: int, kind: string): void {
            if (kind === "chmod" && root.open && root.paths.length === 1)
                root.factTicket = Files.ops.describe(root.paths[0]);
        }
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape || event.key === Qt.Key_I || event.key === Qt.Key_Q) {
            close();
            event.accepted = true;
        } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)
            event.accepted = false;
    }

    Rectangle {
        anchors.fill: parent
        color: Colours.base
        border.width: 1
        border.color: Colours.coolant

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onWheel: wheel => wheel.accepted = true
        }
    }
    Flickable {
        id: flick

        anchors.fill: parent
        anchors.margins: Tokens.t(16)
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Coast {
            target: flick
        }

        Column {
            id: col

            width: flick.width
            spacing: Tokens.t(8)

            Item {
                width: parent.width
                height: closeKey.height

                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "PROPERTIES"
                    label: true
                    color: Colours.coolant
                    font.pixelSize: Tokens.font.small
                }
                SetButton {
                    id: closeKey

                    anchors.right: parent.right
                    glyph: "close"
                    text: "CLOSE  ESC"
                    onClicked: root.close()
                    Keys.onReturnPressed: clicked()
                }
            }
            Txt {
                width: parent.width
                text: root.paths.length === 1 ? (root.facts.name ?? Files.base(root.paths[0])) : root.paths.length + " items"
                color: Colours.bright
                font.pixelSize: Tokens.font.body
                font.weight: Font.Bold
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 3
                elide: Text.ElideRight
            }
            Fact {
                label: "In"
                value: root.paths.length > 0 ? root.fmt.shortDir(Files.dirOf(root.paths[0])) : ""
            }
            Fact {
                label: "Kind"
                value: root.facts.error ? "" : root.paths.length !== 1 ? "" : ((root.facts.link ? "link to a " : "") + (root.facts.kind ?? "")) + (root.facts.mimeName ? " · " + root.facts.mimeName : "")
            }
            Fact {
                label: "Type"
                value: root.facts.mime ?? ""
            }
            Fact {
                label: "Points at"
                value: root.facts.link ? (root.facts.linkTarget ?? "") + (root.facts.broken ? "  (not there)" : "") : ""
                ink: root.facts.broken ? Colours.accent : Colours.text
            }
            Fact {
                label: "Size"
                value: root.sum ? root.fmt.size(root.sum.bytes) + (root.sum.items > 1 ? " in " + root.sum.items + " items" : "") + (root.sum.done ? "" : " · counting…") : "counting…"
            }
            Fact {
                label: "Changed"
                value: root.facts.modified ? Qt.formatDateTime(root.facts.modified, "dd MMM yyyy hh:mm:ss") : ""
            }
            Fact {
                label: "Status changed"
                value: root.facts.changed ? Qt.formatDateTime(root.facts.changed, "dd MMM yyyy hh:mm:ss") : ""
            }
            Fact {
                label: "Read"
                value: root.facts.accessed ? Qt.formatDateTime(root.facts.accessed, "dd MMM yyyy hh:mm:ss") : ""
            }
            Fact {
                label: "Owner"
                value: root.facts.owner ? root.facts.owner + " : " + root.facts.group : ""
            }
            Fact {
                label: "Trouble"
                value: root.facts.error ?? ""
                ink: Colours.accent
            }

            // the mode: who may read, write and run it
            Column {
                visible: root.facts.mode !== undefined
                width: parent.width
                spacing: Tokens.t(6)

                Txt {
                    text: "MODE  " + (root.facts.mode !== undefined ? ("0000" + root.facts.mode.toString(8)).slice(-4) : "") + (root.facts.mine ? "" : "  ·  not yours to change")
                    label: true
                    font.pixelSize: Tokens.font.tiny
                    color: Colours.label
                }
                Repeater {
                    model: [
                        {
                            who: "Owner",
                            shift: 6
                        },
                        {
                            who: "Group",
                            shift: 3
                        },
                        {
                            who: "Others",
                            shift: 0
                        }
                    ]

                    Row {
                        id: who

                        required property var modelData

                        spacing: Tokens.t(6)

                        Txt {
                            width: Tokens.t(64)
                            anchors.verticalCenter: parent.verticalCenter
                            text: who.modelData.who
                            font.pixelSize: Tokens.font.small
                            color: Colours.text
                        }
                        Repeater {
                            model: [
                                {
                                    name: "READ",
                                    bit: 4
                                },
                                {
                                    name: "WRITE",
                                    bit: 2
                                },
                                {
                                    name: root.facts.dir ? "ENTER" : "RUN",
                                    bit: 1
                                }
                            ]

                            SetButton {
                                required property var modelData
                                readonly property int mask: modelData.bit << who.modelData.shift
                                readonly property bool on: ((root.facts.mode ?? 0) & mask) !== 0

                                enabled: !!root.facts.mine
                                glyph: on ? "check_box" : "check_box_outline_blank"
                                text: modelData.name
                                implicitHeight: Tokens.t(30)
                                onClicked: Files.ops.chmod(root.paths, (root.facts.mode ?? 0) ^ mask)
                                Keys.onReturnPressed: clicked()
                            }
                        }
                    }
                }
            }
        }
    }

    component Fact: Item {
        id: fact

        required property string label
        required property string value
        property color ink: Colours.text
        // "STATUS CHANGED" at any text size
        readonly property real labelW: Math.round(Tokens.font.tiny * 12)

        width: parent.width
        height: Math.max(factLabel.implicitHeight, factValue.implicitHeight)
        visible: value !== ""

        Txt {
            id: factLabel

            width: fact.labelW - Tokens.t(8)
            text: fact.label
            label: true
            font.pixelSize: Tokens.font.tiny
            color: Colours.label
        }
        Txt {
            id: factValue

            x: fact.labelW
            width: parent.width - x
            text: fact.value
            color: fact.ink
            font.pixelSize: Tokens.font.small
            wrapMode: Text.WrapAnywhere
        }
    }
}
