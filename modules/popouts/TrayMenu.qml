// modules/popouts/TrayMenu.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import qs.config
import qs.services
import qs.components

// A tray item's menu, drawn in the panel style. Submenus open in place with
// a BACK row, like a stack.
Panel {
    id: root

    property SystemTrayItem trayItem
    property list<QtObject> stack: []
    readonly property var menu: stack.length ? stack[stack.length - 1] : trayItem?.menu ?? null

    signal done

    title: trayItem?.tooltipTitle || trayItem?.title || trayItem?.id || "Menu"
    tag: "AUX"
    accent: Colours.hazard

    function payloadChanged(): void {
        stack = [];
    }

    onTrayItemChanged: stack = []

    QsMenuOpener {
        id: opener

        menu: root.menu
    }

    ColumnLayout {
        width: Math.max(Tokens.s(220), Math.min(Tokens.s(340), widest.width + Tokens.s(70)))
        spacing: 1

        TextMetrics {
            id: widest

            font.family: Tokens.font.mono
            font.pixelSize: Tokens.font.body
            text: opener.children.values.reduce((a, e) => (e.text?.length ?? 0) > a.length ? e.text : a, "")
        }

        Entry {
            visible: root.stack.length > 0
            Layout.fillWidth: true
            text: "BACK"
            iconName: "arrow_back"
            onActivate: root.stack = root.stack.slice(0, -1)
        }

        Repeater {
            model: opener.children

            Loader {
                id: row

                required property QsMenuEntry modelData

                Layout.fillWidth: true
                sourceComponent: modelData.isSeparator ? sep : item

                Component {
                    id: sep

                    Item {
                        implicitHeight: Tokens.s(9)

                        Divider {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                        }
                    }
                }

                Component {
                    id: item

                    Entry {
                        entry: row.modelData
                        text: row.modelData.text.replace(/_(?!_)/g, "")
                        enabled: row.modelData.enabled
                        image: row.modelData.icon
                        checkable: row.modelData.buttonType !== QsMenuButtonType.None
                        checked: row.modelData.checkState === Qt.Checked
                        hasChildren: row.modelData.hasChildren
                        onActivate: {
                            if (row.modelData.hasChildren) {
                                root.stack = [...root.stack, row.modelData];
                            } else {
                                row.modelData.triggered();
                                root.done();
                            }
                        }
                    }
                }
            }
        }
    }

    component Entry: Item {
        id: e

        property QsMenuEntry entry
        property string text
        property string iconName
        property string image
        property bool checkable
        property bool checked
        property bool hasChildren
        signal activate

        implicitHeight: Tokens.s(30)

        Rectangle {
            anchors.fill: parent
            color: m.containsMouse && e.enabled ? Colours.plateRaised : "transparent"
            border.color: m.containsMouse && e.enabled ? Colours.edgeStrong : "transparent"
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Tokens.s(8)
            anchors.rightMargin: Tokens.s(8)
            spacing: Tokens.s(8)

            Item {
                implicitWidth: Tokens.s(16)
                implicitHeight: Tokens.s(16)

                Rectangle {
                    visible: e.checkable
                    anchors.centerIn: parent
                    width: Tokens.s(10)
                    height: Tokens.s(10)
                    color: e.checked ? Colours.hazard : "transparent"
                    border.color: e.checked ? Colours.hazard : Colours.overlay0
                }
                IconImage {
                    visible: !e.checkable && e.image.length > 0
                    anchors.fill: parent
                    source: e.image
                }
                Icon {
                    visible: e.iconName.length > 0
                    anchors.centerIn: parent
                    text: e.iconName
                    size: 15
                    color: Colours.hazard
                }
            }
            Txt {
                Layout.fillWidth: true
                text: e.text
                elide: Text.ElideRight
                color: e.enabled ? Colours.text : Colours.engraving
            }
            Icon {
                visible: e.hasChildren
                text: "chevron_right"
                size: 16
                color: Colours.label
            }
        }

        MouseArea {
            id: m

            anchors.fill: parent
            hoverEnabled: true
            enabled: e.enabled
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                Sounds.play("key-down", 0.7);
                e.activate();
            }
        }
    }
}
