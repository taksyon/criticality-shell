pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Criticality
import qs.config
import qs.services
import qs.components

// The darkroom: a shot just taken, held up on a plate before anything is
// done with it. Nothing is on disk yet (unless screenshot.autoSave is on);
// the shot sits in the runtime directory, in memory, until it's saved here
// or the preview closes.
//   C copy   S save   E edit (screenshot.editor)   Enter copy and close
//   Esc, or a click outside: close
Scope {
    id: root

    required property var shutter

    property bool showing: false
    // the file on show: the scratch copy, or the saved file with autoSave
    property string path: ""
    // where it was saved, once it has been
    property string savedPath: ""
    property bool saveFailed: false
    property bool copied: false
    // handed to the editor, which may still be reading it
    property bool handedOff: false
    property var screen: null

    readonly property bool saved: savedPath !== ""
    readonly property bool canEdit: Config.screenshot.editor.length > 0

    function open(file: string, kept: bool, screen: var): void {
        close();
        path = file;
        savedPath = kept ? file : "";
        saveFailed = copied = handedOff = false;
        root.screen = screen ?? Quickshell.screens[0] ?? null;
        showing = true;
    }

    function close(): void {
        if (!showing)
            return;
        showing = false;
        if (path !== savedPath && !handedOff)
            files.discard(path);
        path = savedPath = "";
    }

    function copy(): void {
        shutter.copy(path, false);
        Sounds.play("copy");
        copied = true;
        copiedLamp.restart();
    }

    function save(): void {
        if (saved)
            return;
        const kept = files.keep(path, Config.screenshot.directory);
        saveFailed = kept === "";
        if (kept !== "")
            savedPath = kept;
    }

    function edit(): void {
        if (!canEdit)
            return;
        handedOff = true;
        const file = savedPath || path;
        const cmd = Config.screenshot.editor.slice();
        if (cmd.some(a => a.includes("{dir}")))
            files.ensureDirectory(Config.screenshot.directory);
        const dir = files.directory(Config.screenshot.directory);
        const args = cmd.map(a => a.replace(/\{file\}/g, file).replace(/\{dir\}/g, dir));
        if (!cmd.some(a => a.includes("{file}")))
            args.push(file);
        Quickshell.execDetached(args);
        close();
    }

    function tilde(p: string): string {
        const home = Quickshell.env("HOME");
        return home && p.startsWith(home + "/") ? "~" + p.slice(home.length) : p;
    }

    // file handling only (keep, discard); this one never grabs
    Snapshot {
        id: files
    }

    Timer {
        id: copiedLamp

        interval: 1400
        onTriggered: root.copied = false
    }

    LazyLoader {
        active: root.showing

        PanelWindow {
            id: win

            screen: root.screen
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            anchors {
                left: true
                right: true
                top: true
                bottom: true
            }

            WlrLayershell.namespace: "criticality-preview"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            readonly property real dpr: screen?.devicePixelRatio || 1

            // the room round it dims; a click there puts it away
            Rectangle {
                anchors.fill: parent
                color: Colours.alpha(Colours.shadow, 0.55)
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: root.close()
            }

            Item {
                id: plate

                readonly property real pad: 20
                // the shot at its own size on this screen, but no more
                // than most of it
                readonly property real natW: shot.sourceSize.width / win.dpr
                readonly property real natH: shot.sourceSize.height / win.dpr
                readonly property real fit: natW > 0 && natH > 0 ? Math.min(1, win.width * 0.66 / natW, win.height * 0.6 / natH) : 1
                readonly property real shotW: Math.max(160, Math.round(natW * fit))
                readonly property real shotH: Math.max(90, Math.round(natH * fit))

                anchors.centerIn: parent
                width: Math.max(shotW, keyRow.implicitWidth, 460) + pad * 2
                height: header.height + shotH + keyRow.height + hints.height + pad * 2 + 40
                focus: true

                Keys.onPressed: event => {
                    const k = event.key;
                    if (k === Qt.Key_Escape)
                        root.close();
                    else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                        root.copy();
                        root.close();
                    } else if (k === Qt.Key_C)
                        root.copy();
                    else if (k === Qt.Key_S)
                        root.save();
                    else if (k === Qt.Key_E)
                        root.edit();
                    else
                        return;
                    event.accepted = true;
                }

                // clicks on the plate stay on it
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                }

                // outlined like a window (Hyprland's active border is the
                // accent at 90%), but finer: one device pixel
                CutBox {
                    anchors.fill: parent
                    tl: 12
                    br: 12
                    color: Colours.alpha(Colours.plate, 0.97)
                    borderColor: Colours.alpha(Colours.accent, 0.9)
                    borderWidth: 1 / win.dpr
                }

                // ---- header: what it is, how big, and where it is ------
                Item {
                    id: header

                    x: plate.pad
                    y: plate.pad - 4
                    width: parent.width - plate.pad * 2
                    height: 40

                    Rectangle {
                        width: 3
                        height: 18
                        y: 2
                        color: Colours.accent
                    }
                    Txt {
                        id: title

                        x: 14
                        text: "EXPOSURE"
                        label: true
                        color: Colours.bright
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Txt {
                        anchors.right: parent.right
                        anchors.baseline: title.baseline
                        text: shot.sourceSize.width + " × " + shot.sourceSize.height + " PX"
                        color: Colours.text
                        font.pixelSize: Tokens.font.small
                    }
                    Txt {
                        x: 14
                        y: title.height + 4
                        width: parent.width - 14
                        elide: Text.ElideMiddle
                        text: root.saveFailed ? "COULDN'T SAVE TO " + root.tilde(files.directory(Config.screenshot.directory)) : root.saved ? "SAVED  " + root.tilde(root.savedPath) : "NOT SAVED · HELD IN MEMORY"
                        label: !root.saved || root.saveFailed
                        color: root.saveFailed ? Colours.error : root.saved ? Colours.coolant : Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                // ---- the shot ----------------------------------------
                Item {
                    id: frame

                    anchors.horizontalCenter: parent.horizontalCenter
                    y: header.y + header.height + 12
                    width: plate.shotW
                    height: plate.shotH

                    Image {
                        id: shot

                        anchors.fill: parent
                        source: root.path ? "file://" + root.path : ""
                        cache: false
                        smooth: true
                        mipmap: true
                        fillMode: Image.PreserveAspectFit
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -1
                        color: "transparent"
                        border.width: 1
                        border.color: Colours.edge
                    }
                    Repeater {
                        model: 4

                        Item {
                            id: corner

                            required property int index
                            readonly property bool atRight: index % 2 === 1
                            readonly property bool atBottom: index >= 2

                            x: atRight ? frame.width - 12 + 3 : -3
                            y: atBottom ? frame.height - 12 + 3 : -3
                            width: 12
                            height: 12

                            Rectangle {
                                y: corner.atBottom ? parent.height - height : 0
                                width: parent.width
                                height: 2
                                color: Colours.accent
                            }
                            Rectangle {
                                x: corner.atRight ? parent.width - width : 0
                                width: 2
                                height: parent.height
                                color: Colours.accent
                            }
                        }
                    }
                }

                // ---- the keys ----------------------------------------
                Row {
                    id: keyRow

                    anchors.horizontalCenter: parent.horizontalCenter
                    y: frame.y + frame.height + 18
                    height: 40
                    spacing: 10

                    Key {
                        width: 108
                        text: root.copied ? "COPIED" : "COPY"
                        led: true
                        lit: root.copied
                        lamp: Colours.coolant
                        onClicked: root.copy()
                    }
                    Key {
                        width: 108
                        text: root.saved ? "SAVED" : "SAVE"
                        led: true
                        lit: root.saved
                        lamp: Colours.coolant
                        enabled: !root.saved
                        onClicked: root.save()
                    }
                    Key {
                        visible: root.canEdit
                        width: 108
                        text: "EDIT"
                        led: true
                        onClicked: root.edit()
                    }
                    Key {
                        width: 108
                        text: "CLOSE"
                        led: true
                        onClicked: root.close()
                    }
                }

                Txt {
                    id: hints

                    anchors.horizontalCenter: parent.horizontalCenter
                    y: keyRow.y + keyRow.height + 12
                    text: "C COPY · S SAVE" + (root.canEdit ? " · E EDIT" : "") + " · ↵ COPY AND CLOSE · ESC CLOSE"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }

                // it arrives the way the bar's drawers do
                GlitchHit {
                    id: arrive

                    tone: Colours.accent
                }

                Component.onCompleted: arrive.hit()
            }
        }
    }
}
