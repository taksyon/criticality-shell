// modules/units/UnitsPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// THE UNITS: systemd's units, the system's and the user's own
// (services/Units), so a SAFETY SYSTEM FAULT can be seen to from where it
// is named.
//   - The LIST on the left: failed first, then the ones on their way up or
//     down, then the rest; type to narrow it, and the latches show only the
//     failed, or only the system's or the user's.
//   - The picked unit on the right: its state, `systemctl status`, and the
//     tail of its journal, followed while the window is open.
//   - Keys for RESTART, START and RESET FAILED; STOP is held, like the
//     plant power panel's keys, so it can't go by a slip.
// A system unit's action asks polkit (the shell's own agent); a user unit's
// doesn't.
//   crit-shell ipc call units toggle | open | close | show <unit>
Item {
    id: win

    // Escape with nothing of the pane's own left to back out of. No
    // window acts on it: Escape does not shut a window.
    signal dismissed

    property string filter: ""
    // only the failed ones
    property bool onlyFailed: false
    // "both" | "system" | "user"
    property string manager: "both"

    readonly property var shown: Units.units.filter(u => (!onlyFailed || u.active === "failed") && (manager === "both" || (manager === "user") === u.user) && (filter === "" || u.name.toLowerCase().includes(filter.toLowerCase()) || u.description.toLowerCase().includes(filter.toLowerCase())))

    // what comes back with the window after a restart (AppWindow.shows)
    function leaves(): var {
        return {
            query: search.text,
            failed: onlyFailed,
            manager: manager
        };
    }
    function takes(c: var): void {
        search.text = String(c.query ?? "");
        onlyFailed = c.failed === true;
        if (["both", "system", "user"].includes(c.manager))
            manager = c.manager;
    }

    function stateColour(active: string): color {
        return active === "failed" ? Colours.accent : active === "active" ? Colours.coolant : active === "inactive" ? Colours.label : Colours.hazard;
    }

    Component.onCompleted: Units.refresh()

    Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: win.dismissed()

        // ---- header ------------------------------------------------------
        WindowHeader {
            id: header

            title: "UNITS"
            line: [Units.units.length + " UNITS", Units.failedCount > 0 ? Units.failedCount + " FAILED" : "NONE FAILED"].join("  ·  ")
            tone: Units.failedCount > 0 ? Colours.accent : Colours.coolant

            SetButton {
                glyph: "refresh"
                text: "READ AGAIN"
                onClicked: {
                    Units.refresh();
                    Units.readStatus();
                }
            }
        }

        // ---- the list ----------------------------------------------------
        Item {
            id: left

            x: Tokens.t(20)
            y: header.y + header.height + Tokens.t(16)
            width: Math.round((parent.width - Tokens.t(60)) * 0.4)
            height: parent.height - y - Tokens.t(20)

            SetField {
                id: search

                objectName: "unitsSearch"
                width: parent.width
                scratch: true
                hint: "Narrow by name or description"
                onTextChanged: win.filter = text.trim()
                Keys.onDownPressed: list.forceActiveFocus()

                // the keys go with the pointer, between this and the list
                HoverFocus {
                    onEntered: search.forceActiveFocus()
                }
            }

            // (a Flow: in a narrow window at a large text size the four
            // are wider than the list, and go onto a second row instead
            // of out over the picked unit)
            Flow {
                id: latches

                y: search.height + Tokens.t(8)
                width: parent.width
                spacing: Tokens.t(6)

                SetButton {
                    text: "FAILED ONLY"
                    glyph: win.onlyFailed ? "check_box" : "check_box_outline_blank"
                    tone: Colours.accent
                    onClicked: {
                        win.onlyFailed = !win.onlyFailed;
                        Sounds.play("tick");
                    }
                }
                Repeater {
                    model: [
                        {
                            k: "both",
                            l: "BOTH"
                        },
                        {
                            k: "system",
                            l: "SYSTEM"
                        },
                        {
                            k: "user",
                            l: "USER"
                        }
                    ]
                    SetButton {
                        required property var modelData
                        text: modelData.l
                        glyph: win.manager === modelData.k ? "radio_button_checked" : "radio_button_unchecked"
                        onClicked: {
                            win.manager = modelData.k;
                            Sounds.play("tick");
                        }
                    }
                }
            }

            Rectangle {
                y: latches.y + latches.height + Tokens.t(8)
                width: parent.width
                height: parent.height - y
                color: Colours.display
                border.color: Colours.displayEdge
                border.width: 1

                HoverFocus {
                    onEntered: list.forceActiveFocus()
                }
                ListView {
                    id: list

                    objectName: "unitsList"
                    Coast {
                        target: list
                    }

                    anchors.fill: parent
                    anchors.margins: 1
                    clip: true
                    model: win.shown
                    boundsBehavior: Flickable.StopAtBounds
                    // (the arrows go from the unit picked, by step(): the
                    // view's own row is put back at the first one each time
                    // the units are read again, and would pick that)
                    keyNavigationEnabled: false
                    function step(by: int): void {
                        if (win.shown.length === 0)
                            return;
                        const at = win.shown.findIndex(u => u.name === Units.picked && u.user === Units.pickedUser);
                        if (at === 0 && by < 0) {
                            search.forceActiveFocus();
                            return;
                        }
                        const to = at < 0 ? 0 : Math.min(win.shown.length - 1, at + by);
                        Units.pick(win.shown[to].name, win.shown[to].user);
                        positionViewAtIndex(to, ListView.Contain);
                    }
                    Keys.onUpPressed: step(-1)
                    Keys.onDownPressed: step(1)
                    T.ScrollBar.vertical: T.ScrollBar {
                        width: Tokens.t(6)
                        contentItem: Rectangle {
                            color: Colours.edgeStrong
                        }
                    }

                    delegate: Item {
                        id: row

                        required property var modelData
                        required property int index
                        readonly property bool chosen: Units.picked === modelData.name && Units.pickedUser === modelData.user

                        width: ListView.view.width
                        height: Tokens.t(36)

                        Rectangle {
                            anchors.fill: parent
                            color: row.chosen ? Colours.surface0 : hit.containsMouse ? Colours.surface1 : "transparent"
                        }
                        Rectangle {
                            width: Tokens.t(3)
                            height: parent.height
                            color: win.stateColour(row.modelData.active)
                            visible: row.chosen || row.modelData.active === "failed"
                        }
                        Column {
                            x: Tokens.t(10)
                            width: parent.width - x - state.width - Tokens.t(16)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.t(2)

                            Txt {
                                width: parent.width
                                text: row.modelData.name
                                color: row.chosen ? Colours.coolant : Colours.bright
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.small
                                elide: Text.ElideMiddle
                            }
                            Txt {
                                width: parent.width
                                text: row.modelData.description
                                color: Colours.label
                                font.pixelSize: Tokens.font.tiny
                                elide: Text.ElideRight
                            }
                        }
                        Column {
                            id: state

                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.t(10)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.t(2)

                            Txt {
                                anchors.right: parent.right
                                text: row.modelData.active + " · " + row.modelData.sub
                                label: true
                                color: win.stateColour(row.modelData.active)
                                font.pixelSize: Tokens.font.tiny
                            }
                            Txt {
                                anchors.right: parent.right
                                text: row.modelData.user ? "USER" : "SYSTEM"
                                label: true
                                color: Colours.label
                                font.pixelSize: Tokens.font.tiny
                            }
                        }
                        MouseArea {
                            id: hit

                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                Units.pick(row.modelData.name, row.modelData.user);
                                list.forceActiveFocus();
                                Sounds.play("tick");
                            }
                        }
                    }
                    Txt {
                        anchors.centerIn: parent
                        visible: list.count === 0
                        text: Units.units.length === 0 ? "READING…" : "NO UNIT MATCHES"
                        label: true
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                    }
                }
                FocusEdge {
                    objectName: "unitsListEdge"
                    on: list.activeFocus
                    tone: Colours.displayCoolant
                }
            }
        }

        // ---- the picked unit ---------------------------------------------
        Item {
            id: right

            x: left.x + left.width + Tokens.t(20)
            y: left.y
            width: parent.width - x - Tokens.t(20)
            height: left.height

            Txt {
                anchors.centerIn: parent
                visible: Units.picked === ""
                text: "PICK A UNIT"
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }

            Item {
                anchors.fill: parent
                visible: Units.picked !== ""

                // name, state and the keys
                Item {
                    id: head

                    width: parent.width
                    height: Tokens.t(52)

                    Column {
                        width: parent.width - keys.width - Tokens.t(12)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.t(3)

                        Txt {
                            width: parent.width
                            text: Units.picked
                            color: Colours.bright
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.body
                            font.weight: Font.Bold
                            elide: Text.ElideMiddle
                        }
                        Txt {
                            readonly property var u: Units.pickedUnit
                            width: parent.width
                            text: [Units.pickedUser ? "USER" : "SYSTEM", u ? u.active + " · " + u.sub : "NOT LOADED", u ? u.load : "", Units.busy !== "" ? Units.busy + "…" : ""].filter(s => s !== "").join("  ·  ")
                            label: true
                            color: u ? win.stateColour(u.active) : Colours.label
                            font.pixelSize: Tokens.font.tiny
                            elide: Text.ElideRight
                        }
                    }
                    Row {
                        id: keys

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.t(8)

                        readonly property string active: Units.pickedUnit?.active ?? ""

                        SetButton {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "RESET FAILED"
                            glyph: "restart_alt"
                            tone: Colours.hazard
                            tip: "Forget that it failed, so the alarm clears (it isn't started)"
                            visible: keys.active === "failed"
                            enabled: Units.busy === ""
                            onClicked: Units.act("reset-failed")
                        }
                        SetButton {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "START"
                            glyph: "play_arrow"
                            enabled: Units.busy === "" && keys.active !== "active"
                            onClicked: Units.act("start")
                        }
                        SetButton {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "RESTART"
                            glyph: "autorenew"
                            enabled: Units.busy === ""
                            tip: Units.pickedUser ? "" : "A system unit: polkit asks first"
                            onClicked: Units.act("restart")
                        }
                        HoldButton {
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: Tokens.s(150)
                            implicitHeight: Tokens.s(40)
                            label: "STOP"
                            detail: "HOLD TO STOP"
                            icon: "stop"
                            accent: Colours.accent
                            enabled: Units.busy === "" && keys.active !== "inactive" && keys.active !== "failed"
                            opacity: enabled ? 1 : 0.4
                            onActivated: Units.act("stop")
                        }
                    }
                }

                // `systemctl status`: as tall as what it says, up to a
                // height of its own, and in a short window up to 0.45 of
                // the room under the unit's name, so the journal under
                // it keeps more than a line (its first lines, the unit's
                // state, are what stays)
                Rectangle {
                    id: statusBox

                    y: head.height + Tokens.t(10)
                    width: parent.width
                    height: Math.min(Tokens.t(170), statusText.implicitHeight + Tokens.t(16), Math.max(Tokens.t(48), Math.round((parent.height - y) * 0.45)))
                    color: Colours.display
                    border.color: Colours.displayEdge
                    border.width: 1
                    clip: true

                    Txt {
                        id: statusText

                        x: Tokens.t(8)
                        y: Tokens.t(8)
                        width: parent.width - Tokens.t(16)
                        text: Units.status || "…"
                        color: Colours.text
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.tiny
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                    }
                }

                Txt {
                    id: journalTitle

                    y: statusBox.y + statusBox.height + Tokens.t(12)
                    width: parent.width
                    text: "JOURNAL  ·  " + (Units.pickedUser ? "journalctl --user-unit " : "journalctl -u ") + Units.picked + "  ·  FOLLOWING"
                    label: true
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                    elide: Text.ElideRight
                }

                // the journal's tail, kept at the bottom while it is there
                Rectangle {
                    y: journalTitle.y + journalTitle.height + Tokens.t(6)
                    width: parent.width
                    height: parent.height - y
                    color: Colours.display
                    border.color: Colours.displayEdge
                    border.width: 1

                    ListView {
                        id: journal

                        Coast {
                            target: journal
                        }

                        property bool atEnd: true

                        anchors.fill: parent
                        anchors.margins: Tokens.t(6)
                        clip: true
                        model: Units.journal
                        boundsBehavior: Flickable.StopAtBounds
                        onMovementEnded: atEnd = atYEnd
                        onCountChanged: if (atEnd)
                            Qt.callLater(positionViewAtEnd)
                        T.ScrollBar.vertical: T.ScrollBar {
                            width: Tokens.t(6)
                            contentItem: Rectangle {
                                color: Colours.edgeStrong
                            }
                        }

                        delegate: Txt {
                            required property string modelData
                            width: ListView.view.width - Tokens.t(8)
                            text: modelData
                            color: /\b(error|failed|fatal)\b/i.test(modelData) ? Colours.accent : /\bwarn/i.test(modelData) ? Colours.hazard : Colours.text
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.tiny
                            wrapMode: Text.WrapAnywhere
                            textFormat: Text.PlainText
                        }

                        Txt {
                            anchors.centerIn: parent
                            visible: journal.count === 0
                            text: "NOTHING IN THE JOURNAL YET"
                            label: true
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                }
            }
        }
    }
}
