// modules/hardware/PortTabs.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// A row of legends of which one is lit: the faces of a desktop's port map,
// and the steps of its calibration. It says what was pressed; what is lit
// is the owner's to set.
Flow {
    id: root

    // { v, l }
    property var tabs: []
    property string value: ""
    signal picked(string v)

    spacing: Tokens.t(4)

    // (by number: the words change with every plug, and the tab under the
    // pointer must not be made anew)
    Repeater {
        model: root.tabs.length

        ChipKey {
            required property int index
            readonly property var it: root.tabs[index] ?? ({})

            objectName: "portTab"
            width: word.implicitWidth + Tokens.t(20)
            height: Tokens.t(26)
            text: it.l ?? ""
            on: it.v === root.value
            sound: "tab"
            color: on ? Colours.plateRaised : "transparent"
            borderColor: on ? Colours.ion : hovered ? Colours.label : Colours.edge
            ink: on ? Colours.ion : Colours.text
            box.tr: Tokens.t(6)
            word.label: true
            onClicked: root.picked(it.v)
        }
    }
}
