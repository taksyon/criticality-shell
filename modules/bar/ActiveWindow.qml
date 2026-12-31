// modules/bar/ActiveWindow.qml
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.services
import qs.components

// The focused window's app, written up the bar like a panel legend in teal
// capitals, reading bottom to top. Only the name: a title can be any length.
// The entry is always bar.activeWindow.maxLength long, whatever the name,
// right under what comes before it (the workspaces), the name at its head
// and cut short to fit; the spacer after it takes the bar's free length,
// where the frame cuts the bar's pocket, so the cut stays put as the focus
// moves. Hover the legend for the title and details.
//
// With the bar too short for even a stub of the name (a small screen, or
// one scaled well up), the legend gives way to a mark across the bar, an
// ellipsis and a chevron towards the panel that has the name in full.
//
// On a wide bar (bar.width, `wide` from the bar) the legend lies flat
// instead: the coolant rule standing at the left, the name beside it and
// (bar.activeWindow.title) the window's title in small grey under it, both
// cut to the bar's width (the title's line is kept with no title to
// show). As on the bar's other wide entries, the panel opens on a click,
// not on hover.
//
// On a wide bar with a spacer, the bar stands the legend in its pocket
// instead (`pocket`, set by the bar on an instance of its own, which is
// the recess the pocket cuts: the channel, the pocket's length long):
// "| NAME" turned a quarter, across the middle of the channel's floor,
// reading upwards on a bar on the left and downwards on one on the right
// (with bar.activeWindow.title, the title under the name where the
// channel is deep enough for both lines). Its own place in the column is
// then given up to the spacer, so the pocket runs on from the
// workspaces, and the flat legend below is only for a wide bar with no
// spacer. A floor too short for a stub of the name (`floor`, from the
// bar) shows the mark instead, and "NO LOAD" is written whole or not at
// all.
//
// Along the top or bottom of the screen (`horizontal`) it always lies
// flat: the rule, the name, and (bar.activeWindow.title) the title after
// it on the same line, both cut to bar.activeWindow.maxLength, three
// times that with the title. With a spacer the bar puts it in its pocket
// too: centred on the pocket, in the recess between the frame and the
// bar's edge, like a tab on the drawer that comes out there (no longer
// than the pocket's floor). Where the bar has no room for a cut, it lies
// over the spacer instead, right after the entry before it (the
// workspaces), as an entry of its own does on a bar with no spacer (less,
// if the bar is short of length). Hover for the panel, as on the usual
// bar; in the pocket, which is the drawer's way in, hover opens nothing
// and a click does (a finger there is left to the drawer's touch zone).
Item {
    id: root

    required property HyprlandMonitor monitor
    required property Item popouts
    readonly property string popoutName: "window"
    // lying along the bar, the panel lines up its left edge with the end of
    // the entry before this one (the workspaces): the bar's gap back, its
    // row's spacing or, on the bar's own instance, handed in (in the
    // pocket, the panel is centred on the tab)
    readonly property string popoutAlign: horizontal && !pocket ? "start" : ""
    property real lead: parent?.parent?.columnSpacing ?? 0
    readonly property real popoutLead: horizontal && !pocket ? lead : 0
    readonly property bool shown: Hypr.available
    property bool wide: false
    // the details open on a click, not on hover (from the bar)
    property bool clicks: wide
    property bool horizontal: false
    // the bar's size across its edge: its own bar's, since a screen can
    // have a bar of a size of its own (the bar hands it over)
    property int across: Tokens.bar.widthOf(horizontal)
    readonly property int inner: across - Tokens.s(6) * 2
    // the bar's side: standing up a bar on the right, the legend reads
    // downwards (its back to the screen's edge), not upwards
    property string side: "left"
    readonly property bool down: side === "right"
    // in the bar's pocket (see above): the item is the recess the pocket
    // cuts, the pocket's length long, and `floor` the length of its floor
    // between the slants (-1: the item's length)
    property bool pocket: false
    property real floor: -1
    readonly property real floorLength: floor >= 0 ? floor : horizontal ? width : height
    // what a popout opened for it lines up with
    readonly property Item anchor: !pocket ? root : horizontal ? row : upright
    // up a side in the pocket, whether the legend (or its mark) is drawn:
    // a channel too short or too shallow for it is left empty
    readonly property bool standing: shown && pocket && !horizontal && upright.fits

    readonly property HyprlandToplevel window: Hypr.activeToplevel
    readonly property string appClass: String(window?.lastIpcObject?.class ?? "")
    // the desktop entry's name ("Visual Studio Code"), else the class with
    // any reverse-DNS prefix dropped (org.gnome.Nautilus -> Nautilus)
    readonly property string appName: {
        if (!appClass)
            return "";
        // one of the shell's own windows (the settings): every Quickshell
        // window has the one class, so it goes by its title
        if (appClass === "org.quickshell" && window?.title)
            return window.title.toUpperCase();
        const entry = DesktopEntries.heuristicLookup(appClass);
        return (entry?.name || appClass.split(".").pop()).toUpperCase();
    }
    readonly property bool empty: !window
    // the window's title beside the name, or under it (lying flat), with
    // bar.activeWindow.title, where it says more than the name
    readonly property bool titled: Config.bar.activeWindow.title && !empty && !!window?.title && window.title.toUpperCase() !== appName
    // wide, the name lies flat, cut to the bar's width: standing up it
    // would move the pocket's cut with every long name
    readonly property bool flat: horizontal || (wide && !pocket)

    // the name's line, at its own size even for "NO LOAD" in smaller
    // letters: the flat legend's height doesn't change with what it says
    FontMetrics {
        id: nameLine

        font.family: Tokens.font.mono
        font.pixelSize: Tokens.font.small
        font.weight: Font.Bold
    }
    // px at ui 1, as the bar's width is
    readonly property int maxLength: Tokens.s(Config.bar.activeWindow.maxLength)
    // the room the name has, and the least worth writing a cut name in
    readonly property real room: height - Tokens.s(12) * 2
    readonly property real minLength: Tokens.s(56)
    readonly property bool compact: !flat && !empty && name.implicitWidth > room && room < minLength
    // "NO LOAD" is written whole or not at all
    readonly property bool idleFits: room >= idle.implicitWidth

    // the name as long as it is, but never more than maxLength or the room
    // there is (the entry is that long whatever the name)
    readonly property real textLength: Math.max(0, Math.min(maxLength, room, empty ? idle.implicitWidth : name.implicitWidth))

    // along the bar: its line's full length, whatever is on it
    implicitWidth: horizontal ? Math.ceil(row.most) + Tokens.s(6) * 2 : root.inner
    // wide and flat: room for both lines at any text size; standing up
    // the bar, maxLength (the layout may give it less: then the name is
    // cut, or marked)
    implicitHeight: horizontal ? root.inner : root.flat ? Math.max(Tokens.s(40), flatText.implicitHeight + Tokens.s(8) * 2) : Math.max(Tokens.s(40), root.maxLength + Tokens.s(10) + Tokens.s(12) * 2)

    // the pointer crossing the empty bar round the legend closes hover popouts
    // (on a wide bar, anywhere over the entry)
    HoverHandler {
        onHoveredChanged: if (hovered && (root.horizontal ? !rowHover.hovered : root.pocket ? !uprightHover.hovered : (root.flat || !legendHover.hovered)))
            root.popouts.hoverOpen("", null)
    }

    // wide: flat, "| NAME" over the title
    Item {
        id: flat

        visible: root.flat && !root.horizontal
        anchors.verticalCenter: parent.verticalCenter
        x: Tokens.s(6)
        width: root.width - x * 2
        height: flatText.implicitHeight

        Rectangle {
            id: flatRule

            anchors.verticalCenter: parent.verticalCenter
            width: 2
            height: Math.max(Tokens.s(10), flatText.implicitHeight - Tokens.s(4))
            color: root.empty ? Colours.surface2 : Colours.coolant
        }

        Column {
            id: flatText

            anchors.left: flatRule.right
            anchors.leftMargin: Tokens.s(6)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter

            Txt {
                width: parent.width
                height: Math.max(implicitHeight, nameLine.height)
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                text: root.empty ? "NO LOAD" : root.appName
                color: root.empty ? Colours.engraving : Colours.coolant
                font.pixelSize: root.empty ? Tokens.font.tiny : Tokens.font.small
                font.weight: Font.Bold
                font.letterSpacing: Tokens.font.tracking
            }
            // kept, empty, with no title to show (bar.activeWindow.title)
            Txt {
                visible: Config.bar.activeWindow.title
                width: parent.width
                elide: Text.ElideRight
                text: root.titled ? (root.window?.title ?? "") : ""
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
        }
    }

    // lying along the bar: "| NAME  title" on one line, from the left (in
    // the pocket, as long as it is and centred, the tab)
    Item {
        id: row

        // the line's length: maxLength, three times that with the title
        readonly property real most: root.maxLength * (Config.bar.activeWindow.title ? 3 : 1)
        readonly property real room: Math.min(root.pocket ? root.floorLength - Tokens.s(12) * 2 : root.width - Tokens.s(6) * 2, most)
        // what is on it, at full length
        readonly property real content: rowRule.width + Tokens.s(6) + rowName.implicitWidth + (root.titled ? Tokens.s(10) + rowTitle.implicitWidth : 0)

        visible: root.horizontal
        x: root.pocket ? Math.round((root.width - width) / 2) : Tokens.s(6)
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, root.pocket ? Math.min(room, Math.ceil(content)) : room)
        height: Math.max(Tokens.s(10), rowName.implicitHeight)

        HoverHandler {
            id: rowHover

            enabled: root.horizontal
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen(root.empty || root.clicks || root.pocket ? "" : root.popoutName, root)
        }
        Rectangle {
            id: rowRule

            anchors.verticalCenter: parent.verticalCenter
            width: 2
            height: Math.max(Tokens.s(10), rowName.implicitHeight - Tokens.s(4))
            color: root.empty ? Colours.surface2 : Colours.coolant
        }
        Txt {
            id: rowName

            anchors.left: rowRule.right
            anchors.leftMargin: Tokens.s(6)
            anchors.verticalCenter: parent.verticalCenter
            // the name before the title: it gives up only what the rule
            // and the room leave it
            width: Math.min(implicitWidth, row.width - x)
            elide: Text.ElideRight
            text: root.empty ? "NO LOAD" : root.appName
            color: root.empty ? Colours.engraving : Colours.coolant
            font.pixelSize: root.empty ? Tokens.font.tiny : Tokens.font.small
            font.weight: Font.Bold
            font.letterSpacing: Tokens.font.tracking
        }
        Txt {
            id: rowTitle

            visible: root.titled
            anchors.left: rowName.right
            anchors.leftMargin: Tokens.s(10)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: root.window?.title ?? ""
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
    }

    // Lying along the bar, the line and a margin either side, across the
    // whole bar (or the recess), opens the panel on a click: with clicks,
    // or in the pocket always, there to a mouse or pen only (a finger in
    // the pocket is the drawer's). With no cut, where the instance spans
    // the spacer, only the legend's own length, so the empty bar past it
    // isn't a button.
    Item {
        visible: root.horizontal
        x: Math.max(0, row.x - Tokens.s(6))
        width: Math.max(0, Math.min(root.width - x, row.width + Tokens.s(6) * 2))
        height: root.height

        TapHandler {
            enabled: root.horizontal && !root.empty && (root.pocket || root.clicks)
            acceptedDevices: root.pocket ? PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus : PointerDevice.AllDevices
            cursorShape: Qt.PointingHandCursor
            onTapped: if (root.popouts.current === root.popoutName)
                root.popouts.close(true)
            else
                root.popouts.openPinned(root.popoutName, root.pocket ? row : root)
        }
    }

    // flat, a wide bar's: the whole entry is the legend's
    TapHandler {
        enabled: !root.empty && !root.pocket && !root.horizontal && root.flat
        cursorShape: Qt.PointingHandCursor
        onTapped: if (root.popouts.current === root.popoutName)
            root.popouts.close(true)
        else
            root.popouts.openPinned(root.popoutName, flat)
    }

    // at the entry's head, under the workspaces (the mark in its middle)
    Item {
        id: legend

        anchors.horizontalCenter: parent.horizontalCenter
        y: root.compact ? (parent.height - height) / 2 : Math.min(Tokens.s(12), Math.max(0, (parent.height - height) / 2))
        // with no length at all, not even the mark: it would lie over the
        // plates either side
        visible: !root.pocket && !root.flat && (!root.compact || root.height >= mark.height)
        width: root.compact ? mark.width : Math.max(name.height, Tokens.s(10))
        height: root.compact ? mark.height + Tokens.s(4) : root.textLength + Tokens.s(10)

        Behavior on height {
            Anim {}
        }

        HoverHandler {
            id: legendHover

            enabled: !root.flat && !root.pocket
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen(root.empty || root.clicks ? "" : root.popoutName, legend)
        }
        // standing up the bar with clicks: only the legend opens it
        TapHandler {
            enabled: !root.flat && !root.pocket && root.clicks && !root.empty
            cursorShape: Qt.PointingHandCursor
            onTapped: if (root.popouts.current === root.popoutName)
                root.popouts.close(true)
            else
                root.popouts.openPinned(root.popoutName, legend)
        }

        Txt {
            id: name

            visible: !root.empty && !root.compact
            // a horizontal legend turned a quarter left, reading upwards
            // (a quarter right, reading downwards, on a bar on the right)
            transform: [
                Rotation {
                    angle: root.down ? 90 : -90
                },
                Translate {
                    x: root.down ? name.height : 0
                    y: root.down ? legend.height - name.width : name.width
                }
            ]
            width: root.textLength
            elide: Text.ElideRight
            text: root.appName
            color: Colours.coolant
            font.pixelSize: Tokens.font.small
            font.weight: Font.Bold
            font.letterSpacing: Tokens.font.tracking
        }

        Txt {
            id: idle

            visible: root.empty && root.idleFits
            x: (name.height - height) / 2
            transform: [
                Rotation {
                    angle: root.down ? 90 : -90
                },
                Translate {
                    x: root.down ? idle.height : 0
                    y: root.down ? legend.height - idle.width : idle.width
                }
            ]
            text: "NO LOAD"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }

        // no room for the name: "… ›", across the bar
        Row {
            id: mark

            visible: root.compact
            anchors.centerIn: parent
            spacing: -2

            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: "…"
                color: Colours.coolant
                font.pixelSize: Tokens.font.body
                font.weight: Font.Bold
            }
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: "chevron_right"
                size: 16
                color: Colours.coolant
            }
        }

        // a coolant rule marks where the legend starts, at its foot (its
        // head, reading downwards); wider than the letters are tall, so it
        // can't be read as an I
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: root.down ? 0 : parent.height - height
            visible: !root.compact && (!root.empty || root.idleFits)
            width: Tokens.s(22)
            height: 2
            color: root.empty ? Colours.surface2 : Colours.coolant
        }
    }

    // In the pocket up a side: the flat legend, "| NAME" (and the title
    // under it on a wide bar), stood up across the middle of the channel.
    // `upright` is what it takes on the bar, as long as the line and as
    // wide as its lines are tall; the line itself is turned a quarter
    // about its middle in it, left (reading upwards) or right on a bar on
    // the right.
    Item {
        id: upright

        // as long as the name, but never more than maxLength or the
        // channel's floor leaves (a margin at either end)
        readonly property real most: Math.max(0, Math.min(root.maxLength, root.floorLength - Tokens.s(6) * 2))
        // too short for a stub of the name: the mark, across the bar
        readonly property bool cramped: !root.empty && most < root.minLength
        // "NO LOAD" whole, or only the rule
        readonly property bool idleFits: most >= uprightRule.width + Tokens.s(6) + uprightName.implicitWidth
        // the title's line as well, if the channel is deep enough for both
        readonly property bool titleFits: uprightName.height + uprightTitle.implicitHeight <= root.width - Tokens.s(2)
        // and drawn only inside the cut: across the channel (shallower in
        // a short pocket) and along its floor, not over its slants
        readonly property bool fits: width <= root.width + 0.5 && height <= root.floorLength

        visible: root.pocket && !root.horizontal && fits
        anchors.centerIn: parent
        width: cramped ? pocketMark.width : line.height
        height: cramped ? pocketMark.height + Tokens.s(4) : line.width

        Row {
            id: pocketMark

            visible: upright.cramped
            anchors.centerIn: parent
            spacing: -2

            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: "…"
                color: Colours.coolant
                font.pixelSize: Tokens.font.body
                font.weight: Font.Bold
            }
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: root.down ? "chevron_left" : "chevron_right"
                size: 16
                color: Colours.coolant
            }
        }

        HoverHandler {
            id: uprightHover

            enabled: root.pocket && !root.horizontal
            onHoveredChanged: if (hovered)
                root.popouts.hoverOpen(root.empty || root.clicks ? "" : root.popoutName, upright)
        }
        TapHandler {
            enabled: root.pocket && !root.horizontal && root.clicks && !root.empty
            cursorShape: Qt.PointingHandCursor
            onTapped: if (root.popouts.current === root.popoutName)
                root.popouts.close(true)
            else
                root.popouts.openPinned(root.popoutName, upright)
        }

        Item {
            id: line

            visible: !upright.cramped
            anchors.centerIn: parent
            rotation: root.down ? 90 : -90
            width: Math.min(upright.most, uprightRule.width + Tokens.s(6) + Math.max(root.empty && !upright.idleFits ? 0 : uprightName.implicitWidth, uprightTitle.visible ? uprightTitle.implicitWidth : 0))
            height: uprightText.implicitHeight

            Rectangle {
                id: uprightRule

                anchors.verticalCenter: parent.verticalCenter
                width: 2
                height: Math.max(Tokens.s(10), uprightText.implicitHeight - Tokens.s(4))
                color: root.empty ? Colours.surface2 : Colours.coolant
            }

            Column {
                id: uprightText

                anchors.left: uprightRule.right
                anchors.leftMargin: Tokens.s(6)
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter

                Txt {
                    id: uprightName

                    // (its room kept with the text hidden: the rule stays
                    // as long as a line)
                    opacity: root.empty && !upright.idleFits ? 0 : 1
                    width: parent.width
                    height: Math.max(implicitHeight, nameLine.height)
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    text: root.empty ? "NO LOAD" : root.appName
                    color: root.empty ? Colours.engraving : Colours.coolant
                    font.pixelSize: root.empty ? Tokens.font.tiny : Tokens.font.small
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.tracking
                }
                // on a wide bar, with bar.activeWindow.title
                Txt {
                    id: uprightTitle

                    visible: root.wide && root.titled && upright.titleFits
                    width: parent.width
                    elide: Text.ElideRight
                    text: root.window?.title ?? ""
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }
        }
    }
}
