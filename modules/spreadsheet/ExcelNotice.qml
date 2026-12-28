// modules/spreadsheet/ExcelNotice.qml
import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The card over an Excel file just opened (Spreadsheet.notice): it is only
// looked at here, never changed, and why; and the ways on: a copy to
// change, or an office program for the file itself. Enter, Escape or a
// click beside it leave it to be looked at.
Item {
    id: root

    required property Item pane
    readonly property var sheet: pane.sheet
    readonly property bool bad: sheet.fault !== ""

    objectName: "excelNotice"
    visible: Spreadsheet.notice
    // (once Qt is done showing or hiding it: before, the keyboard goes back
    // to where it was)
    onVisibleChanged: Qt.callLater(keys)
    Component.onCompleted: Qt.callLater(keys)

    function keys(): void {
        if (visible)
            box.forceActiveFocus();
        else if (!pane.editing)
            pane.takeKeys();
    }
    function look(): void {
        Spreadsheet.notice = false;
    }

    Rectangle {
        anchors.fill: parent
        color: Colours.alpha(Colours.crust, 0.6)

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            onClicked: {
                Sounds.play("dismiss");
                root.look();
            }
            onWheel: wheel => wheel.accepted = true
        }
    }
    CutBox {
        id: box

        objectName: "excelCard"
        anchors.centerIn: parent
        width: Math.min(parent.width - Tokens.t(24), Tokens.t(520))
        height: Math.min(parent.height - Tokens.t(24), words.y + words.height + ways.height + Tokens.t(36))
        tl: Tokens.t(8)
        br: Tokens.t(8)
        color: Colours.base
        borderColor: Colours.hazard
        focus: true
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape || event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                root.look();
            else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)
                return;
            // (nothing typed gets to the sheet under it)
            event.accepted = true;
        }

        MouseArea {
            anchors.fill: parent
        }
        Icon {
            id: mark

            x: Tokens.t(16)
            y: Tokens.t(14)
            text: root.bad ? "error" : "lock"
            size: Tokens.ti(20)
            color: Colours.hazard
        }
        Txt {
            id: head

            anchors.verticalCenter: mark.verticalCenter
            x: mark.x + mark.width + Tokens.t(10)
            width: parent.width - x - Tokens.t(16)
            text: root.bad ? "EXCEL FILE: NOT READ" : "EXCEL FILE: READ ONLY"
            label: true
            color: Colours.hazard
            font.pixelSize: Tokens.font.body
            elide: Text.ElideRight
        }
        Txt {
            id: words

            objectName: "excelNoticeText"
            x: Tokens.t(16)
            y: mark.y + mark.height + Tokens.t(12)
            width: parent.width - Tokens.t(32)
            wrapMode: Text.Wrap
            color: Colours.text
            font.pixelSize: Tokens.font.small
            text: {
                const s = root.sheet, out = [];
                if (root.bad)
                    out.push(Spreadsheet.name + ": " + s.fault + ".");
                else
                    out.push("You can look at " + Spreadsheet.name + " here, but not change it. Saving it from here would lose what Heat balance can't keep, such as colours, charts, macros and its other sheets.");
                if (!root.bad)
                    out.push("EDIT A COPY makes a new sheet of this one, to save as CSV or export to a new Excel file. The Excel file stays as it is." + (s.fixed > 0 ? " " + (s.fixed === 1 ? "One formula" : s.fixed + " formulas") + " of " + s.formulas + " can't be worked out here, and will be the value Excel saved." : ""));
                out.push(Spreadsheet.office ? "To change the file itself, open it in " + Spreadsheet.officeName + "." : "To change the file itself you need an office program, such as LibreOffice. None was found.");
                return out.join("\n\n");
            }
        }
        Flow {
            id: ways

            x: Tokens.t(16)
            y: words.y + words.height + Tokens.t(16)
            width: parent.width - Tokens.t(32)
            spacing: Tokens.t(8)
            layoutDirection: Qt.RightToLeft

            SetButton {
                objectName: "excelLook"
                text: root.bad ? "CLOSE" : "JUST LOOK"
                onClicked: root.look()
            }
            SetButton {
                objectName: "excelCopy"
                visible: !root.bad
                glyph: "edit_document"
                text: "EDIT A COPY"
                onClicked: Spreadsheet.editCopy()
            }
            SetButton {
                objectName: "excelOffice"
                visible: Spreadsheet.office !== null
                glyph: "open_in_new"
                tone: Colours.hazard
                text: "OPEN IN " + Spreadsheet.officeName.toUpperCase()
                onClicked: Spreadsheet.openOffice()
            }
        }
    }
}
