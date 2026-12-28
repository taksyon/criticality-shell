// modules/sharepicker/SharePlate.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import qs.config
import qs.services
import qs.components

// REMOTE VIEWING: what a program that asked to share the screen may see
// (services/SharePicker), a screen, a window, a workspace or a region
// drawn with the pointer, each with a still picture of itself. A click (or
// the arrows) picks, Enter, a second click or SHARE shares it. Nothing is
// picked as it comes up, so a key meant for the program under it shares
// nothing. Tab and 1 to 4 go through the kinds, T is the restore token,
// Escape, CANCEL or a click elsewhere refuses.
PanelWindow {
    id: root

    property string kind: "screen"
    readonly property var kinds: [
        {
            key: "screen",
            name: "SCREEN",
            icon: "desktop_windows",
            list: SharePicker.screens
        },
        {
            key: "window",
            name: "WINDOW",
            icon: "web_asset",
            list: SharePicker.windows
        },
        {
            key: "workspace",
            name: "WORKSPACE",
            icon: "dashboard",
            list: SharePicker.workspaces
        },
        {
            key: "region",
            name: "REGION",
            icon: "crop_free",
            list: null
        }
    ].filter(k => k.key !== "workspace" || k.list.length > 0)
    readonly property var entries: kinds.find(k => k.key === kind)?.list ?? []
    readonly property var chosen: SharePicker.picked === "" ? null : SharePicker.region?.pick === SharePicker.picked ? SharePicker.region : [...SharePicker.screens, ...SharePicker.windows, ...SharePicker.workspaces].find(e => e.pick === SharePicker.picked)
    // The plate shows once the screens' pictures are taken (or it is
    // plain none will come): shown before, it would be in them.
    property int taken: 0
    property bool late: false
    readonly property bool ready: late || SharePicker.screens.length > 0 && taken >= SharePicker.screens.length
    // (heard as it is seen: somebody wants to look in)
    onReadyChanged: if (ready)
        Sounds.play("advisory")

    function turn(to: string): void {
        if (kind === to)
            return;
        kind = to;
        // (what is not on show is not picked)
        SharePicker.picked = to === "region" && SharePicker.region ? SharePicker.region.pick : "";
        Sounds.play("tab");
    }
    function pick(entry: var): void {
        if (SharePicker.picked === entry.pick)
            return;
        SharePicker.picked = entry.pick;
        Sounds.play("tick");
    }
    function step(by: int): void {
        if (entries.length === 0)
            return;
        const at = entries.findIndex(e => e.pick === SharePicker.picked);
        const to = at < 0 ? 0 : Math.max(0, Math.min(entries.length - 1, at + by));
        pick(entries[to]);
        (kind === "screen" ? screens : others).positionViewAtIndex(to, GridView.Contain);
    }
    function share(): void {
        if (SharePicker.picked === "")
            return;
        Sounds.play("lever-on");
        SharePicker.share();
    }
    function refuse(): void {
        Sounds.play("dismiss");
        SharePicker.cancel();
    }

    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "criticality-share-picker"
    // (while a region is drawn the pointer and the keys are slurp's)
    WlrLayershell.keyboardFocus: SharePicker.drawing ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive
    mask: SharePicker.drawing ? nowhere : null

    Region {
        id: nowhere
    }
    Timer {
        running: true
        interval: 400
        onTriggered: root.late = true
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.ready
        onClicked: root.refuse()
    }

    Item {
        id: card

        objectName: "sharePlate"
        anchors.centerIn: parent
        width: desk.width + Tokens.s(18) * 2
        height: desk.height + Tokens.s(18) * 2
        opacity: root.ready && !SharePicker.drawing ? 1 : 0

        Component.onCompleted: SharePicker.card = card
        Component.onDestruction: if (SharePicker.card === card)
            SharePicker.card = null

        MouseArea {
            anchors.fill: parent
        }
        CutBox {
            anchors.fill: parent
            tl: Tokens.s(22)
            br: Tokens.s(22)
            color: Colours.frame
            borderColor: Colours.hazard
        }
        CornerTicks {
            atTop: true
        }

        FocusScope {
            id: desk

            readonly property real gap: Tokens.s(12)

            x: Tokens.s(18)
            y: Tokens.s(18)
            width: Math.min(root.width - Tokens.s(80), Tokens.s(820))
            height: foot.y + foot.height
            focus: true

            Component.onCompleted: forceActiveFocus()
            Keys.onPressed: event => {
                const n = event.key - Qt.Key_1;
                const at = root.kinds.findIndex(k => k.key === root.kind);
                const turned = by => root.turn(root.kinds[(at + by + root.kinds.length) % root.kinds.length].key);
                if (!root.ready)
                    return;
                if (event.key === Qt.Key_Escape)
                    root.refuse();
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                    root.share();
                else if (event.key === Qt.Key_Tab)
                    turned(1);
                else if (event.key === Qt.Key_Backtab)
                    turned(-1);
                else if (n >= 0 && n < root.kinds.length)
                    root.turn(root.kinds[n].key);
                else if (event.key === Qt.Key_T)
                    SharePicker.token = !SharePicker.token;
                else if (root.kind === "region" && event.key === Qt.Key_Space)
                    SharePicker.draw();
                else if (event.key === Qt.Key_Right)
                    root.step(1);
                else if (event.key === Qt.Key_Left)
                    root.step(-1);
                else if (event.key === Qt.Key_Down)
                    root.step(body.columns);
                else if (event.key === Qt.Key_Up)
                    root.step(-body.columns);
                else
                    return;
                event.accepted = true;
            }

            PowerOn {
                target: desk
                running: root.ready
            }

            // REMOTE VIEWING ................ A PROGRAM ASKS TO SEE THE SCREEN
            Item {
                id: head

                width: parent.width
                height: Math.max(Tokens.s(20), title.implicitHeight)

                Rectangle {
                    width: Tokens.s(3)
                    height: parent.height
                    color: Colours.hazard
                }
                Txt {
                    id: title

                    x: Tokens.s(12)
                    anchors.verticalCenter: parent.verticalCenter
                    text: "REMOTE VIEWING"
                    color: Colours.bright
                    font.pixelSize: Tokens.font.body
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, parent.width - title.x - title.width - Tokens.s(16))
                    elide: Text.ElideRight
                    text: "A PROGRAM ASKS TO SEE THE SCREEN"
                    label: true
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                }
            }

            // the kinds
            Row {
                id: tabs

                y: head.height + desk.gap
                spacing: Tokens.s(8)

                Repeater {
                    model: root.kinds.map(k => k.key)

                    Key {
                        required property string modelData
                        readonly property var kind: root.kinds.find(k => k.key === modelData)

                        objectName: "shareKind-" + modelData
                        icon: kind?.icon ?? ""
                        text: (kind?.name ?? "") + (kind?.list ? " " + kind.list.length : "")
                        iconSize: 16
                        fontSize: Tokens.font.tiny
                        latch: true
                        lit: root.kind === modelData
                        onClicked: root.turn(modelData)
                    }
                }
            }

            // what there is of it: one height whatever the kind
            Item {
                id: body

                readonly property int columns: Math.max(1, Math.floor(width / Tokens.s(248)))
                readonly property real cell: Math.floor(width / columns)
                readonly property real tileHeight: Math.round((cell - Tokens.s(24)) * 0.6) + Tokens.s(28) + 2 * Tokens.font.small + Tokens.font.tiny

                y: tabs.y + tabs.height + desk.gap
                width: parent.width
                height: Math.min(tileHeight * 2, Math.max(Tokens.s(160), root.height - Tokens.s(330)))

                // (the screens' stay as they are while another kind is on
                // show: made again, their pictures would have the plate in
                // them)
                Tiles {
                    id: screens

                    objectName: "shareScreens"
                    model: SharePicker.screens
                    opacity: root.kind === "screen" ? 1 : 0
                    enabled: root.kind === "screen"
                }
                Tiles {
                    id: others

                    objectName: "shareOthers"
                    model: root.kind === "screen" || root.kind === "region" ? [] : root.entries
                    visible: root.kind !== "screen" && root.kind !== "region"
                }
                Txt {
                    anchors.centerIn: parent
                    visible: root.kind !== "region" && root.entries.length === 0
                    text: root.kind === "window" ? "NO WINDOW TO SHARE" : "NO SCREEN TO SHARE"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.small
                }

                Column {
                    anchors.centerIn: parent
                    width: parent.width - Tokens.s(40)
                    visible: root.kind === "region"
                    spacing: Tokens.s(14)

                    Icon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "crop_free"
                        size: 48
                        color: SharePicker.region ? Colours.hazard : Colours.engraving
                    }
                    Txt {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: SharePicker.region?.title ?? "Draw a box on the screen: only what is in it is shared"
                        color: SharePicker.region ? Colours.bright : Colours.label
                        font.pixelSize: Tokens.font.small
                    }
                    Key {
                        objectName: "shareDraw"
                        anchors.horizontalCenter: parent.horizontalCenter
                        icon: "draw"
                        iconSize: 16
                        text: SharePicker.region ? "DRAW ANOTHER" : "DRAW A REGION"
                        fontSize: Tokens.font.tiny
                        onClicked: SharePicker.draw()
                    }
                }
            }

            Divider {
                id: rule

                y: body.y + body.height + desk.gap
                width: parent.width
            }

            // the tick box, what is picked, and the keys
            Item {
                id: foot

                y: rule.y + desk.gap
                width: parent.width
                height: Math.max(says.implicitHeight, keys.height)

                Column {
                    id: says

                    anchors.verticalCenter: parent.verticalCenter
                    width: keys.x - Tokens.s(16)
                    spacing: Tokens.s(6)

                    Txt {
                        objectName: "shareChosen"
                        width: parent.width
                        elide: Text.ElideRight
                        text: root.chosen ? "SHARES  " + root.chosen.title : "NOTHING PICKED"
                        color: root.chosen ? Colours.hazard : Colours.engraving
                        font.pixelSize: Tokens.font.small
                    }
                    Item {
                        objectName: "shareToken"
                        width: parent.width
                        height: Math.max(box.height, tokenTxt.implicitHeight)

                        Rectangle {
                            id: box

                            anchors.verticalCenter: parent.verticalCenter
                            width: Tokens.s(16)
                            height: width
                            color: Colours.crust
                            border.width: 1
                            border.color: SharePicker.token ? Colours.coolant : tick.containsMouse ? Colours.label : Colours.edgeStrong

                            Icon {
                                anchors.centerIn: parent
                                visible: SharePicker.token
                                text: "check"
                                size: 13
                                color: Colours.coolant
                            }
                        }
                        Txt {
                            id: tokenTxt

                            anchors.left: box.right
                            anchors.leftMargin: Tokens.s(8)
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            text: "Allow a restore token (it need not ask again)"
                            color: SharePicker.token ? Colours.text : Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                        MouseArea {
                            id: tick

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                SharePicker.token = !SharePicker.token;
                                Sounds.play("tick");
                            }
                        }
                    }
                }
                Row {
                    id: keys

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.s(8)

                    Key {
                        objectName: "shareCancel"
                        text: "CANCEL"
                        fontSize: Tokens.font.tiny
                        onClicked: root.refuse()
                    }
                    Key {
                        objectName: "shareGo"
                        icon: "cast"
                        iconSize: 16
                        text: "SHARE"
                        fontSize: Tokens.font.tiny
                        enabled: SharePicker.picked !== ""
                        lit: enabled
                        onClicked: root.share()
                    }
                }
            }
        }
    }

    component Tiles: GridView {
        id: view

        Coast {
            target: view
        }

        anchors.fill: parent
        clip: true
        cellWidth: body.cell
        cellHeight: body.tileHeight
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: false
        delegate: Tile {}
    }

    component Tile: Item {
        id: tile

        required property var modelData
        required property int index
        readonly property bool current: modelData.pick === SharePicker.picked

        objectName: "shareTile-" + modelData.pick
        width: body.cell
        height: body.tileHeight

        CutBox {
            anchors.fill: parent
            anchors.margins: Tokens.s(4)
            tl: Tokens.s(8)
            br: Tokens.s(8)
            color: tile.current ? Colours.alpha(Colours.hazard, 0.12) : over.containsMouse ? Colours.alpha(Colours.edge, 0.35) : "transparent"
            borderColor: tile.current ? Colours.hazard : over.containsMouse ? Colours.edgeStrong : Colours.edge
        }
        Rectangle {
            id: picture

            x: Tokens.s(12)
            y: Tokens.s(12)
            width: parent.width - Tokens.s(24)
            height: Math.round(width * 0.6)
            color: Colours.crust

            // a still: one frame, taken as the tile is made
            ScreencopyView {
                id: shot

                anchors.centerIn: parent
                captureSource: tile.modelData.source
                live: false
                paintCursor: false
                constraintSize: Qt.size(picture.width, picture.height)
                onHasContentChanged: if (hasContent && tile.modelData.pick.startsWith("screen:"))
                    root.taken++
            }
            // no picture (yet, or none to be had)
            IconImage {
                anchors.centerIn: parent
                visible: !shot.hasContent && tile.modelData.icon !== ""
                implicitSize: Tokens.s(48)
                source: tile.modelData.icon
                asynchronous: false
            }
            Icon {
                anchors.centerIn: parent
                visible: !shot.hasContent && tile.modelData.icon === ""
                text: root.kinds.find(k => k.key === root.kind)?.icon ?? ""
                size: 40
                color: Colours.engraving
            }
        }
        Column {
            x: picture.x
            y: picture.y + picture.height + Tokens.s(6)
            width: picture.width
            spacing: 1

            Txt {
                width: parent.width
                text: tile.modelData.title
                elide: Text.ElideRight
                color: tile.current ? Colours.bright : Colours.text
                font.pixelSize: Tokens.font.small
            }
            Txt {
                width: parent.width
                text: tile.modelData.detail
                elide: Text.ElideRight
                label: true
                color: tile.current ? Colours.hazard : Colours.label
                font.pixelSize: Tokens.font.tiny
            }
        }
        MouseArea {
            id: over

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.pick(tile.modelData)
            onDoubleClicked: root.share()
        }
    }
}
