// modules/files/FilesSheet.qml
import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// A sheet laid over the directories of the file manager or the file picker
// (the station's places, the settings): a plate with a name, a key to put
// it away and a page that scrolls. Not a window. Escape puts it away.
Rectangle {
    id: root

    property string title: ""
    // said beside the name
    property string about: ""
    default property alias body: page.data
    property alias view: flick

    signal closed

    color: Colours.base
    border.width: 1
    border.color: Colours.coolant
    Keys.onPressed: event => {
        const k = event.key;
        if (k === Qt.Key_Escape)
            closed();
        else if (k === Qt.Key_Down || k === Qt.Key_Up || k === Qt.Key_PageDown || k === Qt.Key_PageUp) {
            const by = (k === Qt.Key_Down || k === Qt.Key_Up ? Tokens.t(50) : flick.height * 0.8) * (k === Qt.Key_Down || k === Qt.Key_PageDown ? 1 : -1);
            flick.contentY = Math.max(0, Math.min(Math.max(0, flick.contentHeight - flick.height), flick.contentY + by));
        } else if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier) || k === Qt.Key_Tab || k === Qt.Key_Backtab)
            // (the window's own, Ctrl+W and its like; and Tab goes along the
            // controls by itself: the panes under this are switched off)
            return;
        event.accepted = true;
    }

    // (nothing goes through to the rows under it)
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onClicked: root.forceActiveFocus()
        onWheel: wheel => wheel.accepted = true
    }
    Txt {
        id: head

        x: Tokens.t(16)
        y: Tokens.t(8)
        height: shut.height
        verticalAlignment: Text.AlignVCenter
        text: root.title
        label: true
        color: Colours.coolant
        font.pixelSize: Tokens.font.small
    }
    Txt {
        x: head.x + head.implicitWidth + Tokens.t(14)
        y: head.y
        width: shut.x - x - Tokens.t(10)
        height: shut.height
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        text: root.about
        color: Colours.label
        font.pixelSize: Tokens.font.tiny
    }
    SetButton {
        id: shut

        objectName: "filesSheetDone"
        anchors.right: parent.right
        anchors.rightMargin: Tokens.t(16)
        y: Tokens.t(8)
        text: "DONE"
        glyph: "check"
        tip: "Back to the files (Esc)"
        onClicked: root.closed()
    }
    Flickable {
        id: flick

        x: Tokens.t(16)
        y: shut.y + shut.height + Tokens.t(10)
        width: parent.width - Tokens.t(32)
        height: parent.height - y - Tokens.t(12)
        clip: true
        contentHeight: page.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        Coast {
            target: flick
        }
        T.ScrollBar.vertical: T.ScrollBar {
            width: Tokens.t(10)
            visible: size < 1
            contentItem: Rectangle {
                implicitWidth: Tokens.t(6)
                color: Colours.edgeStrong
            }
        }
        Column {
            id: page

            width: flick.width - Tokens.t(14)
            spacing: Tokens.t(12)
        }
    }
}
