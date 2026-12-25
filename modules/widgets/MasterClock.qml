// modules/widgets/MasterClock.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Criticality
import qs.config
import qs.services
import qs.components

// MASTER CLOCK, a desk widget: the time and the date on two leaning
// shards of glass. The hours stand on the left shard and the minutes on
// the right one, in seven-segment digits that lean as the fault between
// the two does; the small bridge across the fault carries the colon, two
// diamonds. A tab on top of the right shard has the seconds (and AM or
// PM beside them when the shell's clock counts to twelve), a tab under
// the left one the date; at the foot of the right shard is the ISO week
// date.
//
// One piece, which never changes: two shards leaning at a slope of a
// quarter, joined by the bridge; everything on it leans the same way or
// is set along a line that does.
//
// It reads the shell's clock (services/Time.qml) once a second, and only
// while it can be seen. Just inside the fault's left bank a hairline
// grows down a scale with the seconds and starts again with each minute:
// the one light on it that moves. On the hour the minutes' glass tears
// once, as a display does whose scan slips. Under the annunciator's lamp
// test every segment is lit.
//
// A click on the date opens the shift calendar, one on the seconds the
// timer. While the pointer is on the date the tab names the next entry
// of the calendar instead, with its title over it, and the wheel turns to
// the entries after it.
WidgetWindow {
    id: widget

    key: "clock"
    designWidth: 440
    designHeight: 236
    // a quiet edge: on this glass the red is the digits' alone
    tone: Colours.displaySky
    pieces: [
        {
            material: "glass",
            points: [[50, 0], [241.5, 0], [215.5, 104], [231.5, 104], [248.5, 36], [290, 36], [297, 8], [417, 8], [410, 36], [440, 36], [390, 236], [198.5, 236], [224.5, 132], [208.5, 132], [191.5, 200], [150, 200], [143, 228], [23, 228], [30, 200], [0, 200]]
        }
    ]

    // ---- the design ----
    // The fault's slope: every upright edge of the outline runs this far
    // to the left for each px down, and so do the digits.
    readonly property real lean: 0.25
    // (a length square to such an edge, as a length across)
    readonly property real across: Math.sqrt(1 + lean * lean)
    // how far inside the outline the body draws its second line, in
    // design px: the seconds' line lies on that one
    readonly property real set: (Tokens.s(5) + 0.5) / unit

    // a point of the design in the window's px
    function dp(x: real, y: real): point {
        return Qt.point(x * unit, y * unitY);
    }
    // A slab that leans as the fault does: its top left corner, its width
    // and its height in design px, as corners in the window's px.
    function slab(x: real, y: real, w: real, h: real): var {
        return [dp(x, y), dp(x + w, y), dp(x + w - lean * h, y + h), dp(x - lean * h, y + h)];
    }

    // ---- the readings ----
    // The moment shown: the shell's clock, to the second. (Not readonly,
    // nor are the three under it: the rig gives each a value of its own.)
    property date now: Time.now
    // the hours as the bar's clock counts them: to 24, or to 12 with AM
    // and PM
    property bool twentyFour: Time.twentyFour
    // every lamp lit: the annunciator's TEST key, held
    property bool lampTest: Alarms.lampTest
    // the shift calendar's next entries, soonest first, [{ entry, date }]:
    // none while the calendar is turned off
    property var upcoming: Config.calendar.enabled ? Agenda.upcoming : []

    // What the glass shows, as take() last read it: the digits (dashes for
    // a clock that tells no time), AM or PM ("" on a clock that counts to
    // 24), the date, the week date, the second of the minute (which is
    // how far down the fault the seconds' line has grown), and whether
    // every lamp is lit.
    property string hours: "--"
    property string minutes: "--"
    property string seconds: "--"
    property string meridiem: ""
    property string day: ""
    property string week: ""
    property int beat: 0
    property bool testing: false
    // the minute of the reading before (-1: none), to know the hour's turn
    property int minuteBefore: -1

    // One reading of the clock. Unseen, none is taken: the reading of the
    // moment it is seen again is.
    function take(): void {
        const t = now;
        testing = lampTest;
        if (isNaN(t.getTime())) {
            hours = minutes = seconds = "--";
            meridiem = week = "";
            day = "--- -- ---";
            beat = 0;
            minuteBefore = -1;
            return;
        }
        const h = t.getHours(), m = t.getMinutes(), s = t.getSeconds();
        // on the hour the minutes' glass tears, once
        if (live && Tokens.anim.speed > 0 && minuteBefore === 59 && m === 0)
            tear.restart();
        minuteBefore = m;
        hours = Time.pad(twentyFour ? h : (h % 12 || 12));
        minutes = Time.pad(m);
        seconds = Time.pad(s);
        meridiem = twentyFour ? "" : h < 12 ? "AM" : "PM";
        day = Qt.formatDateTime(t, "ddd dd MMM").toUpperCase();
        week = weekDate(t);
        beat = s;
    }
    onNowChanged: if (live)
        take()
    onTwentyFourChanged: if (live)
        take()
    onLampTestChanged: if (live)
        take()
    onLiveChanged: {
        if (live) {
            take();
        } else {
            // (an hour that turns unseen is not torn for once it is seen)
            minuteBefore = -1;
            tear.clear();
        }
    }
    // (once as it is made, so that it comes on with the time on it)
    Component.onCompleted: take()

    // The ISO week date of a day, "2026-W52-5": the year its week belongs
    // to (the one its Thursday is in), the week, and the day of the week
    // from Monday, 1.
    function weekDate(t: date): string {
        const day = (t.getDay() + 6) % 7;
        const thursday = new Date(t.getFullYear(), t.getMonth(), t.getDate() - day + 3);
        // (4 January is always in week 1)
        const first = new Date(thursday.getFullYear(), 0, 4);
        const week = 1 + Math.round(((thursday - first) / 86400000 - 3 + (first.getDay() + 6) % 7) / 7);
        return thursday.getFullYear() + "-W" + Time.pad(week) + "-" + (day + 1);
    }

    // ---- the hand ----
    // Which of `upcoming` the date tab names while the pointer is on it:
    // the next one, until the wheel turns to one after it.
    property int ahead: 0
    // (an entry with no day it falls on is none: Agenda.key would throw on
    // it, and the tab would go blank)
    readonly property var named: {
        if (!dateKey.containsMouse || !Array.isArray(upcoming) || upcoming.length === 0)
            return null;
        const e = upcoming[Math.max(0, Math.min(upcoming.length - 1, ahead))];
        return e?.date instanceof Date && !isNaN(e.date.getTime()) ? e : null;
    }

    // when an entry is: its day (TODAY for today's) and its time, if it
    // has one
    function when(e: var): string {
        if (!e)
            return "";
        const on = Agenda.key(e.date) === Agenda.key(now) ? "TODAY" : Qt.formatDate(e.date, "ddd d").toUpperCase();
        const at = e.entry?.time ? Agenda.showTime(e.entry.time).toUpperCase() : "";
        return at ? on + " " + at : on;
    }

    // ---- the glass ----
    // a faint sheen along the top of each shard and of the seconds' tab,
    // as a display's glass has (components/Display.qml)
    component Sheen: ShapePath {
        id: sheen

        // the strip's top left corner and its width, in design px
        property real left: 0
        property real top: 0
        property real span: 0

        strokeWidth: -1
        fillGradient: LinearGradient {
            x1: 0
            y1: sheen.top * widget.unitY
            x2: 0
            y2: sheen.top * widget.unitY + Tokens.s(12)

            GradientStop {
                position: 0
                color: Colours.alpha(Colours.displayText, 0.16)
            }
            GradientStop {
                position: 1
                color: "transparent"
            }
        }

        PathSvg {
            path: Geom.closed(widget.slab(sheen.left, sheen.top, sheen.span, Tokens.s(12) / widget.unitY))
        }
    }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        Sheen {
            left: 50
            top: 0
            span: 191.5
        }
        Sheen {
            left: 297
            top: 8
            span: 120
        }
        Sheen {
            left: 248.5
            top: 36
            span: 41.5
        }
        Sheen {
            left: 410
            top: 36
            span: 30
        }
    }

    // ---- the digits ----
    // Seven-segment figures that lean as the fault does. The type keeps a
    // digit's slant inside its cell, so the cell is wider than the digit
    // by the run of the lean and the cells overlap: said here as what is
    // seen, in design px, and worked out from that.
    component Figures: SevenSegment {
        // how tall the figures stand, a digit's width upright, a
        // segment's thickness, and the gap between two digits
        property real tall: 108
        property real wide: 58
        property real stroke: 12
        property real gap: 15.5
        // the room kept round the figures for their bloom
        property real room: 10
        readonly property real cell: wide + widget.lean * (tall - stroke)

        // (whole px: a painted item on half a px is drawn soft)
        width: Math.ceil(implicitWidth)
        height: Math.round((tall + room * 2) * widget.unitY)
        padding: room * widget.unitY
        skew: widget.lean
        digitAspect: cell / tall
        thickness: stroke / cell
        spacing: (gap - widget.lean * (tall - stroke)) / cell
        glow: room * widget.unit
    }

    // the hours, in the middle of the left shard
    Figures {
        objectName: "hours"
        x: Math.round(120.75 * widget.unit - width / 2)
        y: Math.round(100 * widget.unitY - height / 2)
        text: widget.testing ? "88" : widget.hours
        color: Colours.displayAccent
        glowStrength: 0.5
    }

    // The minutes, in the middle of the right shard: on a block of their
    // own, which is what tears on the hour. The block is the figures' box
    // without the room at its sides, so that it lies inside the shard
    // whole and no torn band is drawn past the outline.
    Item {
        id: minuteBlock

        x: minuteFigures.room * widget.unit + Math.round(319.25 * widget.unit - minuteFigures.width / 2)
        y: Math.round(136 * widget.unitY - minuteFigures.height / 2)
        width: minuteFigures.width - minuteFigures.room * widget.unit * 2
        height: minuteFigures.height

        Figures {
            id: minuteFigures

            objectName: "minutes"
            x: -room * widget.unit
            text: widget.testing ? "88" : widget.minutes
            color: Colours.displayAccent
            glowStrength: 0.5
        }
    }
    Tear {
        id: tear

        objectName: "tear"
        target: minuteBlock
        tone: Colours.displayAccent
        crossTone: Colours.displayHazard
    }

    // ---- the fault ----
    // The colon, on the bridge: two diamonds, one over the other along
    // the lean.
    function diamond(y: real, r: real): var {
        const x = 249.5 - lean * y;
        return [dp(x + lean * r, y - r), dp(x + r, y), dp(x - lean * r, y + r), dp(x - r, y)];
    }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: -1
            fillColor: Colours.displayAccent

            PathSvg {
                path: Geom.closed(widget.diamond(111, 5)) + " " + Geom.closed(widget.diamond(125, 5))
            }
        }
    }

    // The seconds' line: on the body's second line along the fault's left
    // bank, from the top of the left shard down to its foot in a minute
    // and straight across the bridge's mouth. Under it the whole of its
    // way, faint, as an unlit segment is, and beside it a scale: a mark
    // every five seconds, a longer one every fifteen, lit once passed.
    function bank(second: real): point {
        const y = set + (200 - set * 2) * second / 60;
        return dp(241.5 - lean * y - set * across, y);
    }
    Repeater {
        model: 11

        Rectangle {
            required property int index
            readonly property int second: (index + 1) * 5
            readonly property point at: widget.bank(second)
            readonly property real reach: Math.round((second % 15 === 0 ? 8 : 4) * widget.unit)

            objectName: "mark-" + second
            x: Math.round(at.x) - reach
            y: Math.round(at.y)
            width: reach
            height: 1
            color: widget.testing || widget.beat >= second ? Colours.alpha(Colours.displayHazard, 0.9) : Colours.displayEdge
        }
    }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.alpha(Colours.displayHazard, 0.14)
            strokeWidth: 1
            capStyle: ShapePath.FlatCap
            startX: widget.bank(0).x
            startY: widget.bank(0).y

            PathLine {
                x: widget.bank(60).x
                y: widget.bank(60).y
            }
        }
    }
    Shape {
        id: sweep

        // how much of the minute it has grown by, 0 to 1 (for the rig too)
        readonly property real grown: widget.testing ? 1 : widget.beat / 60
        readonly property point foot: widget.bank(grown * 60)

        objectName: "sweep"
        visible: grown > 0
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.alpha(Colours.displayHazard, 0.9)
            strokeWidth: 1
            capStyle: ShapePath.FlatCap
            startX: widget.bank(0).x
            startY: widget.bank(0).y

            PathLine {
                x: sweep.foot.x
                y: sweep.foot.y
            }
        }
    }

    // ---- the tabs ----
    // The pane of a tab, for the line that lights round it under the
    // pointer: the tab's slab, drawn out into its shard by as much as the
    // line is set in, so that the line closes across the tab's mouth
    // level with the shard's own second line.
    function pane(x: real, y: real, up: bool): var {
        return Geom.inset(up ? slab(x, y, 120, 28 + set * 2) : slab(x + lean * set * 2, y - set * 2, 120, 28 + set * 2), Tokens.s(5) + 0.5);
    }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.alpha(secondsKey.pressed ? Colours.displayText : Colours.displayLabel, secondsKey.containsMouse ? 1 : 0)
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathSvg {
                path: Geom.closed(widget.pane(297, 8, true))
            }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.alpha(dateKey.pressed ? Colours.displayText : Colours.displayLabel, dateKey.containsMouse ? 1 : 0)
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathSvg {
                path: Geom.closed(widget.pane(30, 200, false))
            }
        }
    }

    // The seconds, after their legend: AM or PM in its place on a clock
    // that counts to 12. (Half the figures' room to the right: the row is
    // set by what is lit, not by its box.)
    Row {
        x: Math.round(352.5 * widget.unit - width / 2 + secondFigures.room * widget.unit / 2)
        y: Math.round(26 * widget.unitY - height / 2)
        spacing: Tokens.s(1)

        Txt {
            objectName: "meridiem"
            anchors.verticalCenter: parent.verticalCenter
            text: widget.meridiem || "SEC"
            label: true
            color: widget.meridiem ? Colours.displayHazard : Colours.displayLabel
            font.pixelSize: Tokens.font.tiny
        }
        Figures {
            id: secondFigures

            objectName: "seconds"
            anchors.verticalCenter: parent.verticalCenter
            tall: 18
            wide: 10
            stroke: 2
            gap: 4
            room: 4
            text: widget.testing ? "88" : widget.seconds
            color: Colours.displayHazard
            glowStrength: 0.5
        }
    }
    // (inside the tab's slab from top to foot, so a press on it is never
    // one on the desktop beside the tab)
    MouseArea {
        id: secondsKey

        objectName: "secondsKey"
        x: 297 * widget.unit
        y: 8 * widget.unitY
        width: 113 * widget.unit
        height: 28 * widget.unitY
        enabled: Config.timer.enabled
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: Sounds.play("key-down", 0.7)
        onClicked: ShellState.chronoRequested(false, "timer")
    }

    // The date. Under the pointer, the next entry of the calendar in its
    // place: when it is on the tab, its title over that, at the foot of
    // the shard. An entry's day and time are longer than a date: their
    // letters close up first, then the type is set smaller, and what
    // still does not fit is cut short, so no word is drawn past the tab.
    Txt {
        id: dateWords

        objectName: "date"
        x: 36.5 * widget.unit
        y: Math.round(210 * widget.unitY - height / 2)
        width: 102 * widget.unit
        horizontalAlignment: Text.AlignHCenter
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: Tokens.font.px(8)
        elide: Text.ElideRight
        text: widget.named ? widget.when(widget.named) : widget.day
        label: true
        color: widget.named ? Colours.displayHazard : Colours.displayText
        font.pixelSize: Tokens.font.tiny
        // (a px under the room: at exactly its width it would be set
        // smaller all the same)
        font.letterSpacing: Math.max(0, Math.min(Tokens.font.tracking, (width - 1 - dateWide.advanceWidth) / Math.max(1, text.length)))
    }
    // how wide its words are with their letters closed up
    TextMetrics {
        id: dateWide

        text: dateWords.text.toUpperCase()
        font.family: Tokens.font.mono
        font.pixelSize: Tokens.font.tiny
        font.weight: Font.Medium
    }
    Txt {
        objectName: "next"
        visible: widget.named !== null
        x: 39 * widget.unit
        y: Math.round(184 * widget.unitY - height / 2)
        width: 141 * widget.unit
        elide: Text.ElideRight
        text: widget.named?.entry?.title ?? ""
        color: Colours.displayText
        font.pixelSize: Tokens.font.tiny
    }
    MouseArea {
        id: dateKey

        // what the wheel still owes a step (Scroll.notches)
        property real owed: 0

        objectName: "dateKey"
        x: 30 * widget.unit
        y: 200 * widget.unitY
        width: 113 * widget.unit
        height: 28 * widget.unitY
        enabled: Config.calendar.enabled
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onContainsMouseChanged: widget.ahead = 0
        onPressed: Sounds.play("key-down", 0.7)
        onClicked: Agenda.show(Agenda.key(widget.named ? widget.named.date : widget.now))
        onWheel: wheel => {
            const to = Math.max(0, Math.min((widget.upcoming?.length ?? 1) - 1, widget.ahead - Scroll.notches(dateKey, wheel, true)));
            // a detent, where there is an entry to turn to
            if (to !== widget.ahead)
                Sounds.play("tick");
            widget.ahead = to;
        }
    }

    // ---- the names ----
    // The widget's, at the head of the left shard, and across the whole
    // of the design from it, at the foot of the right one, the week date:
    // each as far from its corner as the other.
    WidgetLegend {
        x: Math.round(75 * widget.unit)
        y: Math.round(20 * widget.unitY - height / 2)
        text: widget.legend
        glass: true
        tone: widget.tone
    }
    Txt {
        objectName: "week"
        // (its tracking's last gap is no part of the word)
        x: Math.round(365 * widget.unit - width + font.letterSpacing)
        y: Math.round(216 * widget.unitY - height / 2)
        text: widget.week
        label: true
        color: Colours.displayLabel
        font.pixelSize: Tokens.font.tiny
    }
}
