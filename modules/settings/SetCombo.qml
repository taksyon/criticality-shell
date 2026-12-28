// modules/settings/SetCombo.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A combo box. `options` are values, or { v: value, l: label }; `value`
// is the one picked. `free` lets anything be typed instead (a path, a font
// that isn't listed): it is set on Enter or when the box is left.
T.ComboBox {
    id: root

    property var options: []
    property var value
    property bool free: false
    // each row in its own face (a font list)
    property bool faces: false
    // shown in the box while it is empty (`free`)
    property string hint: ""
    signal picked(var value)

    readonly property var rows: options.map(o => o !== null && typeof o === "object" ? o : ({
                v: o,
                l: String(o)
            }))

    function sync(): void {
        const i = rows.findIndex(r => r.v === value);
        if (currentIndex !== i)
            currentIndex = i;
        if (free && editText !== String(value ?? "")) {
            // (as it is: "alph" set is not to become "alpha")
            quiet = true;
            editText = String(value ?? "");
            quiet = false;
        }
    }
    function take(): void {
        if (!free)
            return;
        const hit = rows.find(r => r.l.toLowerCase() === editText.toLowerCase());
        const v = hit ? hit.v : editText;
        if (v !== value)
            picked(v);
        // (the value may be as it was: "alpha" typed over Alpha, or a word
        // the one who asked would not have. The box shows what is set)
        sync();
    }
    onValueChanged: sync()
    onRowsChanged: sync()
    // (new rows are a new model, and the box goes back to its first row
    // once it has taken them in: after sync() above has run)
    onModelChanged: Qt.callLater(sync)
    Component.onCompleted: sync()
    onActivated: index => {
        Sounds.play("tick");
        picked(rows[index].v);
    }
    onAccepted: take()
    onActiveFocusChanged: if (!activeFocus && !popup.visible)
        take()

    model: rows
    textRole: "l"
    valueRole: "v"
    // The template fills in the rest of a word it knows at every change of
    // the text but a Backspace or Delete, so what a Vim key takes out would
    // come straight back: it is not listening while one edits, nor while
    // the value set is put in the box
    property bool quiet: false
    editable: free && !quiet
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    opacity: enabled ? 1 : 0.45
    implicitWidth: Tokens.t(220)
    implicitHeight: Tokens.t(26)
    leftPadding: Tokens.t(8)
    rightPadding: Tokens.t(24)

    delegate: T.ItemDelegate {
        id: option

        required property var modelData
        required property int index

        width: ListView.view?.width ?? 0
        implicitHeight: Tokens.t(24)
        leftPadding: Tokens.t(8)
        rightPadding: Tokens.t(8)
        hoverEnabled: true
        highlighted: root.highlightedIndex === index

        contentItem: Txt {
            text: option.modelData.l
            color: option.highlighted ? Colours.crust : option.index === root.currentIndex ? Colours.coolant : Colours.text
            font.family: root.faces && option.modelData.v ? option.modelData.v : Tokens.font.mono
            font.pixelSize: Tokens.font.small
            elide: Text.ElideRight
        }
        background: Rectangle {
            color: option.highlighted ? Colours.coolant : "transparent"
        }
    }

    indicator: Icon {
        x: root.width - width - Tokens.t(5)
        y: Math.round((root.height - height) / 2)
        text: "unfold_more"
        size: Tokens.ti(15)
        color: root.popup.visible ? Colours.displayCoolant : Colours.displayLabel
    }

    contentItem: T.TextField {
        id: shown
        TextScroll {}

        Keys.forwardTo: [shownVim]

        VimField {
            id: shownVim

            px: n => Tokens.t(n)
            quietly: edit => {
                root.quiet = true;
                edit();
                root.quiet = false;
                root.editText = shown.text;
            }
        }

        leftPadding: 0
        rightPadding: 0
        text: root.free ? root.editText : root.displayText
        readOnly: !root.free
        enabled: root.free
        // (scrolled to the cursor only while typing: left, a long name
        // shows its start, not its tail)
        autoScroll: root.free && activeFocus
        inputMethodHints: root.inputMethodHints
        validator: root.validator
        selectByMouse: root.free
        color: Colours.displayText
        selectionColor: Colours.coolant
        selectedTextColor: Colours.crust
        verticalAlignment: TextInput.AlignVCenter
        font.family: Tokens.font.mono
        font.pixelSize: Tokens.font.small
        renderType: Zoom.renderType(shown)
        clip: true

        Txt {
            visible: root.hint !== "" && shown.text === "" && shown.preeditText === ""
            width: parent.width
            anchors.verticalCenter: parent.verticalCenter
            text: root.hint
            elide: Text.ElideRight
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.small
            font.italic: true
        }
    }

    background: Rectangle {
        color: Colours.display
        border.width: 1
        border.color: root.activeFocus || root.popup.visible ? Colours.coolant : root.hovered ? Colours.edgeStrong : Colours.displayEdge

        FocusRing {
            on: root.visualFocus || (root.editable && root.activeFocus)
        }
    }

    popup: T.Popup {
        onAboutToShow: Sounds.play("tick")
        y: root.height + 2
        width: root.width
        height: Math.min(contentItem.implicitHeight + 2, Tokens.t(24) * 9 + 2)
        padding: 1
        margins: Tokens.t(6)

        contentItem: ListView {
            id: list

            Coast {
                target: list
            }

            clip: true
            implicitHeight: contentHeight
            model: root.delegateModel
            currentIndex: root.highlightedIndex
            highlightMoveDuration: 0
            boundsBehavior: Flickable.StopAtBounds

            T.ScrollBar.vertical: SetScrollBar {}
        }
        background: Rectangle {
            color: Colours.surfaceContainerHigh
            border.width: 1
            border.color: Colours.coolant
        }
    }
}
