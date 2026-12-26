// modules/sysmon/SysmonRow.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// A row of a plate of the parameter display: a label and its value, or the
// cells of a table, over a bar as long as the share it is of its whole. A
// click copies the value, or the cells with tabs between them.
Item {
    id: row

    // (the roles of SystemRows)
    required property string label
    required property string value
    required property int level
    required property real fill
    required property list<string> cells

    property color ink: Colours.text
    // the widths of the cells
    property var spans: []

    signal picked(text: string)

    objectName: "sysmonRow"

    Rectangle {
        anchors.fill: parent
        anchors.bottomMargin: 1
        visible: hand.containsMouse
        color: Colours.alpha(Colours.text, 0.07)
    }
    Rectangle {
        y: 1
        width: Math.round(row.width * Math.max(0, Math.min(1, row.fill)))
        height: row.height - 3
        visible: row.fill > 0
        color: Colours.alpha(row.level > 0 ? row.ink : Colours.coolant, 0.16)
    }

    Txt {
        id: name

        x: Tokens.t(4)
        width: Math.min(implicitWidth, row.width * 0.6)
        anchors.verticalCenter: parent.verticalCenter
        visible: row.cells.length === 0
        text: row.label
        label: true
        elide: Text.ElideRight
        color: Colours.label
        font.pixelSize: Tokens.font.tiny
    }
    Txt {
        anchors.right: parent.right
        anchors.rightMargin: Tokens.t(4)
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, row.width - name.width - Tokens.t(18))
        horizontalAlignment: Text.AlignRight
        visible: row.cells.length === 0
        text: row.value
        elide: Text.ElideRight
        color: row.ink
        font.family: Tokens.font.fixed
        font.pixelSize: Tokens.font.small
    }
    Row {
        anchors.verticalCenter: parent.verticalCenter

        Repeater {
            // (by count: the cells' texts change at every read, and a model
            // of the texts would make them all again)
            model: row.cells.length

            Txt {
                required property int index

                width: row.spans[index] ?? 0
                leftPadding: index === 0 ? Tokens.t(4) : 0
                rightPadding: Tokens.t(4)
                horizontalAlignment: index === 0 ? Text.AlignLeft : Text.AlignRight
                text: row.cells[index] ?? ""
                elide: Text.ElideRight
                color: index === 0 && row.level === 0 ? Colours.label : row.ink
                font.family: Tokens.font.fixed
                font.pixelSize: Tokens.font.small
            }
        }
    }
    MouseArea {
        id: hand

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: row.picked(row.cells.length > 0 ? row.cells.join("\t") : row.value)
    }
}
