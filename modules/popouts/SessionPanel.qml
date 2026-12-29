// modules/popouts/SessionPanel.qml
import QtQuick
import QtQuick.Layouts
import Criticality
import qs.config
import qs.services
import qs.components

// PLANT POWER CONTROL: every action is hold-to-confirm, as on the SDDM
// board, so a stray click can't shut the plant down. Over them hangs the
// safety sign: days since the machine last went down without being shut
// down (services/Safety.qml).
Panel {
    id: root

    signal done

    title: "Plant Power Control"
    tag: "SYSTEM"
    accent: Colours.accent

    ColumnLayout {
        // (wider when the sign's lines need it: the text grows before the plates do)
        width: Math.max(Tokens.s(300), signBody.implicitWidth + Tokens.s(12) * 2)
        spacing: Tokens.s(6)

        // the safety sign, in safety green
        Item {
            id: sign

            readonly property color ink: Colours.uranium

            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.s(4)
            implicitHeight: signBody.implicitHeight + Tokens.s(9) * 2

            Rectangle {
                anchors.fill: parent
                color: Colours.alpha(sign.ink, 0.07)
                border.color: sign.ink
                border.width: 1
            }
            // a sign's inner keyline
            Rectangle {
                anchors.fill: parent
                anchors.margins: Tokens.s(3)
                color: "transparent"
                border.color: Colours.alpha(sign.ink, 0.35)
                border.width: 1
            }

            Column {
                id: signBody

                anchors.horizontalCenter: parent.horizontalCenter
                y: Tokens.s(9)
                spacing: Tokens.s(5)

                Txt {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "THIS PLANT HAS OPERATED"
                    label: true
                    color: sign.ink
                    font.pixelSize: Tokens.font.tiny
                    font.weight: Font.Bold
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Tokens.s(10)

                    Display {
                        padX: Tokens.s(8)
                        padY: Tokens.s(5)

                        SevenSegment {
                            height: Tokens.s(34)
                            width: implicitWidth
                            text: Alarms.lampTest ? "888" : String(Math.min(999, Safety.days)).padStart(3, "0")
                            color: Colours.displayUranium
                            glow: Tokens.sf(8)
                        }
                    }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Safety.days === 1 ? "DAY" : "DAYS"
                        color: sign.ink
                        font.pixelSize: Tokens.font.huge
                        font.weight: Font.Bold
                        font.letterSpacing: 2
                    }
                }
                Txt {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "WITHOUT AN UNPLANNED SHUTDOWN"
                    label: true
                    color: sign.ink
                    font.pixelSize: Tokens.font.tiny
                    font.weight: Font.Bold
                }
                Txt {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: (Safety.lastTrip > 0 ? "LAST " + Qt.formatDateTime(new Date(Safety.lastTrip), "d MMM yyyy").toUpperCase() : "NONE ON RECORD") + "  ·  BEST " + Safety.record + " D"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny - 1
                    font.letterSpacing: 1
                }
            }
        }

        HoldButton {
            Layout.fillWidth: true
            label: "SCRAM"
            // (the trip alarm follows: Session.shutdown)
            detail: "SHUT DOWN · HOLD"
            icon: "power_settings_new"
            accent: Colours.accent
            onActivated: {
                root.done();
                Session.shutdown();
            }
        }
        HoldButton {
            Layout.fillWidth: true
            label: "TRIP & RESTART"
            sound: "scram"
            detail: "REBOOT · HOLD"
            icon: "restart_alt"
            accent: Colours.accent
            onActivated: {
                root.done();
                Session.reboot();
            }
        }
        HoldButton {
            Layout.fillWidth: true
            label: "HOT STANDBY"
            detail: "SUSPEND · HOLD"
            icon: "bedtime"
            accent: Colours.hazard
            onActivated: {
                root.done();
                Session.suspend();
            }
        }
        // (not on a machine that never hibernates: session.hibernate empty)
        HoldButton {
            Layout.fillWidth: true
            visible: Session.canHibernate
            label: "COLD STANDBY"
            detail: "HIBERNATE · HOLD"
            icon: "ac_unit"
            accent: Colours.coolant
            onActivated: {
                root.done();
                Session.hibernate();
            }
        }

        Divider {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.s(4)
            Layout.bottomMargin: Tokens.s(4)
        }

        HoldButton {
            Layout.fillWidth: true
            label: "SEAL CONTAINMENT"
            detail: "LOCK · HOLD"
            icon: "lock"
            accent: Colours.coolant
            holdMs: Math.min(400, Config.session.holdMs)
            onActivated: {
                root.done();
                Session.lock();
            }
        }
        HoldButton {
            Layout.fillWidth: true
            label: "END SHIFT"
            sound: "scram"
            detail: "LOG OUT · HOLD"
            icon: "logout"
            accent: Colours.hazard
            onActivated: {
                root.done();
                Session.logout();
            }
        }
    }
}
