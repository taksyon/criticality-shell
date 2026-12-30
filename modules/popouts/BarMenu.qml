// modules/popouts/BarMenu.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components

// The bar's own menu: a right click on the bar, anywhere but on a tray
// item or a status lamp, opens it at the pointer. Rows in the tray menu's
// style; a click on one does its thing and shuts the menu, but for EDIT
// BAR, which turns the plate to its second page (BarEdit.qml): the header's
// key goes back to the rows.
Panel {
    id: root

    // a row was picked: the plate shuts
    signal done

    // the screen whose bar this is the menu of
    property string screen
    // the second page is up: the bar on that screen is told, and lets its
    // entries be dragged (services/BarLayout.qml)
    property bool editing: false

    onEditingChanged: {
        if (editing)
            BarLayout.editing = screen;
        else if (BarLayout.editing === screen)
            BarLayout.editing = "";
    }
    Component.onDestruction: {
        if (editing && BarLayout.editing === screen)
            BarLayout.editing = "";
    }

    // the rows: a name for its item, what it says, its glyph, what it does
    // (`stays`: the menu is not done with)
    readonly property var rows: [
        {
            name: "edit",
            text: "EDIT BAR",
            glyph: "edit",
            stays: true,
            run: () => root.editing = true
        },
        {
            name: "settings",
            text: "BAR SETTINGS",
            glyph: "tune",
            run: () => ShellState.showSettings("bar")
        }
    ]

    objectName: "barMenu-panel"
    title: editing ? "Edit bar" : "Bar"
    tag: "AUX"
    accent: Colours.hazard
    action: editing ? "arrow_back" : ""
    actionTip: "Back to the bar's menu"
    onActionRequested: editing = false

    Loader {
        active: root.editing
        visible: active
        sourceComponent: BarEdit {
            screen: root.screen
            onMoved: root.done()
        }
    }
    ColumnLayout {
        visible: !root.editing
        width: Tokens.s(220)
        spacing: 1

        Repeater {
            model: root.rows

            Item {
                id: row

                required property var modelData

                objectName: "barMenu-" + modelData.name
                Layout.fillWidth: true
                implicitHeight: Tokens.s(30)

                Rectangle {
                    anchors.fill: parent
                    color: hit.containsMouse ? Colours.plateRaised : "transparent"
                    border.color: hit.containsMouse ? Colours.edgeStrong : "transparent"
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Tokens.s(8)
                    anchors.rightMargin: Tokens.s(8)
                    spacing: Tokens.s(8)

                    Icon {
                        Layout.preferredWidth: Tokens.s(16)
                        horizontalAlignment: Text.AlignHCenter
                        text: row.modelData.glyph
                        size: 15
                        color: Colours.hazard
                    }
                    Txt {
                        Layout.fillWidth: true
                        text: row.modelData.text
                        elide: Text.ElideRight
                        color: Colours.text
                    }
                }
                MouseArea {
                    id: hit

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Sounds.play("key-down", 0.7);
                        row.modelData.run();
                        if (!row.modelData.stays)
                            root.done();
                    }
                }
            }
        }
    }
}
