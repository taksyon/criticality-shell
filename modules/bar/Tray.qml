// modules/bar/Tray.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import qs.config
import qs.services
import qs.components

// System tray. Left click activates, right click (or left on menu-only
// items) opens the item's menu as a pinned popout, middle click is the
// secondary action, and the wheel scrolls. Items named in bar.tray.hidden
// (by a part of their id or title) are left out: an applet whose job a
// panel on the bar already does can keep running without its icon. Along
// the top or bottom of the screen (`horizontal`) the icons run in one row,
// as tall as the bar leaves room for.
Item {
    id: root

    required property Item popouts
    readonly property string popoutName: ""
    readonly property var hidden: Array.from(Config.bar.tray.hidden).map(s => s.toLowerCase()).filter(s => s.length > 0)
    readonly property var items: SystemTray.items.values.filter(i => !hidden.some(h => (i.id ?? "").toLowerCase().includes(h) || (i.title ?? "").toLowerCase().includes(h)))
    readonly property bool shown: items.length > 0

    // A wide bar (bar.width, `wide` from the bar) lays the icons in one
    // row across the plate, smaller as more come, and only goes to a
    // second row once one row would make them too small to hit. There
    // hovering the tray leaves an open panel be (see Bar.qml).
    property bool wide: false
    property bool horizontal: false
    // the bar's size across its edge: its own bar's, since a screen can
    // have a bar of a size of its own (the bar hands it over)
    property int across: Tokens.bar.widthOf(horizontal)
    readonly property int inner: across - Tokens.s(6) * 2
    readonly property real room: root.inner - Tokens.s(5) * 2
    readonly property int gap: wide ? Tokens.s(3) : Tokens.s(6)
    function fit(perRow: int): real {
        return Math.min(Tokens.s(26), Math.floor((room - gap * (perRow - 1)) / perRow));
    }
    readonly property int columns: horizontal ? Math.max(1, items.length) : !wide ? 1 : fit(items.length) >= Tokens.s(18) ? Math.max(1, items.length) : Math.max(1, Math.ceil(items.length / 2))
    readonly property real cell: horizontal ? Math.min(Tokens.s(26), root.inner - Tokens.s(4) * 2) : wide ? fit(columns) : Tokens.s(26)

    implicitWidth: horizontal ? column.implicitWidth + Tokens.s(5) * 2 : root.inner
    implicitHeight: horizontal ? root.inner : column.implicitHeight + (wide ? Tokens.s(5) : Tokens.s(7)) * 2

    function anchorFor(name: string): Item {
        return null;
    }

    Plate {
        anchors.fill: parent
    }

    Grid {
        id: column

        anchors.centerIn: parent
        columns: root.columns
        spacing: root.gap

        Repeater {
            model: root.items

            Item {
                id: entry

                required property SystemTrayItem modelData

                width: root.cell
                height: root.cell

                Rectangle {
                    anchors.fill: parent
                    color: mouse.containsMouse ? Colours.plateRaised : "transparent"
                    border.color: mouse.containsMouse ? Colours.edgeStrong : "transparent"
                    border.width: 1
                }

                IconImage {
                    anchors.centerIn: parent
                    implicitSize: Math.round(root.cell * 17 / 26)
                    source: {
                        // some apps hand over icon paths with a ?path= suffix
                        const icon = entry.modelData.icon;
                        if (icon.includes("?path=")) {
                            const [name, path] = icon.split("?path=");
                            // (the folder is the app's to name: only a
                            // regular file in it is opened, never a pipe)
                            const file = `${path}/${name.slice(name.lastIndexOf("/") + 1)}`;
                            return FileFacts.plainSize(file) >= 0 ? `file://${file}` : "";
                        }
                        return icon;
                    }
                    // a needs-attention item pulses amber
                    opacity: entry.modelData.status === Status.NeedsAttention ? pulse.value : 1

                    QtObject {
                        id: pulse

                        property real value: 1

                        SequentialAnimation on value {
                            running: entry.modelData.status === Status.NeedsAttention
                            // a few beats, then it settles lit: many apps
                            // never clear the status, and an endless pulse
                            // redraws the whole frame window every frame
                            loops: 6
                            NumberAnimation {
                                to: 0.35
                                duration: 500
                            }
                            NumberAnimation {
                                to: 1
                                duration: 500
                            }
                        }
                    }
                }

                MouseArea {
                    id: mouse

                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: m => {
                        const item = entry.modelData;
                        // (a menu's popout has its own)
                        if (m.button !== Qt.RightButton && !item.onlyMenu)
                            Sounds.play("key-down", 0.7);
                        if (m.button === Qt.MiddleButton)
                            item.secondaryActivate();
                        else if (m.button === Qt.RightButton || item.onlyMenu)
                            item.hasMenu && root.popouts.openPinned("traymenu", entry, item);
                        else
                            item.activate();
                    }
                    onWheel: w => entry.modelData.scroll(w.angleDelta.y, false)
                }

                HoverHandler {
                    onHoveredChanged: if (hovered && !root.wide)
                        root.popouts.hoverOpen("", null)
                }
            }
        }
    }
}
