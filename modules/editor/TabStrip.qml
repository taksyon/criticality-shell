// modules/editor/TabStrip.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The editor's open files, as tabs along the top of the text: the one
// shown is lit, an orange dot marks unsaved edits and a struck name a file
// gone from the disk. A click shows one, a middle click or its × closes it
// (asking first when it is unsaved). Two files of one name show their
// folder too. More tabs than fit scroll sideways. A tab of editor.engine's
// (nvim, Vim or a command in a terminal: TermBuffer) has a terminal glyph.
Item {
    id: strip

    // the CodeBuffers (and TermBuffers), in order, and the one shown
    property var buffers: []
    property int current: -1
    // the tab shown in the split's other pane (EditorPane.twin), -1 for none
    property int second: -1

    signal picked(int index)
    signal closing(int index)

    implicitHeight: Math.max(Tokens.t(32), probe.implicitHeight + Tokens.t(14))

    // what a tab is called: the name, with its folder when another open
    // file has the same name
    function label(b: var): string {
        const n = b.name || "untitled";
        if (buffers.filter(x => x.name === b.name).length < 2)
            return n;
        const dir = b.path.slice(0, b.path.lastIndexOf("/"));
        return dir.slice(dir.lastIndexOf("/") + 1) + "/" + n;
    }
    function show(i: int): void {
        const tab = tabs.itemAt(i);
        if (!tab)
            return;
        if (tab.x < flick.contentX)
            flick.contentX = tab.x;
        else if (tab.x + tab.width > flick.contentX + flick.width)
            flick.contentX = tab.x + tab.width - flick.width;
    }
    onCurrentChanged: Qt.callLater(() => strip.show(strip.current))

    Txt {
        id: probe

        visible: false
        text: "Ag"
        font.pixelSize: Tokens.font.small
    }
    // the line under the tabs (none with no tabs: a bare rule under the
    // header says nothing)
    Rectangle {
        visible: strip.buffers.length > 0
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Colours.edge
    }

    Flickable {
        id: flick

        anchors.fill: parent
        contentWidth: row.width
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Coast {
            target: flick
        }

        Row {
            id: row

            height: flick.height
            spacing: Tokens.t(3)

            Repeater {
                id: tabs

                model: strip.buffers

                delegate: Item {
                    id: tab

                    required property var modelData
                    required property int index
                    readonly property bool lit: index === strip.current
                    readonly property bool gone: modelData.doc.missing

                    width: Math.min(Tokens.t(280), glyph.width + name.implicitWidth + mark.width + shut.width + Tokens.t(40))
                    height: row.height

                    CutBox {
                        anchors.fill: parent
                        anchors.bottomMargin: tab.lit ? 0 : 1
                        tl: Tokens.t(6)
                        tr: 0
                        br: 0
                        bl: 0
                        color: tab.lit ? Colours.display : hit.containsMouse ? Colours.surface1 : Colours.surface0
                        borderColor: tab.lit ? Colours.alpha(Colours.coolant, 0.7) : Colours.edge
                    }
                    Rectangle {
                        visible: tab.lit
                        x: Tokens.t(6)
                        width: parent.width - x
                        height: Tokens.t(2)
                        color: Colours.coolant
                    }
                    // in the other pane: a cold rule along its foot
                    Rectangle {
                        visible: tab.index === strip.second
                        x: Tokens.t(6)
                        y: parent.height - height - 1
                        width: parent.width - x - Tokens.t(6)
                        height: Tokens.t(2)
                        color: Colours.alpha(Colours.coolant, 0.4)
                    }
                    Icon {
                        id: glyph

                        x: Tokens.t(10)
                        anchors.verticalCenter: parent.verticalCenter
                        text: tab.modelData.external ? "terminal" : tab.modelData.doc.readOnly ? "lock" : Files.glyph(tab.modelData.name.includes(".") ? tab.modelData.name.split(".").pop().toLowerCase() : "", false, false)
                        size: Tokens.ti(14)
                        color: tab.lit ? Colours.coolant : Colours.label
                    }
                    Txt {
                        id: name

                        anchors.left: glyph.right
                        anchors.leftMargin: Tokens.t(6)
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, tab.width - glyph.width - mark.width - shut.width - Tokens.t(40))
                        text: strip.label(tab.modelData)
                        elide: Text.ElideMiddle
                        font.pixelSize: Tokens.font.small
                        font.strikeout: tab.gone
                        color: tab.gone ? Colours.label : tab.lit ? Colours.bright : Colours.text
                    }
                    // unsaved
                    Rectangle {
                        id: mark

                        anchors.left: name.right
                        anchors.leftMargin: Tokens.t(6)
                        anchors.verticalCenter: parent.verticalCenter
                        width: tab.modelData.dirty || tab.modelData.doc.recovered ? Tokens.t(8) : 0
                        height: width
                        radius: width / 2
                        color: tab.modelData.doc.recovered ? Colours.hazard : Colours.peach
                    }
                    MouseArea {
                        id: hit

                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        onClicked: mouse => {
                            Sounds.play(mouse.button === Qt.MiddleButton ? "dismiss" : "tab");
                            if (mouse.button === Qt.MiddleButton)
                                strip.closing(tab.index);
                            else
                                strip.picked(tab.index);
                        }
                    }
                    Icon {
                        id: shut

                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.t(6)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "close"
                        size: Tokens.ti(13)
                        color: shutHit.containsMouse ? Colours.accent : tab.lit || hit.containsMouse ? Colours.label : "transparent"

                        MouseArea {
                            id: shutHit

                            anchors.fill: parent
                            anchors.margins: -Tokens.t(4)
                            hoverEnabled: true
                            onClicked: {
                                Sounds.play("dismiss");
                                strip.closing(tab.index);
                            }
                        }
                    }
                }
            }
        }
    }
}
