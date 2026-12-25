// modules/widgets/Synchroscope.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// SYNCHROSCOPE, a desk widget: the music player, as a triangle with a
// dial. A placeholder for its builder: the outline, the body and the
// name, and nothing on it yet.
//
// Three pieces: the triangle's body in glass, and its two base corners
// sawn off by upright slots as feet of plate (the keys for the track
// before and the next one).
WidgetWindow {
    id: widget

    key: "synchroscope"
    designWidth: 384
    designHeight: 336
    // (amber, the tape deck's colour)
    tone: Colours.displayHazard
    pieces: [
        {
            material: "glass",
            points: [[164, 0], [220, 0], [310, 155.85], [310, 336], [214, 336], [209, 331], [175, 331], [170, 336], [74, 336], [74, 155.85]]
        },
        {
            material: "plate",
            points: [[0, 284], [50, 197.41], [62, 197.41], [62, 336], [14, 336], [0, 322]]
        },
        {
            material: "plate",
            points: [[322, 197.41], [334, 197.41], [384, 284], [384, 322], [370, 336], [322, 336]]
        }
    ]

    WidgetLegend {
        x: widget.px(88)
        y: widget.px(308)
        text: widget.legend
        glass: true
        tone: widget.tone
    }
}
