// modules/assistant/UsageFigures.qml
import QtQuick
import qs.services

// How much of the plan is used, as the assistant's pane says it (its header,
// and the foot of the desk's left column): the five hours, the week, and a
// weekly limit of a model's own that is fuller than the whole week's, each
// with its words, its share, the colour of whether it will last at this
// pace (Assistant.pace: teal, green, amber, red) and a tip that says so.
// One whose time to start over is past is not `on`: nothing is known of the
// new one yet.
Item {
    id: usage

    // on show: the pace is looked at again each minute, and at each word on
    // the use
    property bool shown: false
    property real at: Date.now()
    readonly property bool any: Assistant.used5h >= 0 || Assistant.used7d >= 0 || Assistant.usedOwn >= 0
    readonly property var hues: [Colours.coolant, Colours.uranium, Colours.hazard, Colours.accent]

    readonly property var five: figure("5H", Assistant.used5h, Assistant.resets5h, 5 * 3600, Assistant.since5h, "the five hours'")
    readonly property var week: figure("7D", Assistant.used7d, Assistant.resets7d, 7 * 86400, Assistant.since7d, "the week's")
    // (named after the model once a request on it counted toward it)
    readonly property var own: figure(Assistant.ownName || "LIMIT", Assistant.usedOwn, Assistant.resetsOwn, 7 * 86400, Assistant.sinceOwn, Assistant.ownName ? `${Assistant.ownName}'s own weekly` : "a separate weekly", " The whole week's is a separate figure (7D), the one the plan's page shows.")
    readonly property var all: [five, week, own].filter(f => f.on)

    function figure(name: string, used: real, resets: real, span: real, since: real, whose: string, more = ""): var {
        const level = Assistant.pace(used, resets, span, at, since);
        return {
            on: used >= 0 && !(resets > 0 && resets * 1000 <= at),
            name: name,
            used: used,
            share: `${Math.round(used * 100)}%`,
            words: `${name} ${Math.round(used * 100)}%`,
            hue: level >= 0 ? hues[level] : used >= 0.9 ? Colours.accent : Colours.engraving,
            tip: tip(used, resets, span, since, whose) + more
        };
    }
    function tip(used: real, resets: real, span: real, since: real, whose: string): string {
        const level = Assistant.pace(used, resets, span, at, since);
        const t = `${Math.round(used * 100)}% of ${whose} allowance is used.`;
        if (level < 0)
            return t;
        const over = t + ` It starts over in ${Time.duration(Math.max(0, resets - at / 1000))}.`;
        if (used >= 1)
            return over;
        const end = Math.round(Assistant.paceEnd(used, resets, span, at, since) * 100);
        return over + ` At this pace it comes to ${end}% by then: ` + ["there is no way it runs out.", "it should last.", "more likely than not it runs out first.", "it will very likely run out first."][level];
    }

    visible: false

    Timer {
        interval: 60000
        repeat: true
        triggeredOnStart: true
        running: usage.shown
        onTriggered: usage.at = Date.now()
    }
    Connections {
        target: Assistant

        function onUsedAtChanged(): void {
            usage.at = Date.now();
        }
    }
}
