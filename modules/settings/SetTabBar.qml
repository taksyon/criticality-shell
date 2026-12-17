import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services

// A tab bar: SetTabButtons in a row, or (`vertical`) in a column down the
// side of the window. The arrow keys move along it either way.
T.TabBar {
    id: root

    property bool vertical: false

    implicitWidth: Tokens.t(180)
    implicitHeight: vertical ? contentHeight : Tokens.t(28)
    spacing: vertical ? 1 : 0

    Keys.onUpPressed: event => {
        if (vertical)
            decrementCurrentIndex();
        else
            event.accepted = false;
    }
    Keys.onDownPressed: event => {
        if (vertical)
            incrementCurrentIndex();
        else
            event.accepted = false;
    }

    contentItem: ListView {
        model: root.contentModel
        currentIndex: root.currentIndex
        spacing: root.spacing
        orientation: root.vertical ? ListView.Vertical : ListView.Horizontal
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.AutoFlickIfNeeded
        snapMode: ListView.SnapToItem
        highlightMoveDuration: 0
        clip: true
    }
    background: Item {
        Rectangle {
            visible: !root.vertical
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Colours.edge
        }
    }
}
