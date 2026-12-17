import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A tooltip: a small plate under the pointer's control.
T.ToolTip {
    id: tip

    // (never wider than this: a long one wraps)
    property real wide: Tokens.s(340)

    x: 0
    y: (parent?.height ?? 0) + Tokens.s(6)
    implicitWidth: Math.min(wide, probe.implicitWidth + leftPadding + rightPadding + 1)
    implicitHeight: body.implicitHeight + topPadding + bottomPadding
    padding: Tokens.s(7)
    leftPadding: Tokens.s(9)
    rightPadding: Tokens.s(9)
    delay: 550
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutsideParent | T.Popup.CloseOnReleaseOutsideParent
    margins: Tokens.s(6)

    Txt {
        id: probe

        visible: false
        text: tip.text
        font.pixelSize: Tokens.font.tiny
    }

    contentItem: Txt {
        id: body

        text: tip.text
        color: Colours.text
        font.pixelSize: Tokens.font.tiny
        wrapMode: Text.Wrap
        verticalAlignment: Text.AlignTop
    }
    background: Rectangle {
        color: Colours.surfaceContainerHigh
        border.width: 1
        border.color: Colours.edgeStrong

        Rectangle {
            width: 2
            height: parent.height
            color: Colours.coolant
        }
    }
}
