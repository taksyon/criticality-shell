// modules/settings/SetProgress.qml
import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A progress bar: a row of cells, lit as far as it has got.
T.ProgressBar {
    id: root

    property color tone: Colours.coolant
    property int cells: 20

    implicitWidth: Tokens.t(120)
    implicitHeight: Tokens.t(8)

    contentItem: RodBar {
        value: root.position
        cells: root.cells
        colour: root.tone
        offColour: Colours.surface0
    }
    background: Item {}
}
