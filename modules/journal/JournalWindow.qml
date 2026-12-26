// modules/journal/JournalWindow.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// THE SEQUENCE OF EVENTS in a window of its own (JournalPane.qml is what
// it shows): the journal, live. It tells services/Journal whether it is
// showing, as the follow runs only while it is seen.
//   crit-shell ipc call journal toggle | open | close
AppWindow {
    id: win

    app: "journal"
    shows: pane
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(380))

    onBackingWindowVisibleChanged: Journal.windowShown = backingWindowVisible
    Component.onCompleted: {
        Journal.window = win;
        Journal.windowShown = backingWindowVisible;
    }
    Component.onDestruction: {
        if (Journal.window === win)
            Journal.window = null;
        Journal.windowShown = false;
    }

    JournalPane {
        id: pane

        anchors.fill: parent
    }
}
