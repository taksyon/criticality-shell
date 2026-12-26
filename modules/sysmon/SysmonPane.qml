// modules/sysmon/SysmonPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// THE PARAMETER DISPLAY: the machine's own figures of its work
// (services/Sysmon), a tab a kind of hardware.
//   - The tabs across the top: OVERVIEW, CPU, MEMORY, GPU, DISKS, NETWORK,
//     POWER and SENSORS, by their keys, 1 to 8, or Left and Right. Each is a
//     board of plates: a chart, and rows under it. What the machine has not
//     got is said in words on the plate it would be on.
//   - PAUSE (or Space) stops the reading, the charts with it; RATE (R) and
//     SPAN (S) step through how often it reads and how far back the charts
//     go. The pointer on a chart says what it was then.
//   - A click on a row copies its value; COPY (C) takes the whole tab.
//   - The keys at the foot open the windows that go deeper.
//   crit-shell ipc call sysmon toggle | open [tab] | close
Item {
    id: pane

    Component.onCompleted: {
        Sysmon.pane = pane;
        deal();
    }
    Component.onDestruction: {
        if (Sysmon.pane === pane)
            Sysmon.pane = null;
    }

    readonly property var plates: Sysmon.monitor.plates
    readonly property var here: Sysmon.tabs.find(t => t.key === Sysmon.tab)
    // the last thing copied, said for a moment
    property string said: ""

    function copy(text: string, what: string): void {
        Quickshell.clipboardText = text;
        Sounds.play("tick");
        said = what;
        hush.restart();
    }
    function copyTab(): void {
        copy(Sysmon.monitor.asText(), "THE WHOLE TAB");
    }
    function time(s: real): string {
        return s < 1 ? s.toFixed(s * 10 % 1 ? 2 : 1) + " S" : s < 60 ? +s.toFixed(1) + " S" : +(s / 60).toFixed(1) + " MIN";
    }

    Timer {
        id: hush

        interval: 1800
        onTriggered: pane.said = ""
    }

    // The plates dealt to the columns, each to the shortest so far, by the
    // rows each has as it comes. Only as a plate comes or goes, or the
    // columns do: a row more or less moves no plate.
    property var dealt: []
    property string dealtTab: ""
    function deal(): void {
        const n = board.columns;
        const out = Array.from({
            length: n
        }, () => []);
        const tall = new Array(n).fill(0);
        for (const p of plates) {
            const i = tall.indexOf(Math.min(...tall));
            out[i].push(p);
            tall[i] += 3 + p.rows.count + (p.traceKeys.length > 0 ? 5 : 0) + (p.note ? 2 : 0) + (p.heat ? 2 : 0);
        }
        const y = dealtTab === Sysmon.tab ? board.contentY : 0;
        dealt = out;
        dealtTab = Sysmon.tab;
        board.contentY = Math.max(0, Math.min(y, board.contentHeight - board.height));
    }
    onPlatesChanged: deal()

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: e => {
            if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                return;
            const digit = e.key - Qt.Key_1;
            if (digit >= 0 && digit < Sysmon.tabs.length)
                Sysmon.tab = Sysmon.tabs[digit].key;
            else if (e.key === Qt.Key_Left)
                Sysmon.step(-1);
            else if (e.key === Qt.Key_Right)
                Sysmon.step(1);
            else if (e.key === Qt.Key_Space || e.key === Qt.Key_P)
                Sysmon.paused = !Sysmon.paused;
            else if (e.key === Qt.Key_R)
                Sysmon.nextRate();
            else if (e.key === Qt.Key_S)
                Sysmon.nextSpan();
            else if (e.key === Qt.Key_C)
                pane.copyTab();
            else if (e.key === Qt.Key_Down)
                board.go(Tokens.t(60));
            else if (e.key === Qt.Key_Up)
                board.go(-Tokens.t(60));
            else if (e.key === Qt.Key_PageDown)
                board.go(board.height * 0.9);
            else if (e.key === Qt.Key_PageUp)
                board.go(-board.height * 0.9);
            else
                return;
            e.accepted = true;
        }

        // ---- header ------------------------------------------------------
        Item {
            id: header

            x: Tokens.t(20)
            y: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            height: Tokens.t(44)

            Rectangle {
                width: Tokens.t(4)
                height: parent.height
                color: Sysmon.paused ? Colours.hazard : Sysmon.sampling ? Colours.coolant : Colours.engraving
            }
            Column {
                x: Tokens.t(14)
                width: parent.width - x - keys.width - Tokens.t(16)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(3)

                Txt {
                    width: parent.width
                    elide: Text.ElideRight
                    text: "PARAMETER DISPLAY"
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    objectName: "sysmonState"
                    width: parent.width
                    elide: Text.ElideRight
                    text: pane.said ? "COPIED: " + pane.said : Sysmon.paused ? "PAUSED, NOTHING IS READ" : ["READ EVERY " + pane.time(Sysmon.monitor.interval / 1000), "IN " + Sysmon.monitor.cost.toFixed(1) + " MS", "THE OTHER TABS EVERY 10 S"].join("  ·  ")
                    label: true
                    color: pane.said ? Colours.uranium : Sysmon.paused ? Colours.hazard : Colours.coolant
                    font.pixelSize: Tokens.font.tiny
                }
            }
            Row {
                id: keys

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(8)

                Key {
                    objectName: "sysmonRate"
                    height: Tokens.t(36)
                    text: "RATE " + pane.time(Config.sysmon.interval / 1000)
                    fontSize: Tokens.font.tiny
                    onClicked: Sysmon.nextRate()
                }
                Key {
                    objectName: "sysmonSpan"
                    height: Tokens.t(36)
                    text: "SPAN " + pane.time(Config.sysmon.span)
                    fontSize: Tokens.font.tiny
                    onClicked: Sysmon.nextSpan()
                }
                Key {
                    objectName: "sysmonCopy"
                    height: Tokens.t(36)
                    text: "COPY"
                    fontSize: Tokens.font.tiny
                    onClicked: pane.copyTab()
                }
                Key {
                    objectName: "sysmonPause"
                    width: Tokens.t(96)
                    height: Tokens.t(36)
                    text: Sysmon.paused ? "RESUME" : "PAUSE"
                    led: true
                    lit: Sysmon.paused
                    lamp: Colours.hazard
                    onClicked: Sysmon.paused = !Sysmon.paused
                }
            }
        }

        // ---- the tabs ----------------------------------------------------
        Row {
            id: strip

            x: Tokens.t(20)
            anchors.top: header.bottom
            anchors.topMargin: Tokens.t(12)
            width: parent.width - Tokens.t(40)
            spacing: Tokens.t(6)

            Repeater {
                model: Sysmon.tabs

                Key {
                    required property var modelData

                    objectName: "sysmonTab"
                    width: (strip.width - strip.spacing * (Sysmon.tabs.length - 1)) / Sysmon.tabs.length
                    height: Tokens.t(32)
                    text: modelData.name
                    fontSize: Tokens.font.tiny
                    latch: true
                    lit: Sysmon.tab === modelData.key
                    lamp: Colours.coolant
                    onClicked: Sysmon.tab = modelData.key
                }
            }
        }

        // ---- the plates --------------------------------------------------
        Flickable {
            id: board

            readonly property int columns: Math.max(1, Math.floor((width + Tokens.t(12)) / Tokens.t(370)))
            readonly property real columnWidth: (width - Tokens.t(12) * (columns - 1)) / columns

            function go(by: real): void {
                contentY = Math.max(0, Math.min(contentHeight - height, contentY + by));
            }

            objectName: "sysmonBoard"
            anchors.top: strip.bottom
            anchors.topMargin: Tokens.t(12)
            anchors.bottom: foot.top
            anchors.bottomMargin: Tokens.t(10)
            x: Tokens.t(20)
            width: parent.width - Tokens.t(32)
            clip: true
            contentHeight: flow.height
            boundsBehavior: Flickable.StopAtBounds
            onColumnsChanged: pane.deal()

            T.ScrollBar.vertical: SetScrollBar {}

            Coast {
                target: board
            }

            Row {
                id: flow

                width: board.width - Tokens.t(12)
                spacing: Tokens.t(12)

                Repeater {
                    model: pane.dealt

                    Column {
                        id: stack

                        required property var modelData

                        width: (flow.width - flow.spacing * (board.columns - 1)) / board.columns
                        spacing: Tokens.t(12)

                        Repeater {
                            model: stack.modelData

                            SysmonPlate {
                                required property var modelData

                                width: stack.width
                                facts: modelData
                                monitor: Sysmon.monitor
                                onCopied: text => pane.copy(text, text.replace(/\t/g, "  "))
                                onWanted: tab => {
                                    Sounds.play("tab");
                                    Sysmon.tab = tab;
                                }
                            }
                        }
                    }
                }
            }
        }
        Txt {
            anchors.centerIn: board
            visible: pane.plates.length === 0
            text: "READING…"
            label: true
            color: Colours.label
        }

        // ---- the foot: the windows that go deeper --------------------------
        Item {
            id: foot

            x: Tokens.t(20)
            width: parent.width - Tokens.t(40)
            height: Tokens.t(30)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Tokens.t(12)

            Row {
                id: ways

                height: parent.height
                spacing: Tokens.t(8)

                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "DEEPER"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Repeater {
                    model: pane.here.deeper.map(k => ShellApps.find(k)).filter(a => a?.on)

                    Key {
                        required property ShellApp modelData

                        objectName: "sysmonDeeper"
                        height: foot.height
                        text: modelData.name
                        fontSize: Tokens.font.tiny
                        onClicked: modelData.open()
                    }
                }
            }
            Txt {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Math.max(0, parent.width - ways.width - Tokens.t(16)))
                elide: Text.ElideRight
                text: "1 TO 8 TABS  ·  SPACE PAUSE  ·  R RATE  ·  S SPAN  ·  C COPY  ·  A CLICK COPIES A ROW"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
        }
    }
}
