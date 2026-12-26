// components/OperatorBadge.qml
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import qs.config
import qs.services

// The operator on shift: a hexagonal photo (or their initial), full name
// from the passwd entry, and the login name as their ID.
Item {
    id: root

    readonly property string user: Quickshell.env("USER") ?? ""
    property string realName: ""
    readonly property list<string> photos: [Config.lock.avatar.replace(/^~(?=\/)/, Quickshell.env("HOME") ?? ""), (Quickshell.env("HOME") ?? "") + "/.face", "/var/lib/AccountsService/icons/" + user].filter(p => p.length > 0)
    property int photo: 0

    implicitWidth: Tokens.s(520)
    implicitHeight: Tokens.s(112)

    Process {
        running: root.user.length > 0
        command: ["getent", "passwd", root.user]
        stdout: StdioCollector {
            onStreamFinished: root.realName = (text.split(":")[4] ?? "").split(",")[0].trim()
        }
    }

    Item {
        id: avatar

        width: root.height
        height: width

        // the hexagon, pointy side up, inset for the frame's stroke
        readonly property var hex: {
            const cx = width / 2, cy = height / 2, r = width / 2 - 3, pts = [];
            for (let i = 0; i <= 6; i++) {
                const a = Math.PI / 180 * (60 * (i % 6) - 30);
                pts.push(Qt.point(cx + r * Math.cos(a), cy + r * Math.sin(a)));
            }
            return pts;
        }

        // the photo (or the initial on a raised plate), masked to the
        // hexagon, so nothing outside it is painted: the badge sits on a
        // see-through panel (appearance.transparency) as well as a solid one
        Item {
            id: face

            anchors.fill: parent
            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: hexMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
            }

            Rectangle {
                anchors.fill: parent
                color: Colours.plateRaised
            }
            Txt {
                anchors.centerIn: parent
                visible: img.status !== Image.Ready
                text: (root.realName || root.user || "?").charAt(0).toUpperCase()
                color: Colours.accent
                font.pixelSize: Tokens.font.px(48)
                font.weight: Font.ExtraBold
            }
            Image {
                id: img

                anchors.fill: parent
                source: root.photo < root.photos.length ? "file://" + root.photos[root.photo] : ""
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(width * 2, height * 2)
                asynchronous: true
                smooth: true
                mipmap: true
                // not there: try the next place a photo might be
                onStatusChanged: if (status === Image.Error)
                    root.photo++
            }
        }

        Shape {
            id: hexMask

            anchors.fill: parent
            visible: false
            layer.enabled: true
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                fillColor: "white"
                strokeWidth: -1
                PathPolyline {
                    path: avatar.hex
                }
            }
        }

        // the frame: the accent, with a little glow
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: Colours.accent
                shadowBlur: 0.5
                shadowHorizontalOffset: 0
                shadowVerticalOffset: 0
            }

            ShapePath {
                fillColor: "transparent"
                strokeColor: Colours.accent
                strokeWidth: 2.5
                joinStyle: ShapePath.MiterJoin
                PathPolyline {
                    path: avatar.hex
                }
            }
        }
    }

    Column {
        anchors.left: avatar.right
        anchors.leftMargin: Tokens.s(24)
        anchors.right: parent.right
        anchors.verticalCenter: avatar.verticalCenter
        spacing: Tokens.s(6)

        Txt {
            text: "OPERATOR ON SHIFT"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.small
        }
        Txt {
            width: parent.width
            elide: Text.ElideRight
            text: (root.realName || root.user).toUpperCase()
            color: Colours.bright
            font.pixelSize: Tokens.font.px(26)
            font.weight: Font.Bold
            font.letterSpacing: 2
        }
        Txt {
            text: "ID  " + root.user
            color: Colours.coolant
            font.pixelSize: Tokens.font.px(14)
            font.letterSpacing: 2
        }
    }
}
