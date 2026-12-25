// components/Recoil.qml
import QtQuick
import qs.config

// The knock when something hits its end stop: `target`'s `axis` property jumps
// back by `amount`, springs past zero and settles. Animate a Translate's x
// or y, so layout isn't disturbed.
SequentialAnimation {
    id: root

    property QtObject target
    property string axis: "x"
    property real amount: 3

    NumberAnimation {
        target: root.target
        property: root.axis
        to: -root.amount
        duration: 35 * Tokens.anim.speed
        easing.type: Easing.OutQuad
    }
    NumberAnimation {
        target: root.target
        property: root.axis
        to: root.amount * 0.35
        duration: 55 * Tokens.anim.speed
        easing.type: Easing.InOutQuad
    }
    NumberAnimation {
        target: root.target
        property: root.axis
        to: 0
        duration: 70 * Tokens.anim.speed
        easing.type: Easing.OutQuad
    }
}
