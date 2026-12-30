// modules/settings/OutlineTree.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// shell.json as a tree view: a branch to each object in it, a leaf to each
// key with its value, the ones off their default in amber. Click a branch
// (or Right / Left on it) to open or shut it; click a leaf (or Enter) to go
// to its control.
Item {
    id: root

    required property var store
    required property var schema
    signal chosen(string key)

    // the branches that are open, by path
    property var open: ({})

    // the keys: whether the tree has them, and given to it (the window's
    // HoverFocus does, as the pointer comes in)
    readonly property bool hasKeys: list.activeFocus
    function takeKeys(): void {
        list.forceActiveFocus();
    }

    function toggle(path: string, to: var): void {
        const next = Object.assign({}, open);
        const now = to ?? !next[path];
        if (now)
            next[path] = true;
        else
            delete next[path];
        open = next;
    }
    // open the branches down to a key, and pick it
    function reveal(key: string): void {
        const next = Object.assign({}, open);
        const parts = key.split(".");
        for (let i = 1; i < parts.length; i++)
            next[parts.slice(0, i).join(".")] = true;
        open = next;
        Qt.callLater(() => {
            const i = root.nodes.findIndex(n => n.path === key);
            if (i >= 0)
                list.currentIndex = i;
        });
    }

    // the tree, flattened to the rows on show
    readonly property var nodes: {
        store.rev;
        const tree = {};
        for (const fd of schema.fields) {
            const parts = fd.k.split(".");
            let o = tree;
            for (const part of parts.slice(0, -1)) {
                if (o[part] === undefined)
                    o[part] = {};
                o = o[part];
            }
            o[parts[parts.length - 1]] = fd;
        }
        const out = [];
        const walk = (o, path, depth) => {
            for (const name of Object.keys(o)) {
                const here = path ? path + "." + name : name;
                const leaf = o[name].k !== undefined;
                if (leaf) {
                    out.push({
                        path: here,
                        name: name,
                        depth: depth,
                        leaf: true,
                        text: JSON.stringify(store.value(here)),
                        changed: !store.isDefault(here)
                    });
                    continue;
                }
                const below = schema.fields.filter(fd => fd.k.startsWith(here + "."));
                out.push({
                    path: here,
                    name: name,
                    depth: depth,
                    leaf: false,
                    text: String(below.length),
                    changed: below.some(fd => !store.isDefault(fd.k))
                });
                if (open[here])
                    walk(o[name], here, depth + 1);
            }
        };
        walk(tree, "", 0);
        return out;
    }

    Rectangle {
        anchors.fill: parent
        color: Colours.display
        border.width: 1
        border.color: list.activeFocus ? Colours.coolant : Colours.displayEdge
    }

    ListView {
        id: list

        anchors.fill: parent
        anchors.margins: 1
        model: root.nodes
        clip: true
        activeFocusOnTab: true
        keyNavigationEnabled: true
        boundsBehavior: Flickable.StopAtBounds
        highlightMoveDuration: 0
        reuseItems: true
        highlight: Rectangle {
            color: list.activeFocus ? Colours.mix(Colours.display, Colours.displayCoolant, 0.32) : Colours.displayGrid

            Rectangle {
                width: 2
                height: parent.height
                color: Colours.displayCoolant
            }
        }

        Keys.onRightPressed: {
            const n = root.nodes[currentIndex];
            if (n && !n.leaf)
                root.toggle(n.path, true);
        }
        Keys.onLeftPressed: {
            const n = root.nodes[currentIndex];
            if (!n)
                return;
            if (!n.leaf && root.open[n.path]) {
                root.toggle(n.path, false);
            } else if (n.depth > 0) {
                // up to the branch it hangs from
                const up = n.path.slice(0, n.path.lastIndexOf("."));
                currentIndex = root.nodes.findIndex(x => x.path === up);
            }
        }
        Keys.onReturnPressed: {
            const n = root.nodes[currentIndex];
            if (n?.leaf)
                root.chosen(n.path);
            else if (n)
                root.toggle(n.path);
        }

        T.ScrollBar.vertical: SetScrollBar {}

        delegate: Item {
            id: node

            required property var modelData
            required property int index

            width: list.width
            height: Tokens.t(22)

            MouseArea {
                anchors.fill: parent
                onClicked: {
                    Sounds.play("tick");
                    list.forceActiveFocus();
                    list.currentIndex = node.index;
                    if (node.modelData.leaf)
                        root.chosen(node.modelData.path);
                    else
                        root.toggle(node.modelData.path);
                }
            }
            // the lines a tree is drawn with
            Repeater {
                model: node.modelData.depth

                Rectangle {
                    required property int index

                    x: Tokens.t(13) + index * Tokens.t(14)
                    width: 1
                    height: node.height
                    color: Colours.displayGrid
                }
            }
            Icon {
                id: twist

                x: Tokens.t(5) + node.modelData.depth * Tokens.t(14)
                anchors.verticalCenter: parent.verticalCenter
                visible: !node.modelData.leaf
                text: root.open[node.modelData.path] ? "expand_more" : "chevron_right"
                size: Tokens.ti(15)
                color: Colours.displayLabel
            }
            Txt {
                id: name

                x: Tokens.t(22) + node.modelData.depth * Tokens.t(14)
                height: parent.height
                text: node.modelData.name
                color: node.modelData.changed ? Colours.displayHazard : node.modelData.leaf ? Colours.displayText : Colours.displayLabel
                font.pixelSize: Tokens.font.tiny
                font.weight: node.modelData.leaf ? Font.Medium : Font.Bold
            }
            Txt {
                anchors.left: name.right
                anchors.leftMargin: Tokens.t(8)
                anchors.right: parent.right
                anchors.rightMargin: Tokens.t(12)
                height: parent.height
                text: node.modelData.text
                color: Colours.displayLabel
                opacity: node.modelData.leaf ? 1 : 0.6
                font.pixelSize: Tokens.font.tiny
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideRight
            }
        }

        Coast {
            target: list
        }
    }

    FocusEdge {
        objectName: "treeEdge"
        on: root.hasKeys
        tone: Colours.displayCoolant
    }
}
