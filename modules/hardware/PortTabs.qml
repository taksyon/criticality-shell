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

        Item {
            id: tab

            required property int index
            readonly property var it: root.tabs[index] ?? ({})
            readonly property bool lit: it.v === root.value

            objectName: "portTab"
            width: legend.implicitWidth + Tokens.t(20)
            height: Tokens.t(26)

            CutBox {
                anchors.fill: parent
                tr: Tokens.t(6)
                color: tab.lit ? Colours.plateRaised : "transparent"
                borderColor: tab.lit ? Colours.ion : mouse.containsMouse ? Colours.label : Colours.edge
            }
            Txt {
                id: legend

                anchors.centerIn: parent
                text: tab.it.l ?? ""
                label: true
                color: tab.lit ? Colours.ion : Colours.text
                font.pixelSize: Tokens.font.tiny
            }
            MouseArea {
                id: mouse

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Sounds.play("tab");
                    root.picked(tab.it.v);
                }
            }
        }
    }
}
