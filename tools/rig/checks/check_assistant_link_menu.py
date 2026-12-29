# tools/rig/checks/check_assistant_link_menu.py
"""The menu on a link in the assistant's replies (LinkMenu): a right click
on a link brings it up with the rows its kind has (a web page, a text file,
one at a line, Markdown, a PDF, a folder, any other address), a right click
beside a link brings up nothing, and Escape puts away the menu and nothing
else, with the keys back in the box. Each row does what it says: open as a
click does, the shell's editor and reader, the file manager on the file,
the address or the path copied. Open with... lists the applications for
the link (OpenWith: a browser's for a web page, and never the shell's own
reader or editor there), and gives it to the one picked. No row runs a
file: a script is handed to xdg-open like any other. In the window too, at
its smallest. The applications are the check's own (check_folder_open)."""

import json
import os
import subprocess

from check_assistant_links import PANE, WORDS, _files, _href, _open, _say, _shut
from check_folder_open import _opened
from rig import tool

RIG = {"group": "assistant-link-menu", "config": {"assistant": {"directory": "~/proj"}, "files": {"folders": "shell"}},
       "env": {"XDG_DATA_DIRS": "/nonexistent"}, "timeout": 240}

WINDOW = '(Assistant.panes.find(p => p.place === "window") ?? null)'
MENU = "(Array.from(%s?.resources ?? []).find(r => r.objectName === 'linkMenu') ?? null)"
ROWS = "(function(m) { if (!m || !m.visible) return null; const o = []; for (let i = 0; i < m.count; i++) o.push(m.itemAt(i).text ?? '-'); return o; })(%s)" % MENU
ROW = "(function(m) { for (let i = 0; i < m.count; i++) if (m.itemAt(i).text === %s) { const it = m.itemAt(i); const p = it.mapToItem(null, it.width / 2, it.height / 2); return [p.x, p.y]; } return null; })(%s)"
WITH = "root.find(%s, 'objectName', 'linkOpenWith')"

REPLY = ("See https://example.com/guide and ~/proj/notes.txt first.\n\nThen src/foo.cpp:12 is the place.\n\n"
         "Read ~/proj/README.md as well.\n\nThe paper is ~/proj/paper.pdf here.\n\nThe folder is ~/proj/src as before.\n\n"
         "The script is ~/proj/run.sh there.\n\nWrite to [the list](mailto:list@example.com) or so.")

WEB = ["Open", "Open in the link window", "Open with…", "-", "Copy link"]
ENDS = ["-", "Show in the file manager", "Copy path"]
KINDS = [("example.com/guide", WEB),
         ("notes.txt", ["Open", "Open with…", "Open in the shell's editor"] + ENDS),
         ("foo.cpp:12", ["Open at line 12", "Open with…"] + ENDS),
         ("README.md", ["Open", "Open with…", "Open in the shell's editor", "Open in the shell's reader"] + ENDS),
         ("paper.pdf", ["Open", "Open with…", "Open in the shell's PDF reader"] + ENDS),
         ("~/proj/src", ["Open", "Open with…", "Open in the shell's editor"] + ENDS),
         ("the list", ["Copy link"])]


def _apps(rig):
    """A browser and a viewer of the check's own: each writes down what it
    was given."""
    apps = os.path.join(rig.dir, "data", "applications")
    os.makedirs(apps, exist_ok=True)
    for name, title, kinds in (("rigbrowser", "Rig browser", "x-scheme-handler/http;x-scheme-handler/https;"),
                               ("rigviewer", "Rig viewer", "text/plain;"), ("rigfolders", "Rig folders", "inode/directory;")):
        path = os.path.join(rig.home, "bin-" + name)
        with open(path, "w") as f:
            f.write('#!/bin/sh\nprintf "%%s\\n" "$1" >> "%s"\n' % os.path.join(rig.home, "opened-" + name))
        os.chmod(path, 0o755)
        with open(os.path.join(apps, name + ".desktop"), "w") as f:
            f.write("[Desktop Entry]\nType=Application\nName=%s\nExec=%s %%U\nMimeType=%s\n" % (title, path, kinds))
    with open(os.path.join(rig.dir, "config", "mimeapps.list"), "w") as f:
        f.write("[Default Applications]\nx-scheme-handler/https=rigbrowser.desktop\nx-scheme-handler/http=rigbrowser.desktop\n"
                "text/plain=rigviewer.desktop\ninode/directory=rigfolders.desktop\n")
    for name in ("rigbrowser", "rigviewer", "rigfolders"):
        rig.wait_probe("DesktopEntries.byId(%s) !== null" % json.dumps(name), True, 15)


