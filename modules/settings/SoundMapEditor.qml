// modules/settings/SoundMapEditor.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components
import qs.modules.tools

// The settings window's Sounds › Your sounds page: every sound the shell
// plays, a row each (SoundMapRow): its key (the files in assets/sounds, and
// the names only a folder of your own can hold: Sounds.optional) and the
// file it plays now, both there to be changed. The file: another of the
// shell's own by its name, or any sound file of yours (Config.sounds.own).
// The key: the row's file goes to another sound. Either is asked about
// first, on the row, with what it will do said in words, what else plays
// the files among it. A change goes through the window's store, so it can
// be undone like any other setting.
Item {
    id: root

    // the settings window's Store
    required property var store

    // the sounds, and those of them the shell has a file of its own for
    property var names: []
    property var bundled: []
    readonly property var mapped: store.value("sounds.own") ?? ({})
    readonly property int ownCount: Object.keys(mapped).filter(k => names.includes(k)).length
    readonly property bool locked: !!store.readOnly || !!store.broken

    // the names on show: those that hold what is looked for, or whose file
    // does
    property string sought: ""
    readonly property var shown: {
        const q = sought.trim().toLowerCase();
        return q === "" ? names : names.filter(n => (n + "\n" + playing(n)).toLowerCase().includes(q));
    }

    // the box being typed in ({ name, what }: "key" or "file"), and the
    // change that is asked about ({ name, what, to }); one of each
    property var editing: null
    property var asking: null

    function fileOf(name: string): string {
        const f = mapped[name];
        return typeof f === "string" ? f : "";
    }

    function setFile(name: string, path: string): void {
        const next = Object.assign({}, mapped);
        if (path.trim())
            next[name] = path.trim();
        else
            delete next[name];
        store.set("sounds.own", next);
    }

    // what a row says stands for the sound (`made` read so it is asked
    // again once the WAVs are made)
    function state(name: string): string {
        void Sounds.made;
        if (fileOf(name) && Sounds.unreadable.includes(name))
            return "CAN'T READ";
        if (fileOf(name))
            return Sounds.standing(name) === "own" ? "YOUR FILE" : "MAKING";
        if (Sounds.standing(name) === "directory")
            return "DIRECTORY";
        // (a shared sound plays in its place, or none)
        return Sounds.optional.includes(name) ? "NO FILE" : "BUNDLED";
    }

    // the file the sound has with none chosen for it: the sounds
    // directory's, else the shell's own by its name; "" for none
    function usual(name: string): string {
        void Sounds.made;
        if (Sounds.inDirectory(name))
            return Config.sounds.directory.replace(/\/+$/, "") + "/" + name + ".wav";
        return bundled.includes(name) ? name + ".wav" : "";
    }
    // the file it plays now
    function playing(name: string): string {
        return fileOf(name) || usual(name);
    }
    // a file as typed: one of the shell's own by its name ("alarm",
    // "alarm.wav") as "alarm.wav", anything else as it is
    function tidy(file: string): string {
        const f = file.trim();
        const own = f.replace(/\.wav$/i, "").toLowerCase();
        return bundled.includes(own) ? own + ".wav" : f;
    }
    // the other sounds that play that file
    function alsoPlaying(file: string, but: var): var {
        const whole = f => FilePicker.expand(tidy(f));
        const f = whole(file);
        return f === "" ? [] : names.filter(n => !but.includes(n) && whole(playing(n)) === f);
    }

    // ---- a change asked about ----------------------------------------------

    function edit(name: string, what: string): void {
        if (locked)
            return;
        asking = null;
        editing = {
            name: name,
            what: what
        };
    }
    function stopEditing(): void {
        editing = null;
    }
    // `what`: "file" (`to` a file, "" for the usual one) or "key" (`to`
    // another sound). Nothing is asked where nothing would change.
    function ask(name: string, what: string, to: string): void {
        editing = null;
        asking = null;
        if (locked)
            return;
        const t = what === "file" ? tidy(to) : to.trim().toLowerCase();
        if (what === "key" ? t === name || t === "" : t === playing(name) || (t === "" && fileOf(name) === ""))
            return;
        asking = {
            name: name,
            what: what,
            // (its usual file chosen by name is no choice of a file)
            to: what === "file" && t === usual(name) ? "" : t
        };
    }
    // why it can't be done ("" when it can)
    function fault(a: var): string {
        if (!a)
            return "";
        if (a.what === "key")
            return names.includes(a.to) ? "" : `The shell plays no sound called ${a.to}: pick one from the list.`;
        if (a.to === "" || a.to.startsWith("/") || a.to.startsWith("~/") || bundled.includes(a.to.replace(/\.wav$/, "")))
            return "";
        return `The shell has no sound of its own called ${a.to}: pick one from the list, or give a file's whole path.`;
    }
    function said(list: var): string {
        const some = list.length > 4 ? list.slice(0, 3).concat([(list.length - 3) + " more"]) : list;
        return some.length < 2 ? some.join("") : some.slice(0, -1).join(", ") + " and " + some[some.length - 1];
    }
    // what it will do, in words
    function consequence(a: var): string {
        if (!a)
            return "";
        const out = [];
        const now = playing(a.name);
        if (a.what === "key") {
            const was = playing(a.to);
            out.push(`${a.to} will play ${now}` + (was ? `, in place of ${was}.` : ", where it has no file now."));
            if (fileOf(a.name) === "") {
                out.push(`${a.name} goes on playing it too.`);
            } else {
                const back = usual(a.name);
                out.push(back ? `${a.name} goes back to ${back}.` : `${a.name} is left with no file: a shared sound plays in its place.`);
            }
            const with_ = alsoPlaying(now, [a.name, a.to]);
            if (with_.length > 0)
                out.push(`${said(with_)} ${with_.length > 1 ? "play" : "plays"} the same file and ${with_.length > 1 ? "stay" : "stays"} as ${with_.length > 1 ? "they are" : "it is"}.`);
            return out.join(" ");
        }
        const to = a.to || usual(a.name);
        out.push(to ? `${a.name} will play ${to}` + (now ? `, in place of ${now}.` : ", where it has no file now.") : `${a.name} is left with no file: a shared sound plays in its place, not ${now}.`);
        const left = alsoPlaying(now, [a.name]);
        if (left.length > 0)
            out.push(`${said(left)} ${left.length > 1 ? "play" : "plays"} ${now} too, and ${left.length > 1 ? "are" : "is"} not changed.`);
        const joined = alsoPlaying(to, [a.name]);
        if (joined.length > 0)
            out.push(`${said(joined)} ${joined.length > 1 ? "play" : "plays"} ${to} too: they will sound the same.`);
        return out.join(" ");
    }
    // the change made, one step for undo
    function doIt(): void {
        const a = asking;
        if (!a || locked || fault(a))
            return;
        asking = null;
        if (a.what === "file") {
            setFile(a.name, a.to);
            return;
        }
        const next = Object.assign({}, mapped);
        const file = playing(a.name);
        delete next[a.name];
        // (the shell's own file given back to its own sound is no choice)
        if (file === usual(a.to))
            delete next[a.to];
        else
            next[a.to] = file;
        store.set("sounds.own", next);
    }

    function browse(name: string): void {
        FilePicker.ask({
            caller: "soundmap",
            owner: root,
            title: "A file for " + name,
            kinds: Instruments.soundKinds,
            start: Config.sounds.directory
        }, answer => {
            if (answer.ok)
                root.ask(name, "file", FilePicker.tilde(answer.path));
        });
    }

    Process {
        running: true
        command: ["sh", "-c", "cd \"$1\" && for f in *.wav; do echo \"${f%.wav}\"; done", "sh", Assets.dir + "/sounds"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.bundled = text.split("\n").filter(l => /^[a-z0-9][a-z0-9-]*$/.test(l));
                root.names = root.bundled.concat(Sounds.optional).sort();
            }
        }
    }

    Column {
        id: head

        x: Tokens.t(18)
        y: Tokens.t(14)
        width: parent.width - Tokens.t(36)
        spacing: Tokens.t(6)

        Txt {
            text: "SOUND BY SOUND  ·  " + root.ownCount + " OF " + root.names.length + " YOUR OWN"
            label: true
            color: Colours.coolant
            font.pixelSize: Tokens.font.small
        }
        Txt {
            width: parent.width
            text: "Each sound and the file it plays. Click the file to choose another: one of the shell's by its name, or a path of yours (any format ffmpeg reads, the first 30 seconds of it). Click the sound to give the file to another one. You are told what changes before it does."
            wrapMode: Text.Wrap
            color: Colours.label
            font.pixelSize: Tokens.font.tiny
        }
        SetField {
            objectName: "soundFind"
            width: Math.min(parent.width, Tokens.t(280))
            scratch: true
            hint: "find a sound or a file"
            onTextChanged: root.sought = text
            Keys.onEscapePressed: text = ""
        }
    }

    // ---- the table ----------------------------------------------------------

    Rectangle {
        id: listBox

        // too narrow for a sound and its file side by side
        readonly property bool tight: width < Tokens.t(560)

        x: Tokens.t(18)
        anchors.top: head.bottom
        anchors.topMargin: Tokens.t(12)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.t(18)
        width: parent.width - Tokens.t(36)
        color: Colours.mantle
        border.color: Colours.edge
        border.width: 1

        ListView {
            id: list

            objectName: "soundRows"
            anchors.fill: parent
            anchors.margins: 1
            clip: true
            model: root.shown
            boundsBehavior: Flickable.StopAtBounds

            T.ScrollBar.vertical: SetScrollBar {}

            Coast {
                target: list
            }

            delegate: SoundMapRow {
                required property string modelData
                required property int index
                // (the question opens under the row: brought into view)
                onHeightChanged: if (asked)
                    Qt.callLater(list.positionViewAtIndex, index, ListView.Contain)

                width: list.width
                name: modelData
                page: root
                tight: listBox.tight
            }
        }
        Txt {
            anchors.centerIn: parent
            visible: root.names.length > 0 && root.shown.length === 0
            text: "No sound or file holds that"
            color: Colours.label
            font.pixelSize: Tokens.font.small
        }
    }
}
