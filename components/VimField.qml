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
// field's top right corner while it is not insert (one letter in a small
// field, at the left where the text keeps to the right). Setting off, in a
// field that is not typed in (readOnly) or one that hides what is typed (a
// password, which must not go into the register the fields share): nothing
// taken, nothing shown.
//
// It brings the field its menu too (FieldMenu: cut, copy and paste on a
// right click), with the setting off as well.
//
// Every field a person types in has one: check_vim_fields.py fails on a
// field with neither this nor a line in its list of exceptions.
Item {
    id: root

    objectName: "vimField"

    property Item field: parent
    // the field's window's px (Tokens.s or Tokens.t)
    property var px: n => Tokens.s(n)

    readonly property bool on: Config.windows.vimFields && !off && !field.readOnly && (field.echoMode ?? TextInput.Normal) === TextInput.Normal
    // Vim keys of the field's own stand in for these (the launcher's)
    property bool off: false
    // For a field on a plate, whether the plate is out: put away, it is back
    // in insert mode at once (one brought out again before it was all the way
    // in never stopped being visible)
    property bool out: true
    onOutChanged: if (!out)
        reset()
    // The field's own Escape is wanted at once (it answers a question,
    // puts a sheet away): insert mode lets it by, and stays insert
    property bool passEscape: false
    // "insert", "normal", "visual" or "vline", and the keys typed so far
    property string mode: "insert"
    property string pending: ""
    property var st: VimEdit.create()
    // How an edit is made, for a field in something that answers each change
    // of its text with one of its own (SetCombo's filling in of a word)
    property var quietly: edit => edit()
    // a key Vim took, which the field's own handlers never see
    signal took
    // the field's menu, and how it pastes (FieldMenu); `opening` when it
    // comes up
    readonly property FieldMenu fieldMenu: menu
    property alias paster: menu.paster
    signal opening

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
            replace: (s, e, t) => root.quietly(() => {
                    if (e > s)
                        f.remove(s, e);
                    if (t !== "")
                        f.insert(s, t);
                })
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
        function onActiveFocusChanged(): void {
            if (root.field.activeFocus && root.mode !== "insert")
                VimEdit.resume(root.st, root.host());
        }
    }

    FieldMenu {
        id: menu

        field: root.field
        px: root.px
        onOpening: root.opening()
        // (the selection it was opened on is dealt with)
        onActed: if (root.mode === "visual" || root.mode === "vline")
            root.feed("<Esc>")
    }

    Keys.onPressed: event => {
        if (menu.keyed(event)) {
            event.accepted = true;
            return;
        }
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
        if (event.accepted)
            root.took();
    }

    // the mode, as Vim's status line has it, in a small lit tag
    Rectangle {
        id: tag

        objectName: "vimTag"

        // a number's box or a tab's name: the whole word would cover it
        readonly property bool small: root.width < root.px(140)
        readonly property bool atLeft: root.field.horizontalAlignment === TextInput.AlignRight
        // a box of lines longer than the well it scrolls in: the tag stays
        // in sight, not at the top of the text
        readonly property var well: root.field.lineCount !== undefined ? root.field.parent?.parent : null
        readonly property real scrolled: visible && well?.contentY !== undefined ? well.contentY - root.field.y : 0

        visible: root.on && root.mode !== "insert"
        x: atLeft ? 0 : root.width - width - root.px(2)
        // (a line no higher than its text has no room for the margin)
        y: Math.max(0, Math.min(root.height - height, Math.max(0, scrolled) + root.px(2)))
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
            text: (tag.small ? (root.mode === "normal" ? "N" : root.mode === "visual" ? "V" : "L") : root.mode === "normal" ? "NORMAL" : root.mode === "visual" ? "VISUAL" : "V-LINE") + (root.pending !== "" ? " " + root.pending : "")
            color: root.mode === "normal" ? Colours.displayCoolant : Colours.displayHazard
            font.pixelSize: Tokens.font.tiny
            font.letterSpacing: Tokens.font.tracking
        }
    }
}
