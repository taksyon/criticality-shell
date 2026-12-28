// modules/editor/CompletionList.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// The language server's completions for the word at the cursor, on a
// plate under it (over it, near the bottom of the view): what kind each
// is, its name and a dim detail. Up and Down pick, Enter or Tab puts it in,
// Escape puts the list away; it narrows as the word is typed. Several
// definitions of one name are listed on another of it (EditorPane.places).
Item {
    id: list

    objectName: "completionList"
    // [{label, detail, kind, ...}] as CodeAssist gives them, narrowed
    property var items: []
    property int index: 0
    // how a label too long for its row is cut
    property int labelElide: Text.ElideRight
    // how much of the row the label may have
    property real labelShare: 1
    readonly property int rows: Math.min(10, items.length)
    readonly property real rowHeight: Math.max(Tokens.t(24), probe.implicitHeight + Tokens.t(6))

    signal chosen(int index)

    function move(by: int): void {
        if (items.length === 0)
            return;
        index = Math.max(0, Math.min(items.length - 1, index + by));
        view.positionViewAtIndex(index, ListView.Contain);
    }
    // a Material Symbols glyph for an LSP CompletionItemKind
    function glyph(kind: int): string {
        switch (kind) {
        case 2:
        case 3:
        case 4:
            return "functions";
        case 5:
        case 10:
            return "label";
        case 6:
            return "data_object";
        case 7:
        case 22:
            return "category";
        case 8:
            return "interests";
        case 9:
            return "inventory_2";
        case 11:
            return "straighten";
        case 12:
        case 21:
            return "pin";
        case 13:
        case 20:
            return "format_list_numbered";
        case 14:
            return "key";
        case 15:
            return "content_paste";
        case 16:
            return "palette";
        case 17:
            return "draft";
        case 18:
            return "link";
        case 19:
            return "folder";
        case 23:
            return "bolt";
        case 24:
            return "calculate";
        case 25:
            return "code";
        default:
            return "notes";
        }
    }

    implicitWidth: Tokens.t(460)
    implicitHeight: rows * rowHeight + 2
    onItemsChanged: {
        index = 0;
        view.positionViewAtBeginning();
    }

    Txt {
        id: probe

        visible: false
        text: "Ag"
        font.family: Procedures.face
        font.pixelSize: Tokens.font.small
    }
    CutBox {
        anchors.fill: parent
        tr: Tokens.t(6)
        bl: Tokens.t(6)
        color: Colours.plateRaised
        borderColor: Colours.coolant
    }

    ListView {
        id: view

        x: 1
        y: 1
        width: parent.width - 2
        height: parent.height - 2
        clip: true
        model: list.items
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: list.index
        T.ScrollBar.vertical: T.ScrollBar {
            visible: size < 1
            width: Tokens.t(5)
            contentItem: Rectangle {
                implicitWidth: Tokens.t(5)
                color: Colours.edgeStrong
            }
        }

        Coast {
            target: view
        }

        delegate: Item {
            id: row

            required property var modelData
            required property int index
            readonly property bool lit: index === list.index

            width: ListView.view.width
            height: list.rowHeight

            Rectangle {
                anchors.fill: parent
                color: row.lit ? Colours.alpha(Colours.coolant, 0.22) : rowHit.containsMouse ? Colours.surface1 : "transparent"
            }
            Icon {
                id: kind

                x: Tokens.t(8)
                anchors.verticalCenter: parent.verticalCenter
                text: list.glyph(row.modelData.kind ?? 0)
                size: Tokens.ti(14)
                color: row.lit ? Colours.coolant : Colours.label
            }
            Txt {
                id: name

                objectName: "completionLabel"
                anchors.left: kind.right
                anchors.leftMargin: Tokens.t(8)
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, row.width * list.labelShare - x, row.width - x - Tokens.t(60))
                text: row.modelData.label
                elide: list.labelElide
                font.family: Procedures.face
                font.pixelSize: Tokens.font.small
                color: row.lit ? Colours.bright : Colours.text
            }
            Txt {
                anchors.left: name.right
                anchors.leftMargin: Tokens.t(10)
                anchors.right: parent.right
                anchors.rightMargin: Tokens.t(10)
                anchors.verticalCenter: parent.verticalCenter
                text: (row.modelData.detail ?? "").split("\n")[0]
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignRight
                font.family: Procedures.face
                font.pixelSize: Tokens.font.tiny
                color: Colours.label
            }
            MouseArea {
                id: rowHit

                anchors.fill: parent
                hoverEnabled: true
                onClicked: {
                    Sounds.play("tick");
                    list.chosen(row.index);
                }
            }
        }
    }
}
