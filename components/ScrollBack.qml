// components/ScrollBack.qml
import QtQuick

// How far down a scrolling view is, and that given back to it: for a
// window that comes back after a restart of the shell where it was
// (AppWindow.shows). `at` is a share of the whole content, so it holds
// where the text is wrapped to another width. Given back (go), it is put
// there again as the content is laid out, until that has rested a moment
// or you scroll. With nothing there yet to scroll (a file still being
// read, git still at work) it waits.
Item {
    id: root

    required property Flickable target
    // 0: at the top
    readonly property real at: wanted > 0 ? wanted : target.contentHeight > 0 ? Math.max(0, Math.round((target.contentY - target.originY) / target.contentHeight * 100000) / 100000) : 0
    // where it is being put
    property real wanted: 0

    function go(share: real): void {
        wanted = share > 0 && share < 1 ? share : 0;
        put();
    }
    function put(): void {
        if (wanted <= 0)
            return;
        // (content there is, but less than a view of it, may be a heading
        // over what is yet to come, or all there is now: a while, then)
        if (target.contentHeight > 0) {
            rested.interval = target.contentHeight > target.height ? 1000 : 20000;
            rested.restart();
        }
        target.contentY = target.originY + Math.max(0, Math.min(wanted * target.contentHeight, target.contentHeight - target.height));
    }

    visible: false

    Connections {
        target: root.wanted > 0 ? root.target : null

        function onContentHeightChanged(): void {
            Qt.callLater(root.put);
        }
        function onHeightChanged(): void {
            Qt.callLater(root.put);
        }
        function onMovementStarted(): void {
            root.wanted = 0;
        }
    }
    Timer {
        id: rested

        interval: 1000
        onTriggered: root.wanted = 0
    }
}
