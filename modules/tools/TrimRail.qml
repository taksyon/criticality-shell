// modules/tools/TrimRail.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components

// The clips of TRIM VIDEO's edit (TrimDeck.qml), end to end in the order
// they come out, each as wide as the time it takes there. A click goes to
// one; dragged along the rail it takes its place among the others. The one
// the deck works on is lit.
Item {
    id: root

    property var edit: null
    property TrimFrames frames: null
    // the clip the deck is on, by its id
    property int clipId: 0
    property bool live: true
    // the clip in the hand and where it would go, -1 with none
    property int dragged: -1
    property int target: -1
    readonly property var clips: edit?.clips ?? []
    // how long each comes out
    readonly property var lengths: clips.map(c => edit.keptOf(c) / c.speed)
    readonly property real whole: lengths.reduce((a, b) => a + b, 0)
    readonly property real gap: Tokens.s(4)
    readonly property real least: Tokens.t(108)
    // the clips' places on the rail, as they are or would be: indexes
    readonly property var order: {
        const o = clips.map((c, i) => i);
        if (dragged >= 0 && target >= 0 && dragged < o.length)
            o.splice(target, 0, o.splice(dragged, 1)[0]);
        return o;
    }

    signal picked(int id)

    function widthOf(i: int): real {
        const room = width - gap * (clips.length - 1);
        // (each has room for its name, whatever it lasts; the rail scrolls
        // where that is more than there is)
        const free = Math.max(0, room - least * clips.length);
        return least + (whole > 0 ? free * lengths[i] / whole : 0);
    }
    function placeOf(i: int): real {
        let x = 0;
        for (const k of order) {
            if (k === i)
                break;
            x += widthOf(k) + gap;
        }
        return x;
    }
    // the place among the others a clip dragged to `x` (its middle) takes
    function aim(x: real): int {
        let at = 0, n = 0;
        for (let i = 0; i < clips.length; i++) {
            if (i === dragged)
                continue;
            if (x > at + widthOf(i) / 2)
                n++;
            at += widthOf(i) + gap;
        }
        return n;
    }
    function reveal(id: int): void {
        const i = clips.findIndex(c => c.id === id);
        if (i < 0 || dragged >= 0)
            return;
        const x = placeOf(i), w = widthOf(i);
        if (x < view.contentX)
            view.contentX = x;
        else if (x + w > view.contentX + view.width)
            view.contentX = Math.max(0, x + w - view.width);
    }
    onClipIdChanged: Qt.callLater(reveal, clipId)

    implicitHeight: Tokens.t(44)

    Flickable {
        id: view

        Coast {
            target: view
        }

        anchors.fill: parent
        clip: true
        interactive: false
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: root.clips.reduce((n, c, i) => n + root.widthOf(i) + (i ? root.gap : 0), 0)
        contentHeight: height

        Repeater {
            model: ScriptModel {
                values: root.clips.map(c => c.id)
            }

            CutBox {
                id: block

                required property int modelData
                readonly property int place: root.clips.findIndex(c => c.id === modelData)
                readonly property var clip: root.clips[place] ?? null
                readonly property bool lit: root.clipId === modelData
                readonly property bool held: root.dragged >= 0 && root.dragged === place
                readonly property string name: VideoTrim.nameOf(clip?.path ?? "")

                objectName: "trimClip"
                z: held ? 1 : 0
                x: held ? Math.max(0, Math.min(view.contentWidth - width, hand.startX + hand.moved)) : root.placeOf(place)
                width: clip ? root.widthOf(place) : 0
                height: root.height
                tl: Tokens.s(6)
                br: Tokens.s(6)
                color: held ? Colours.surface1 : lit ? Colours.lampFill(Colours.uranium) : Colours.crust
                borderColor: lit || held ? Colours.uranium : hand.containsMouse ? Colours.edgeStrong : Colours.edge

                Behavior on x {
                    enabled: block.visible && !block.held && root.clips.length > 1

                    Anim {
                        duration: Tokens.anim.fast
                    }
                }

                Image {
                    id: still

                    x: Tokens.s(6)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.t(40)
                    height: parent.height - Tokens.s(8)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                    source: block.clip && root.frames ? root.frames.shot(block.clip.path, block.clip.inAt) : ""
                }
                Column {
                    x: still.x + still.width + Tokens.s(8)
                    width: parent.width - x - Tokens.s(8)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1

                    Txt {
                        width: parent.width
                        elide: Text.ElideMiddle
                        color: block.lit ? Colours.bright : Colours.text
                        font.pixelSize: Tokens.font.tiny
                        text: (block.place + 1) + " " + block.name
                    }
                    Txt {
                        width: parent.width
                        elide: Text.ElideRight
                        color: Colours.label
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.tiny
                        text: Instruments.clock(root.lengths[block.place] ?? 0) + (block.clip && block.clip.speed !== 1 ? " ×" + block.clip.speed : "")
                    }
                }

                MouseArea {
                    id: hand

                    property real startX: 0
                    property real pressX: 0
                    property real moved: 0

                    anchors.fill: parent
                    enabled: root.live
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: mouse => {
                        Sounds.play("tick");
                        pressX = mapToItem(view.contentItem, mouse.x, 0).x;
                        startX = block.x;
                        moved = 0;
                    }
                    onPositionChanged: mouse => {
                        if (!pressed)
                            return;
                        const by = mapToItem(view.contentItem, mouse.x, 0).x - pressX;
                        if (root.dragged < 0) {
                            if (Math.abs(by) < Tokens.s(5) || root.clips.length < 2)
                                return;
                            root.dragged = block.place;
                            root.target = block.place;
                        }
                        moved = by;
                        const to = root.aim(block.x + block.width / 2);
                        if (to !== root.target) {
                            root.target = to;
                            Sounds.move(Sounds.pick("clip-shift", "slide"));
                        }
                    }
                    onReleased: {
                        if (root.dragged < 0) {
                            root.picked(block.modelData);
                            return;
                        }
                        const from = root.dragged, to = root.target;
                        root.edit.move(from, to);
                        root.dragged = -1;
                        root.target = -1;
                    }
                    onCanceled: {
                        root.dragged = -1;
                        root.target = -1;
                    }
                }
            }
        }
    }
}
