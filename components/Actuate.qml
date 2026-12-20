// components/Actuate.qml
import QtQuick
import qs.config

// A drawer or door stroke: drive, catch on the detent, drive home into the
// stop (Tokens.anim.actuator). Pair with a Recoil for the impact.
NumberAnimation {
    duration: Tokens.anim.actuate
    easing.type: Easing.BezierSpline
    easing.bezierCurve: Tokens.anim.actuator
}
