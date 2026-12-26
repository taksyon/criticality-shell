// modules/shiftlog/ClearTime.qml
import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The foot of a cleared card's report, at its right end: TIME TO CLEAR,
// how long the work itself took (the order's `spent`, free text), beside
// the time the tag hung for, which the shift log works out by itself. A
// click on it, or on the box where it would be, opens a line to write it
// in: Enter keeps it, and so does leaving the line; Escape leaves it as it
// was. The words typed are the pane's (`draft`), since a card is made again
// under them when another order changes.
Item {
    id: root

    // as it is kept ("" for none), whether it is being written, and what
    // is typed for it
    property string value: ""
    property bool writing: false
    property string draft: ""
    signal begin
    signal edited(string text)
    // done with it: kept or not, and whether the line was left for
    // something else (which then has the keyboard)
    signal end(bool save, bool left)

    implicitHeight: Tokens.t(26)

    // (the keyboard gone to something else in the window: with the window
    // itself behind another, the line waits as it is, and is looked at
    // again when the window is back)
    readonly property bool inFront: Window.active
    function leave(): void {
        if (root.writing && line.item && !line.item.activeFocus && root.inFront)
            root.end(true, true);
    }
    onInFrontChanged: if (inFront)
        Qt.callLater(root.leave)

    Row {
        anchors.right: parent.right
        height: parent.height
        spacing: Tokens.t(6)

        Icon {
            anchors.verticalCenter: parent.verticalCenter
            text: "timer"
            size: Tokens.ti(13)
            color: Colours.displayLabel
        }
        Txt {
            id: name

            anchors.verticalCenter: parent.verticalCenter
            text: "TIME TO CLEAR"
            label: true
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.tiny
        }
        // the time, or the empty box that asks for it
        Rectangle {
            objectName: "cardSpentBox"
            visible: !root.writing
            width: Math.min(spent.implicitWidth + Tokens.t(7) * 2, root.width - name.width - Tokens.t(13 + 6 * 2))
            height: parent.height
            color: over.containsMouse ? Colours.alpha(Colours.displayCoolant, 0.12) : "transparent"
            border.width: 1
            border.color: over.containsMouse ? Colours.displayCoolant : Colours.displayEdge

            Txt {
                id: spent

                objectName: "cardSpent"
                anchors.verticalCenter: parent.verticalCenter
                x: Tokens.t(7)
                width: parent.width - x * 2
                elide: Text.ElideRight
                text: root.value !== "" ? root.value.toUpperCase() : "NOT WRITTEN"
                label: true
                color: root.value !== "" ? Colours.displayHazard : Colours.displayLabel
                font.family: Tokens.font.mono
                font.pixelSize: Tokens.font.tiny
            }
            MouseArea {
                id: over

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.begin()
            }
            SetTip {
                want: over.containsMouse
                text: "How long the work itself took: click to write it"
            }
        }
        Loader {
            id: line

            active: root.writing
            visible: active

            sourceComponent: SetField {
                objectName: "cardSpentField"
                width: Math.min(Tokens.t(190), root.width - name.width - Tokens.t(13 + 6 * 2))
                scratch: true
                hint: "40 min, 2 h"
                maximumLength: ShiftLog.estimateLength
                Component.onCompleted: {
                    text = root.draft;
                    forceActiveFocus();
                    cursorPosition = length;
                }
                onTextEdited: root.edited(text)
                onAccepted: root.end(true, false)
                Keys.onEscapePressed: root.end(false, false)
                onActiveFocusChanged: if (!activeFocus)
                    Qt.callLater(root.leave)
            }
        }
    }
}
