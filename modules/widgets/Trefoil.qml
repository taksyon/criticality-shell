// modules/widgets/Trefoil.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// TREFOIL, a desk widget: three blades of plant readings round a hub. A
// placeholder for its builder: the outline, the body and the name, and
// nothing on it yet.
//
// Four pieces of glass: three faceted blades (from 64 to 164 px out from
// the middle, 60 degrees each) and a hexagonal hub between them, with
// three wedges of desktop in between.
WidgetWindow {
    id: widget

    key: "trefoil"
    designWidth: 328
    designHeight: 306
    tone: Colours.displayUranium
    pieces: [
        {
            material: "glass",
            points: [[100, 142], [0, 142], [21.97, 60], [82, 0], [132, 86.57]]
        },
        {
            material: "glass",
            points: [[196, 86.57], [246, 0], [306.03, 60], [328, 142], [228, 142]]
        },
        {
            material: "glass",
            points: [[132, 197.43], [196, 197.43], [246, 284.03], [164, 306], [82, 284.03]]
        },
        {
            material: "glass",
            points: [[164, 112], [189.98, 127], [189.98, 157], [164, 172], [138.02, 157], [138.02, 127]]
        }
    ]

    WidgetLegend {
        x: widget.px(20)
        y: widget.px(118)
        text: widget.legend
        glass: true
        tone: widget.tone
    }
}
