// modules/files/FilesTerminal.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.dashboard

// The terminal docked under the directories, Dolphin's way: F4 (or
// Ctrl+`, VS Code's key, or Ctrl+T) slides it up, started in the folder of
// the pane last used, and it follows that pane about (a cd typed for
// you) whenever the shell is at its prompt; a program running in it is
// left alone. Drag the bar along its top to size it. The shell only lives
// while the dock is up: closing it, or the shell exiting, hangs it up;
// with keepAlive (the editor's vty) it lives on, down, once it has been up.
Item {
    id: root

    // up or down
    property bool open: false
    // where it starts, and where it follows to
    property string directory: ""
    // the folder goTo() asked for, in its place until that is another
    property string asked: ""
    // the height it is dragged to, kept for the next time it comes up
    property real dockHeight: Tokens.t(260)
    // the most it may take of the room it sits in
    property real maxHeight: Tokens.t(600)
    // the shell kept, not hung up, while the dock is down
    property bool keepAlive: false
    // it has been up (a kept shell starts then, not before)
    property bool started: false
    // the folder changed while a kept shell was down: it follows on the way up
    property bool behind: false
    // up as it was left, not by a hand: not heard
    property bool quiet: false
    // the pointer coming in gives the shell the keys, but not while they are
    // held where they are; and it is lit while it has them
    property bool hovers: false
    property bool held: false
    readonly property bool hasKeys: tray.item?.hasKeys ?? false
    property bool lit: hasKeys

    readonly property real minHeight: Tokens.t(120)
    readonly property real upHeight: Math.max(minHeight, Math.min(dockHeight, maxHeight))

    function grabKeys(): void {
        tray.item?.grabKeys();
    }

    // up, in this folder; false where a program runs in it: it is left alone
    function goTo(dir: string): bool {
        if (open && busy())
            return false;
        asked = dir;
        if (open) {
            tray.item?.cd(dir);
            grabKeys();
        } else
            open = true;
        return true;
    }

    // a program runs in it: its shell is there, and not at its prompt
    function busy(): bool {
        return tray.item?.busy() ?? false;
    }

    // a kept shell ended, and the dock down with it: the next is a new one
    function hangUp(): void {
        hanging = true;
        open = false;
        started = false;
        hanging = false;
    }
    property bool hanging: false

    implicitHeight: open ? upHeight : 0
    clip: true
    visible: height > 0

    Behavior on implicitHeight {
        enabled: !splitter.pressed
        NumberAnimation {
            duration: Tokens.anim.normal
            easing.type: Easing.OutCubic
        }
    }

    onOpenChanged: {
        if (!quiet && !hanging)
            Sounds.move(open ? Sounds.pick("dock-out", "tray-out") : Sounds.pick("dock-in", "tray-in"));
        if (open) {
            started = true;
            // reopened mid-slide: the old tray is reused, its shell may have
            // exited (a new one starts in the folder as it is now)
            if (tray.item && !tray.item.running)
                tray.item.start();
            else if ((behind || asked !== "") && tray.item)
                tray.item.cd(asked || directory);
            behind = false;
            Qt.callLater(root.grabKeys);
        } else
            asked = "";
    }
    Component.onCompleted: if (open)
        started = true
    onDirectoryChanged: {
        asked = "";
        if (open)
            tray.item?.cd(directory);
        else if (started && keepAlive)
            behind = true;
    }

    // the splitter: drag up for more terminal
    Rectangle {
        id: bar

        width: parent.width
        height: Tokens.t(8)
        color: splitter.pressed || splitter.containsMouse ? Colours.alpha(Colours.coolant, 0.3) : "transparent"

        Rectangle {
            anchors.centerIn: parent
            width: Tokens.t(48)
            height: Tokens.t(2)
            color: splitter.pressed ? Colours.coolant : Colours.edgeStrong
        }
        MouseArea {
            id: splitter

            property real fromY
            property real fromH

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.SizeVerCursor
            onPressed: mouse => {
                Sounds.play("tick");
                // (on what holds the dock, not the window, which is not at
                // its scale while it is zoomed)
                fromY = mapToItem(root.parent, mouse.x, mouse.y).y;
                fromH = root.height;
            }
            onPositionChanged: mouse => {
                if (!pressed)
                    return;
                const y = mapToItem(root.parent, mouse.x, mouse.y).y;
                root.dockHeight = Math.max(root.minHeight, Math.min(root.maxHeight, fromH + fromY - y));
            }
        }
    }

    // loaded only while up (or sliding down): no shell behind a closed
    // dock, unless it is kept
    Loader {
        id: tray

        y: bar.height
        width: parent.width
        // the full height even while sliding, so the shell isn't resized
        // on the way
        height: root.upHeight - bar.height
        active: root.open || root.height > 0 || (root.keepAlive && root.started)

        sourceComponent: TerminalTray {
            fill: true
            directory: root.asked || root.directory
            focused: hasKeys
            pointable: root.hovers && !root.held
            lit: root.hovers && root.lit
            onPointed: grabKeys()
            onPressed: grabKeys()
            onEnded: root.open = false
            Component.onCompleted: start()
        }
    }
    // (its screen takes the hover, and says so itself: `pointed`)
    HoverFocus {
        enabled: root.hovers
        when: !root.held
        onEntered: root.grabKeys()
    }
}
