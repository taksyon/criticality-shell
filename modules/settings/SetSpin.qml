// modules/settings/SetSpin.qml
import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A spin box: a number on glass with up and down keys. `decimals` above 0
// makes it a real one (the template counts in whole steps). What is typed
// is set on Enter or as the box is left. What is no number (the box
// cleared, a minus sign alone) sets nothing, and the box always ends up
// showing the value it has.
T.SpinBox {
    id: root

    property real number: 0
    property real min: 0
    property real max: 100
    property real step: 1
    property int decimals: 0
    property string unit: ""
    signal picked(real number)

    readonly property real scale10: Math.pow(10, decimals)

    function sync(): void {
        const v = Math.round(number * scale10);
        if (value !== v)
            value = v;
    }
    onNumberChanged: sync()
    Component.onCompleted: sync()
    onValueModified: {
        Sounds.play("tick");
        picked(value / scale10);
    }

    // the box shows its value again, whatever was typed. (Its binding alone
    // runs only when the value's text changes: 55 typed over a value at its
    // most, or a box cleared, would stay on show)
    function settle(): void {
        if (input.text !== displayText)
            input.text = Qt.binding(() => root.displayText);
    }
    // (both after the template has read the box: it does so as Enter is let
    // go, and before it says that the keys have gone)
    Keys.priority: Keys.AfterItem
    Keys.onReleased: event => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            settle();
        event.accepted = false;
    }
    onActiveFocusChanged: if (!activeFocus)
        settle()

    from: Math.round(min * scale10)
    to: Math.round(max * scale10)
    stepSize: Math.max(1, Math.round(step * scale10))
    editable: true
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    wheelEnabled: activeFocus
    opacity: enabled ? 1 : 0.45
    implicitWidth: Tokens.t(132)
    implicitHeight: Tokens.t(26)
    leftPadding: Tokens.t(8)
    rightPadding: Tokens.t(22)

    validator: DoubleValidator {
        bottom: Math.min(root.min, 0)
        top: root.max
        decimals: root.decimals
        notation: DoubleValidator.StandardNotation
    }
    textFromValue: (v, locale) => (v / root.scale10).toFixed(root.decimals)
    // (Number, not parseFloat, which reads 1,234 as 1; but of nothing it
    // makes 0)
    valueFromText: (text, locale) => {
        const n = text.trim() === "" ? NaN : Number(text);
        return isNaN(n) ? root.value : Math.round(n * root.scale10);
    }

    contentItem: Item {
        // the template reads what was typed off its content item, on Enter
        // and as the box is left
        readonly property alias text: input.text

        TextInput {
            id: input
            TextScroll {}

            Keys.forwardTo: [inputVim]

            VimField {
                id: inputVim

                px: n => Tokens.t(n)
            }

            anchors.left: parent.left
            anchors.right: suffix.left
            anchors.rightMargin: Tokens.t(4)
            anchors.verticalCenter: parent.verticalCenter
            text: root.displayText
            readOnly: !root.editable
            validator: root.validator
            inputMethodHints: Qt.ImhFormattedNumbersOnly
            color: Colours.displayText
            selectionColor: Colours.coolant
            selectedTextColor: Colours.crust
            selectByMouse: true
            horizontalAlignment: TextInput.AlignRight
            font.family: Tokens.font.mono
            font.pixelSize: Tokens.font.small
            renderType: Zoom.renderType(input)
            clip: true
        }
        Txt {
            id: suffix

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: root.unit ? implicitWidth : 0
            text: root.unit
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.tiny
        }
    }

    component Arrow: Rectangle {
        property bool held: false
        property bool over: false
        property string glyph

        width: Tokens.t(18)
        color: held ? Colours.surface2 : over ? Colours.surface1 : Colours.surface0

        Icon {
            anchors.centerIn: parent
            text: parent.glyph
            size: Tokens.ti(14)
            color: parent.enabled ? Colours.text : Colours.engraving
        }
    }

    up.indicator: Arrow {
        x: root.width - width - 1
        y: 1
        height: Math.floor((root.height - 2) / 2)
        glyph: "keyboard_arrow_up"
        held: root.up.pressed
        over: root.up.hovered
        enabled: root.value < root.to
    }
    down.indicator: Arrow {
        x: root.width - width - 1
        y: root.height - height - 1
        height: Math.floor((root.height - 2) / 2)
        glyph: "keyboard_arrow_down"
        held: root.down.pressed
        over: root.down.hovered
        enabled: root.value > root.from
    }

    background: Rectangle {
        color: Colours.display
        border.width: 1
        border.color: root.activeFocus ? Colours.coolant : root.hovered ? Colours.edgeStrong : Colours.displayEdge

        FocusRing {
            on: root.activeFocus
        }
        // (short of the up and down keys)
        TextReach {
            anchors.rightMargin: Tokens.t(20)
            field: input
        }
    }
}
