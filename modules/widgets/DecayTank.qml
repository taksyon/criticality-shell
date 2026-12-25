// modules/widgets/DecayTank.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// DECAY TANK, a desk widget: the timer, as an hourglass in straight
// lines. A placeholder for its builder: the outline in its two states,
// the body and the name, and nothing on it yet.
//
// One piece while the timer runs; two while it stands, parted by a slot
// of desktop across the neck (the valve). The outline changes with
// `running`: the body and the window's shape follow at once.
//
// The checks of every widget's frame (tools/rig/checks/check_widgets.py)
// use this one as their example: they set `running` through the probe,
// and hold, tap and drag the widget by its two flanges (the first and the
// last 30 px of the design, down), which so stay bare of anything that
// takes the pointer.
WidgetWindow {
    id: widget

    key: "tank"
    designWidth: 220
    designHeight: 380
    tone: Colours.displayBlue

    // the timer is running (its builder binds this to the timer; until
    // then the rig turns it)
    property bool running: false

    pieces: running ? [
        {
            material: "glass",
            points: [[8, 0], [212, 0], [220, 8], [220, 30], [206, 30], [128, 172], [128, 208], [206, 350], [220, 350], [220, 372], [212, 380], [8, 380], [0, 372], [0, 350], [14, 350], [92, 208], [92, 172], [14, 30], [0, 30], [0, 8]]
        }
    ] : [
        {
            material: "glass",
            points: [[8, 0], [212, 0], [220, 8], [220, 30], [206, 30], [128, 172], [128, 184], [92, 184], [92, 172], [14, 30], [0, 30], [0, 8]]
        },
        {
            material: "glass",
            points: [[92, 196], [128, 196], [128, 208], [206, 350], [220, 350], [220, 372], [212, 380], [8, 380], [0, 372], [0, 350], [14, 350], [92, 208]]
        }
    ]

    WidgetLegend {
        x: widget.px(20)
        y: widget.px(9)
        text: widget.legend
        glass: true
        tone: widget.tone
    }
}
