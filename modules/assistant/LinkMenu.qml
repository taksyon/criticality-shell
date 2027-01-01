// modules/assistant/LinkMenu.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import Criticality
import qs.config
import qs.services
import qs.modules.files
import qs.modules.settings

// The menu on a link in the assistant's conversation (a right click on it):
// to open it as a click does, a web link the other way too (the link window
// or the default browser: Links), with an application picked from the list
// (OpenWith), in the shell's own editor or reader where that suits it, to
// show it in the file manager, and to copy the address or the path. Nothing
// here runs a file: each row opens it in something that reads it. A link of
// another kind (mailto:, say), which a click does not open, is copied only.
SetMenu {
    id: menu

    required property PaneState pane

    // OPEN WITH was asked for: what (a web address or a path), and whether
    // it is a folder
    signal openWith(string what, bool dir)

    // the rows are for a conversation in sight
    readonly property bool inPlace: pane.shown && pane.listed === ""
    // the rows made for the link it was last opened on
    property var made: []

    objectName: "linkMenu"
    rowHeight: Tokens.t(30)
    glyphs: true
    implicitWidth: Tokens.t(270)
    modal: false
    focus: true
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside

    onInPlaceChanged: if (!inPlace)
        close()

    Component {
        id: actComp

        MenuAct {}
    }
    Component {
        id: sepComp

        SetMenuSeparator {}
    }

    // the rows for a link ("-": a rule between two groups)
    function rowsFor(link: string): var {
        const copy = (words, what) => ({
                    text: words,
                    glyph: "content_copy",
                    run: () => {
                        Sounds.play("copy");
                        Quickshell.execDetached(["wl-copy", "--", what]);
                    }
                });
        const open = {
            text: "Open",
            glyph: "open_in_new",
            run: () => Files.follow(link)
        };
        const other = (what, dir) => ({
                    text: "Open with…",
                    glyph: "apps",
                    run: () => menu.openWith(what, dir)
                });
        if (/^https?:\/\//i.test(link))
            return [open,
                {
                    text: Links.inWindow ? "Open in the default browser" : "Open in the link window",
                    glyph: Links.inWindow ? "public" : "smartphone",
                    run: () => Links.open(link, true)
                },
                other(link, false), "-", copy("Copy link", link)];
        const to = PathLinks.target(link);
        if (!to.path)
            return [copy("Copy link", link)];
        const rows = [open, other(to.path, to.dir)];
        // (a text file given a line opens in the editor as it is)
        const atLine = to.text && to.line > 0 && Config.editor.enabled;
        if (atLine)
            open.text = "Open at line " + to.line;
        if (Config.editor.enabled && !atLine && (to.text || to.dir))
            rows.push({
                text: "Open in the shell's editor",
                glyph: "code",
                run: () => Procedures.show(to.path)
            });
        if (!to.dir && /\.(md|markdown)$/i.test(to.path))
            rows.push({
                text: "Open in the shell's reader",
                glyph: "menu_book",
                run: () => Reader.show(to.path)
            });
        else if (!to.dir && /\.pdf$/i.test(to.path))
            rows.push({
                text: "Open in the shell's PDF reader",
                glyph: "picture_as_pdf",
                run: () => PdfReader.show(to.path)
            });
        else if (!to.dir && PictureViewer.isPicture(to.path))
            rows.push({
                text: "Open in the shell's picture viewer",
                glyph: "image",
                run: () => PictureViewer.show(to.path)
            });
        rows.push("-", {
            text: "Show in the file manager",
            glyph: "folder_open",
            run: () => Files.reveal(to.path)
        }, copy("Copy path", to.path));
        return rows;
    }

    // Up at x, y of the pane, for a link in it.
    function show(link: string, x: real, y: real): void {
        close();
        while (count > 0)
            removeItem(itemAt(0));
        for (const m of made)
            m.destroy();
        made = [];
        for (const r of rowsFor(link)) {
            if (r === "-") {
                const s = sepComp.createObject(contentItem);
                made.push(s);
                addItem(s);
                continue;
            }
            const a = actComp.createObject(menu, {
                text: r.text,
                glyph: r.glyph,
                act: r,
                ctx: menu.pane
            });
            made.push(a);
            addAction(a);
        }
        currentIndex = -1;
        popup(pane, x, y);
        Sounds.play("tick");
    }
}
