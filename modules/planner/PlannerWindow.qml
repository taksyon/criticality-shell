// modules/planner/PlannerWindow.qml
import QtQuick
import qs.config
import qs.components

// THE SHIFT CALENDAR in a window of its own (PlannerPane.qml is what it
// shows): the month, the picked day's entries and the subscribed calendars.
// It opens at calendar.size of the screen's area, in the screen's shape,
// until you give it a size of your own.
//   crit-shell ipc call calendar toggle | open | close
AppWindow {
    id: win

    app: "calendar"
    shows: pane
    readonly property real part: Math.sqrt(Math.max(0.2, Math.min(0.9, Config.calendar.size)))
    firstWidth: Math.round((screen?.width ?? Tokens.t(2160)) * part)
    firstHeight: Math.round((screen?.height ?? Tokens.t(1480)) * part)
    // the month needs room for its seven columns, the day for its form
    minimumSize: Qt.size(Tokens.s(860), Tokens.s(400))

    PlannerPane {
        id: pane

        anchors.fill: parent
    }
}
