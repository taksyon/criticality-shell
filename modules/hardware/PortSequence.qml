// modules/hardware/PortSequence.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// What was heard at each numbered port, one under the other, once the
// round behind the machine is done. A port that was passed over puts all
// that came after it one out: drag what was heard to the port it was in,
// and what is in its way moves on.
Column {
    id: root

    readonly property var wizard: Ports.deskWizard
    readonly property var rows: wizard.sequence
    property int held: 0
    property real pull: 0
    // the row it is over
    readonly property int over: held === 0 ? -1 : Math.max(0, Math.min(rows.length - 1, rows.findIndex(r => r.key === held) + Math.round(pull / (Tokens.t(32) + spacing))))

    spacing: Tokens.t(4)

    Repeater {
        model: root.rows.length

        Item {
            id: line

            required property int index
            readonly property var row: root.rows[index] ?? ({})

            objectName: "heardRow"
            width: root.width
            height: Tokens.t(32)
            z: root.held === row.key ? 1 : 0

            CutBox {
                anchors.fill: parent
                tr: Tokens.t(6)
                color: Colours.plate
                borderColor: root.over === line.index ? Colours.bright : line.row.linked ? Colours.coolant : Colours.edge
            }
            Txt {
                x: Tokens.t(10)
                width: Tokens.t(26)
                anchors.verticalCenter: parent.verticalCenter
                text: line.row.number ?? ""
                color: Colours.ion
                font.pixelSize: Tokens.font.body
                font.weight: Font.Bold
            }
            Txt {
                id: where

                x: Tokens.t(40)
                width: parent.width * 0.5 - x
                anchors.verticalCenter: parent.verticalCenter
                text: `${line.row.label ?? ""}  ·  ${line.row.module ?? ""}`
                elide: Text.ElideRight
                color: Colours.text
                font.pixelSize: Tokens.font.small
            }
            CutBox {
                objectName: "heardTag"
                x: where.x + where.width + Tokens.t(10)
                y: Tokens.t(3) + (root.held === line.row.key ? root.pull : 0)
                width: leave.x - x - Tokens.t(8)
                height: parent.height - Tokens.t(6)
                tl: Tokens.t(5)
                br: Tokens.t(5)
                color: line.row.linked ? Colours.plateRaised : "transparent"
                borderColor: line.row.linked ? Colours.coolant : "transparent"

                Txt {
                    x: Tokens.t(10)
                    width: parent.width - 2 * x
                    anchors.verticalCenter: parent.verticalCenter
                    text: line.row.linked ? line.row.heard || "Linked" : line.row.passed ? "Left out" : "Nothing heard"
                    elide: Text.ElideRight
                    color: line.row.linked ? Colours.coolant : Colours.label
                    font.pixelSize: Tokens.font.small
                }
                MouseArea {
                    property real from: 0

                    anchors.fill: parent
                    enabled: line.row.linked === true
                    preventStealing: true
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    onPressed: e => {
                        from = mapToItem(root, e.x, e.y).y;
                        root.pull = 0;
                        root.held = line.row.key;
                    }
                    onPositionChanged: e => root.pull = mapToItem(root, e.x, e.y).y - from
                    onCanceled: root.held = 0
                    onReleased: {
                        const key = root.held, to = root.rows[root.over]?.key ?? 0;
                        root.held = 0;
                        root.pull = 0;
                        if (to > 0 && to !== key) {
                            Sounds.play("drop");
                            root.wizard.moveHeard(key, to);
                        }
                    }
                }
            }
            SetToolButton {
                id: leave

                anchors.right: parent.right
                anchors.rightMargin: Tokens.t(6)
                anchors.verticalCenter: parent.verticalCenter
                glyph: line.row.linked ? "link_off" : line.row.passed ? "undo" : "block"
                tip: line.row.linked ? "That is wrong: forget it, and do this port again" : line.row.passed ? "Take it in again" : "Leave this port out of the round"
                onClicked: line.row.linked ? root.wizard.unlink(line.row.key) : root.wizard.leaveOut(line.row.key)
            }
        }
    }
}
