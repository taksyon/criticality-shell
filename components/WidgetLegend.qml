// components/WidgetLegend.qml
import QtQuick
import qs.config
import qs.services

// A desk widget's name on its body, the one way every widget says it: a
// small tab of the widget's colour, and beside it the name once, in label
// capitals. Put it at the top left of the widget's main piece.
Row {
    id: root

    // the name: the widget's legend in services/Widgets.qml
    property string text: ""
    // it stands on a pane of glass (false: on plate)
    property bool glass: false
    // the tab's colour: the widget's tone
    property color tone: Colours.accent

    spacing: Tokens.s(6)

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: Tokens.s(3)
        height: Tokens.s(10)
        color: root.tone
    }
    Txt {
        anchors.verticalCenter: parent.verticalCenter
        text: root.text
        label: true
        color: root.glass ? Colours.displayLabel : Colours.engraving
        font.pixelSize: Tokens.font.tiny
    }
}
