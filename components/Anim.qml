// components/Anim.qml
import QtQuick
import qs.config

// The default motion: a servo move (Tokens.anim.servo). Colours use CAnim.
NumberAnimation {
    duration: Tokens.anim.normal
    easing.type: Easing.BezierSpline
    easing.bezierCurve: Tokens.anim.servo
}
