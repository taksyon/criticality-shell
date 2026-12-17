pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Criticality
import qs.config
import qs.services
import qs.components

// The vertical bar. Entries come from Config.bar.entries, top to bottom;
// "spacer" takes up the slack. Each entry reports hover to the popouts with
// the name of the panel it opens (or "" for none).
Item {
    id: root

    required property ShellScreen screen
    required property HyprlandMonitor monitor
    required property Item popouts
    // the active window's legend takes the bar's free length itself (so it
    // can sit centred in it); then the spacer has nothing left to fill
    readonly property bool legendFills: Config.bar.entries.includes("activeWindow") && Hypr.available

    // the item a popout should line up with, for popouts opened over IPC
    function anchorFor(name: string): Item {
        for (let i = 0; i < entries.count; i++) {
            const loader = entries.itemAt(i);
            const it = loader?.item;
            if (!it)
                continue;
            if (it.popoutName === name)
                return it;
            const sub = it.anchorFor?.(name);
            if (sub)
                return sub;
        }
        return null;
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: Tokens.border.thickness + Tokens.bar.padding
        anchors.bottomMargin: Tokens.border.thickness + Tokens.bar.padding
        spacing: Tokens.spacing.m

        Repeater {
            id: entries

            model: Config.bar.entries

            Loader {
                id: entry

                required property string modelData

                Layout.alignment: Qt.AlignHCenter
                readonly property bool fills: modelData === "spacer" ? !root.legendFills : modelData === "activeWindow"

                Layout.fillHeight: fills
                Layout.preferredWidth: item?.implicitWidth ?? 0
                Layout.preferredHeight: modelData === "spacer" ? -1 : item?.implicitHeight ?? 0
                // an idle spacer is dropped, so it adds no gap either
                visible: (item?.shown ?? true) && (modelData !== "spacer" || fills)

                sourceComponent: {
                    switch (modelData) {
                    case "logo":
                        return logo;
                    case "workspaces":
                        return workspaces;
                    case "activeWindow":
                        return activeWindow;
                    case "tray":
                        return tray;
                    case "output":
                        return output;
                    case "status":
                        return status;
                    case "clock":
                        return clock;
                    case "power":
                        return power;
                    case "spacer":
                        return spacer;
                    }
                    Logger.warn("bar", "unknown entry in bar.entries: " + modelData);
                    return null;
                }
            }
        }
    }

    Component {
        id: spacer

        Item {
            // the pointer crossing empty bar closes hover popouts
            HoverHandler {
                onHoveredChanged: if (hovered)
                    root.popouts.hoverOpen("", null)
            }
        }
    }
    Component {
        id: logo

        CoreLogo {
            popouts: root.popouts
        }
    }
    Component {
        id: workspaces

        Workspaces {
            monitor: root.monitor
            popouts: root.popouts
        }
    }
    Component {
        id: activeWindow

        ActiveWindow {
            monitor: root.monitor
            popouts: root.popouts
        }
    }
    Component {
        id: tray

        Tray {
            popouts: root.popouts
        }
    }
    Component {
        id: output

        OutputMeter {
            popouts: root.popouts
        }
    }
    Component {
        id: status

        StatusLamps {
            popouts: root.popouts
        }
    }
    Component {
        id: clock

        Clock {
            popouts: root.popouts
        }
    }
    Component {
        id: power

        Scram {
            popouts: root.popouts
        }
    }
}
