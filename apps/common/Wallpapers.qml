// apps/common/Wallpapers.qml
pragma Singleton

import Quickshell

// No wallpaper, in place of services/Wallpapers.qml: an app process draws
// none, and the scheme made from the image on show (services/Colours.qml)
// is made by the core; an app follows its file.
Singleton {
    readonly property string current: ""
}
