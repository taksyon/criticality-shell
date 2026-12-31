// modules/pick/PickPanes.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.services

// What the pick mode draws (services/PickMode.qml), made while it is on:
// a see-through window over each screen with the outlines and the card in
// it, so the frame window under it is not drawn again as the pointer goes
// from thing to thing. The pointer passes through it everywhere but on the
// card. A thing in a window that does not cover its screen (an app's) is
// outlined inside that window, whose place on the screen is not known here,
// and its card stands at the screen's edge.
Scope {
    id: root

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: pane

            required property ShellScreen modelData
            readonly property bool focusedHere: Hypr.focusedMonitor === Hypr.monitorFor(modelData) || !Hypr.available

            // a place on this screen, of a thing in a window that covers it
            function here(s: var): bool {
                return !!s && s.fills && s.screen === modelData.name;
            }
            // the card is on the screen of what is held, by it where its
            // place is known
            readonly property bool carded: !!PickMode.heldSpot && (PickMode.heldSpot.screen === modelData.name || (PickMode.heldSpot.screen === "" && focusedHere))

            screen: modelData
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            anchors {
                left: true
                right: true
                top: true
                bottom: true
            }
            mask: Region {
                item: cardBox
            }

            WlrLayershell.namespace: "criticality-pick"
            WlrLayershell.layer: WlrLayer.Overlay
            // Escape and the card's keys, on the focused screen: every
            // other key is held back meanwhile (tools.pickKeys)
            WlrLayershell.keyboardFocus: Config.tools.pickKeys && focusedHere ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            Component.onCompleted: PickMode.panes = [...PickMode.panes, pane]
            Component.onDestruction: PickMode.panes = PickMode.panes.filter(p => p !== pane)

            Item {
                id: body

                anchors.fill: parent
                focus: true
                // (the namer leaves this window's pointer and keys alone)
                Component.onCompleted: PickMode.eye?.spare(body)
                Window.onWindowChanged: PickMode.eye?.spare(body)

                Keys.onPressed: event => {
                    event.accepted = true;
                    if (event.key === Qt.Key_Escape)
                        PickMode.on = false;
                    else if (event.key === Qt.Key_C)
                        PickMode.copy();
                    else if (event.key === Qt.Key_W)
                        PickMode.order();
                    else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backspace)
                        PickMode.stepOut(0);
                    else if (event.key === Qt.Key_Down)
                        PickMode.stepIn();
                    else
                        event.accepted = false;
                }

                PickMark {
                    visible: pane.here(PickMode.underSpot) && PickMode.marked !== PickMode.held
                    around: visible ? PickMode.underSpot.rect : Qt.rect(0, 0, 0, 0)
                }
                PickMark {
                    locked: true
                    visible: pane.here(PickMode.heldSpot)
                    around: visible ? PickMode.heldSpot.rect : Qt.rect(0, 0, 0, 0)
                }

                // (empty while no card is up: the window's mask goes by
                // its box, shown or not)
                Item {
                    id: cardBox

                    objectName: "pickCard"
                    readonly property real gap: Tokens.s(12)
                    readonly property bool beside: pane.here(PickMode.heldSpot)
                    // the thing held, and the plate it is part of, which
                    // the card stands clear of where it can
                    readonly property rect by: beside ? PickMode.heldSpot.rect : Qt.rect(0, 0, 0, 0)
                    readonly property rect room: beside ? PickMode.heldRoom : Qt.rect(0, 0, 0, 0)
                    // at the screen's edge: the other one, once its header
                    // is pressed
                    property bool flipped: false
                    // where it goes: at the right of the plate or at its
                    // left, level with the thing; else under the plate or
                    // over it; else on the plate, beside the thing
                    readonly property point place: {
                        const roomX = body.width - width - gap;
                        const roomY = body.height - height - gap;
                        if (!beside)
                            return Qt.point(flipped ? gap : roomX, Math.round(roomY / 2));
                        const level = clamp(by.y, gap, roomY);
                        const along = clamp(by.x, gap, roomX);
                        for (const r of [room, by]) {
                            if (r.x + r.width + gap <= roomX)
                                return Qt.point(r.x + r.width + gap, level);
                            if (r.x - gap - width >= gap)
                                return Qt.point(r.x - gap - width, level);
                            if (r.y + r.height + gap <= roomY)
                                return Qt.point(along, r.y + r.height + gap);
                            if (r.y - gap - height >= gap)
                                return Qt.point(along, r.y - gap - height);
                        }
                        // (a thing as big as the screen: in its corner)
                        return Qt.point(gap, roomY);
                    }

                    function clamp(v: real, lo: real, hi: real): real {
                        return Math.max(lo, Math.min(hi, v));
                    }

                    visible: pane.carded
                    width: pane.carded ? card.implicitWidth : 0
                    height: pane.carded ? card.implicitHeight : 0
                    x: Math.round(place.x)
                    y: Math.round(place.y)

                    Loader {
                        id: card

                        active: pane.carded
                        sourceComponent: PickCard {
                            onFlip: cardBox.flipped = !cardBox.flipped
                        }
                    }
                }
            }
        }
    }

    // the same two outlines for a thing in a window of its own, drawn in
    // that window over all it holds
    PickMark {
        readonly property var at: PickMode.underSpot
        readonly property bool wanted: !!at && !at.fills && !!at.top && PickMode.marked !== PickMode.held

        parent: wanted ? at.top : null
        visible: wanted
        z: 1000000
        around: wanted ? at.rect : Qt.rect(0, 0, 0, 0)
    }
    PickMark {
        readonly property var at: PickMode.heldSpot
        readonly property bool wanted: !!at && !at.fills && !!at.top

        locked: true
        parent: wanted ? at.top : null
        visible: wanted
        z: 1000000
        around: wanted ? at.rect : Qt.rect(0, 0, 0, 0)
    }
}
