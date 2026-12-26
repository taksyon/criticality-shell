// modules/picker/PickerWindow.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// THE FILE PICKER's window, one for each request out (services/
// FilePicker.qml; PickerPane.qml is what it shows). It floats whatever
// windows.tile says (services/Hypr.qml, layoutLua: found by its title),
// and opens at the size you last gave it.
// Closed by you or by the compositor, the request is cancelled.
AppWindow {
    id: win

    required property FilePick modelData

    // (numbered while others are out: the title is what Hyprland's list
    // knows a window by, and two alike could not be told apart there)
    title: modelData?.number > 1 ? "File picker " + modelData.number : "File picker"
    zoomAs: "File picker"
    firstWidth: Math.min(roomWidth, FilePicker.view.w > 0 ? FilePicker.view.w : Tokens.t(1000))
    firstHeight: Math.min(roomHeight, FilePicker.view.h > 0 ? FilePicker.view.h : Tokens.t(660))
    minimumSize: Qt.size(Tokens.t(560), Tokens.t(380))

    onClosed: modelData.cancel()
    Component.onDestruction: modelData?.cancel()

    // the size it comes up at is no size you gave it: only one it is
    // changed to later is kept
    property size came: Qt.size(0, 0)
    Timer {
        interval: 500
        running: win.backingWindowVisible
        onTriggered: win.came = Qt.size(win.width, win.height)
    }
    Connections {
        target: win.modelData

        // (Hyprland tells every window it is maximised, so that none draws
        // a title bar: there its own word, `fullscreen` 1, is the one to go by)
        function onAnswered(): void {
            const maximised = Hypr.available ? (Hypr.shellToplevel(win.title)?.lastIpcObject?.fullscreen ?? 0) > 0 : win.maximized;
            if (win.came.width > 0 && !win.fullscreen && !maximised && (Math.abs(win.width - win.came.width) > 1 || Math.abs(win.height - win.came.height) > 1))
                FilePicker.keepView({
                    w: Math.round(win.width),
                    h: Math.round(win.height)
                });
        }
    }

    // Asked for from a plate of the frame (the assistant's), the
    // compositor leaves the keyboard there: taken once Hyprland lists the
    // window, a moment later, as an app that `grabs` does
    // (services/WindowKeep.qml).
    readonly property string address: Hypr.shellToplevel(title)?.address ?? ""
    onAddressChanged: if (address !== "")
        grab.restart()
    Timer {
        id: grab

        interval: 60
        onTriggered: if (win.address !== "" && !(Hypr.shellToplevel(win.title)?.activated ?? true))
            Hypr.focusWindow(win.address)
    }

    PickerPane {
        anchors.fill: parent
        request: win.modelData
    }
}
