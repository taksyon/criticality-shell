// modules/widgets/MasterClock.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// MASTER CLOCK, a desk widget: the time and the date on two leaning
// shards of glass. A placeholder for its builder: the outline, the body
// and the name, and nothing on it yet.
//
// One piece: two shards leaning at a slope of a quarter, joined by a
// small bridge across the fault between them; a tab for the date hangs
// under the left shard and one for the seconds stands on the right one.
WidgetWindow {
    id: widget

    key: "clock"
    designWidth: 440
    designHeight: 236
    tone: Colours.displaySky
    pieces: [
        {
            material: "glass",
            points: [[50, 0], [241.5, 0], [215.5, 104], [231.5, 104], [248.5, 36], [290, 36], [297, 8], [417, 8], [410, 36], [440, 36], [390, 236], [198.5, 236], [224.5, 132], [208.5, 132], [191.5, 200], [150, 200], [143, 228], [23, 228], [30, 200], [0, 200]]
        }
    ]

    WidgetLegend {
        x: widget.px(62)
        y: widget.px(14)
        text: widget.legend
        glass: true
        tone: widget.tone
    }
}
