// modules/settings/SetTip.qml
import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A tooltip: a small plate under the pointer's control. It stays open until
// the pointer leaves, however long it is read.
T.ToolTip {
    id: tip

    // (never wider than this: a long one wraps)
    property real wide: Tokens.t(340)

    x: 0
    y: (parent?.height ?? 0) + Tokens.t(6)
    implicitWidth: Math.min(wide, probe.implicitWidth + leftPadding + rightPadding + 1)
    implicitHeight: body.implicitHeight + topPadding + bottomPadding
    padding: Tokens.t(7)
    leftPadding: Tokens.t(9)
    rightPadding: Tokens.t(9)
    // Shown by `want`, not `visible`: the wait is counted here, and what is
    // wanted is looked at again when it is over, and while the tip is up.
    // (Left to the template's own delay, a tip whose pointer had already
    // gone could still come up, and then nothing took it down.)
    property bool want: false
    // the hover handler (or control) it is for: anything with `hovered`
    property var source: null
    // how long the pointer rests before it comes up, ms (longer over a list
    // that is read with the pointer going down it)
    property int after: 550
    readonly property bool wanted: want && (source ? source.hovered === true : true)

    onWantedChanged: {
        if (wanted) {
            wait.restart();
        } else {
            wait.stop();
            close();
        }
    }

    // one tip for all the rows of a list, gone on to another: down, and the
    // wait begun again
    function again(): void {
        close();
        wait.stop();
        if (wanted)
            wait.start();
    }

    Timer {
        id: wait

        interval: tip.after
        onTriggered: if (tip.wanted)
            tip.open()
    }
    // a hover that never heard the pointer leave (the page scrolled under
    // it, its control went grey): look again while the tip is up
    Timer {
        interval: 250
        repeat: true
        running: tip.visible
        onTriggered: if (!tip.wanted)
            tip.close()
    }

    delay: 0
    // (no timeout: it stays for as long as the pointer does)
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutsideParent | T.Popup.CloseOnReleaseOutsideParent
    margins: Tokens.t(6)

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
