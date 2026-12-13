import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components

// PLANT POWER CONTROL: every action is hold-to-confirm, as on the SDDM
// board, so a stray click can't shut the plant down.
Panel {
    id: root

    signal done

    title: "Plant Power Control"
    tag: "SYSTEM"
    accent: Colours.accent

    ColumnLayout {
        width: 300
        spacing: 6

        HoldButton {
            Layout.fillWidth: true
            label: "SCRAM"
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
        HoldButton {
            Layout.fillWidth: true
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
            Layout.topMargin: 4
            Layout.bottomMargin: 4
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
