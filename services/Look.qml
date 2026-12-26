// services/Look.qml
pragma Singleton

import QtQuick
import Quickshell
import qs.config

// The shell's two looks (appearance.look): the reactor control room, and
// the plain one, which is modern and quiet and has no theme. `of(item)` is
// the set of measures, colours and words (LookSet) an item is drawn with.
// While the plain look is being made only the surfaces done in it follow
// the setting: such a surface says so at its root, with `readonly property
// bool dressed: true`, and everything inside it, the shared components
// too, finds that by going up through its parents. The rest of the shell
// stays whole in the reactor look (docs/dev/looks.md).
Singleton {
    id: root

    readonly property bool plainChosen: Config.appearance.look === "plain"

    // (with the reactor look nothing is walked: the default costs a test)
    function of(item: var): LookSet {
        if (plainChosen)
            for (let i = item; i; i = i.parent)
                if (i.dressed === true)
                    return plain;
        return reactor;
    }

    // Whether a key going down is the keyboard pressing the control it is
    // on: Space or Return, and once for each press. Held down it repeats
    // some 25 times a second, which would throw a switch as often.
    function struck(event: var): bool {
        if (event.key !== Qt.Key_Space && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter)
            return false;
        event.accepted = true;
        return !event.isAutoRepeat;
    }

    readonly property LookSet reactor: LookSet {}

    readonly property LookSet plain: LookSet {
        plain: true

        // The launcher's font where one was chosen, else the system's own
        // sans. (Its default is the panel font, which has fixed-width
        // letters.)
        face: Config.appearance.sansFont !== root.panelDefault ? Config.appearance.sansFont : "sans-serif"
        iconFace: rounded.status === FontLoader.Ready ? rounded.name : Config.appearance.iconFont
        engraved: false
        title: Tokens.font.px(16)
        label: Tokens.font.px(13)
        legend: Tokens.font.px(13)
        note: Tokens.font.px(12)
        value: Tokens.font.px(12)
        valueWeight: Font.Medium

        joined: false
        clear: Tokens.s(8)
        skirt: Tokens.s(20)
        pad: Tokens.s(16)
        gap: Tokens.s(10)
        lines: Tokens.s(2)
        edge: Tokens.s(12)
        inset: Tokens.s(12)
        group: Tokens.s(12)
        // (wide enough for the longest name on one, at any text size)
        tile: Math.max(Tokens.s(176), Tokens.s(68) + Math.ceil(legend * 7.8))
        // (two lines of words, where they outgrow the mark)
        tileRise: Math.max(Tokens.s(60), Math.ceil((legend + note) * 1.35) + Tokens.s(20))
        head: Tokens.s(56)
        mark: Tokens.s(36)
        dot: Tokens.s(16)
        stop: Tokens.s(12)
        touch: Tokens.s(36)
        halo: Tokens.s(4)
        bleed: pad - 1 // (inside the hairline)
        tabbed: true

        text: root.text
        dim: root.dim
        well: root.key
        wellHover: root.keyHover
        wellEdge: "transparent"
        wellEdgeHover: "transparent"
        alarm: root.alarm

        curve: Tokens.anim.curve
        quick: 180 * Tokens.anim.speed
    }

    // ---- the plain look's shapes: one scale, a step for each level ----
    readonly property real sheetRadius: Tokens.s(22)
    readonly property real tileRadius: Tokens.s(14)
    readonly property real keyRadius: Tokens.s(10)

    // ---- the plain look's colours, all made from the scheme's ----
    // Four levels, each a step from the one under it toward the text: the
    // sheet, a tile on it, a key on the tile, and the pointer on either.
    readonly property color sheetSolid: Colours.isLight ? Colours.mix(Colours.background, "#ffffff", 0.55) : Colours.surfaceContainer
    readonly property color sheet: Colours.alpha(sheetSolid, Colours.panelOpacity)
    readonly property color sheetEdge: Colours.alpha(Colours.text, Colours.isLight ? 0.12 : 0.14)
    readonly property color tile: raise(Colours.isLight ? 0.06 : 0.07)
    readonly property color tileHover: raise(Colours.isLight ? 0.1 : 0.11)
    readonly property color tileDown: raise(Colours.isLight ? 0.14 : 0.15)
    readonly property color key: raise(Colours.isLight ? 0.13 : 0.15)
    readonly property color keyHover: raise(Colours.isLight ? 0.18 : 0.21)
    readonly property color keyDown: raise(Colours.isLight ? 0.24 : 0.27)
    // the one colour of what is on. What is printed on it is in the sheet's
    // own colour (`ink`), as if cut out of it, so it is held to 4.5:1
    // against that
    readonly property color ink: sheetSolid
    readonly property color active: legible(Colours.coolant, [ink], 4.5)
    readonly property color activeHover: Colours.mix(active, Colours.inkOn(ink), 0.14)
    readonly property color tileOn: Colours.mix(tile, active, 0.14)
    readonly property color tileOnHover: Colours.mix(tile, active, 0.2)
    readonly property color tileOnDown: Colours.mix(tile, active, 0.26)
    readonly property color tileAlarm: Colours.mix(tile, Colours.accent, 0.12)
    // words, words that stand back, and the two warnings, legible (4.5:1) on
    // every tile they are set on
    readonly property color text: legible(Colours.text, [tileOn, tileAlarm, key], 4.5)
    readonly property color dim: legible(Colours.label, [tileHover, tileOn], 4.5)
    readonly property color alarm: legible(Colours.accent, [tile, tileAlarm], 4.5)
    readonly property color warn: legible(Colours.hazard, [tile], 3)

    function raise(t: real): color {
        return Colours.mix(sheetSolid, Colours.text, t);
    }
    // `c`, taken only as far as it must be to be read `least`:1 on each of
    // `faces`, toward the scheme's colour that reads best there
    function legible(c: color, faces: var, least: real): color {
        const best = Colours.inkOn(faces[0]);
        for (let t = 0; t < 1; t += 0.1) {
            const out = Colours.mix(c, best, t);
            if (faces.every(f => Colours.contrast(out, f) >= least))
                return out;
        }
        return best;
    }

    // The icons with rounded ends: the same family in another cut, which
    // lies beside the sharp one in the package. Read only once the plain
    // look is chosen (15 MB); without it the icons stay as they are, and so
    // does an icon font of the user's own.
    readonly property string panelDefault: "Hack Nerd Font Propo"
    FontLoader {
        id: rounded

        readonly property string sharp: Quickshell.env("CRITICALITY_ICON_FONT") ?? ""

        source: root.plainChosen && Config.appearance.iconFont === "Material Symbols Sharp" && sharp.includes("SymbolsSharp") ? "file://" + sharp.replace("SymbolsSharp", "SymbolsRounded") : ""
    }
}
