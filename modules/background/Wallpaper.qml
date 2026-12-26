// modules/background/Wallpaper.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.services

// The wallpaper, on the background layer of every screen, cropped to fill
// it, or one flat colour in its place. A new one fades in over the old.
// With none set, the scheme's background colour.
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
        // Takes input only to hold it: Hyprland clears the keyboard focus on
        // a click or touch where nothing is under it (the gaps, the frame),
        // so a swipe in from an edge for the on-screen keyboard took the
        // text field it was for away. Landing here, the focus stays put.
        // It never takes the keyboard (the default).

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        // the fuel map's wallpaper, held decoded at the size the map asks for
        // (services/FuelMap.qml): drawn nowhere. Asked for just as the map
        // asks (the fill mode is part of the image cache's key: a crop is
        // decoded otherwise).
        Image {
            readonly property bool ready: status === Image.Ready

            visible: false
            source: FuelMap.wallpaperSource
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            sourceSize.width: win.modelData.width
            sourceSize.height: win.modelData.height
            onReadyChanged: FuelMap.hold(win.modelData.name, ready ? String(source) : "")
            onSourceChanged: FuelMap.hold(win.modelData.name, ready ? String(source) : "")
        }

        // what to show: an image's URL, a colour ("#rrggbb" or "scheme"),
        // or "" for nothing
        readonly property string source: Wallpapers.solid ? Wallpapers.colour : Wallpapers.current ? "file://" + Wallpapers.current : ""
        // the plate on show; the other one loads the next and fades in
        property Plate front: a
        // the one coming in was chosen, not found as the screen came up
        property bool chosen: false

        function show(): void {
            const back = front === a ? b : a;
            fade.stop();
            back.opacity = 0;
            back.z = 1;
            front.z = 0;
            back.key = source;
            if (!source) {
                front.key = "";
                return;
            }
            if (back.solid || back.loaded)
                back.ready();
        }

        // the plate that came in is the one on show; the old one lets go
        function land(plate: Plate): void {
            const old = front;
            front = plate;
            if (old !== front)
                old.key = "";
        }
        onSourceChanged: {
            chosen = Sounds.armed;
            show();
        }
        Component.onCompleted: show()

        Plate {
            id: a
        }
        Plate {
            id: b
        }

        // The live core (wallpaper.live) in place of the image or colour,
        // over the plates and under the colour being tried on. Loaded only
        // while it's wanted, so with it off it costs nothing.
        Loader {
            anchors.fill: parent
            z: 1.5
            active: !!Config.wallpaper.live
            asynchronous: true

            sourceComponent: Core {
                // hold still while nobody can see it: locked, screens
                // off, or a fullscreen window over this screen
                running: !ShellState.sessionLocked && !Idle.screensOff && !(Hypr.monitorFor(win.screen)?.activeWorkspace?.hasFullscreen ?? false)
            }
        }

        NumberAnimation {
            id: fade

            property: "opacity"
            to: 1
            duration: 450 * Tokens.anim.speed
            easing.type: Easing.OutCubic
            onFinished: win.land(fade.target)
        }

        // The colour the launcher's selector is trying on, over whatever
        // is on. It follows the selector as it moves, with no fade; taken
        // away, it keeps its last colour while it fades out.
        Rectangle {
            id: trial

            readonly property string wanted: Wallpapers.preview

            anchors.fill: parent
            z: 2
            opacity: wanted !== "" ? 1 : 0
            visible: opacity > 0
            onWantedChanged: if (wanted !== "")
                color = wanted
            Component.onCompleted: if (wanted !== "")
                color = wanted

            Behavior on opacity {
                NumberAnimation {
                    duration: 200 * Tokens.anim.speed
                    easing.type: Easing.OutCubic
                }
            }
        }
    }

    // An image, or a flat colour: the same plate, so one fades into
    // the other as two images do.
    component Plate: Rectangle {
        id: plate

        // win.source, as this plate holds it
        property string key: ""
        readonly property bool solid: key !== "" && !key.startsWith("file://")
        readonly property bool loaded: image.status === Image.Ready

        signal ready

        anchors.fill: parent
        // "scheme" follows the scheme as it changes
        color: !solid ? "transparent" : key === "scheme" ? Colours.background : key
        onReady: {
            if (plate === win.front || plate.key !== win.source)
                return;
            if (win.chosen)
                Wallpapers.hung(win.source);
            win.chosen = false;
            // under the colour being tried on there is nothing to see
            // of a fade: be there when that lifts
            if (trial.opacity >= 1) {
                plate.opacity = 1;
                win.land(plate);
                return;
            }
            fade.target = plate;
            fade.start();
        }

        Image {
            id: image

            anchors.fill: parent
            source: plate.solid ? "" : plate.key
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            smooth: true
            // decoded at the screen's size, not the photo's
            sourceSize.width: win.width * (win.screen?.devicePixelRatio ?? 1)
            sourceSize.height: win.height * (win.screen?.devicePixelRatio ?? 1)
            onStatusChanged: if (status === Image.Ready)
                plate.ready()
        }
    }
}
