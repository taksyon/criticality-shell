// modules/assistant/Lightbox.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// A picture of the conversation held up larger over the whole pane:
// a monitor of the board brought up on one feed, its frame the shape
// of the plates, its name and path under it. Escape (it has the keys
// while it is up) or a click anywhere puts it down, and nothing else:
// the window or the plate stays as it was.
Item {
    id: lightboxView

    required property PaneState pane

    objectName: "lightbox"
    anchors.fill: parent
    visible: lightboxView.pane.lightbox !== null
    z: 50
    Keys.onEscapePressed: lightboxView.pane.closeShot()

    readonly property real pad: Tokens.s(16)
    readonly property real roomW: width - pad * 2 - Tokens.s(12)
    readonly property real roomH: height - pad * 2 - Tokens.s(12) - caption.height - title.height - Tokens.s(16)
    // the picture's own size, or what fits of it
    readonly property real fit: big.implicitWidth > 0 && big.implicitHeight > 0 ? Math.min(1, roomW / big.implicitWidth, roomH / big.implicitHeight) : 1

    Rectangle {
        anchors.fill: parent
        color: Colours.alpha(Colours.base, 0.94)
    }
    MouseArea {
        anchors.fill: parent
        enabled: lightboxView.visible
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onClicked: {
            Sounds.play("tick");
            lightboxView.pane.closeShot();
        }
        onWheel: wheel => wheel.accepted = true
    }
    Column {
        anchors.centerIn: parent
        spacing: Tokens.s(8)

        Item {
            id: title

            width: frame.width
            height: titleWord.implicitHeight

            Txt {
                id: titleWord

                text: "FEED · " + String(lightboxView.pane.lightbox?.name ?? "").toUpperCase()
                width: Math.min(implicitWidth, parent.width - closeWord.width - Tokens.s(12))
                elide: Text.ElideMiddle
                label: true
                color: Colours.coolant
                font.pixelSize: Tokens.font.tiny
            }
            Txt {
                id: closeWord

                anchors.right: parent.right
                text: "ESC · CLOSE"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
        }
        Item {
            id: frame

            width: Math.max(Tokens.s(160), Math.round(big.implicitWidth * lightboxView.fit) + Tokens.s(12))
            height: Math.max(Tokens.s(100), Math.round(big.implicitHeight * lightboxView.fit) + Tokens.s(12))

            Image {
                id: big

                objectName: "lightboxImage"
                anchors.centerIn: parent
                width: Math.round(implicitWidth * lightboxView.fit)
                height: Math.round(implicitHeight * lightboxView.fit)
                source: lightboxView.visible ? lightboxView.pane.fileUrl(String(lightboxView.pane.lightbox?.path ?? "")) : ""
                // (decoded at no more than the pane can show: a
                // photograph's full size is many times that. No
                // fillMode: with PreserveAspectFit the decoder takes
                // sourceSize as a box to fill and blows a small
                // picture up; without, it only ever scales down.)
                sourceSize.width: Math.max(1, Math.round(lightboxView.roomW))
                sourceSize.height: Math.max(1, Math.round(lightboxView.roomH))
                asynchronous: true
                cache: false
                smooth: true
                mipmap: true
            }
            Txt {
                visible: big.status === Image.Error
                anchors.centerIn: parent
                text: "GONE"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.small
            }
            CutBox {
                anchors.fill: parent
                tl: Tokens.s(12)
                br: Tokens.s(12)
                color: "transparent"
                borderColor: Colours.coolant
                borderWidth: 1
            }
            CornerTicks {
                atTop: true
                inset: -Tokens.s(6)
                color: Colours.alpha(Colours.coolant, 0.6)
            }
        }
        Txt {
            id: caption

            width: frame.width
            text: Assistant.tilde(String(lightboxView.pane.lightbox?.path ?? ""))
            elide: Text.ElideMiddle
            color: Colours.engraving
            font.family: Tokens.font.mono
            font.pixelSize: Tokens.font.tiny
        }
    }
}
