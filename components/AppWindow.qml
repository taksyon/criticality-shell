// components/AppWindow.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// THE FRAME of the shell's own windows: a floating window in the shell's
// colour. A window says which app it is (`app`, its key in
// services/ShellApps.qml), its smallest size and what it shows. The frame
// takes the title from the entry, opens at the settings window's share
// of the screen, and shuts through the entry.
// A window with no entry leaves `app` out and says its own title and
// onClosed. The frame draws nothing and takes no key, and no window
// goes on Escape: you close it, or its key or its IPC target does.
FloatingWindow {
    id: frame

    // the app this is the window of ("": none)
    property string app: ""
    readonly property ShellApp entry: app ? ShellApps.find(app) : null
    // what the shell keeps of it while it comes and goes
    readonly property WindowKeep keeper: app ? Windows.keeper(app) : null
    // the share of each side of the screen it opens at: settings.size is
    // a share of the screen's area, kept in the screen's shape
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    // the size it opens at (a window with a size of its own says these)
    property real firstWidth: Math.round((screen?.width ?? Tokens.t(2160)) * share)
    property real firstHeight: Math.round((screen?.height ?? Tokens.t(1480)) * share)

    title: entry?.title ?? ""
    color: Colours.base
    implicitWidth: Math.max(minimumSize.width, firstWidth)
    implicitHeight: Math.max(minimumSize.height, firstHeight)

    // Shut from inside, by a close key of its own (never Escape, which
    // is for what the window holds): the same as closed by you, so
    // onClosed runs and the window goes. Hiding it would leave it open
    // and out of sight.
    function dismiss(): void {
        closed();
    }

    // (not while the shell itself is going: a window that shuts then was
    // not shut by you)
    onClosed: if (entry && !ShellApps.leaving)
        entry.close()
    Component.onCompleted: if (app && !entry)
        console.warn("AppWindow: no app", app)
}
