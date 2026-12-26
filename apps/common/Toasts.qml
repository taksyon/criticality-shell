// apps/common/Toasts.qml
pragma Singleton

import QtQuick
import Quickshell

// Toasts raised in an app process, in place of services/Toasts.qml: handed
// to the core, on whose frame they show.
Singleton {
    id: root

    // As the core's. What it gives back has an `action` to set as there,
    // but a click can't come back here: say where it came from (`from`).
    function show(title: string, message: string, icon: string, level: string, timeout: int, from): QtObject {
        CoreLink.tell("toast", {
            title: title,
            // (no more than a toast can show, and never more than a message
            // can hold: a language server's error can be pages. Not half an
            // emoji at the cut: it can't be encoded, and nothing would go)
            message: String(message ?? "").slice(0, 4000).replace(/[\uD800-\uDBFF]$/, ""),
            icon: icon ?? "",
            level: level ?? "",
            timeout: timeout ?? -1,
            from: typeof from === "string" ? from : ""
        });
        return said;
    }

    QtObject {
        id: said

        property var action: null
    }
}
