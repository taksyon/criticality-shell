// modules/bar/Bar.qml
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
    // lying along the top or bottom of the screen (bar.side), its entries
    // left to right, rather than standing up a side
    property bool horizontal: false
    // the edge it stands on: "left", "right", "top" or "bottom"
    property string side: "left"
    // the active window's legend takes the bar's free length itself (so it
    // can sit centred in it); then the spacer has nothing left to fill
    // A wide bar (bar.width): once half the plate is as wide as a lamp on
    // the usual bar, the status lamps and workspace cells go two abreast,
    // the tray lies in one row and the battery on its side. Then hovering
    // those entries opens nothing: a click does, so the pointer can cross
    // the bar to a panel without tripping the items it passes. Handed to
    // every entry that has a `wide` property.
    readonly property bool wide: (Tokens.bar.inner - Tokens.s(3) * 3) / 2 >= Tokens.s(34)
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

    // A bar with more on it than the screen is long (large text, or a
    // drawer of special workspaces out on a small screen) closes its gaps
    // up first; then the entries that can do with less are told to (`tight`:
    // the clock gives up its date).
    readonly property int gap: Tokens.spacing.m
    readonly property int minGap: Math.min(gap, Tokens.s(4))
    readonly property real room: height - (Tokens.border.thickness + Tokens.bar.padding) * 2
    // what the entries take: as they stand, or all at their full length
    // (which is what `tight` goes by, so it can't undo itself)
    function taken(loose: bool): real {
        let length = 0;
        for (let i = 0; i < entries.count; i++) {
            const e = entries.itemAt(i);
            if (e?.fitted)
                length += e.fills ? e.reserve : loose ? e.looseLength : e.length;
        }
        return length;
    }
    readonly property int gaps: {
        let n = 0;
        for (let i = 0; i < entries.count; i++)
            if (entries.itemAt(i)?.fitted)
                n++;
        return Math.max(0, n - 1);
    }
    readonly property bool tight: height > 0 && taken(true) + gaps * minGap > room
    readonly property real over: taken(false) + gaps * gap - room
    // Then the entries that can be drawn smaller (`maxLength`: the SCRAM
    // button) are given what the rest leave, at the least gaps: so the
    // spacer goes first, then the gaps, then the clock's date, then these.
    // What they take themselves is left out, so it can't chase itself.
    function lengthFor(skip: Item): real {
        let length = 0;
        for (let i = 0; i < entries.count; i++) {
            const e = entries.itemAt(i);
            if (e && e !== skip && e.fitted)
                length += e.fills ? e.reserve : e.length;
        }
        return room - length - gaps * minGap;
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: Tokens.border.thickness + Tokens.bar.padding
        anchors.bottomMargin: Tokens.border.thickness + Tokens.bar.padding
        spacing: root.over > 0 && root.gaps > 0 ? Math.max(root.minGap, Math.floor(root.gap - root.over / root.gaps)) : root.gap

        Repeater {
            id: entries

            model: Config.bar.entries

            Loader {
                id: entry

                required property string modelData

                Layout.alignment: Qt.AlignHCenter
                readonly property bool fills: modelData === "spacer" ? !root.legendFills : modelData === "activeWindow"

                // an idle spacer is dropped, so it adds no gap either
                readonly property bool fitted: (item?.shown ?? true) && (modelData !== "spacer" || fills)
                readonly property real length: item?.implicitHeight ?? 0
                readonly property real looseLength: item?.looseHeight ?? length
                // on the wide bar the active window's two-line legend needs
                // its full height: it is reserved, never squeezed into the
                // plates beside it
                readonly property real reserve: fills && root.wide && modelData === "activeWindow" ? length : 0

                Layout.fillHeight: fills
                Layout.minimumHeight: reserve
                Layout.preferredWidth: item?.implicitWidth ?? 0
                Layout.preferredHeight: modelData === "spacer" ? -1 : length
                visible: fitted

                Binding {
                    when: entry.item?.tight !== undefined
                    target: entry.item
                    property: "tight"
                    value: root.tight
                }

                Binding {
                    when: entry.modelData === "power" && root.height > 0
                    target: entry.item
                    property: "maxLength"
                    value: root.lengthFor(entry)
                }

                Binding {
                    when: entry.item?.wide !== undefined
                    target: entry.item
                    property: "wide"
                    value: root.wide
                }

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
