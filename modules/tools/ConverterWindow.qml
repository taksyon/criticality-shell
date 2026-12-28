// modules/tools/ConverterWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings
import "Measures.js" as Measures

// The converter: a value in units, or a time across time zones.
//   - UNITS: a family (length, mass, temperature, data, area, volume,
//     speed, time, pressure, energy), a value typed, a unit to convert
//     from and one to: the answer in large, and the value in every other
//     unit of the family below it (a click on one makes it the unit to).
//   - TIME ZONES: a time (or now) on the clock in one zone, shown in each
//     of the zones listed (tools.zones), with its offset, whether summer
//     time is on there, and a day ahead or behind. From Qt's zone data
//     (ZoneClock), so each zone's rules on that day are the ones used.
AppWindow {
    id: win

    // "units" or "zones"
    property string mode: "units"
    property string familyKey: "length"
    readonly property var family: Measures.family(familyKey)
    property string from: "mi"
    property string to: "km"
    readonly property real value: Measures.read(amount.text)
    readonly property real answer: Measures.convert(family, value, from, to)

    // the time zones: the zone the time is on the clock in, the time
    // typed ("" is now), and a tick for now while seen
    property string home: ZoneClock.local || "UTC"
    property int tick: 0
    readonly property var faces: {
        tick;
        return ZoneClock.convert(when.text.trim(), home, Config.tools.zones);
    }
    readonly property bool whenBad: when.text.trim() !== "" && faces.length === 0

    title: "Converter"
    shapePlate: panel.plate
    implicitWidth: Tokens.s(760)
    implicitHeight: Tokens.s(720)
    minimumSize: Qt.size(Tokens.s(560), Tokens.s(460))

    onClosed: Instruments.converterOpen = false

    function pickFamily(key: string): void {
        familyKey = key;
        const u = family.units;
        // a sensible pair to begin with: the base and the one after it
        from = (u.find(x => x[2] === 1 && !x[3]) ?? u[0])[0];
        to = (u.find(x => x[0] !== from) ?? u[0])[0];
    }
    function name(key: string): string {
        return Measures.unit(family, key)?.[1] ?? key;
    }
    function setZones(list: var): void {
        Config.tools.zones = list;
        const why = ShellJson.put("tools.zones", list);
        if (why)
            Toasts.show("Time zones not saved", why, "error", "error", -1);
    }

    Timer {
        // now, on the minute (a few seconds late at worst), while seen
        interval: 5000
        repeat: true
        running: win.visible && win.mode === "zones" && when.text.trim() === ""
        onTriggered: win.tick++
    }

    component Field: Rectangle {
        color: Colours.crust
        border.color: Colours.edge
        clip: true
    }
    component Legend: Txt {
        label: true
        color: Colours.label
        font.pixelSize: Tokens.font.tiny
        font.letterSpacing: Tokens.font.tracking
    }

    Item {
        anchors.fill: parent
        focus: true

        Panel {
            id: panel

            anchors.fill: parent
            anchors.margins: Tokens.s(10)
            title: "CONVERTER"
            tag: win.mode === "units" ? win.family.name : "TIME ZONES"
            accent: Colours.uranium

            // (the page scrolls when the window is shorter than it: the
            // lists keep room for a few rows, and the keys over them stay
            // whole)
            Flickable {
                id: page

                objectName: "converterPage"
                width: col.width
                height: col.room
                contentWidth: col.width
                contentHeight: col.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Coast {
                    target: page
                }

                Column {
                    id: col

                    // the height the panel leaves its content (the panel takes
                    // its height from what it holds, so not parent.height)
                    readonly property real room: win.stageHeight - Tokens.s(20) - panel.headerHeight - panel.padding * 2

                    // (from the window, not the body: the panel's implicit
                    // width is the body's, which would come round again)
                    width: win.stageWidth - Tokens.s(20) - panel.padding * 2
                    spacing: Tokens.s(10)

                    Row {
                        spacing: Tokens.s(6)

                        Repeater {
                            model: [["units", "UNITS"], ["zones", "TIME ZONES"]]

                            Key {
                                required property var modelData

                                width: Tokens.s(130)
                                height: Tokens.s(32)
                                text: modelData[1]
                                latch: true
                                lit: win.mode === modelData[0]
                                lamp: Colours.uranium
                                onClicked: win.mode = modelData[0]
                            }
                        }
                    }

                    // ---- units -------------------------------------------------
                    Column {
                        id: unitsPart

                        visible: win.mode === "units"
                        width: parent.width
                        spacing: Tokens.s(10)

                        Flow {
                            width: parent.width
                            spacing: Tokens.s(5)

                            Repeater {
                                model: Measures.families

                                Key {
                                    required property var modelData

                                    width: Tokens.s(124)
                                    height: Tokens.s(28)
                                    text: modelData.name
                                    fontSize: Tokens.font.tiny
                                    latch: true
                                    lit: win.familyKey === modelData.key
                                    lamp: Colours.uranium
                                    onClicked: win.pickFamily(modelData.key)
                                }
                            }
                        }

                        Row {
                            width: parent.width
                            spacing: Tokens.s(8)

                            Field {
                                width: parent.width - fromBox.width - swap.width - toBox.width - Tokens.s(24)
                                height: Tokens.s(36)
                                border.color: amount.text !== "" && isNaN(win.value) ? Colours.red : Colours.edge

                                TextReach {
                                    field: amount
                                }
                                TextInput {
                                    id: amount
                                    TextScroll {}

                                    objectName: "converterValue"

                                    Keys.forwardTo: [amountVim]

                                    VimField {
                                        id: amountVim
                                    }

                                    anchors.fill: parent
                                    anchors.margins: Tokens.s(8)
                                    verticalAlignment: TextInput.AlignVCenter
                                    text: "1"
                                    focus: true
                                    selectByMouse: true
                                    clip: true
                                    color: Colours.bright
                                    selectionColor: Colours.coolant
                                    font.family: Tokens.font.mono
                                    font.pixelSize: Tokens.font.body
                                }
                            }
                            SetCombo {
                                id: fromBox

                                anchors.verticalCenter: parent.verticalCenter
                                width: Tokens.s(190)
                                options: win.family.units.map(u => ({
                                            v: u[0],
                                            l: u[1]
                                        }))
                                value: win.from
                                onPicked: v => win.from = v
                            }
                            SetButton {
                                id: swap

                                anchors.verticalCenter: parent.verticalCenter
                                glyph: "swap_horiz"
                                text: ""
                                tip: "Swap the two units"
                                onClicked: {
                                    const f = win.from;
                                    win.from = win.to;
                                    win.to = f;
                                }
                            }
                            SetCombo {
                                id: toBox

                                anchors.verticalCenter: parent.verticalCenter
                                width: Tokens.s(190)
                                options: fromBox.options
                                value: win.to
                                onPicked: v => win.to = v
                            }
                        }

                        // the answer
                        Txt {
                            objectName: "converterAnswer"
                            width: parent.width
                            text: isNaN(win.value) ? "TYPE A NUMBER" : Measures.show(win.value) + " " + win.from + "  =  " + Measures.show(win.answer) + " " + win.to
                            elide: Text.ElideRight
                            color: isNaN(win.value) ? Colours.engraving : Colours.uranium
                            font.pixelSize: Tokens.font.huge
                            font.weight: Font.Bold
                        }
                        Legend {
                            text: isNaN(win.value) ? "" : win.name(win.from) + " to " + win.name(win.to)
                        }
                        Legend {
                            text: "IN EVERY UNIT OF " + win.family.name
                        }
                    }
                    Field {
                        visible: win.mode === "units"
                        width: parent.width
                        height: Math.max(Tokens.s(124), col.room - unitsPart.height - Tokens.s(42) - col.spacing * 2)

                        ListView {
                            id: every

                            anchors.fill: parent
                            anchors.margins: 1
                            clip: true
                            model: win.family.units
                            boundsBehavior: Flickable.StopAtBounds

                            Coast {
                                target: every
                            }

                            delegate: Item {
                                id: urow

                                required property var modelData
                                readonly property bool isTo: modelData[0] === win.to
                                readonly property bool isFrom: modelData[0] === win.from

                                width: ListView.view.width
                                height: Tokens.s(30)

                                Rectangle {
                                    anchors.fill: parent
                                    color: urow.isTo ? Colours.alpha(Colours.uranium, 0.12) : umouse.containsMouse ? Colours.surface0 : "transparent"
                                }
                                Rectangle {
                                    width: Tokens.s(3)
                                    height: parent.height
                                    visible: urow.isTo || urow.isFrom
                                    color: urow.isTo ? Colours.uranium : Colours.label
                                }
                                Txt {
                                    x: Tokens.s(14)
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width * 0.5
                                    text: urow.modelData[1]
                                    elide: Text.ElideRight
                                    color: urow.isTo ? Colours.bright : Colours.text
                                    font.pixelSize: Tokens.font.small
                                }
                                Txt {
                                    anchors.right: parent.right
                                    anchors.rightMargin: Tokens.s(14)
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width * 0.45
                                    horizontalAlignment: Text.AlignRight
                                    text: isNaN(win.value) ? "-" : Measures.show(Measures.convert(win.family, win.value, win.from, urow.modelData[0])) + " " + urow.modelData[0]
                                    elide: Text.ElideLeft
                                    color: urow.isTo ? Colours.uranium : Colours.text
                                    font.pixelSize: Tokens.font.small
                                }
                                MouseArea {
                                    id: umouse

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Sounds.play("tick");
                                        win.to = urow.modelData[0];
                                    }
                                }
                            }
                        }
                    }

                    // ---- time zones --------------------------------------------
                    Column {
                        id: zonesPart

                        visible: win.mode === "zones"
                        width: parent.width
                        spacing: Tokens.s(10)

                        Row {
                            width: parent.width
                            spacing: Tokens.s(8)

                            Field {
                                width: Tokens.s(300)
                                height: Tokens.s(36)
                                border.color: win.whenBad ? Colours.red : Colours.edge

                                TextReach {
                                    field: when
                                }
                                TextInput {
                                    id: when
                                    TextScroll {}

                                    objectName: "converterWhen"

                                    Keys.forwardTo: [whenVim]

                                    VimField {
                                        id: whenVim
                                    }

                                    anchors.fill: parent
                                    anchors.margins: Tokens.s(8)
                                    verticalAlignment: TextInput.AlignVCenter
                                    selectByMouse: true
                                    clip: true
                                    color: Colours.bright
                                    selectionColor: Colours.coolant
                                    font.family: Tokens.font.mono
                                    font.pixelSize: Tokens.font.body
                                }
                                Txt {
                                    visible: when.text === ""
                                    x: Tokens.s(8)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "NOW, OR 2027-03-28 14:30"
                                    label: true
                                    color: Colours.engraving
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                            SetButton {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "NOW"
                                onClicked: when.text = ""
                            }
                            Legend {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "IN"
                            }
                            SetCombo {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - x
                                free: true
                                options: ZoneClock.zones
                                value: win.home
                                onPicked: v => {
                                    if (ZoneClock.known(v))
                                        win.home = v;
                                }
                            }
                        }
                        Legend {
                            width: parent.width
                            wrapMode: Text.Wrap
                            readonly property var me: win.faces[0] ?? null
                            text: win.whenBad ? "NOT A TIME: WRITE IT AS 2027-03-28 14:30" : !me ? "" : (me.moved ? "THAT TIME IS SKIPPED THERE AS SUMMER TIME STARTS: READ AS " + me.time + ".  " : "") + me.weekday + " " + me.date + " " + me.time + "  " + me.abbreviation + "  UTC" + me.offset + (me.dst ? "  SUMMER TIME" : "")
                            color: win.whenBad || me?.moved ? Colours.hazard : Colours.label
                        }
                    }
                    Field {
                        visible: win.mode === "zones"
                        width: parent.width
                        height: Math.max(Tokens.s(124), col.room - zonesPart.height - adder.height - Tokens.s(42) - col.spacing * 3)

                        ListView {
                            id: clocks

                            anchors.fill: parent
                            anchors.margins: 1
                            clip: true
                            model: win.faces.slice(1)
                            boundsBehavior: Flickable.StopAtBounds

                            Coast {
                                target: clocks
                            }

                            delegate: Item {
                                id: zrow

                                required property var modelData
                                required property int index

                                width: ListView.view.width
                                height: Tokens.s(54)

                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    width: parent.width
                                    height: 1
                                    color: Colours.edge
                                }
                                // summer time there: a lamp
                                Rectangle {
                                    x: Tokens.s(12)
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Tokens.s(8)
                                    height: width
                                    radius: width / 2
                                    color: zrow.modelData.dst ? Colours.hazard : Colours.base
                                    border.width: 1
                                    border.color: Colours.edgeStrong
                                }
                                Column {
                                    x: Tokens.s(30)
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width * 0.5
                                    spacing: Tokens.s(2)

                                    Txt {
                                        width: parent.width
                                        text: zrow.modelData.zone.replace(/_/g, " ")
                                        elide: Text.ElideRight
                                        color: Colours.bright
                                        font.pixelSize: Tokens.font.small
                                    }
                                    Legend {
                                        width: parent.width
                                        elide: Text.ElideRight
                                        text: !zrow.modelData.valid ? "NOT A ZONE THIS MACHINE KNOWS" : zrow.modelData.abbreviation + "  UTC" + zrow.modelData.offset + (zrow.modelData.dst ? "  SUMMER TIME" : "")
                                        color: zrow.modelData.valid ? Colours.label : Colours.red
                                    }
                                }
                                Column {
                                    anchors.right: drop.left
                                    anchors.rightMargin: Tokens.s(12)
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: zrow.modelData.valid
                                    spacing: Tokens.s(2)

                                    Txt {
                                        anchors.right: parent.right
                                        text: zrow.modelData.time ?? ""
                                        color: Colours.uranium
                                        font.pixelSize: Tokens.font.large
                                        font.weight: Font.Bold
                                    }
                                    Legend {
                                        anchors.right: parent.right
                                        text: (zrow.modelData.weekday ?? "") + " " + (zrow.modelData.date ?? "") + (zrow.modelData.day > 0 ? "  +" + zrow.modelData.day + " DAY" : zrow.modelData.day < 0 ? "  " + zrow.modelData.day + " DAY" : "")
                                        color: zrow.modelData.day !== 0 ? Colours.hazard : Colours.label
                                    }
                                }
                                SetButton {
                                    id: drop

                                    anchors.right: parent.right
                                    anchors.rightMargin: Tokens.s(10)
                                    anchors.verticalCenter: parent.verticalCenter
                                    glyph: "remove"
                                    text: ""
                                    tip: "Take this zone off the list"
                                    onClicked: win.setZones(Config.tools.zones.filter((z, i) => i !== zrow.index))
                                }
                            }
                        }
                        Txt {
                            anchors.centerIn: parent
                            visible: Config.tools.zones.length === 0
                            text: "NO ZONES LISTED: ADD ONE BELOW"
                            label: true
                            color: Colours.engraving
                        }
                    }
                    Row {
                        id: adder

                        visible: win.mode === "zones"
                        width: parent.width
                        spacing: Tokens.s(8)

                        SetCombo {
                            id: addBox

                            width: parent.width - addKey.width - Tokens.s(8)
                            free: true
                            options: ZoneClock.zones
                            value: ""
                            onPicked: v => addBox.value = v
                        }
                        SetButton {
                            id: addKey

                            glyph: "add"
                            text: "ADD ZONE"
                            enabled: ZoneClock.known(addBox.value) && !Config.tools.zones.includes(addBox.value)
                            onClicked: {
                                win.setZones(Config.tools.zones.concat([addBox.value]));
                                addBox.value = "";
                            }
                        }
                    }
                }
            }
        }
    }
}
