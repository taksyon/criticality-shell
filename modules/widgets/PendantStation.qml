// modules/widgets/PendantStation.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// PENDANT STATION, a desk widget: a tabbed plate of keys that start what
// you pick for them. A placeholder for its builder: the outline in its
// three states, the body and the name, and nothing on it yet.
//
// The tab of the bank that is up stands 14 px taller than the other two,
// so the outline changes with the bank: the body and the window's shape
// follow at once. The bank is kept (`bank` in the widget's state: 0, 1 or
// 2), which is also how the rig turns it:
// Widgets.setState("pendant", "bank", 2). The checks of every widget's
// frame (tools/rig/checks/check_widgets.py) use this as their example of
// an outline that follows a kept state: `bank` and its three outlines stay.
WidgetWindow {
    id: widget

    key: "pendant"
    designWidth: 400
    designHeight: 420

    // the bank whose tab is up
    readonly property int bank: Math.max(0, Math.min(2, Math.round(Number(store.bank) || 0)))

    // a tab between x `a` and `d`, its top cut at both corners, up or down
    function tab(a: real, b: real, c: real, d: real, up: bool): var {
        const top = up ? 0 : 14;
        return [[a, 40], [a, top + 8], [b, top], [c, top], [d, top + 8], [d, 40]];
    }

    pieces: [
        {
            material: "plate",
            points: [[0, 50], [10, 40]].concat(tab(16, 24, 100, 108, bank === 0), tab(120, 128, 204, 212, bank === 1), tab(224, 232, 308, 316, bank === 2), [[350, 40], [372, 62], [372, 150], [400, 178], [400, 242], [372, 270], [372, 398], [361, 409], [357, 409], [346, 420], [152, 420], [147, 415], [113, 415], [108, 420], [10, 420], [0, 410]])
        }
    ]

    WidgetLegend {
        x: widget.px(20)
        y: widget.px(54)
        text: widget.legend
    }
}
