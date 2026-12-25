// components/VimField.qml
import QtQuick
import qs.config
import qs.services
import "VimEdit.js" as VimEdit

// Basic Vim editing for a text field, with windows.vimFields on: put one
// inside a TextInput, TextField or TextEdit, give it an id and give the
// field `Keys.forwardTo: [thatId]` (the forwarded keys come to it before
// the field's own handlers, so an Escape it takes never reaches them). The
// keys themselves are in VimEdit.js. The field starts in insert mode, where
// it is as it always was; Escape goes to normal mode, and a second Escape
// does what the field's Escape did before. The mode shows as a tag in the
// field's top right corner while it is not insert. Setting off: nothing
// taken, nothing shown.
Item {
    id: root

    objectName: "vimField"

    property Item field: parent
    // the field's window's px (Tokens.s or Tokens.t)
    property var px: n => Tokens.s(n)

    readonly property bool on: Config.windows.vimFields
    // The field's own Escape is wanted at once (it answers a question,
    // puts a sheet away): insert mode lets it by, and stays insert
    property bool passEscape: false
    // "insert", "normal", "visual" or "vline", and the keys typed so far
    property string mode: "insert"
    property string pending: ""
    property var st: VimEdit.create()

    anchors.fill: field

    function host(): var {
        const f = root.field;
        return {
            multiline: f.lineCount !== undefined,
            readOnly: !!f.readOnly,
            text: () => f.text,
            cursor: () => f.cursorPosition,
            selection: () => ({
                        start: f.selectionStart,
                        end: f.selectionEnd
                    }),
            select: (a, b) => f.select(a, b),
            setCursor: p => {
                f.deselect();
                f.cursorPosition = p;
            },
            replace: (s, e, t) => {
                if (e > s)
                    f.remove(s, e);
                if (t !== "")
                    f.insert(s, t);
            }
        };
    }

    // a key by its Vim name; true when Vim took it
    function feed(name: string): bool {
        const was = field.text;
        const taken = VimEdit.feed(st, host(), name);
        after(was);
        return taken;
    }
    // keys as a string, as typed ("0dw", "ihi<Esc>"), for the rig
    function feedAll(keys: string): void {
        const was = field.text;
        VimEdit.feedAll(st, host(), keys);
        after(was);
    }
    function after(was: string): void {
        mode = st.mode;
        pending = st.keys.join("");
        // (a change Vim made is the user's own edit: a field that listens
        // for textEdited, as SetField's users do, hears of it)
        if (field.text !== was && typeof field.textEdited === "function")
            field.textEdited();
    }
    function reset(): void {
        st = VimEdit.create();
        mode = "insert";
        pending = "";
    }

    onOnChanged: if (!on) {
        if (mode !== "insert")
            field.deselect();
        reset();
    }
    // a field shown again (its window or plate opened anew) types at once
    Connections {
        target: root.field
        function onVisibleChanged(): void {
            if (!root.field.visible)
                root.reset();
        }
    }

    Keys.onPressed: event => {
        if (!root.on) {
            event.accepted = false;
            return;
        }
        const name = VimEdit.keyName(Qt, event);
        if (root.passEscape && root.mode === "insert" && event.key === Qt.Key_Escape) {
            event.accepted = false;
            return;
        }
        event.accepted = name !== "" && root.feed(name);
    }

    // the mode, as Vim's status line has it, in a small lit tag
    Rectangle {
        objectName: "vimTag"

        visible: root.on && root.mode !== "insert"
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.px(2)
        width: tagText.implicitWidth + root.px(10)
        height: tagText.implicitHeight + root.px(2)
        color: Colours.alpha(Colours.crust, 0.85)
        border.width: 1
        border.color: Colours.alpha(root.mode === "normal" ? Colours.coolant : Colours.hazard, 0.6)

        Rectangle {
            width: root.px(2)
            height: parent.height
            color: root.mode === "normal" ? Colours.coolant : Colours.hazard
        }
        Txt {
            id: tagText

            anchors.centerIn: parent
            anchors.horizontalCenterOffset: root.px(1)
            text: (root.mode === "normal" ? "NORMAL" : root.mode === "visual" ? "VISUAL" : "V-LINE") + (root.pending !== "" ? " " + root.pending : "")
            color: root.mode === "normal" ? Colours.displayCoolant : Colours.displayHazard
            font.pixelSize: Tokens.font.tiny
            font.letterSpacing: Tokens.font.tracking
        }
    }
}
