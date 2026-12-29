// modules/hardware/PortDesk.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// A desktop's port map: the back and the front of its case side by side
// where there is room, else one at a time behind a tab each, which says how
// many of its ports are in use; the top and the sides only where there is
// something on them. Any part of it can be looked at alone. The drawing is
// PortFace's, for the map and for the calibration alike.
Item {
    id: root

    property string view: Ports.map.view
    property var modules: []
    property var ports: []
    property bool labels: true
    property bool numbers: false
    property string chosen: ""
    property string part: ""
    property string edits: ""
    property string arm: ""
    property var adds: null
    signal portClicked(var port)
    signal partPicked(string id)
    signal portMoved(int key, real fx, real fy)
    signal partMoved(string id, real fx, real fy)
    signal partSized(string id, real w, real h)

    property string face: "back"
    property string zoom: ""
    property string hot: ""

    readonly property bool wide: width >= Tokens.t(labels ? 2 * 430 : 2 * 220)
    readonly property bool paired: wide && zoom === "" && (face === "back" || face === "front")
    readonly property var zoomed: modules.find(m => m.id === zoom) ?? null
    readonly property var faces: zoomed ? [zoomed.face] : paired ? ["back", "front"] : [face]
    // side by side, the one without a port leaves its labels' room to the
    // other: the names of what is plugged in are long
    readonly property real backs: {
        if (!paired || !labels)
            return 0.5;
        const back = ports.some(p => p.side === "back"), front = ports.some(p => p.side === "front");
        return back === front ? 0.5 : back ? 0.7 : 0.3;
    }
    readonly property var used: Ports.faces.filter(f => f.v === "back" || f.v === "front" || ports.some(p => p.side === f.v) || modules.some(m => m.face === f.v))
    function words(face: string, name: string): string {
        const live = ports.filter(p => p.side === face && p.connected).length;
        return live > 0 ? `${name}  ·  ${live} in use` : name;
    }
    // (one tab alone is no choice)
    readonly property var tabs: {
        const first = wide ? [
            {
                v: "back",
                l: "Back and front"
            }
        ] : used.slice(0, 2).map(f => ({
                    v: f.v,
                    l: words(f.v, f.l)
                }));
        const all = first.concat(used.slice(2).map(f => ({
                    v: f.v,
                    l: words(f.v, f.l)
                })));
        return all.length > 1 ? all : [];
    }
    readonly property real leastHeight: bar.height + Tokens.t(8) + Math.max(0, ...Array.from({
        length: sheets.count
    }, (_, i) => sheets.itemAt(i)?.leastHeight ?? 0))

    // (a part taken away, or a face that has nothing more on it)
    onZoomedChanged: if (zoom !== "" && !zoomed)
        zoom = ""
    onUsedChanged: if (!used.some(f => f.v === face))
        face = "back"

    Item {
        id: bar

        width: parent.width
        height: Math.max(tabRow.height, look.height)

        PortTabs {
            id: tabRow

            width: parent.width - look.width - Tokens.t(12)
            tabs: root.tabs
            value: root.zoomed ? "" : root.wide && root.face === "front" ? "back" : root.face
            onPicked: v => {
                root.zoom = "";
                root.face = v;
            }
        }
        Txt {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.edits === "" && !root.ports.some(p => p.side !== "") && root.tabs.length === 0
            text: "No port has a place yet"
            color: Colours.hazard
            font.pixelSize: Tokens.font.small
            font.weight: Font.Bold
        }
        SetCombo {
            id: look

            objectName: "lookAt"
            anchors.right: parent.right
            width: Tokens.t(190)
            options: [
                {
                    v: "",
                    l: "The whole case"
                }
            ].concat(root.modules.filter(m => !m.absent && m.kind !== "supply").map(m => ({
                        v: m.id,
                        l: m.name
                    })))
            value: root.zoom
            onPicked: v => {
                root.zoom = v;
                if (root.zoomed)
                    root.face = root.zoomed.face;
            }
        }
    }
    Repeater {
        id: sheets

        model: root.faces.length

        PortFace {
            id: sheet

            required property int index

            objectName: "portFace"
            readonly property real share: root.faces.length === 1 ? 1 : index === 0 ? root.backs : 1 - root.backs

            x: index * (root.width - width)
            y: bar.height + Tokens.t(8)
            width: (root.width - (root.faces.length - 1) * Tokens.t(14)) * share
            height: root.height - y
            view: root.view
            face: root.faces[index] ?? "back"
            modules: root.modules
            ports: root.ports
            labels: root.labels
            numbers: root.numbers
            counts: root.tabs.length === 0 && root.edits === ""
            zoom: root.zoomed ? root.zoom : ""
            chosen: root.chosen
            part: root.part
            edits: root.edits
            arm: root.arm
            adds: root.adds
            onHotChanged: root.hot = hot
            onPortClicked: p => root.portClicked(p)
            onPartPicked: id => root.partPicked(id)
            onPortMoved: (key, fx, fy) => root.portMoved(key, fx, fy)
            onPartMoved: (id, fx, fy) => root.partMoved(id, fx, fy)
            onPartSized: (id, w, h) => root.partSized(id, w, h)
        }
    }
}
