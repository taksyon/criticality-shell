// modules/dashboard/TerminalTray.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config
import qs.services
import qs.components

// The terminal tray's face: a shell behind glass (the plugin's Terminal: a
// pty, libvterm's screen, drawn as a grid), under a strip that names it.
// The dashboard ejects the tray from under its plate and keeps this loaded
// once it has been out, so the session is still there the next time.
//
// Ctrl+Shift+C copies the selection and Ctrl+Shift+V pastes; a selection
// made with the mouse is the primary one (middle click, Shift+Insert).
// Shift+PageUp/PageDown and the wheel run through the scrollback.
//
// The file manager docks one too (modules/files/FilesTerminal): fill sizes
// the screen from the room it is given instead of terminal.columns/rows,
// and directory is where the shell starts. The update panel runs a rebuild
// in one (program and arguments), which the popout drawer keeps while the
// panel is away. The screen is in the panel font when that is monospaced,
// else in the system's monospace (`face`).
Item {
    id: root

    // the room under the dashboard: the rows give way to it
    property real maxHeight: 10000
    // the keyboard is the terminal's
    property bool focused: false
    // the screen from the width and height given, not the config's grid
    property bool fill: false
    // where the shell starts ("": home)
    property string directory: ""
    // what the strip calls it
    property string name: "Terminal"
    // what runs in it: the configured shell, or a command (the update
    // panel's rebuild: "/bin/sh" and ["-c", script])
    property string program: Config.terminal.shell
    property list<string> arguments: []

    readonly property real roomRows: ((fill ? height : maxHeight) - strip.height - Tokens.s(8) - glass.padY * 2) / term.cellSize.height
    readonly property int columns: fill ? Math.max(20, Math.floor((width - glass.padX * 2) / term.cellSize.width)) : Math.max(20, Math.min(300, Config.terminal.columns))
    readonly property int rows: fill ? Math.max(2, Math.floor(roomRows)) : Math.max(4, Math.min(Config.terminal.rows, Math.floor(roomRows)))
    readonly property alias running: term.running
    // The screen's face: the panel font (appearance.font) when its letters
    // are all one width, else the system's monospace (Tokens.font.fixed). A
    // grid of cells needs one, and the panel font may be a sans (an "i"
    // then takes the room of a "W" and the words come apart).
    readonly property bool panelFaceFixed: Tokens.font.monoFixed
    readonly property string face: Tokens.font.fixed
    // the keyboard is with the screen
    readonly property bool hasKeys: term.activeFocus
    // the pointer is on the screen, which takes the hover (a HoverHandler
    // round the tray is not told; the popout drawer's is not, for one)
    readonly property alias screenHovered: screenHover.hovered

    // a button went down on the screen
    signal pressed
    // the pointer came onto it, and may take the keys there (HoverFocus)
    signal pointed
    property bool pointable: false
    // the edge of its glass lit, as FocusEdge does a part with square corners
    property bool lit: false
    // the shell ended (exit, Ctrl+D), with its exit status
    signal ended(int status)

    function start(): void {
        term.start();
    }

    function stop(): void {
        term.stop();
    }

    function grabKeys(): void {
        term.forceActiveFocus();
    }

    // a program runs in it: the shell is not at its prompt
    function busy(): bool {
        return term.running && !term.idle();
    }

    // the shell to dir, if it is at its prompt; false if it is busy
    function cd(dir: string): bool {
        if (!term.running || !term.idle())
            return false;
        // a leading space keeps it out of most shells' history; Ctrl+E Ctrl+U
        // clears whatever was half typed first
        term.send("\x05\x15 cd -- '" + dir.replace(/'/g, "'\\''") + "'\r");
        return true;
    }

    implicitWidth: glass.width
    implicitHeight: strip.height + Tokens.s(8) + glass.height

    Item {
        id: strip

        width: parent.width
        height: Math.max(Tokens.s(18), legend.implicitHeight)

        Icon {
            id: mark

            anchors.verticalCenter: parent.verticalCenter
            text: "terminal"
            size: 16
            color: root.focused ? Colours.coolant : Colours.label
        }
        Txt {
            id: legend

            anchors.left: mark.right
            anchors.leftMargin: Tokens.s(8)
            anchors.verticalCenter: parent.verticalCenter
            text: root.name
            label: true
            color: Colours.text
        }
        Txt {
            anchors.left: legend.right
            anchors.leftMargin: Tokens.s(14)
            anchors.right: readout.left
            anchors.rightMargin: Tokens.s(14)
            anchors.verticalCenter: parent.verticalCenter
            text: term.title
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
            elide: Text.ElideMiddle
        }
        Txt {
            id: readout

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: term.scrolled > 0 ? "▲ " + term.scrolled + " BACK" : term.columns + " × " + term.rows
            color: term.scrolled > 0 ? Colours.hazard : Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
    }

    Display {
        id: glass

        y: strip.height + Tokens.s(8)
        padX: Tokens.s(8)
        padY: Tokens.s(6)
        width: term.width + padX * 2
        height: term.height + padY * 2

        Terminal {
            id: term

            objectName: "trayTerm"
            width: Math.ceil(cellSize.width * root.columns)
            height: cellSize.height * root.rows
            textureSize: Zoom.texture(term)
            font.family: root.face
            font.pixelSize: Math.max(6, Math.round(Config.terminal.fontSize * Tokens.font.scale))
            program: root.program
            arguments: root.arguments
            workingDirectory: root.directory
            scrollback: Config.terminal.scrollback
            foreground: Colours.displayText
            cursorColor: Colours.displayCoolant
            selectionColor: Colours.alpha(Colours.displayCoolant, 0.35)
            palette: [Colours.displayGrid, Colours.displayAccent, Colours.displayUranium, Colours.displayHazard, Colours.displayBlue, Colours.displayIon, Colours.displayCoolant, Colours.displayLabel, Qt.lighter(Colours.displayGrid, 2.2), Qt.lighter(Colours.displayAccent, 1.25), Qt.lighter(Colours.displayUranium, 1.25), Qt.lighter(Colours.displayHazard, 1.25), Qt.lighter(Colours.displayBlue, 1.25), Qt.lighter(Colours.displayIon, 1.25), Colours.displaySky, Colours.displayText]

            HoverFocus {
                id: screenHover

                when: root.pointable
                onEntered: root.pointed()
            }

            onPressed: root.pressed()
            onBell: Sounds.play("bell")
            onExited: status => root.ended(status)
            onSelected: text => Quickshell.execDetached(["wl-copy", "--primary", "--", text])
            onCopyRequested: {
                const text = selectedText();
                if (text)
                    Quickshell.execDetached(["wl-copy", "--", text]);
            }
            onPasteRequested: primary => {
                if (clip.running)
                    return;
                clip.command = primary ? ["wl-paste", "--no-newline", "--primary"] : ["wl-paste", "--no-newline"];
                clip.running = true;
            }
        }
    }

    Item {
        anchors.fill: glass
        opacity: root.lit ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            enabled: root.visible
            NumberAnimation {
                duration: Tokens.anim.fast
            }
        }

        CutBox {
            anchors.fill: parent
            tl: glass.cut
            br: glass.cut
            color: "transparent"
            borderColor: Colours.displayCoolant
        }
        CutBox {
            anchors.fill: parent
            anchors.margins: 1
            tl: glass.cut
            br: glass.cut
            color: "transparent"
            borderColor: Colours.alpha(Colours.displayCoolant, 0.18)
            borderWidth: Tokens.t(3)
        }
    }

    Process {
        id: clip

        stdout: StdioCollector {
            onStreamFinished: term.paste(text)
        }
    }
}
