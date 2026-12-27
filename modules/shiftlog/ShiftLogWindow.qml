// modules/shiftlog/ShiftLogWindow.qml
import QtQuick
import qs.config
import qs.components

// THE SHIFT LOG in a window of its own (ShiftLogPane.qml is what it shows).
//   crit-shell ipc call shiftlog toggle | open | close | today | day <day>
AppWindow {
    id: win

    app: "shiftlog"
    shows: pane
    // With no size of yours kept, a clipboard's: portrait, in the shape
    // of a board of 9 x 12.5 in, most of the height the bar and the frame
    // leave (no lower than the least height), held to their room in that
    // shape on a screen too narrow for it. It is the size the window
    // first floats at in a login session (its entry says `sessionSize`).
    readonly property real boardHeight: Math.max(Math.round(roomHeight * 0.88), minimumSize.height)
    readonly property size board: fitted(boardHeight * 9 / 12.5, boardHeight)

    firstWidth: board.width
    firstHeight: board.height
    // The least size is as narrow as a clipboard but short: the page
    // scrolls, so a window tiled into a quarter of the screen at text
    // scale 1.2 still takes it. Standing up, the pane puts the parts
    // of the log one under another, each the whole width.
    minimumSize: Qt.size(Tokens.t(432), Tokens.t(380))

    ShiftLogPane {
        id: pane

        anchors.fill: parent
        host: win
    }
}
