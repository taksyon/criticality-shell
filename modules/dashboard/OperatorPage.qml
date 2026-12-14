pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Criticality
import qs.config
import qs.services
import qs.components

// OPERATOR: the person on shift, as a plant's personnel record would have
// them. Their credentials (photo, name, badge, clearance, session), the
// zones their keycard opens (one per Unix group), their dosimetry (the TLD
// badge's change date, shift and year-to-date dose against the annual
// limit), the qualifications that keep them on the roster, and the console
// keys to lock up or end the shift.
//
// The account details are real; the dose, the badge serials and the due
// dates are a mock, steady for a given user (see services/Radiation.qml).
Item {
    id: root

    property bool live: false
    readonly property string user: Quickshell.env("USER") ?? ""
    property string uid: ""
    property list<string> groups: []
    property string kernel: ""
    readonly property int seed: Radiation.hash(user)
    readonly property date now: Time.now
    readonly property int dayNum: Math.floor(now.getTime() / 86400000)
    readonly property real gap: 8

    // the TLD is exchanged quarterly: issued at the start of the quarter,
    // read out at the start of the next
    readonly property int quarter: Math.floor(now.getMonth() / 3)
    readonly property date tldIssued: new Date(now.getFullYear(), quarter * 3, 1)
    readonly property date tldDue: new Date(now.getFullYear(), quarter * 3 + 3, 1)
    readonly property int tldDays: Math.max(0, Math.ceil((tldDue - now) / 86400000))

    // a status colour for something due in `days`
    function dueColour(days: int): color {
        return days <= 14 ? Colours.accent : days <= 45 ? Colours.hazard : Colours.uranium;
    }
    function dueDate(days: int): string {
        return Qt.formatDate(new Date(now.getTime() + days * 86400000), "dd MMM yyyy").toUpperCase();
    }
    // a recurring requirement every `period` days, at a phase fixed per
    // operator: days until it's next due
    function cycle(period: int, salt: int): int {
        const phase = (seed * salt) % period;
        return period - ((dayNum + phase) % period);
    }

    implicitHeight: column.implicitHeight

    onLiveChanged: if (live && uid === "")
        info.running = true

    Process {
        id: info

        command: ["sh", "-c", "id -u; id -Gn; uname -r"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                root.uid = lines[0] ?? "";
                root.groups = (lines[1] ?? "").split(/\s+/).filter(g => g.length > 0);
                root.kernel = lines[2] ?? "";
            }
        }
    }

    FileView {
        id: hostFile

        path: "/etc/hostname"
        printErrors: false
    }

    // keycard zones: one per group, lit if the operator is in it
    readonly property var zones: [
        { group: "wheel", name: "CONTAINMENT", icon: "shield" },
        { group: "input", name: "CONTROL DESK", icon: "keyboard" },
        { group: "networkmanager", name: "SWITCHYARD", icon: "bolt" },
        { group: "docker", name: "HOT CELL", icon: "science" },
        { group: "video", name: "CCTV", icon: "videocam" },
        { group: "audio", name: "PA SYSTEM", icon: "campaign" },
        { group: "vboxusers", name: "SIMULATOR", icon: "school" },
        { group: "lpadmin", name: "RECORDS", icon: "folder" }
    ]
    readonly property bool supervisor: groups.includes("wheel")

    readonly property var quals: [
        { name: "RAD WORKER II", days: cycle(730, 3) },
        { name: "RESPIRATOR FIT TEST", days: cycle(365, 7) },
        { name: "WHOLE BODY COUNT", days: cycle(365, 11) },
        { name: "SIMULATOR REQUAL", days: cycle(182, 13) },
        { name: "MEDICAL EXAM", days: cycle(730, 17) }
    ]

    component Field: Column {
        property string name
        property string value
        property color colour: Colours.text

        spacing: 2

        Txt {
            text: parent.name
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            text: parent.value
            color: parent.colour
            font.pixelSize: Tokens.font.body
            font.weight: Font.Bold
        }
    }

    Column {
        id: column

        width: parent.width
        spacing: root.gap

        // ---- row 1: credentials, zone access --------------------------
        Row {
            spacing: root.gap

            Panel {
                id: creds

                width: 560
                height: Math.max(implicitHeight, access.implicitHeight)
                title: "Operator Credentials"
                tag: root.supervisor ? "SHIFT SUPERVISOR" : "REACTOR OPERATOR"
                accent: Colours.coolant

                Column {
                    width: 532
                    spacing: 12

                    OperatorBadge {
                        width: parent.width
                        height: 96
                    }
                    Divider {
                        width: parent.width
                    }
                    Grid {
                        width: parent.width
                        columns: 3
                        columnSpacing: 18
                        rowSpacing: 10

                        Field {
                            width: 165
                            name: "BADGE NO."
                            value: "CR-" + (root.uid || "----") + "-" + String(root.seed % 1000).padStart(3, "0")
                            colour: Colours.coolant
                        }
                        Field {
                            width: 165
                            name: "CLEARANCE"
                            value: root.supervisor ? "LEVEL 3 · SRO" : "LEVEL 1 · RO"
                            colour: root.supervisor ? Colours.hazard : Colours.text
                        }
                        Field {
                            width: 165
                            name: "STATION"
                            value: hostFile.text().trim().toUpperCase()
                        }
                        Field {
                            width: 165
                            name: "SESSION"
                            value: ((Quickshell.env("XDG_SESSION_TYPE") ?? "") + " · " + (Quickshell.env("XDG_CURRENT_DESKTOP") ?? "")).toUpperCase()
                        }
                        Field {
                            width: 165
                            name: "SHELL"
                            value: (Quickshell.env("SHELL") ?? "").replace(/.*\//, "")
                        }
                        Field {
                            width: 165
                            name: "KERNEL"
                            value: root.kernel
                        }
                        Field {
                            width: 165
                            name: "ON SHIFT SINCE"
                            value: Qt.formatTime(new Date(root.now.getTime() - Plant.monitor.uptime * 1000), Time.twentyFour ? "HH:mm" : "h:mm AP")
                        }
                        Field {
                            width: 165
                            name: "TIME ON SHIFT"
                            value: Time.duration(Plant.monitor.uptime)
                        }
                        Field {
                            width: 165
                            name: "CREW"
                            // a five-crew rotation, turning over weekly
                            value: "SHIFT " + "ABCDE"[Math.floor(root.dayNum / 7) % 5]
                        }
                    }
                }
            }

            Panel {
                id: access

                width: 900 - 560 - root.gap
                height: creds.height
                title: "Zone Access"
                tag: "KEYCARD " + (root.uid || "----")
                accent: Colours.hazard

                Column {
                    width: access.width - 28
                    spacing: 10

                    Grid {
                        columns: 2
                        columnSpacing: 6
                        rowSpacing: 6

                        Repeater {
                            model: root.zones

                            Rectangle {
                                id: zone

                                required property var modelData
                                readonly property bool granted: root.groups.includes(modelData.group)

                                width: (access.width - 28 - 6) / 2
                                height: 30
                                color: granted ? Colours.lampFill(Colours.coolant) : "transparent"
                                border.color: granted ? Colours.alpha(Colours.coolant, 0.7) : Colours.edge
                                border.width: 1

                                Icon {
                                    x: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: zone.modelData.icon
                                    size: 15
                                    color: zone.granted ? Colours.coolant : Colours.engraving
                                }
                                Txt {
                                    x: 30
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 36
                                    elide: Text.ElideRight
                                    text: zone.modelData.name
                                    label: true
                                    color: zone.granted ? Colours.bright : Colours.engraving
                                    font.pixelSize: Tokens.font.tiny
                                    font.letterSpacing: 1.2
                                }
                            }
                        }
                    }

                    Divider {
                        width: parent.width
                    }

                    // the console keys
                    Row {
                        spacing: 6

                        Key {
                            width: 46
                            height: 40
                            icon: "lock"
                            iconSize: 18
                            onClicked: Session.lock()
                        }
                        HoldButton {
                            width: access.width - 28 - 6 - 46
                            height: 40
                            label: "END SHIFT"
                            detail: "LOG OUT · HOLD"
                            icon: "logout"
                            accent: Colours.accent
                            onActivated: Session.logout()
                        }
                    }
                }
            }
        }

        // ---- row 2: dosimetry, qualifications --------------------------
        Row {
            spacing: root.gap

            Panel {
                id: dosimetry

                width: 560
                height: Math.max(implicitHeight, qualPanel.implicitHeight)
                title: "Dosimetry"
                tag: "TLD · EPD"
                accent: Colours.uranium

                Row {
                    spacing: 22

                    // the TLD: how long until it's swapped
                    Column {
                        spacing: 8

                        Display {
                            padX: 12
                            padY: 8

                            Row {
                                spacing: 8

                                SevenSegment {
                                    height: 46
                                    width: implicitWidth
                                    text: String(root.tldDays).padStart(2, " ")
                                    color: Colours.lit(root.dueColour(root.tldDays))
                                    glow: 9
                                }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2

                                    Txt {
                                        text: "DAYS"
                                        color: Colours.displayText
                                        font.pixelSize: Tokens.font.small
                                        font.weight: Font.Bold
                                    }
                                    Txt {
                                        text: "TO TLD CHANGE"
                                        color: Colours.displayLabel
                                        font.pixelSize: Tokens.font.tiny
                                    }
                                }
                            }
                        }
                        Field {
                            name: "TLD SERIAL"
                            value: "TLD-" + String(root.seed % 100000).padStart(5, "0") + "-Q" + (root.quarter + 1)
                            colour: Colours.coolant
                        }
                        Row {
                            spacing: 18

                            Field {
                                name: "ISSUED"
                                value: Qt.formatDate(root.tldIssued, "dd MMM").toUpperCase()
                            }
                            Field {
                                name: "CHANGE BY"
                                value: Qt.formatDate(root.tldDue, "dd MMM").toUpperCase()
                                colour: root.dueColour(root.tldDays)
                            }
                        }
                    }

                    // the dose: this shift (the EPD), and the year so far
                    Column {
                        width: 560 - 28 - 22 - 210
                        spacing: 10

                        Row {
                            spacing: 24

                            Field {
                                name: "SHIFT DOSE · EPD"
                                value: Radiation.formatDose(Radiation.shiftDose)
                                colour: Colours.uranium
                            }
                            Field {
                                name: "AREA RATE"
                                value: Radiation.doseRate.toFixed(2) + " µSv/h"
                                colour: [Colours.text, Colours.hazard, Colours.accent][Radiation.level]
                            }
                        }

                        Column {
                            width: parent.width
                            spacing: 5

                            Row {
                                width: parent.width

                                Txt {
                                    width: parent.width / 2
                                    text: "YEAR TO DATE"
                                    label: true
                                    color: Colours.engraving
                                    font.pixelSize: Tokens.font.tiny
                                }
                                Txt {
                                    width: parent.width / 2
                                    horizontalAlignment: Text.AlignRight
                                    text: Radiation.formatDose(Radiation.ytdDose) + " / " + Radiation.formatDose(Radiation.annualLimit)
                                    color: Colours.text
                                    font.pixelSize: Tokens.font.small
                                    font.weight: Font.Bold
                                }
                            }
                            RodBar {
                                width: parent.width
                                height: 10
                                cells: 40
                                value: Radiation.ytdDose / Radiation.annualLimit
                                colour: Radiation.ytdDose > Radiation.annualLimit * 0.8 ? Colours.accent : Radiation.ytdDose > Radiation.annualLimit * 0.5 ? Colours.hazard : Colours.uranium
                            }
                            Txt {
                                text: (Radiation.ytdDose / Radiation.annualLimit * 100).toFixed(1) + " % OF LIMIT  ·  " + Radiation.formatDose(Radiation.dailyDose) + " / DAY"
                                label: true
                                // the unit keeps its case: µSv, not MSV
                                font.capitalization: Font.MixedCase
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                            }
                        }

                        Txt {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            text: "Return the TLD to dosimetry by " + Qt.formatDate(root.tldDue, "dddd d MMMM") + " for read-out; collect the next quarter's badge at the access point."
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                }
            }

            Panel {
                id: qualPanel

                width: 900 - 560 - root.gap
                height: dosimetry.height
                title: "Qualifications"
                tag: "ROSTER"
                accent: Colours.ion

                Column {
                    width: qualPanel.width - 28
                    spacing: 7

                    Repeater {
                        model: root.quals

                        Item {
                            id: qual

                            required property var modelData
                            readonly property color tone: root.dueColour(modelData.days)

                            width: parent.width
                            height: 30

                            Rectangle {
                                width: 3
                                height: parent.height
                                color: qual.tone
                            }
                            Column {
                                x: 10
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1

                                Txt {
                                    text: qual.modelData.name
                                    label: true
                                    color: Colours.text
                                    font.pixelSize: Tokens.font.tiny
                                }
                                Txt {
                                    text: "DUE " + root.dueDate(qual.modelData.days)
                                    color: Colours.engraving
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                            Txt {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: qual.modelData.days + " D"
                                color: qual.tone
                                font.pixelSize: Tokens.font.body
                                font.weight: Font.Bold
                            }
                        }
                    }
                }
            }
        }
    }
}
