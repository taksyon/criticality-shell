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
// panel on the bar already does can keep running without its icon.
Item {
    id: root

    required property Item popouts
    readonly property string popoutName: ""
    readonly property var hidden: Array.from(Config.bar.tray.hidden).map(s => s.toLowerCase()).filter(s => s.length > 0)
    readonly property var items: SystemTray.items.values.filter(i => !hidden.some(h => (i.id ?? "").toLowerCase().includes(h) || (i.title ?? "").toLowerCase().includes(h)))
    readonly property bool shown: items.length > 0

    // as many icons abreast as a wide bar (bar.width) has room for
    readonly property int columns: Math.max(1, Math.floor(Tokens.bar.inner / (Tokens.s(26) + Tokens.s(6))))

    implicitWidth: Tokens.bar.inner
    implicitHeight: column.implicitHeight + Tokens.s(7) * 2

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
        spacing: Tokens.s(6)

        Repeater {
            model: root.items

            Item {
                id: entry

                required property SystemTrayItem modelData

                width: Tokens.s(26)
                height: Tokens.s(26)

                Rectangle {
                    anchors.fill: parent
                    color: mouse.containsMouse ? Colours.plateRaised : "transparent"
                    border.color: mouse.containsMouse ? Colours.edgeStrong : "transparent"
                    border.width: 1
                }

                IconImage {
                    anchors.centerIn: parent
                    implicitSize: Tokens.s(17)
                    source: {
                        // some apps hand over icon paths with a ?path= suffix
                        const icon = entry.modelData.icon;
                        if (icon.includes("?path=")) {
                            const [name, path] = icon.split("?path=");
                            return `file://${path}/${name.slice(name.lastIndexOf("/") + 1)}`;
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
                            loops: Animation.Infinite
                            NumberAnimation { to: 0.35; duration: 500 }
                            NumberAnimation { to: 1; duration: 500 }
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
                    onHoveredChanged: if (hovered)
                        root.popouts.hoverOpen("", null)
                }
            }
        }
    }
}
