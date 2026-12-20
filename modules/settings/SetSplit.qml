// modules/settings/SetSplit.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services

// A splitter: panes side by side (or stacked), the dividers between them
// dragged to give one more room.
T.SplitView {
    id: root

    handle: Rectangle {
        id: grip

        implicitWidth: Tokens.t(7)
        implicitHeight: Tokens.t(7)
        color: T.SplitHandle.pressed ? Colours.surface1 : T.SplitHandle.hovered ? Colours.surface0 : Colours.crust

        Column {
            visible: root.orientation === Qt.Horizontal
            anchors.centerIn: parent
            spacing: 3

            Repeater {
                model: 5

                Rectangle {
                    width: 3
                    height: 3
                    color: grip.T.SplitHandle.pressed ? Colours.coolant : grip.T.SplitHandle.hovered ? Colours.overlay1 : Colours.surface2
                }
            }
        }
        Row {
            visible: root.orientation === Qt.Vertical
            anchors.centerIn: parent
            spacing: 3

            Repeater {
                model: 5

                Rectangle {
                    width: 3
                    height: 3
                    color: grip.T.SplitHandle.pressed ? Colours.coolant : grip.T.SplitHandle.hovered ? Colours.overlay1 : Colours.surface2
                }
            }
        }
    }
}
