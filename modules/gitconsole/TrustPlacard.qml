// modules/gitconsole/TrustPlacard.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The hold placard over CONFIGURATION CONTROL while a repository is held
// (services/GitTrust): it names programs of its own, git would run them on
// a status, a diff, STAGE, DISCARD, COMMIT or SWITCH, and nothing is run
// until TRUST is held. The lines are what GitTrust found, as plain text.
Item {
    id: placard

    CutBox {
        anchors.fill: parent
        tr: Tokens.t(12)
        bl: Tokens.t(8)
        color: Colours.alpha(Colours.crust, 0.7)
        borderColor: Colours.hazard
    }
    HazardStripes {
        x: Tokens.t(2)
        y: Tokens.t(2)
        width: parent.width - Tokens.t(4)
        height: Tokens.t(10)
        opacity: 0.6
    }

    Column {
        id: head

        x: Tokens.t(24)
        y: Tokens.t(28)
        width: parent.width - Tokens.t(48)
        spacing: Tokens.t(8)

        Row {
            spacing: Tokens.t(12)

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: "gpp_maybe"
                size: Tokens.ti(30)
                color: Colours.hazard
            }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: "REPOSITORY HELD"
                label: true
                color: Colours.hazard
                font.pixelSize: Tokens.font.body
            }
        }
        Txt {
            width: parent.width
            text: GitConsole.repo
            elide: Text.ElideMiddle
            font.family: Tokens.font.fixed
            font.pixelSize: Tokens.font.small
            color: Colours.bright
        }
        Txt {
            width: parent.width
            text: "It runs programs of its own. Git would start them on a status, a diff, STAGE, DISCARD, COMMIT or SWITCH. Nothing has run. Trust it only if you know where it came from."
            wrapMode: Text.Wrap
            color: Colours.text
            font.pixelSize: Tokens.font.small
        }
    }

    ListView {
        id: list

        objectName: "trustList"
        x: Tokens.t(24)
        anchors.top: head.bottom
        anchors.topMargin: Tokens.t(14)
        anchors.bottom: keys.top
        anchors.bottomMargin: Tokens.t(14)
        width: parent.width - Tokens.t(48)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: GitConsole.heldItems

        Coast {
            target: list
        }

        delegate: Txt {
            required property string modelData

            width: list.width
            height: Tokens.t(22)
            text: modelData
            elide: Text.ElideRight
            textFormat: Text.PlainText
            verticalAlignment: Text.AlignVCenter
            font.family: Tokens.font.fixed
            font.pixelSize: Tokens.font.small
            color: Colours.uranium
        }
    }

    Row {
        id: keys

        anchors.right: parent.right
        anchors.rightMargin: Tokens.t(24)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.t(20)
        spacing: Tokens.t(14)

        Key {
            anchors.verticalCenter: parent.verticalCenter
            width: Tokens.t(150)
            height: Tokens.t(44)
            icon: "close"
            text: "BACK OUT"
            onClicked: GitConsole.untrust()
        }
        HoldButton {
            objectName: "trustKey"
            width: Tokens.t(400)
            height: Tokens.t(48)
            label: "TRUST"
            detail: "HOLD: LET IT RUN THESE"
            icon: "verified_user"
            accent: Colours.hazard
            onActivated: GitConsole.trustHeld()
        }
    }
}
