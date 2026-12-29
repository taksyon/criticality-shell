// components/PlainLinks.qml
import QtQuick
import qs.config
import qs.services

// The web addresses in a text shown as it was typed, as links: put one
// inside a TextEdit of plain text. They are underlined and the pointer over
// one is a hand; what a click does is the host's, which asks `at` for the
// link at a point of the text. The text itself is left alone, so what is
// selected and copied is what was typed.
Item {
    id: root

    property TextEdit field: parent
    property color colour: Colours.coolant
    // where they are in the text: [{link, start, end}]
    readonly property var found: {
        const out = [];
        const words = /\bhttps?:\/\/[^\s<>"'`]+/gi;
        for (let m = words.exec(field.text); m; m = words.exec(field.text)) {
            // the full stop or the bracket after an address is the
            // sentence's, but for a bracket opened in the address itself
            let s = m[0];
            for (; ; ) {
                const last = s.slice(-1);
                const open = ({
                        ")": "(",
                        "]": "[",
                        "}": "{"
                    })[last];
                if (/[.,;:!?*_]/.test(last) || open && s.split(open).length < s.split(last).length)
                    s = s.slice(0, -1);
                else
                    break;
            }
            // (more than anyone types: a whole log pasted in)
            if (/^https?:\/\/[^\/?#]/i.test(s) && out.length < 200)
                out.push({
                    link: s,
                    start: m.index,
                    end: m.index + s.length
                });
        }
        return out;
    }
    // each one's piece on each line it runs over
    readonly property var pieces: {
        const laid = [field.width, field.contentHeight, field.font.pixelSize, field.font.family];
        const out = [];
        for (const f of laid ? found : []) {
            let from = f.start;
            while (from < f.end) {
                const a = field.positionToRectangle(from);
                // the last place on this line: halved, a long address over
                // many lines asks little
                let lo = from, hi = f.end;
                while (lo < hi) {
                    const mid = Math.ceil((lo + hi) / 2);
                    if (field.positionToRectangle(mid).y > a.y)
                        hi = mid - 1;
                    else
                        lo = mid;
                }
                const b = field.positionToRectangle(lo);
                // (where a line is broken in the middle of an address the
                // place after its last letter counts as the next line's)
                const right = lo < f.end ? field.width : b.x;
                out.push({
                    link: f.link,
                    x: a.x,
                    y: a.y,
                    width: right - a.x,
                    height: a.height
                });
                from = Math.max(lo, from) + 1;
                if (lo >= f.end)
                    break;
            }
        }
        return out;
    }
    readonly property string over: hover.hovered ? at(hover.point.position.x, hover.point.position.y) : ""

    // the link at a point of the text ("": none)
    function at(x: real, y: real): string {
        return pieces.find(p => x >= p.x && x < p.x + p.width && y >= p.y && y < p.y + p.height)?.link ?? "";
    }

    objectName: "plainLinks"
    anchors.fill: field

    Repeater {
        model: root.pieces

        Rectangle {
            required property var modelData

            x: modelData.x
            y: modelData.y + modelData.height - height
            width: modelData.width
            height: Math.max(1, Math.round(field.font.pixelSize / 14))
            color: root.over === modelData.link ? root.colour : Colours.alpha(root.colour, 0.6)

            readonly property TextEdit field: root.field
        }
    }
    HoverHandler {
        id: hover

        enabled: root.found.length > 0
        cursorShape: root.over !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
    }
}
