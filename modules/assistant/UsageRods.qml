// modules/assistant/UsageRods.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// How much of the plan is used, on rods: a line for each figure there is
// (UsageFigures), at the foot of the assistant desk's left column. In a low
// window the figures stand in one line without their rods.
Item {
    id: usage

    required property PaneState pane
    readonly property bool flat: usage.pane.low

    objectName: "usageRods"
    // (the plan is Claude's)
    visible: figures.any && usage.pane.talk.engine === "claude"
    height: visible ? lines.height + Tokens.s(8) : 0

    UsageFigures {
        id: figures

        shown: usage.pane.shown
    }
    Rectangle {
        width: parent.width
        height: 1
        color: Colours.edge
    }
    Flow {
        id: lines

        y: Tokens.s(8)
        width: parent.width
        spacing: usage.flat ? Tokens.s(12) : Tokens.s(5)

        Repeater {
            model: figures.all

            Item {
                id: line

                required property var modelData

                objectName: "usageLine"
                width: usage.flat ? name.implicitWidth + Tokens.s(6) + share.implicitWidth : lines.width
                height: name.implicitHeight

                Txt {
                    id: name

                    width: usage.flat ? implicitWidth : Tokens.s(52)
                    elide: Text.ElideRight
                    text: line.modelData.name
                    label: true
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                }
                RodBar {
                    visible: !usage.flat
                    x: Tokens.s(56)
                    width: Math.max(0, share.x - x - Tokens.s(8))
                    height: Tokens.s(5)
                    anchors.verticalCenter: name.verticalCenter
                    cells: 16
                    value: line.modelData.used
                    colour: line.modelData.hue
                    animate: false
                }
                Txt {
                    id: share

                    anchors.right: parent.right
                    width: usage.flat ? implicitWidth : Math.max(implicitWidth, Tokens.s(34))
                    horizontalAlignment: Text.AlignRight
                    text: line.modelData.share
                    label: true
                    color: line.modelData.hue
                    font.pixelSize: Tokens.font.tiny
                }
                HoverHandler {
                    id: over
                }
                SetTip {
                    source: over
                    want: over.hovered
                    y: -height - Tokens.s(6)
                    text: line.modelData.tip
                }
            }
        }
    }
}
