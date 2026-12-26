// modules/assistant/Latch.qml
import QtQuick

// Whether a size has come up to a mark, with some give: once over it, it
// is so until the size is `slack` under the mark again. A layout that
// changes at a width asks this and not the width itself, or a window's
// edge held at the mark would throw it back and forth.
QtObject {
    id: latch

    property real value: 0
    property real at: 0
    property real slack: 0
    property bool over: false

    function judge(): void {
        over = value >= (over ? at - slack : at);
    }

    onValueChanged: judge()
    onAtChanged: judge()
    Component.onCompleted: judge()
}
