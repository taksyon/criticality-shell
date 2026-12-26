// services/LookSet.qml
import QtQuick
import qs.config
import qs.services

// What a thing on screen may ask about how it is drawn: the same names for
// both looks, with the reactor's values here and the plain ones laid over
// them in Look. A module takes its set with Look.of(root) and names things
// by what they are (`pad`, `touch`, `say(...)`); only the shared components
// ask `plain` itself (docs/dev/looks.md).
QtObject {
    // the plain look: for components/ only
    property bool plain: false

    // ---- type ----
    property string face: Tokens.font.mono
    property string iconFace: Config.appearance.iconFont
    // legends are engraved: small, wide-tracked capitals
    property bool engraved: true
    property int title: Tokens.font.small // a panel's name
    property int label: Tokens.font.small // what Txt's `label` is set in
    property int legend: Tokens.font.tiny // the name of a control
    property int note: Tokens.font.tiny // its state, beside or under the name
    property int value: Tokens.font.small // a reading of its own
    property int valueWeight: Font.Bold

    // ---- shape and room ----
    // panels are joined to the frame; else they stand `clear` of it
    property bool joined: true
    property real clear: 0
    // what a panel needs round it: a gusset, or the reach of its shadow
    property real skirt: Math.max(Tokens.s(8), Tokens.border.rounding)
    property real pad: Tokens.s(14) // from a panel's edge to what it holds
    property real gap: Tokens.s(12) // between a control's mark and its words
    property real lines: Tokens.s(4) // between a control's name and its state
    property real edge: Tokens.s(10) // from a tile's right end to its keys
    property real inset: 0 // from a fold's edge to what it holds
    property real group: 0 // round loose controls set on a tile together
    property real tile: Tokens.s(170) // a switch's tile: half a row
    property real tileRise: 0 // and how tall, where the look says
    property real head: Tokens.s(48) // a row that opens
    property real mark: Tokens.s(40) // a round mark or key at a tile's left
    property real dot: Tokens.s(22) // the red cap on the recording key
    property real stop: Tokens.s(14) // and the square it is while it runs
    property real touch: 0 // no key is drawn smaller than this
    property real halo: 0 // kept free beside what scrolls, for a focus ring
    property real bleed: 0 // how far into `pad` what scrolls may go

    // Tab goes from control to control, and Space or Return presses one
    property bool tabbed: false

    // ---- colours ----
    property color text: Colours.text
    property color dim: Colours.engraving // a state at rest
    property color well: Colours.crust // what a round key is sunk in
    property color wellHover: well
    property color wellEdge: Colours.edgeStrong
    property color wellEdgeHover: Colours.overlay1
    property color alarm: Colours.accent

    // ---- motion ----
    property list<real> curve: Tokens.anim.servo
    property int quick: Tokens.anim.fast

    // a name or a state in the look's own words
    function say(plant: string, words: string): string {
        return plain ? words : plant;
    }
    // A name from outside (a network, a VPN) under a control: cut to what an
    // engraved plate has room for, or whole, for the label to elide.
    function name(foreign: string): string {
        return plain ? foreign : foreign.toUpperCase().slice(0, 14);
    }
}
