// modules/assistant/BankMenu.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.components

// The bank's menus (model, effort, mode, commands): one plate rising
// from the key pressed, over the conversation, kept inside the pane. (In a
// low pane the bank is a menu itself: LowMenu.)
PlateMenu {
    id: bankMenu

    required property PaneState pane
    required property KeyBank bank
    // for a moment after the bank went elsewhere under an open menu (the
    // pane's layout changed): the plate is put over its key again
    property bool adrift: false

    function settle(): void {
        adrift = false;
    }

    objectName: "bankMenu"
    visible: bankMenu.pane.menu !== "" && bankMenu.pane.shown && !bankMenu.pane.low
    z: 20
    anchor: adrift ? null : bankMenu.pane.menu === "model" ? bankMenu.bank.modelKey : bankMenu.pane.menu === "effort" ? (bankMenu.bank.roomy ? bankMenu.bank.effortKey : bankMenu.bank.modelKey) : bankMenu.pane.menu === "mode" ? bankMenu.bank.modeKey : bankMenu.pane.menu === "commands" ? bankMenu.bank.commandKey : null
    title: options.titleOf(bankMenu.pane.menu)
    items: options.itemsOf(bankMenu.pane.menu)
    onDismissed: {
        bankMenu.pane.menu = "";
        bankMenu.pane.engage();
    }
    onPicked: index => {
        const it = items[index];
        bankMenu.pane.menu = "";
        options.take(it);
        if (it.ultra === undefined)
            bankMenu.pane.engage();
    }

    BankOptions {
        id: options

        pane: bankMenu.pane
        effortApart: bankMenu.bank.roomy
    }
    Connections {
        target: bankMenu.pane

        function onDeskChanged(): void {
            bankMenu.adrift = true;
            Qt.callLater(bankMenu.settle);
        }
    }
}
