// components/ZoomReadout.qml
import QtQuick
import qs.config
import qs.services

// The zoom readout of an app window: how far it is zoomed ("125%"), lit on
// a small display over the window's top right corner while the zoom
// changes and for a moment after, then gone. AppWindow puts it outside
// the zoom, so it keeps its size whatever the window is at.
Display {
    id: root

    // the window's zoom, and whether a pinch is still going (it stays up
    // until the fingers lift)
    property real zoom: 1
    property bool held: false
    readonly property bool shown: held || linger.running

    // a change was made: up, and up a moment longer
    function show(): void {
        linger.restart();
    }

    anchors.top: parent.top
    anchors.right: parent.right
    anchors.margins: Tokens.t(12)
    z: 10
    padX: Tokens.t(10)
    padY: Tokens.t(5)
    opacity: shown ? 1 : 0
    visible: opacity > 0

    Behavior on opacity {
        Anim {
            duration: Tokens.anim.fast
        }
    }

    Timer {
        id: linger

        interval: 1200
    }

    Txt {
        text: Math.round(root.zoom * 100) + "%"
        color: Colours.displayText
        font.family: Tokens.font.fixed
        font.pixelSize: Tokens.font.large
        font.weight: Font.Bold
    }
}
