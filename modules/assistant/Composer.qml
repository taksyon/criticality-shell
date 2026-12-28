// modules/assistant/Composer.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// Where a message to Claude is made: what is attached to it, the bank of
// keys, the box to type in and the send key, laid out for the pane:
//
//   as it always was   the attachments, the bank in a row as wide as the
//                      pane, and under it the box with the send key
//   low                no bank: one key by the box, whose menu has all of
//                      it (LowMenu)
//   desk               one piece: the box, with the attachments over the
//                      words and the keys under them, each as wide as its
//                      words, and the send key in its corner
//
// The parts are the same ones in each, only placed: what is typed, what is
// selected in it and the keyboard stay as a window's size changes.
Item {
    id: composer

    required property PaneState pane
    required property BankMenu bankMenu
    required property HeadMenu headMenu
    required property LowMenu lowMenu
    readonly property alias entry: box.entry
    readonly property alias bank: bank
    readonly property alias menuKey: menuKey

    readonly property bool low: composer.pane.low
    readonly property bool one: composer.pane.desk && !low
    readonly property real gap: low ? Tokens.s(5) : Tokens.s(8)
    readonly property real pad: one ? Tokens.s(9) : 0
    readonly property real chipsRoom: chips.visible ? chips.height + gap : 0

    width: parent.width
    implicitHeight: box.y + box.height

    MessageBox {
        id: box

        pane: composer.pane
        bankMenu: composer.bankMenu
        headMenu: composer.headMenu
        lowMenu: composer.lowMenu
        x: composer.low ? menuKey.width + Tokens.s(6) : 0
        y: composer.one ? 0 : composer.chipsRoom + (composer.low ? 0 : bank.height + composer.gap)
        width: composer.one ? parent.width : parent.width - x - sendKey.width - Tokens.s(composer.low ? 6 : 8)
        height: implicitHeight
        headRoom: composer.one ? composer.chipsRoom : 0
        footRoom: composer.one ? bank.height + Tokens.s(4) : 0
        most: composer.one ? Tokens.s(240) : composer.low ? Tokens.s(110) : Tokens.s(150)
        padX: composer.one ? Tokens.s(14) : Tokens.s(10)
        padY: composer.low ? Tokens.s(7) : composer.one ? composer.pad : Tokens.s(8)
    }
    // lit while it has the keyboard: one piece, one rim
    CutBox {
        objectName: "composerRim"
        visible: composer.one
        anchors.fill: box
        tl: box.cut
        br: box.cut
        color: "transparent"
        borderColor: composer.pane.typing && composer.pane.engaged ? Colours.alpha(Colours.peach, 0.6) : Colours.edgeStrong
    }
    // a press on it anywhere but on a key is for the words
    MouseArea {
        visible: composer.one
        anchors.left: box.left
        anchors.right: box.right
        anchors.bottom: box.bottom
        height: box.footRoom
        onPressed: composer.pane.engage()
    }

    // what goes with the next message
    AttachmentChips {
        id: chips

        pane: composer.pane
        x: composer.pad
        y: composer.pad
        width: parent.width - composer.pad * 2
    }
    // attach · commands · agents · model and effort · mode · dictate
    KeyBank {
        id: bank

        pane: composer.pane
        visible: !composer.low
        natural: composer.one
        x: composer.pad
        y: composer.one ? box.y + box.height - height - composer.pad : composer.chipsRoom
        width: composer.one ? parent.width - composer.pad * 2 - sendKey.width - spacing : parent.width
    }
    // The bank behind one key, by the first of the words: a chevron to the
    // right, and up while its menu is. Its strip is lit in the colour of a
    // permission mode that is not manual (red for auto), as the mode key's
    // is.
    Key {
        id: menuKey

        readonly property string mode: composer.pane.talk.tools ? composer.pane.talk.mode : "manual"

        objectName: "bankMenuKey"
        visible: composer.low
        y: box.y
        width: Tokens.s(34)
        height: Tokens.s(34)
        cut: Tokens.s(4)
        strong: true
        icon: composer.pane.keysUp ? "keyboard_arrow_up" : "chevron_right"
        tip: composer.pane.keysUp ? "Put the keys away" : "The conversation's keys: model, effort, permissions"
        iconSize: 22
        latch: true
        led: true
        ledLit: mode !== "manual"
        lit: composer.pane.keysUp
        lamp: lit || mode === "manual" ? Colours.peach : composer.pane.modeHue(mode)
        onClicked: composer.pane.toggleKeys()
    }
    SendKey {
        id: sendKey

        pane: composer.pane
        anchors.right: parent.right
        anchors.rightMargin: composer.pad
        y: composer.one ? bank.y : box.y + box.height - height
        width: composer.one ? Tokens.s(44) : composer.low ? Tokens.s(40) : Tokens.s(48)
        height: composer.one ? bank.height : composer.low ? Tokens.s(34) : Tokens.s(44)
        cut: composer.one ? Tokens.s(4) : Tokens.s(6)
    }
}