def _talk(rig):
    top = _files(rig)
    with open(os.path.join(top, "paper.pdf"), "wb") as f:
        f.write(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    with open(os.path.join(top, "run.sh"), "w") as f:
        f.write("#!/bin/sh\ntouch %s\n" % os.path.join(top, "it-ran"))
    os.chmod(os.path.join(top, "run.sh"), 0o755)
    rig.probe("Assistant.code.clear()")
    _say(rig, REPLY)
    return top


def _linked(rig):
    for words in ("~/proj/notes.txt", "foo.cpp:12", "README.md", "paper.pdf", "~/proj/src", "run.sh"):
        rig.wait_for(lambda: _href(rig, words) not in ("", None), 10, what="%s made a link" % words)
    rig.settle(0.3)


def _ask(rig, words, top=PANE, off=(0, 0)):
    """A right click on `words`; the rows that came up."""
    at = rig.probe(WORDS.replace(PANE, top) % json.dumps(words))
    rig.click(round(off[0] + at[0]), round(off[1] + at[1]), button="right")
    return rig.wait_for(lambda: rig.probe(ROWS % top), 5, what="the menu on %s" % words)


def _take(rig, row, top=PANE, off=(0, 0)):
    x, y = rig.probe(ROW % (json.dumps(row), MENU % top))
    rig.click(round(off[0] + x), round(off[1] + y))
    rig.wait_for(lambda: rig.probe(ROWS % top) is None or None, 5, what="the menu gone")


def _away(rig, top=PANE):
    rig.key_until("Escape", lambda: rig.probe(ROWS % top) is None or None, what="the menu put away")


def _keys_in_the_box(rig):
    rig.type("ok")
    rig.wait_probe(PANE + ".entry.text", "ok", 5)
    rig.probe(PANE + ".entry.clear()")


def _new(rig, cmd, n):
    return [c["args"] for c in rig.stub_calls(cmd)[n:]]


def _pasted(rig):
    r = subprocess.run([tool("wl-paste"), "--no-newline"], env=rig.env(), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                       stderr=subprocess.DEVNULL, text=True, timeout=5)
    return r.stdout if r.returncode == 0 else None


def _copied(rig, words, row, want):
    rows = _ask(rig, words)
    assert row in rows, rows
    _take(rig, row)
    rig.wait_for(lambda: _pasted(rig) == want or None, 5, what="%r on the clipboard" % want)


def check_each_kind_of_link_has_its_rows(rig):
    mark = rig.mark()
    _talk(rig)
    _open(rig)
    try:
        _linked(rig)
        for words, want in KINDS:
            assert _ask(rig, words) == want, (words, rig.probe(ROWS % PANE))
            if words == "README.md":
                rig.settle(0.3)
                rig.shot("link-menu-plate")
            _away(rig)
            # Escape was the menu's: the plate is out, the keys are the box's
            assert rig.probe(PANE + "?.shown ?? false") is True, "Escape put the plate away with the menu"
            _keys_in_the_box(rig)
        x, y = rig.probe(WORDS % json.dumps("is the place"))
        rig.click(round(x), round(y), button="right")
        rig.settle(0.5)
        assert rig.probe(ROWS % PANE) is None, "a menu on words that are no link"
        # it goes with the conversation it is over
        _ask(rig, "notes.txt")
        rig.probe(PANE + ".sheet = 'history'")
        rig.wait_for(lambda: rig.probe(ROWS % PANE) is None or None, 5, what="the menu gone under a list")
        rig.probe(PANE + ".sheet = ''")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_rows_do_what_they_say(rig):
    mark = rig.mark()
    top = _talk(rig)
    _open(rig)
    try:
        _linked(rig)
        _copied(rig, "example.com/guide", "Copy link", "https://example.com/guide")
        _copied(rig, "foo.cpp:12", "Copy path", os.path.join(top, "src", "foo.cpp"))
        _copied(rig, "the list", "Copy link", "mailto:list@example.com")
        n = len(rig.stub_calls("xdg-open"))
        for words, what in (("example.com/guide", "https://example.com/guide"), ("notes.txt", os.path.join(top, "notes.txt")),
                            ("run.sh", os.path.join(top, "run.sh"))):
            _ask(rig, words)
            _take(rig, "Open")
            rig.wait_for(lambda: _new(rig, "xdg-open", n)[-1:] == [[what]] or None, 10, what="%s opened" % what)
        assert len(_new(rig, "xdg-open", n)) == 3, _new(rig, "xdg-open", n)
        _ask(rig, "notes.txt")
        _take(rig, "Show in the file manager")
        rig.wait_probe("ShellApps.find('files').isOpen", True, 10)
        rig.wait_probe("Files.pane?.here?.currentPath ?? ''", os.path.join(top, "notes.txt"), 10)
        rig.ipc("files", "close")
        rig.wait_probe("ShellApps.find('files').isOpen", False, 10)
        _open(rig)
        _ask(rig, "README.md")
        _take(rig, "Open in the shell's reader")
        rig.wait_probe("Reader.path", os.path.join(top, "README.md"), 10)
        rig.ipc("reader", "close")
        _open(rig)
        _ask(rig, "notes.txt")
        _take(rig, "Open in the shell's editor")
        rig.wait_probe("Procedures.pane?.buffer?.doc.path ?? ''", os.path.join(top, "notes.txt"), 15)
        assert not os.path.exists(os.path.join(top, "it-ran")), "the script was run"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")
        _shut(rig)


def check_open_with_lists_what_opens_it(rig):
    mark = rig.mark()
    top = _talk(rig)
    _apps(rig)
    _open(rig)
    first = "(%s)?.rows?.filter(r => r.fits).map(r => r.entry.name) ?? null" % (WITH % PANE)
    try:
        _linked(rig)
        for words, name, app, what in (
                ("example.com/guide", ["Rig browser"], "rigbrowser", "https://example.com/guide"),
                ("notes.txt", ["Procedures (the shell's editor)", "Rig viewer"], "rigviewer", os.path.join(top, "notes.txt")),
                ("~/proj/src", ["Fuel handling (the shell's file manager)", "Procedures (the shell's editor)", "Rig folders"],
                 "rigfolders", os.path.join(top, "src"))):
            _ask(rig, words)
            _take(rig, "Open with…")
            rig.wait_for(lambda: rig.probe(first) == name or None, 10, what="the applications for %s: %r" % (words, rig.probe(first)))
            rig.settle(0.3)
            rig.shot("open-with-" + app)
            assert _opened(rig, app) == [], _opened(rig, app)
            # typed to narrow the list, and Enter
            rig.type(name[-1])
            rig.wait_for(lambda: rig.probe("(%s)?.rows?.length ?? 0" % (WITH % PANE)) == 1 or None, 5, what="the list narrowed")
            rig.key_until("Return", lambda: _opened(rig, app) == [what] or None, what="%s given it" % app)
            rig.wait_probe("(%s) === null" % (WITH % PANE), True, 5)
            assert rig.probe(PANE + ".entry.text") == "", "what was typed to narrow the list is in the box"
            _keys_in_the_box(rig)
        # Escape puts the list away and leaves the plate
        _ask(rig, "notes.txt")
        _take(rig, "Open with…")
        rig.wait_probe("(%s) !== null" % (WITH % PANE), True, 5)
        rig.key_until("Escape", lambda: rig.probe("(%s) === null" % (WITH % PANE)) or None, what="the list put away")
        assert rig.probe(PANE + "?.shown ?? false") is True, "Escape put the plate away with the list"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_the_menu_in_a_small_window(rig):
    """The window at its smallest: the menu and the list are inside it."""
    mark = rig.mark()
    _talk(rig)
    _apps(rig)
    rig.ipc("assistant-window", "code")
    try:
        rig.wait_for(lambda: rig.probe(WINDOW + "?.shown ?? false") or None, 15, what="the window's pane")
        w = rig.wait_for(lambda: next((w for w in rig.windows() if w["title"] == "Assistant"), None), 10, what="the window")
        rig.swaymsg('[title="^Assistant$"] floating enable, resize set 380 620')
        rig.settle(1)
        w = [w for w in rig.windows() if w["title"] == "Assistant"][0]
        off = w["rect"][:2]
        at = lambda: rig.probe(WORDS.replace(PANE, WINDOW) % json.dumps("the list"))
        rig.wait_for(at, 10, what="the reply in the window")
        assert _ask(rig, "the list", WINDOW, off) == ["Copy link"]
        _away(rig, WINDOW)
        rows = _ask(rig, "run.sh", WINDOW, off)
        assert rows[:2] == ["Open", "Open with…"], rows
        rig.settle(0.3)
        rig.shot("link-menu-window")
        inside = rig.probe("(function(m, p) { const c = m.contentItem.mapToItem(p, 0, 0); return c.x >= 0 && c.y >= 0 && c.x + m.contentItem.width <= p.Window.width && c.y + m.contentItem.height <= p.Window.height; })(%s, %s)" % (MENU % WINDOW, WINDOW))
        assert inside is True, "the menu is not inside the window"
        _take(rig, "Open with…", WINDOW, off)
        rig.wait_probe("(%s) !== null" % (WITH % WINDOW), True, 5)
        rig.settle(0.5)
        rig.shot("open-with-window")
        rig.key_until("Escape", lambda: rig.probe("(%s) === null" % (WITH % WINDOW)) or None, what="the list put away")
        assert rig.probe("Assistant.windowOpen") is True, "Escape closed the window"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Assistant.code.clear()")
        rig.ipc("assistant-window", "close")
        rig.wait_probe("Assistant.windowOpen", False)
