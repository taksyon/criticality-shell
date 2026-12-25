// modules/files/OpenWith.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// OPEN WITH (Shift+Enter, o with vim keys): the shell's own PDF reader (for
// a PDF), its own editor (when it is on) and, for a Markdown file, its
// reader (Document control), the applications that say they open this
// kind of file, the
// default first, then every other application. The kind comes from FileOps.describe (off the GUI
// thread) and the applications for it from `gio mime <type>`, which reads
// the same mimeapps.list everything else on the desktop does.
// Type to narrow, Up/Down (j/k when the field is empty), Enter opens;
// ALWAYS makes the lit one the default for the kind (`gio mime <type>
// <app>`). Escape closes.
Item {
    id: root

    property string path: ""
    property string mime: ""
    property string defaultId: ""
    property var ids: []
    property int ticket: 0
    property int at: 0
    readonly property bool open: path !== ""

    signal closed

    visible: open

    function show(p: string): void {
        path = p;
        mime = "";
        ids = [];
        defaultId = "";
        at = 0;
        filter.text = "";
        ticket = Files.ops.describe(p);
        filter.forceActiveFocus();
    }
    function close(): void {
        if (!open)
            return;
        path = "";
        closed();
    }
    Connections {
        target: Files.ops

        function onDescribed(ticket: int, facts: var): void {
            if (ticket !== root.ticket)
                return;
            root.ticket = 0;
            root.mime = facts.mime ?? "";
            if (root.mime !== "") {
                ask.command = ["gio", "mime", root.mime];
                ask.running = true;
            }
        }
    }
    // "Default application for “text/plain”: org.x.desktop", then lists of
    // registered and recommended ones, one desktop id a line
    Process {
        id: ask

        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                let def = "";
                for (const line of text.split("\n")) {
                    const d = line.match(/^Default application.*:\s*(\S+\.desktop)\s*$/);
                    if (d)
                        def = d[1];
                    const m = line.match(/^\s+(\S+\.desktop)\s*$/);
                    if (m && !out.includes(m[1]))
                        out.push(m[1]);
                }
                if (def !== "" && out.includes(def))
                    out.splice(out.indexOf(def), 1);
                if (def !== "")
                    out.unshift(def);
                root.defaultId = def;
                root.ids = out;
            }
        }
    }

    // [{ entry, fits }]: the ones for this kind, then the rest
    readonly property var rows: {
        const all = [...DesktopEntries.applications.values].filter(e => !e.noDisplay);
        const byId = {};
        for (const e of all)
            byId[e.id + ".desktop"] = e;
        const q = filter.text.toLowerCase();
        const out = [];
        const used = {};
        // the shell's own PDF reader first for a PDF (FileOps.describe may not
        // have said the kind yet: the name will do until it has)
        const pdf = "Records room (the shell's PDF reader)";
        if ((mime === "application/pdf" || /\.pdf$/i.test(path)) && (q === "" || pdf.toLowerCase().includes(q)))
            out.push({
                entry: {
                    id: "",
                    name: pdf,
                    pdf: true
                },
                fits: true,
                editor: true
            });
        // the shell's own editor, when it is on
        const mine = "Procedures (the shell's editor)";
        if (Config.editor.enabled && (q === "" || mine.toLowerCase().includes(q)))
            out.push({
                entry: {
                    id: "",
                    name: mine
                },
                fits: true,
                editor: true
            });
        // the shell's own Markdown reader, for a Markdown file
        const reader = "Document control (the shell's Markdown reader)";
        if (/\.(md|markdown)$/i.test(path) && (q === "" || reader.toLowerCase().includes(q)))
            out.push({
                entry: {
                    id: "",
                    name: reader,
                    reader: true
                },
                fits: true,
                // (the shell's own: no default to make of it)
                editor: true
            });
        for (const id of ids) {
            const e = byId[id];
            if (e && !used[e.id] && (q === "" || e.name.toLowerCase().includes(q))) {
                used[e.id] = true;
                out.push({
                    entry: e,
                    fits: true
                });
            }
        }
        const rest = all.filter(e => !used[e.id] && (q === "" || e.name.toLowerCase().includes(q))).sort((a, b) => a.name.localeCompare(b.name));
        for (const e of rest)
            out.push({
                entry: e,
                fits: false
            });
        return out;
    }
    onRowsChanged: at = Math.max(0, Math.min(at, rows.length - 1))

    function launch(e: var, always: bool): void {
        if (!e)
            return;
        Sounds.play("key-down", 0.7);
        if (e.id === "" && e.pdf) {
            PdfReader.show(path);
            close();
            return;
        }
        if (e.reader) {
            Reader.show(path);
            close();
            return;
        }
        if (e.id === "") {
            Procedures.show("");
            Procedures.open(path, -1, 0);
            close();
            return;
        }
        if (always && mime !== "")
            Quickshell.execDetached(["gio", "mime", mime, e.id + ".desktop"]);
        // the entry's command is its Exec line without the %f, %U codes
        let cmd = [...e.command, path];
        if (e.runInTerminal)
            cmd = [...Config.launcher.terminal, ...cmd];
        Quickshell.execDetached({
            command: cmd,
            workingDirectory: Files.dirOf(path)
        });
        close();
    }
    function move(by: int): void {
        at = Math.max(0, Math.min(rows.length - 1, at + by));
        list.positionViewAtIndex(at, ListView.Contain);
    }

    Rectangle {
        anchors.fill: parent
        color: Colours.alpha(Colours.crust, 0.6)

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onClicked: {
                Sounds.play("dismiss");
                root.close();
            }
            onWheel: wheel => wheel.accepted = true
        }
    }
    CutBox {
        anchors.centerIn: parent
        width: Math.min(parent.width - Tokens.t(24), Tokens.t(520))
        height: Math.min(parent.height - Tokens.t(24), Tokens.t(520))
        tl: Tokens.t(8)
        br: Tokens.t(8)
        color: Colours.base
        borderColor: Colours.coolant

        MouseArea {
            anchors.fill: parent
        }
        Txt {
            id: head

            x: Tokens.t(16)
            y: Tokens.t(14)
            width: parent.width - Tokens.t(32)
            text: "OPEN " + Files.base(root.path).toUpperCase() + " WITH"
            label: true
            color: Colours.coolant
            font.pixelSize: Tokens.font.small
            elide: Text.ElideMiddle
        }
        Txt {
            id: kind

            x: Tokens.t(16)
            y: head.y + head.height + Tokens.t(4)
            text: root.mime === "" ? "finding out what it is…" : root.mime
            font.pixelSize: Tokens.font.tiny
            color: Colours.label
        }
        SetField {
            id: filter

            x: Tokens.t(16)
            y: kind.y + kind.height + Tokens.t(10)
            width: parent.width - Tokens.t(32)
            scratch: true
            hint: "An application"
            Keys.onPressed: event => {
                const k = event.key;
                if (k === Qt.Key_Down || (text === "" && k === Qt.Key_J))
                    root.move(1);
                else if (k === Qt.Key_Up || (text === "" && k === Qt.Key_K))
                    root.move(-1);
                else if (k === Qt.Key_Return || k === Qt.Key_Enter)
                    root.launch(root.rows[root.at]?.entry, (event.modifiers & Qt.ControlModifier) !== 0 && !root.rows[root.at]?.editor);
                else if (k === Qt.Key_Escape)
                    root.close();
                else if (k === Qt.Key_Tab || k === Qt.Key_Backtab) {
                    // stays in the panel
                } else
                    return;
                event.accepted = true;
            }
        }
        ListView {
            id: list

            x: Tokens.t(16)
            y: filter.y + filter.height + Tokens.t(8)
            width: parent.width - Tokens.t(32)
            height: parent.height - y - foot.height - Tokens.t(24)
            clip: true
            model: root.rows
            boundsBehavior: Flickable.StopAtBounds

            Coast {
                target: list
            }
            T.ScrollBar.vertical: T.ScrollBar {
                width: Tokens.t(10)
                visible: size < 1
                contentItem: Rectangle {
                    implicitWidth: Tokens.t(6)
                    color: Colours.edgeStrong
                }
            }
            delegate: Item {
                id: app

                required property var modelData
                required property int index

                width: ListView.view.width
                height: Tokens.t(34)

                Rectangle {
                    anchors.fill: parent
                    color: app.index === root.at ? Colours.alpha(Colours.coolant, 0.2) : appHit.containsMouse ? Colours.surface1 : "transparent"
                    border.width: app.index === root.at ? 1 : 0
                    border.color: Colours.coolant
                }
                Icon {
                    x: Tokens.t(8)
                    anchors.verticalCenter: parent.verticalCenter
                    text: app.modelData.fits ? "check_circle" : "apps"
                    size: 16
                    color: app.modelData.fits ? Colours.coolant : Colours.label
                }
                Txt {
                    x: Tokens.t(34)
                    width: parent.width - x - tag.width - Tokens.t(16)
                    anchors.verticalCenter: parent.verticalCenter
                    text: app.modelData.entry.name
                    elide: Text.ElideRight
                    font.pixelSize: Tokens.font.small
                    color: Colours.text
                }
                Txt {
                    id: tag

                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.t(10)
                    anchors.verticalCenter: parent.verticalCenter
                    text: app.modelData.entry.id + ".desktop" === root.defaultId ? "DEFAULT" : ""
                    label: true
                    font.pixelSize: Tokens.font.tiny
                    color: Colours.hazard
                }
                MouseArea {
                    id: appHit

                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: {
                        Sounds.play("tick");
                        root.at = app.index;
                        filter.forceActiveFocus();
                    }
                    onDoubleClicked: root.launch(app.modelData.entry, false)
                }
            }
        }
        Row {
            id: foot

            anchors.right: parent.right
            anchors.rightMargin: Tokens.t(16)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Tokens.t(12)
            spacing: Tokens.t(8)

            SetButton {
                text: "CANCEL  ESC"
                onClicked: root.close()
            }
            SetButton {
                glyph: "star"
                text: "ALWAYS  CTRL+ENTER"
                enabled: root.rows.length > 0 && root.mime !== "" && !root.rows[root.at]?.editor
                onClicked: root.launch(root.rows[root.at]?.entry, true)
            }
            SetButton {
                glyph: "open_in_new"
                text: "OPEN  ENTER"
                enabled: root.rows.length > 0
                onClicked: root.launch(root.rows[root.at]?.entry, false)
            }
        }
    }
}
