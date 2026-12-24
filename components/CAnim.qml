// components/CAnim.qml
import QtQuick
import qs.config

// The default animation of a colour: Tokens.anim.normal on the smooth curve
// (no overshoot, which would flash). Anim is the same for numbers.
ColorAnimation {
    duration: Tokens.anim.normal
    easing.type: Easing.BezierSpline
    easing.bezierCurve: Tokens.anim.curve
}
