// components/ReflowHold.qml
import QtQuick
import qs.config
import qs.services

// A HEAVY PART of an app window held through a resize of it
// (AppWindow.resizing, windows.holdTextOnResize): the size it is laid out
// at (`laidWidth`, `laidHeight`) stays at the one it had while the
// window's size keeps changing, so its text is not wrapped again at every
// step, and takes the new size once the window rests. Then a picture of
// the part as it was, taken just before, fades into it laid out again
// (Tokens.anim.normal; none with animations off). The part says the size
// it would have (`liveWidth`, `liveHeight`) and lays itself out at the
// laid one; this sits over what shows it (`target`, filled), drawing
// nothing but the picture while it fades. `gripped` holds it as well, for
// as long as the part's owner says so, whatever the setting: an edge inside
// the window being dragged, say (it is let go of with no picture).
Item {
    id: hold

    // the window whose resize holds the part (null: never held, as on a
    // plate of the frame)
    property AppWindow host: null
    // held by the part's owner
    property bool gripped: false
    // what the picture is taken of: what shows the part, where this is
    property Item target: null
    // the colour behind the part, drawn under its picture so that the
    // part laid out again shows through the picture only as it fades
    property color ground: "transparent"
    // the size the part has when nothing holds it
    property real liveWidth: 0
    property real liveHeight: 0
    // (asked of the window where it is needed, not read from a binding:
    // the part's size follows a step before any binding hears of it)
    readonly property bool held: holding()
    readonly property real laidWidth: holding() && keptWidth > 0 ? keptWidth : liveWidth
    readonly property real laidHeight: holding() && keptHeight > 0 ? keptHeight : liveHeight
    // the size it was laid out at when the window last rested
    property real keptWidth: 0
    property real keptHeight: 0
    // the picture is being taken (the window waits for it)
    property bool taking: false
    // fades begun, and whether the picture is up (the rig asks: it holds a
    // texture and draws a frame at each step of the fade only while it is)
    property int fades: 0
    readonly property bool pictured: shot.visible

    function holding(): bool {
        return gripped || (!!host && host.stirred());
    }
    function keep(): void {
        keptWidth = liveWidth;
        keptHeight = liveHeight;
    }
    // the window rests: a picture of the part as it is, if it is about to
    // be laid out at another width (only seen, with animations on)
    function picture(): void {
        if (gripped || !target || !visible || Tokens.anim.speed <= 0 || !host.backingWindowVisible)
            return;
        if (Math.abs(keptWidth - liveWidth) < 1 && Math.abs(keptHeight - liveHeight) < 1)
            return;
        fade.stop();
        // (the size it is taken at, kept through the fade: where this is
        // the held size, as over the shift log's page, it takes the new one
        // as the part is laid out again, and a picture filling it would be
        // drawn stretched into it)
        shot.width = width;
        shot.height = height;
        shot.sourceItem = target;
        shot.opacity = 1;
        shot.visible = true;
        taking = true;
        host.picturing++;
        shot.scheduleUpdate();
        giveUp.restart();
    }
    function taken(): void {
        if (!taking)
            return;
        taking = false;
        giveUp.stop();
        if (host && host.picturing > 0)
            host.picturing--;
    }
    // the picture away, and the texture with it
    function drop(): void {
        fade.stop();
        taken();
        shot.visible = false;
        shot.sourceItem = null;
    }

    onLiveWidthChanged: if (!holding())
        keep()
    onLiveHeightChanged: if (!holding())
        keep()
    onHeldChanged: {
        if (held)
            return;
        keep();
        if (shot.visible && !taking) {
            fades++;
            fade.restart();
        } else
            drop();
    }
    Component.onCompleted: keep()
    Component.onDestruction: drop()

    Connections {
        target: hold.host

        function onResting(): void {
            hold.picture();
        }
        // a step after the picture: the drag goes on, and the picture is
        // of nothing now
        function onWidthChanged(): void {
            if (shot.visible && hold.holding())
                hold.drop();
        }
        function onHeightChanged(): void {
            if (shot.visible && hold.holding())
                hold.drop();
        }
        function onBackingWindowVisibleChanged(): void {
            hold.drop();
        }
    }

    // (a picture that never comes, a window not drawn after all, does not
    // keep the part held)
    Timer {
        id: giveUp

        interval: 250
        onTriggered: hold.drop()
    }

    ShaderEffectSource {
        id: shot

        objectName: "reflowShot"
        visible: false
        live: false
        hideSource: false
        onScheduledUpdateCompleted: hold.taken()

        Rectangle {
            z: -1
            anchors.fill: parent
            color: hold.ground
        }
    }

    NumberAnimation {
        id: fade

        target: shot
        property: "opacity"
        from: 1
        to: 0
        duration: Tokens.anim.normal
        easing.type: Easing.OutCubic
        onFinished: hold.drop()
    }
}
