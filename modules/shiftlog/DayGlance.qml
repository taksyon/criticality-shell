// modules/shiftlog/DayGlance.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// THE DAY AT A GLANCE, on the shift log's LOG tab: the 24 hours of the day
// on show as an event recorder's strip, a lane for the notes, the orders
// hung, the orders cleared and the annunciator's trips, a mark at the time
// of each; the hours gone by are tinted as far as a hairline at the
// present time, today. Under it, how many of each, which is its key too.
// The heading says what the mark under the pointer is; a press on one is
// `picked`.
Item {
    id: root

    // the day's events (ShiftLog.eventsOf)
    property var events: []
    // the minute of the day it is on today, -1 on another day
    property int now: -1
    // the day is over (all of it is tinted)
    property bool past: false

    signal picked(event: var)

    readonly property var lanes: [
        {
            kind: "entry",
            one: "ENTRY",
            many: "ENTRIES",
            word: "ENTRY",
            tone: Colours.displayHazard
        },
        {
            kind: "hung",
            one: "HUNG",
            many: "HUNG",
            word: "HUNG",
            tone: Colours.displayCoolant
        },
        {
            kind: "cleared",
            one: "CLEARED",
            many: "CLEARED",
            word: "CLEARED",
            tone: Colours.displayUranium
        },
        {
            kind: "trip",
            one: "TRIP",
            many: "TRIPS",
            word: "TRIP",
            tone: Colours.displayAccent
        }
    ]
    // the marks under the pointer, the nearest first
    property var under: []

    function laneOf(kind: string): int {
        return lanes.findIndex(l => l.kind === kind);
    }
    function placeOf(minute: real): real {
        return strip.inset + Math.max(0, Math.min(1440, minute)) / 1440 * (strip.width - 2 * strip.inset);
    }
    // The marks at (x, y) of the strip: in reach sideways, of the lane
    // nearest the pointer that has any there (a mark is a few px wide, and
    // may be the only one at that hour).
    function near(x: real, y: real): var {
        const lane = Math.max(0, Math.min(lanes.length - 1, Math.floor((y - strip.head) / strip.lane)));
        const hits = events.map(e => ({
                    event: e,
                    aside: Math.abs(placeOf(e.minute) - x),
                    off: Math.abs(laneOf(e.kind) - lane)
                })).filter(h => h.aside <= Tokens.t(6));
        const least = Math.min(...hits.map(h => h.off));
        return hits.filter(h => h.off === least).sort((a, b) => a.aside - b.aside).map(h => h.event);
    }

    // (the marks are made again: what was under the pointer is not one now)
    onEventsChanged: under = []

    implicitHeight: tally.y + tally.implicitHeight

    Txt {
        id: heading

        readonly property var event: root.under[0] ?? null

        objectName: "glanceSays"
        width: parent.width
        elide: Text.ElideRight
        maximumLineCount: 1
        // (a note can be thousands of letters: only what can show is laid
        // out)
        text: event ? [event.at, root.lanes[root.laneOf(event.kind)].word, event.says.slice(0, 200).replace(/\s+/g, " ")].join("  ") + (root.under.length > 1 ? "  +" + (root.under.length - 1) + " MORE" : "") : "THE DAY AT A GLANCE"
        label: event === null
        color: event ? Colours.bright : Colours.label
        font.pixelSize: Tokens.font.tiny
        font.letterSpacing: event ? 0 : Tokens.font.tracking
    }

    Rectangle {
        id: strip

        // the room at either end, for half an hour's figures
        readonly property real inset: Tokens.t(14)
        readonly property real head: Tokens.t(5)
        readonly property real lane: Tokens.t(9)
        // where the lanes end and the hours' figures start
        readonly property real foot: head + lane * root.lanes.length + Tokens.t(3)

        objectName: "glanceStrip"
        y: heading.y + heading.implicitHeight + Tokens.t(5)
        width: parent.width
        height: foot + Tokens.t(18)
        color: Colours.display
        border.color: Colours.displayEdge
        border.width: 1

        // the hours gone by
        Rectangle {
            x: strip.inset
            y: 1
            width: root.past ? strip.width - 2 * strip.inset : root.now >= 0 ? root.placeOf(root.now) - x : 0
            height: strip.foot - 1
            color: Colours.alpha(Colours.displayCoolant, 0.07)
        }
        // the hours, every sixth stronger and named
        Repeater {
            model: 25

            Item {
                id: hour

                required property int index
                readonly property bool main: index % 6 === 0

                x: root.placeOf(index * 60)

                Rectangle {
                    x: -0.5
                    y: 1
                    width: 1
                    height: strip.foot - 1
                    color: hour.main ? Colours.displayEdge : Colours.displayGrid
                }
                Txt {
                    visible: hour.main || (hour.index % 3 === 0 && strip.width >= Tokens.t(520))
                    x: -width / 2
                    y: strip.foot + Tokens.t(1)
                    text: ShiftLog.pad(hour.index)
                    color: Colours.displayLabel
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.tiny
                }
            }
        }
        Repeater {
            model: root.events

            Rectangle {
                id: mark

                required property var modelData
                readonly property int lane: root.laneOf(modelData.kind)
                // (by what it says: a delegate's modelData is a copy)
                readonly property bool lit: root.under.some(e => e.id === modelData.id && e.kind === modelData.kind && e.minute === modelData.minute)

                objectName: "mark-" + modelData.kind + "-" + modelData.id
                x: Math.round(root.placeOf(modelData.minute) - width / 2)
                y: strip.head + strip.lane * lane + 1 - (lit ? Tokens.t(1) : 0)
                z: lit ? 1 : 0
                width: Tokens.t(lit ? 5 : 3)
                height: strip.lane - 2 + (lit ? 2 * Tokens.t(1) : 0)
                // (a warning's trip is no alarm's)
                color: lit ? Colours.displayText : modelData.warn ? Colours.displayPeach : root.lanes[lane].tone
            }
        }
        // the present time
        Rectangle {
            objectName: "glanceNow"
            visible: root.now >= 0
            x: Math.round(root.placeOf(root.now))
            y: 1
            z: 2
            width: 1
            height: strip.foot + Tokens.t(2)
            color: Colours.displayText
        }

        MouseArea {
            anchors.fill: parent
            z: 3
            hoverEnabled: true
            cursorShape: root.under.length > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
            onPositionChanged: e => root.under = root.near(e.x, e.y)
            onExited: root.under = []
            onClicked: e => {
                const hit = root.near(e.x, e.y)[0];
                if (hit)
                    root.picked(hit);
            }
        }
    }

    Flow {
        id: tally

        objectName: "glanceTally"
        y: strip.y + strip.height + Tokens.t(6)
        width: parent.width
        spacing: Tokens.t(16)

        Repeater {
            model: root.lanes

            Row {
                id: count

                required property var modelData
                readonly property int many: root.events.filter(e => e.kind === modelData.kind).length

                spacing: Tokens.t(6)

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.t(3)
                    height: strip.lane - 2
                    color: count.modelData.tone
                    opacity: count.many > 0 ? 1 : 0.35
                }
                Txt {
                    objectName: "tally-" + count.modelData.kind
                    text: count.many + " " + (count.many === 1 ? count.modelData.one : count.modelData.many)
                    label: true
                    color: count.many > 0 ? Colours.text : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }
        }
    }
}
