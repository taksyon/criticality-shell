// components/Glide.qml
import QtQuick
import qs.config

// A smooth run with no detent or knock (Tokens.anim.strokes.slide): for
// things that follow your hand, like the dashboard's pages under a swipe.
NumberAnimation {
    duration: Tokens.anim.strokes.slide.duration
    easing.type: Easing.BezierSpline
    easing.bezierCurve: Tokens.anim.strokes.slide.curve
}
