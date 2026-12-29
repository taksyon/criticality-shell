// components/TextReach.qml
import QtQuick

// A text field's reach over the whole box it is drawn in: put one in the
// box, before the rest, and name the field. The pointer is the text cursor
// all over the box, not only on the line of text in it, and a press beside
// the text puts the keyboard and the cursor in the field, at the place
// nearest the press. A right click there brings up the field's menu
// (FieldMenu). Under the field, which takes its own presses as before.
MouseArea {
    id: root

    required property Item field

    anchors.fill: parent
    enabled: field.enabled && !(field.readOnly ?? false)
    cursorShape: enabled ? Qt.IBeamCursor : undefined
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onPressed: mouse => {
        if (mouse.button === Qt.RightButton)
            return;
        const at = mapToItem(field, mouse.x, mouse.y);
        field.forceActiveFocus(Qt.MouseFocusReason);
        field.cursorPosition = field.positionAt(Math.max(0, Math.min(field.width, at.x)), Math.max(0, Math.min(field.height - 1, at.y)));
    }
    onClicked: mouse => {
        if (mouse.button !== Qt.RightButton)
            return;
        const at = mapToItem(field, mouse.x, mouse.y);
        for (const part of field.children)
            if (part.fieldMenu)
                part.fieldMenu.open(at.x, at.y);
    }
}
