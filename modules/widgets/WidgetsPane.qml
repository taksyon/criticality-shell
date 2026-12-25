// modules/widgets/WidgetsPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// WIDGETS, the settings window's page of them: the desk widgets down the
// page, each with a switch that puts it out or away (services/Widgets.qml
// keeps that in widgets.json, not in shell.json), and what the pointer
// does in the empty parts of a widget's box.
Item {
    id: pane

    // Escape with nothing of the pane's own to back out of. No window
    // acts on it: Escape does not shut a window.
    signal dismissed

    Component.onCompleted: Widgets.pane = pane
    Component.onDestruction: if (Widgets.pane === pane)
        Widgets.pane = null

    readonly property real margin: Tokens.t(18)
    readonly property bool through: (Config.windows.shapes?.enabled ?? true) && (Config.windows.shapes?.passThrough ?? false)

    Flickable {
        id: view

        anchors.fill: parent
        contentHeight: page.height + pane.margin * 2
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        focus: true
        Keys.onEscapePressed: pane.dismissed()

        T.ScrollBar.vertical: SetScrollBar {}

        Coast {
            target: view
        }

        Column {
            id: page

            x: pane.margin
            y: pane.margin
            width: Math.min(view.width - pane.margin * 2, Tokens.t(760))
            spacing: Tokens.t(12)

            Txt {
                width: parent.width
                wrapMode: Text.WordWrap
                text: "Small windows of the shell's own, each cut to a shape of its own, to stand on the desktop. Put one out here, from the launcher (:widgets, or a widget's own command) or over IPC. Drag one by its body to where it should stand; a middle click puts it away. One that is out comes back where it stood when the shell starts again."
                color: Colours.label
                font.pixelSize: Tokens.font.small
            }
            Txt {
                visible: !Config.widgets.enabled
                width: parent.width
                wrapMode: Text.WordWrap
                text: "Widgets are turned off (this tab's Options page): none is out, whatever the switches here say."
                color: Colours.hazard
                font.pixelSize: Tokens.font.small
            }

            SetGroup {
                width: parent.width
                title: "On the desk"

                Column {
                    width: parent.width

                    Repeater {
                        model: Widgets.all

                        Item {
                            id: row

                            required property var modelData
                            required property int index
                            readonly property bool isOut: Widgets.out.includes(modelData.key)

                            width: parent.width
                            height: Tokens.t(46)

                            Divider {
                                visible: row.index > 0
                                width: parent.width
                            }
                            Icon {
                                id: glyph

                                anchors.verticalCenter: parent.verticalCenter
                                width: Tokens.t(30)
                                text: row.modelData.icon
                                size: Tokens.ti(20)
                                color: row.isOut && Config.widgets.enabled ? Colours.uranium : Colours.engraving
                            }
                            Column {
                                anchors.left: glyph.right
                                anchors.leftMargin: Tokens.t(8)
                                anchors.right: lever.left
                                anchors.rightMargin: Tokens.t(12)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Tokens.t(2)

                                Txt {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: row.modelData.legend
                                    label: true
                                    color: Colours.text
                                    font.pixelSize: Tokens.font.small
                                    font.weight: Font.Bold
                                }
                                Txt {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: row.modelData.about + "  ·  :" + row.modelData.key
                                    color: Colours.label
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                            SetSwitch {
                                id: lever

                                objectName: "widget-" + row.modelData.key
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                enabled: Config.widgets.enabled && Widgets.ready
                                checked: row.isOut
                                onToggled: {
                                    const why = checked ? Widgets.open(row.modelData.key) : Widgets.close(row.modelData.key);
                                    if (why !== "")
                                        Toasts.show("Widgets", why, "widgets", "warn", -1);
                                    // (refused: the lever goes back to what is so)
                                    checked = Qt.binding(() => row.isOut);
                                }
                            }
                        }
                    }
                }
            }

            SetGroup {
                width: parent.width
                title: "The pointer"

                Column {
                    width: parent.width
                    spacing: Tokens.t(10)

                    Txt {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: "A widget is a window in the shape it is drawn in: the shell's Hyprland plugin gives it that shape, so nothing of Hyprland's is drawn round its box. The empty parts of the box still take the pointer, as a rectangle's would, until \"Pointer passes through\" is on: then clicks, hover and scrolling in the room round a widget reach whatever is underneath. A narrow slot between two of its pieces may not let them through: Hyprland keeps a band round every outline for resizing while its resize_on_border is on. Without the plugin a widget looks the same, and its whole box takes the pointer."
                        color: Colours.label
                        font.pixelSize: Tokens.font.small
                    }
                    Row {
                        spacing: Tokens.t(12)

                        Txt {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Pointer passes through"
                            font.pixelSize: Tokens.font.small
                        }
                        Txt {
                            objectName: "widgets-through"
                            anchors.verticalCenter: parent.verticalCenter
                            text: pane.through ? "ON" : "OFF"
                            label: true
                            color: pane.through ? Colours.uranium : Colours.hazard
                            font.pixelSize: Tokens.font.tiny
                            font.weight: Font.Bold
                        }
                        SetButton {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Window shapes"
                            glyph: "arrow_forward"
                            tip: "Appearance, Window shapes: where the switch is"
                            onClicked: ShellState.showSettings("appearance")
                        }
                    }
                }
            }
        }
    }
}
