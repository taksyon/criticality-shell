// modules/shiftlog/ShiftLogWindow.qml
import QtQuick
import qs.config
import qs.components

// THE SHIFT LOG in a window of its own (ShiftLogPane.qml is what it shows).
//   crit-shell ipc call shiftlog toggle | open | close | today | day <day>
AppWindow {
    id: win

    app: "shiftlog"
    // With no size of yours kept, a clipboard's: portrait, in the shape
    // of a board of 9 x 12.5 in, most of the height the bar and the frame
    // leave, held to their room in that shape on a screen too narrow for
    // it. It is the size the window first floats at in a login session
    // (its entry says `sessionSize`).
    readonly property real boardHeight: Math.round(roomHeight * 0.88)
    readonly property size board: fitted(boardHeight * 9 / 12.5, boardHeight)

    firstWidth: board.width
    firstHeight: board.height
    // (narrow enough for that board on a 1440 x 900 screen: standing
    // up, the pane puts the log over the orders, each the whole width)
    minimumSize: Qt.size(Tokens.t(440), Tokens.t(600))

    ShiftLogPane {
        anchors.fill: parent
    }
}
