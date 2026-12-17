import QtQuick
import QtQuick.Shapes

// The grain of brushed metal: fine lines along the brushing, some catching
// the light and some in shadow, at uneven spacing. A fill to lay over a
// plate's own colour; it repeats every `span` px across the brushing, which
// runs level unless `upright`.
LinearGradient {
    id: root

    property real span: 47
    property real strength: 1
    property bool upright: false

    x1: 0
    y1: 0
    x2: upright ? span : 0
    y2: upright ? 0 : span
    spread: ShapeGradient.RepeatSpread

    GradientStop {
        position: 0.0000
        color: "#00000000"
    }
    GradientStop {
        position: 0.0248
        color: "#00000000"
    }
    GradientStop {
        position: 0.0459
        color: "#00000000"
    }
    GradientStop {
        position: 0.0622
        color: Qt.rgba(1, 1, 1, 0.022 * root.strength)
    }
    GradientStop {
        position: 0.0900
        color: "#00000000"
    }
    GradientStop {
        position: 0.1081
        color: Qt.rgba(1, 1, 1, 0.065 * root.strength)
    }
    GradientStop {
        position: 0.1312
        color: "#00000000"
    }
    GradientStop {
        position: 0.1608
        color: Qt.rgba(0, 0, 0, 0.070 * root.strength)
    }
    GradientStop {
        position: 0.1804
        color: Qt.rgba(0, 0, 0, 0.033 * root.strength)
    }
    GradientStop {
        position: 0.2094
        color: "#00000000"
    }
    GradientStop {
        position: 0.2224
        color: "#00000000"
    }
    GradientStop {
        position: 0.2474
        color: Qt.rgba(0, 0, 0, 0.043 * root.strength)
    }
    GradientStop {
        position: 0.2738
        color: Qt.rgba(1, 1, 1, 0.040 * root.strength)
    }
    GradientStop {
        position: 0.2961
        color: "#00000000"
    }
    GradientStop {
        position: 0.3122
        color: "#00000000"
    }
    GradientStop {
        position: 0.3434
        color: Qt.rgba(1, 1, 1, 0.037 * root.strength)
    }
    GradientStop {
        position: 0.3648
        color: Qt.rgba(1, 1, 1, 0.036 * root.strength)
    }
    GradientStop {
        position: 0.3904
        color: Qt.rgba(1, 1, 1, 0.033 * root.strength)
    }
    GradientStop {
        position: 0.4101
        color: Qt.rgba(1, 1, 1, 0.068 * root.strength)
    }
    GradientStop {
        position: 0.4349
        color: "#00000000"
    }
    GradientStop {
        position: 0.4611
        color: "#00000000"
    }
    GradientStop {
        position: 0.4762
        color: Qt.rgba(0, 0, 0, 0.041 * root.strength)
    }
    GradientStop {
        position: 0.4998
        color: "#00000000"
    }
    GradientStop {
        position: 0.5250
        color: Qt.rgba(0, 0, 0, 0.070 * root.strength)
    }
    GradientStop {
        position: 0.5506
        color: "#00000000"
    }
    GradientStop {
        position: 0.5708
        color: Qt.rgba(1, 1, 1, 0.052 * root.strength)
    }
    GradientStop {
        position: 0.5903
        color: Qt.rgba(0, 0, 0, 0.096 * root.strength)
    }
    GradientStop {
        position: 0.6133
        color: Qt.rgba(1, 1, 1, 0.023 * root.strength)
    }
    GradientStop {
        position: 0.6391
        color: Qt.rgba(1, 1, 1, 0.075 * root.strength)
    }
    GradientStop {
        position: 0.6635
        color: "#00000000"
    }
    GradientStop {
        position: 0.6803
        color: Qt.rgba(1, 1, 1, 0.021 * root.strength)
    }
    GradientStop {
        position: 0.7040
        color: "#00000000"
    }
    GradientStop {
        position: 0.7221
        color: "#00000000"
    }
    GradientStop {
        position: 0.7537
        color: "#00000000"
    }
    GradientStop {
        position: 0.7693
        color: "#00000000"
    }
    GradientStop {
        position: 0.8005
        color: "#00000000"
    }
    GradientStop {
        position: 0.8175
        color: Qt.rgba(1, 1, 1, 0.069 * root.strength)
    }
    GradientStop {
        position: 0.8453
        color: Qt.rgba(0, 0, 0, 0.049 * root.strength)
    }
    GradientStop {
        position: 0.8625
        color: "#00000000"
    }
    GradientStop {
        position: 0.8916
        color: Qt.rgba(0, 0, 0, 0.041 * root.strength)
    }
    GradientStop {
        position: 0.9047
        color: "#00000000"
    }
    GradientStop {
        position: 0.9282
        color: Qt.rgba(1, 1, 1, 0.052 * root.strength)
    }
    GradientStop {
        position: 0.9513
        color: "#00000000"
    }
    GradientStop {
        position: 0.9762
        color: "#00000000"
    }
    GradientStop {
        position: 1.0000
        color: "#00000000"
    }
}
