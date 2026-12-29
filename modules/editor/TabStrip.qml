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
// folder too. A tab of editor.engine's (nvim, Vim or a command in a
// terminal: TermBuffer) has a terminal glyph, a picture's an image.
//
// The tabs are all one width: narrower the more there are, down to a least,
// past which they scroll sideways. A tab closed with the pointer on the
// strip leaves the width and the place of the rest as they are until the
// pointer goes, so the × of the next tab comes under the pointer and
// several are closed by clicking on the spot. (With the last tab closed the
// next is the one before it, so the row moves right by a tab.)
Item {
    id: strip

    // the CodeBuffers (and TermBuffers and PictureBuffers), in order, and the one shown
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
    // (by where the tab will be: the row lays its tabs out with the next
    // frame, and until then a new one is at its start)
    function show(i: int): void {
        // (held, the tabs stay where the pointer has them)
        if (i < 0 || i >= buffers.length || held > 0)
            return;
        const x = i * (each + gap);
        if (x < flick.contentX)
            flick.contentX = x;
        else if (x + each > flick.contentX + flick.width)
            flick.contentX = x + each - flick.width;
    }
    onCurrentChanged: Qt.callLater(() => strip.show(strip.current))

    // ---- the tabs' width -------------------------------------------------
    readonly property real gap: Tokens.t(3)
    readonly property real most: Tokens.t(210)
    readonly property real least: Tokens.t(144)
    readonly property real share: buffers.length > 0 ? Math.floor((width + gap) / buffers.length - gap) : most
    readonly property real natural: Math.max(least, Math.min(most, share))
    // held while tabs are closed with the pointer here: the width, how far
    // the row has moved right for last tabs closed, and where its right end
    // was (0, 0 and 0 when not)
    property real held: 0
    property real lead: 0
    property real reach: 0
    // 1 while held, to 0 as it is let go
    property real grip: 0
    readonly property real each: held > 0 ? natural + (held - natural) * grip : natural
    readonly property bool pointed: over.hovered
    // the tabs as they last were, to tell which went
    property var were: []

    function letGo(): void {
        if (held > 0 && !easing.running)
            easing.restart();
    }
    function forget(): void {
        easing.stop();
        held = lead = reach = grip = 0;
        flick.returnToBounds();
        Qt.callLater(() => strip.show(strip.current));
    }
    onPointedChanged: if (!pointed)
        letGo()
    // (a narrower window keeps the tab shown in sight)
    onWidthChanged: {
        if (held > 0)
            forget();
        else
            Qt.callLater(() => strip.show(strip.current));
    }
    onBuffersChanged: {
        const was = were;
        were = buffers;
        const fewer = was.length - buffers.length;
        if (fewer <= 0 || buffers.length === 0 || !pointed) {
            if (held > 0 && (fewer !== 0 || buffers.length === 0))
                forget();
            return;
        }
        // (each by the count before this: `natural` has the new one)
        const wide = held > 0 ? natural + (held - natural) * grip : Math.max(least, Math.min(most, Math.floor((width + gap) / was.length - gap)));
        easing.stop();
        if (held === 0)
            reach = was.length * (wide + gap) - gap;
        held = wide;
        grip = 1;
        if (fewer === 1 && !buffers.includes(was[was.length - 1]))
            lead += wide + gap;
    }

    HoverHandler {
        id: over
    }
    Anim {
        id: easing

        target: strip
        property: "grip"
        to: 0
        duration: Tokens.anim.fast
        onFinished: strip.forget()
    }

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
        contentWidth: Math.max(row.x + row.width, strip.reach * strip.grip)
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Coast {
            target: flick
        }

        Row {
            id: row

            objectName: "tabRow"
            x: strip.lead * strip.grip
            height: flick.height
            spacing: strip.gap

            Repeater {
                id: tabs

                model: strip.buffers

                delegate: Item {
                    id: tab

                    required property var modelData
                    required property int index
                    readonly property bool lit: index === strip.current
                    readonly property bool gone: modelData.doc.missing

                    objectName: "editorTab-" + index
                    width: strip.each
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
                        text: tab.modelData.external ? tab.modelData.glyph ?? "terminal" : tab.modelData.doc.readOnly ? "lock" : Files.glyph(tab.modelData.name.includes(".") ? tab.modelData.name.split(".").pop().toLowerCase() : "", false, false)
                        size: Tokens.ti(14)
                        color: tab.lit ? Colours.coolant : Colours.label
                    }
                    Txt {
                        id: name

                        anchors.left: glyph.right
                        anchors.leftMargin: Tokens.t(6)
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, tab.width - glyph.width - mark.width - shut.width - Tokens.t(mark.width > 0 ? 32 : 26))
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

                        objectName: "editorTabShut"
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
