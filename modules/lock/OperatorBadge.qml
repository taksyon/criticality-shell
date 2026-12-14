import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components

// The operator on shift: a hexagonal photo (or their initial), full name
// from the passwd entry, and the login name as their ID.
Item {
    id: root

    readonly property string user: Quickshell.env("USER") ?? ""
    property string realName: ""
    readonly property list<string> photos: [Config.lock.avatar, (Quickshell.env("HOME") ?? "") + "/.face", "/var/lib/AccountsService/icons/" + user].filter(p => p.length > 0)
    property int photo: 0

    implicitWidth: 520
    implicitHeight: 112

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

        // paint over everything outside the hexagon, then frame it
        Canvas {
            anchors.fill: parent
            onWidthChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                const cx = width / 2, cy = height / 2, r = width / 2 - 3;
                const hex = () => {
                    for (let i = 0; i < 6; i++) {
                        const a = Math.PI / 180 * (60 * i - 30);
                        const x = cx + r * Math.cos(a), y = cy + r * Math.sin(a);
                        if (i === 0)
                            ctx.moveTo(x, y);
                        else
                            ctx.lineTo(x, y);
                    }
                    ctx.closePath();
                };
                ctx.fillStyle = Colours.plate;
                ctx.fillRule = Qt.OddEvenFill;
                ctx.beginPath();
                ctx.rect(0, 0, width, height);
                hex();
                ctx.fill();
                ctx.shadowColor = Colours.accent;
                ctx.shadowBlur = 10;
                ctx.strokeStyle = Colours.accent;
                ctx.lineWidth = 2.5;
                ctx.beginPath();
                hex();
                ctx.stroke();
            }
        }
    }

    Column {
        anchors.left: avatar.right
        anchors.leftMargin: 24
        anchors.right: parent.right
        anchors.verticalCenter: avatar.verticalCenter
        spacing: 6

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
