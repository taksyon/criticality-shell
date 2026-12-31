// modules/bar/CoreLogo.qml
import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components

// The reactor, live: rings spin faster as CPU load rises, and the core
// SCRAMs (dims, red trefoil) if the CPU runs past the temperature limit.
// Hover for the core monitor; click to pin it.
Item {
    id: root

    required property Item popouts
    readonly property string popoutName: "core"
    // lying along a top or bottom bar (from the bar): sized to its height
    property bool horizontal: false
    // the bar's size across its edge: its own bar's, since a screen can
    // have a bar of a size of its own (the bar hands it over)
    property int across: Tokens.bar.widthOf(horizontal)
    readonly property int inner: across - Tokens.s(6) * 2
    readonly property bool shown: true

    // the fuel channels open where the core monitor does
    function anchorFor(name: string): Item {
        return name === "channels" ? root : null;
    }

    implicitWidth: root.across - Tokens.s(2) * 2
    implicitHeight: implicitWidth

    // The core turns all the time, and anything that moves in the frame
    // window has all of it redrawn (see Pulse). So while the bar is out and
    // still, the core is drawn by a small window of its own laid over this
    // spot (`live`), and its turning redraws that and nothing else. While
    // the bar or the frame slides, the frame window draws it (`still`),
    // which carries on from where the other had got to.
    readonly property var win: QsWindow.window
    readonly property bool steady: !!win && win.barReveal === 1 && win.frameReveal === 1 && !win.barLifted && Config.appearance.animateCore && Pulse.running
    // not behind the lock, where the tick goes on for the lock's own core
    readonly property bool turning: Config.appearance.animateCore && !ShellState.sessionLocked
    // this item's corner on the screen, found once the bar has settled
    property point origin
    property bool placed: false
    readonly property bool afloat: steady && placed
    // the glow reaches past the core (CoreView draws it 1.6 times as wide)
    readonly property real pad: Math.ceil((width + 2) * 0.3) + 2

    function place(): void {
        if (!steady)
            return;
        const p = mapToItem(null, 0, 0);
        if (p.x !== origin.x || p.y !== origin.y)
            origin = Qt.point(p.x, p.y);
        placed = true;
    }

    onSteadyChanged: {
        if (steady)
            Qt.callLater(place);
        else
            placed = false;
    }
    Component.onCompleted: Qt.callLater(place)
    onAfloatChanged: {
        if (afloat)
            live.adopt(still);
        else
            still.adopt(live);
    }
    // the bar's entries can move it: look again at each plant sample
    Connections {
        target: Plant

        function onFluxChanged(): void {
            root.place();
        }
    }

    CoreView {
        id: still

        anchors.fill: parent
        anchors.margins: -1
        visible: !root.afloat
        running: root.turning
        activity: Plant.activity
        scram: Plant.overTemp
        showGlow: true
    }

    AmbientWindow {
        id: lifted

        // (kept on the screen: the glow would reach past its edge)
        readonly property real left: Math.max(0, Math.floor(root.origin.x - root.pad))
        readonly property real top: Math.max(0, Math.floor(root.origin.y - root.pad))

        over: root.win
        rect: Qt.rect(left, top, Math.ceil(root.origin.x + root.width + root.pad) - left, Math.ceil(root.origin.y + root.height + root.pad) - top)

        CoreView {
            id: live

            x: root.origin.x - 1 - lifted.left
            y: root.origin.y - 1 - lifted.top
            width: root.width + 2
            height: root.height + 2
            visible: root.afloat
            running: root.turning
            activity: Plant.activity
            scram: Plant.overTemp
            showGlow: true
        }
    }

    HoverHandler {
        onHoveredChanged: if (hovered)
            root.popouts.hoverOpen(Config.bar.clickToOpen ? "" : root.popoutName, root)
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.popouts.openPinned(root.popoutName, root)
    }
}
