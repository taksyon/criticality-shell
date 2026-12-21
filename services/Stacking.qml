// services/Stacking.qml
pragma Singleton

import QtQuick
import Quickshell

// The order the panels came up in. The frame window's plates (the
// dashboard, the launcher, the control panel, the apparatus rack, the
// event log, the assistant and the rest) are all one window, so the
// compositor never stacks them: the window does, by their z. Whatever was
// actuated last lies on top: brought out by the pointer, a click, a key,
// IPC or a hot corner, or brought out again while it was already out (and
// a press anywhere on a plate counts, as a click on a window does). A
// panel tells `raise(name)` whenever it is actuated, and the window takes
// each panel's z from `level(name)`.
//
// One order for every screen, by kind of panel: a panel raised on one
// screen stands over the others of its screen the same way on every
// screen, which only matters where both are out.
Singleton {
    id: root

    // the panels by name, the last actuated at the end
    property var order: []

    function raise(name: string): void {
        if (order[order.length - 1] === name)
            return;
        order = order.filter(n => n !== name).concat([name]);
    }

    // 0 for a panel never raised (those keep the window's own order, under
    // the rest), then 1, 2 … up to the last actuated
    function level(name: string): int {
        return order.indexOf(name) + 1;
    }
}
