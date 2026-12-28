// modules/popouts/LampsPanel.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components

// AUXILIARY LAMPS: the lamps scripts have lit on the bar (services/Lamps.qml),
// each with what it says and since when. The key at a lamp's end puts it out.
Panel {
    id: root

    title: "Auxiliary Lamps"
    tag: Lamps.lamps.length + " LIT"
    accent: Colours.coolant

    function tone(level: string): color {
        return level === "error" ? Colours.accent : level === "warn" ? Colours.hazard : level === "ok" ? Colours.uranium : Colours.coolant;
    }

    ColumnLayout {
        width: Tokens.s(300)
        spacing: Tokens.s(6)

        Repeater {
            model: Lamps.lamps

            Item {
                id: row

                required property var modelData

                Layout.fillWidth: true
                implicitHeight: Tokens.s(44)

                CutBox {
                    anchors.fill: parent
                    tl: Tokens.s(4)
                    br: Tokens.s(4)
                    color: Colours.lampFill(root.tone(row.modelData.level))
                    borderColor: Colours.alpha(root.tone(row.modelData.level), 0.6)
                }
                Icon {
                    id: glyph

                    x: Tokens.s(10)
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.icon
                    size: 20
                    fill: 1
                    color: root.tone(row.modelData.level)
                }
                Column {
                    anchors.left: glyph.right
                    anchors.leftMargin: Tokens.s(10)
                    anchors.right: off.left
                    anchors.rightMargin: Tokens.s(8)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    Txt {
                        width: parent.width
                        text: row.modelData.text || row.modelData.key
                        elide: Text.ElideRight
                        color: Colours.bright
                        font.pixelSize: Tokens.font.small
                    }
                    Txt {
                        width: parent.width
                        text: row.modelData.key.toUpperCase() + " · " + row.modelData.level.toUpperCase() + " · SINCE " + Qt.formatDateTime(new Date(row.modelData.at), new Date(row.modelData.at).toDateString() === new Date().toDateString() ? "hh:mm" : "d MMM hh:mm")
                        elide: Text.ElideRight
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
                Key {
                    id: off

                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.s(6)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.s(28)
                    height: Tokens.s(26)
                    cut: Tokens.s(4)
                    icon: "close"
                    tip: "Put this lamp out"
                    iconSize: 14
                    onClicked: Lamps.clear(row.modelData.key)
                }
            }
        }

        Txt {
            Layout.fillWidth: true
            text: "crit-shell ipc call lamps set <key> <icon> <level> <text>"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny - 1
            wrapMode: Text.WrapAnywhere
        }
    }
}
