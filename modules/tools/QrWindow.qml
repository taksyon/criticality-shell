// modules/tools/QrWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components

// The QR window: the text a QR READ found (COPY, and OPEN for a link), or
// the code QR MAKE drew from the clipboard, large enough to scan off the
// screen (SAVE beside the screenshots, COPY the picture).
FloatingWindow {
    id: win

    readonly property bool making: Instruments.qrMode === "make"

    title: "QR code"
    color: Colours.base
    implicitWidth: Tokens.s(520)
    implicitHeight: making ? Tokens.s(660) : Tokens.s(380)
    minimumSize: Qt.size(Tokens.s(360), Tokens.s(280))

    onClosed: Instruments.closeQr()

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape)
                Instruments.closeQr();
            else if (event.key === Qt.Key_C && (event.modifiers & Qt.ControlModifier))
                win.making ? Instruments.copyQrImage() : Instruments.copy(Instruments.qrText);
            else if (event.key === Qt.Key_S && (event.modifiers & Qt.ControlModifier) && win.making)
                Instruments.saveQr();
            else
                return;
            event.accepted = true;
        }

        Panel {
            anchors.fill: parent
            anchors.margins: Tokens.s(10)
            title: win.making ? "QR MAKE" : "QR READ"
            tag: win.making ? "FROM CLIPBOARD" : Instruments.qrText.length + " CHARS"
            accent: Colours.coolant

            Column {
                width: parent.width
                spacing: Tokens.s(12)

                // the code, drawn without smoothing so its modules stay sharp
                Rectangle {
                    visible: win.making
                    anchors.horizontalCenter: parent.horizontalCenter
                    readonly property real side: Math.min(parent.width, win.height - Tokens.s(260))
                    width: side
                    height: side
                    color: "white"

                    Image {
                        anchors.fill: parent
                        anchors.margins: Tokens.s(4)
                        fillMode: Image.PreserveAspectFit
                        smooth: false
                        mipmap: false
                        cache: false
                        source: win.making && Instruments.qrImage ? "file://" + Instruments.qrImage + "?" + Instruments.qrStamp : ""
                    }
                }

                Rectangle {
                    width: parent.width
                    height: Math.min(Tokens.s(win.making ? 70 : 200), textBox.implicitHeight + Tokens.s(16))
                    color: Colours.crust
                    border.color: Colours.edge
                    clip: true

                    Flickable {
                        id: qrFlick

                        Coast {
                            target: qrFlick
                        }

                        anchors.fill: parent
                        anchors.margins: Tokens.s(8)
                        contentHeight: textBox.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        TextEdit {
                            id: textBox

                            width: parent.width
                            text: Instruments.qrText
                            readOnly: true
                            selectByMouse: true
                            wrapMode: TextEdit.WrapAnywhere
                            color: Colours.text
                            selectionColor: Colours.coolant
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.body
                        }
                    }
                }

                Row {
                    anchors.right: parent.right
                    spacing: Tokens.s(8)

                    Key {
                        visible: !win.making && Instruments.isUrl(Instruments.qrText)
                        width: Tokens.s(96)
                        text: "OPEN"
                        onClicked: {
                            Instruments.open(Instruments.qrText.trim());
                            Instruments.closeQr();
                        }
                    }
                    Key {
                        visible: win.making
                        width: Tokens.s(96)
                        text: "SAVE"
                        onClicked: Instruments.saveQr()
                    }
                    Key {
                        width: Tokens.s(96)
                        text: "COPY"
                        onClicked: win.making ? Instruments.copyQrImage() : Instruments.copy(Instruments.qrText)
                    }
                    Key {
                        width: Tokens.s(96)
                        text: "CLOSE"
                        onClicked: Instruments.closeQr()
                    }
                }
            }
        }
    }
}
