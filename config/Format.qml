// config/Format.qml
pragma Singleton

import QtQuick
import Quickshell

// How a size and a path are written, the same wherever they are shown.
// (Here and not in services/, so that an app run as a process of its own has
// them with nothing linked for it: docs/dev/app-processes.md.)
Singleton {
    readonly property string home: Quickshell.env("HOME") ?? ""

    // The ways to write a size: how many of a unit make one of the next, the
    // units, what stands before them, and for each the number under which it
    // is given with a tenth (0: never).
    //
    // Files and disks count in 1000s, as what they are sold by does
    readonly property var disk: ({
            base: 1000,
            units: ["B", "KB", "MB", "GB", "TB"],
            gap: " ",
            tenths: [0, 100, 100, 100, 100]
        })
    // the same in a narrow column: 1.2G
    readonly property var diskShort: ({
            base: 1000,
            units: ["B", "K", "M", "G", "T"],
            gap: "",
            tenths: [0, 10, 10, 10, 10]
        })
    // memory counts in 1024s
    readonly property var memory: ({
            base: 1024,
            units: ["B", "KiB", "MiB", "GiB", "TiB"],
            gap: " ",
            tenths: [0, 100, 100, 100, 100]
        })
    // the same in a narrow column, a tenth only where it says something
    readonly property var memoryShort: ({
            base: 1024,
            units: ["B", "K", "M", "G"],
            gap: "",
            tenths: [0, 0, 0, 10]
        })
    // what goes over the network, in a narrow column
    readonly property var traffic: ({
            base: 1024,
            units: ["B", "K", "M", "G"],
            gap: "",
            tenths: [0, 0, Infinity, Infinity]
        })
    // the file manager's own: 1024s, as `ls -h` has them
    readonly property var fuel: ({
            base: 1024,
            units: ["B", "K", "M", "G", "T"],
            gap: " ",
            tenths: [0, 10, 10, 10, 10]
        })

    // `n` bytes, written one of the ways above (`disk` with none given), in
    // no unit smaller than `least`
    function size(n: real, way: var, least: string): string {
        way = way ?? disk;
        let i = Math.max(0, way.units.indexOf(least));
        n = n > 0 ? n / Math.pow(way.base, i) : 0;
        while (n >= way.base && i < way.units.length - 1) {
            n /= way.base;
            i++;
        }
        return (n < way.tenths[i] ? n.toFixed(1) : Math.round(n)) + way.gap + way.units[i];
    }

    // a path as it is shown, the home folder as ~
    function tilde(path: string): string {
        return home !== "" && (path === home || path.startsWith(home + "/")) ? "~" + path.slice(home.length) : path;
    }
}
