// apps/common/ShellJson.qml
pragma Singleton

import QtQuick
import Quickshell

// A setting changed from an app process, in place of
// services/ShellJson.qml: the core writes shell.json, the only one that
// does, and the change comes back here as any other does (config/Config.qml
// follows the file). A write that fails is said by the core, in a toast.
Singleton {
    // `key` is a dotted path ("bar.side"). Always "": it is on its way
    function put(key: string, value: var): string {
        const one = {};
        one[key] = value;
        return putAll(one);
    }
    // several at once, as the core's
    function putAll(changes: var, along: var): string {
        CoreLink.tell("set", {
            changes: changes,
            along: along
        });
        return "";
    }
}
