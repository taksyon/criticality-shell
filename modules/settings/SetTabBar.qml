// modules/settings/SetTabBar.qml
import QtQuick
import QtQuick.Templates as T
import qs.components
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
        id: list

        Coast {
            target: list
            mouseWheel: root.vertical ? null : list.wheelAcross
        }

        // Tabs come in one at a time as the window builds (a Repeater's
        // buttons land before a fixed button written after it), and the
        // current item slides along with each insert, so the view follows
        // it to the far end. Once the count settles, start again from the
        // beginning and only scroll as far as the current tab needs.
        function settle(): void {
            positionViewAtBeginning();
            if (currentIndex >= 0)
                positionViewAtIndex(currentIndex, ListView.Contain);
        }

        // A row with more tabs than it has room for scrolls sideways: the
        // fingers through Coast, and a mouse wheel (up and down) a tab a
        // notch, down for the tabs further right.
        property real owed: 0
        function wheelAcross(w: var): bool {
            if (contentWidth <= width + 0.5 || Math.abs(w.angleDelta.x) > Math.abs(w.angleDelta.y))
                return false;
            const n = Scroll.notches(list, w, true);
            if (n !== 0) {
                const first = Math.max(0, indexAt(contentX + 1, height / 2));
                positionViewAtIndex(Math.max(0, Math.min(count - 1, first - n)), ListView.Beginning);
            }
            return true;
        }

        model: root.contentModel
        currentIndex: root.currentIndex
        spacing: root.spacing
        orientation: root.vertical ? ListView.Vertical : ListView.Horizontal
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.AutoFlickIfNeeded
        snapMode: ListView.SnapToItem
        highlightMoveDuration: 0
        clip: true
        onCountChanged: Qt.callLater(list.settle)
        Component.onCompleted: Qt.callLater(list.settle)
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
