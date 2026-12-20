// config/Assets.qml
pragma Singleton

import QtQuick
import Quickshell

Singleton {
    readonly property string dir: Quickshell.shellDir + "/assets"

    function url(name: string): url {
        return "file://" + dir + "/" + name;
    }

    // one of the 40 seamless reactor-core frames (rendered by the boot theme)
    function core(frame: int): url {
        return url("core/core-" + (frame < 10 ? "0" : "") + frame + ".png");
    }
}
