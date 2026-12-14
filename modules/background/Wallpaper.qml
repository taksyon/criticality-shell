pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.services

// The wallpaper, on the background layer of every screen, cropped to fill
// it. A new one fades in over the old. With none set, the scheme's
// background colour.
Variants {
    model: Quickshell.screens

    PanelWindow {
        id: win

        required property ShellScreen modelData

        screen: modelData
        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.namespace: "criticality-wallpaper"
        exclusionMode: ExclusionMode.Ignore
        color: Colours.background
        // never takes input
        mask: Region {}

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        readonly property string source: Wallpapers.current ? "file://" + Wallpapers.current : ""
        // the image on show; the other one loads the next and fades in
        property Image front: a

        function show(): void {
            const back = front === a ? b : a;
            fade.stop();
            back.opacity = 0;
            back.z = 1;
            front.z = 0;
            back.source = source;
            if (!source) {
                front.source = "";
                return;
            }
            if (back.status === Image.Ready)
                back.ready();
        }
        onSourceChanged: show()
        Component.onCompleted: show()

        component Plate: Image {
            id: plate

            signal ready

            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            smooth: true
            // decoded at the screen's size, not the photo's
            sourceSize.width: win.width * (win.screen?.devicePixelRatio ?? 1)
            sourceSize.height: win.height * (win.screen?.devicePixelRatio ?? 1)
            onStatusChanged: if (status === Image.Ready)
                ready()
            onReady: {
                if (plate === win.front || plate.source.toString() !== win.source)
                    return;
                fade.target = plate;
                fade.start();
            }
        }

        Plate {
            id: a
        }
        Plate {
            id: b
        }

        NumberAnimation {
            id: fade

            property: "opacity"
            to: 1
            duration: 450 * Tokens.anim.speed
            easing.type: Easing.OutCubic
            onFinished: {
                const old = win.front;
                win.front = fade.target;
                if (old !== win.front)
                    old.source = "";
            }
        }
    }
}
