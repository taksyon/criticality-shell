# tools/rig/checks/check_picker_callers.py
"""Where the shell asks the file picker: the editor's Save as and Open
files, the key beside a path in the settings, and the BROWSE keys of the
Records room, the reader, the channel check, configuration control, the
checksum and the trimmers, and the assistant's attachments. Each brings the
picker up by its own key, and what is picked gets where a typed path goes;
the fields are there to type in still."""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_picker as picker  # noqa: E402

RIG = {"group": "picker", "timeout": 300}

EDITOR = "Procedures.pane"
CHAT = '(Assistant.panes.find(p => p.place === "plate") ?? null)'


def browse(rig, name, click=True):
    """The key `name` pressed, in whichever window has it: the picker comes
    up."""
    app = rig.wait_for(lambda: rig.probe("Object.keys(Zoom.open).find(t => root.find(Zoom.open[t].zoomStage, 'objectName', %s)) ?? null" % json.dumps(name)), 12, what="a window with %s" % name)
    at = "root.find(Zoom.open[%s].zoomStage, 'objectName', %s)" % (json.dumps(app), json.dumps(name))
    title = rig.probe("Zoom.open[%s].title" % json.dumps(app))
    rig.settle(0.8)
    if click:
        rect = [w["rect"] for w in rig.windows() if w["title"] == title][0]
        spot = rig.wait_for(lambda: rig.probe("root.spot(%s)" % at), 5, what="%s on show" % name)
        rig.click(round(rect[0] + spot[0]), round(rect[1] + spot[1]))
    else:
        rig.probe("%s.clicked()" % at)
    picker.up(rig)


def pick(rig, *paths):
    """These picked, as the picker answers."""
    rig.probe("FilePicker.requests[0].take(%s, false, [])" % json.dumps(paths))
    picker.gone(rig)


def check_picker_from_the_editor(rig):
    """Ctrl+Shift+O opens the files picked; Ctrl+Shift+S saves under the
    name given and the tab is that file from then on, over another only
    once told to; a file open in another tab is not saved over."""
    mark = rig.mark()
    d = picker.folder(rig)
    note = os.path.join(d, "note.txt")
    other = os.path.join(d, "other.txt")
    with open(other, "w") as f:
        f.write("other\n")
    try:
        rig.ipc("editor", "open", note)
        rig.wait_probe("(%s?.buffer?.path ?? '')" % EDITOR, note, 12)
        rig.settle(1)
        rect = [w["rect"] for w in rig.windows() if w["title"] == "Procedures"][0]
        text = "%s.buffer.edit" % EDITOR
        x, y = rig.probe("(e => { const p = e.mapToItem(null, 30, 10); return [p.x, p.y]; })(%s)" % text)
        focus = lambda: rig.click(round(rect[0] + x), round(rect[1] + y))
        focus()
        rig.key_until("ctrl+shift+s", lambda: rig.probe("FilePicker.open"), what="Save as")
        picker.up(rig)
        assert rig.probe(picker.PANE + ".path") == d
        assert rig.probe(picker.item("pickerName") + ".text") == "note.txt"
        picker.press(rig, "pickerName")
        rig.key("ctrl+a")
        rig.type("second")
        rig.key("Return")
        picker.gone(rig)
        second = os.path.join(d, "second.txt")
        rig.wait_probe(EDITOR + ".buffer.path", second, 5)
        with open(second) as f:
            assert f.read() == "words\n"

        focus()
        rig.key_until("ctrl+shift+o", lambda: rig.probe("FilePicker.open"), what="Open files")
        picker.up(rig)
        assert rig.probe("FilePicker.requests[0].mode") == "many"
        pick(rig, note, other)
        rig.wait_probe("%s.buffers.map(b => b.path)" % EDITOR, [second, note, other], 8)

        # other.txt is in a tab: second is not saved over it
        rig.probe("%s.saveAs(%s.buffers[0])" % (EDITOR, EDITOR))
        picker.up(rig)
        rig.probe("FilePicker.requests[0].take([%s], true, [])" % json.dumps(other))
        picker.gone(rig)
        rig.settle(0.4)
        with open(other) as f:
            assert f.read() == "other\n"
        assert rig.probe("%s.buffers[0].path" % EDITOR) == second
        # a file nobody has open, the question answered with REPLACE
        third = os.path.join(d, "third.txt")
        with open(third, "w") as f:
            f.write("third\n")
        rig.probe("%s.saveAs(%s.buffers[0])" % (EDITOR, EDITOR))
        picker.up(rig)
        rig.probe("FilePicker.requests[0].take([%s], true, [])" % json.dumps(third))
        rig.wait_probe("%s.buffers[0].path" % EDITOR, third, 5)
        with open(third) as f:
            assert f.read() == "words\n"
    finally:
        rig.probe("Toasts.dismissTitled(\"Can't save as other.txt\")")
        rig.ipc("editor", "close")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_picker_save_over_by_a_link(rig):
    """Save as: a file open in another tab is not saved over through a
    linked folder either; and a file that can be written to in a folder that
    cannot is left alone, since it could only be written over in place, and
    a write that failed half way would leave neither."""
    mark = rig.mark()
    d = picker.folder(rig)
    note = os.path.join(d, "note.txt")
    other = os.path.join(d, "sub", "other.txt")
    shut = os.path.join(d, "other")
    for path in (other, os.path.join(shut, "alone.txt")):
        with open(path, "w") as f:
            f.write("other\n")
    os.symlink(os.path.join(d, "sub"), os.path.join(d, "linked"))

    # (tabs of the checks before may still be there)
    paths = "%s.buffers.map(b => b.path)" % EDITOR

    def save_as(path):
        rig.probe("(e => e.saveAs(e.buffers.find(b => b.path === %s)) ?? 0)(%s)" % (json.dumps(note), EDITOR))
        picker.up(rig)
        rig.probe("FilePicker.requests[0].take([%s], true, [])" % json.dumps(path))
        picker.gone(rig)
        rig.settle(0.4)

    try:
        rig.ipc("editor", "open", note)
        rig.wait_probe("(%s?.buffer?.path ?? '')" % EDITOR, note, 12)
        rig.ipc("editor", "open", other)
        rig.wait_for(lambda: {note, other} <= set(rig.probe(paths)), 8, what="both files in tabs")
        os.chmod(shut, 0o555)
        for path, real in ((os.path.join(d, "linked", "other.txt"), other), (os.path.join(shut, "alone.txt"), os.path.join(shut, "alone.txt"))):
            save_as(path)
            with open(real) as f:
                assert f.read() == "other\n", "saved over " + path
            assert note in rig.probe(paths) and path not in rig.probe(paths)
        # its own file by another path is no other tab's
        os.symlink(note, os.path.join(d, "mine.txt"))
        save_as(os.path.join(d, "mine.txt"))
        assert os.path.join(d, "mine.txt") in rig.probe(paths) and note not in rig.probe(paths)
        assert os.path.islink(os.path.join(d, "mine.txt"))
    finally:
        os.chmod(shut, 0o755)
        rig.probe("Toasts.dismissTitled(\"Can't save as other.txt\")")
        rig.ipc("editor", "close")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_picker_in_the_settings(rig):
    """The key beside a folder's field brings the picker up for a folder,
    and what is picked is set, with ~ for the home directory; a setting
    that is no path has no such key."""
    mark = rig.mark()
    d = picker.folder(rig)
    was = rig.probe("Config.screenshot.directory")
    try:
        rig.ipc("settings", "section", "capture")
        browse(rig, "browse screenshot.directory", click=False)
        assert rig.probe("FilePicker.requests[0].mode") == "folder"
        rig.probe("%s.go(%s)" % (picker.PANE, json.dumps(os.path.join(d, "sub"))))
        rig.wait_probe(picker.PANE + ".path", os.path.join(d, "sub"), 5)
        picker.press(rig, "pickerAccept")
        picker.gone(rig)
        rig.wait_probe("Config.screenshot.directory", "~/Pictures/pick/sub", 8)
        assert rig.probe("(k => { const i = root.find(Object.values(Zoom.open).find(w => w.title === 'Shell settings').zoomStage, 'objectName', k); return !!i && i.visible; })('browse screenshot.textLanguages')") is False
    finally:
        rig.write_config({"screenshot": {"directory": was}})
        rig.wait_probe("Config.screenshot.directory", was, 8)
        rig.ipc("settings", "close")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_picker_browse_keys(rig):
    """Each key asks for the kinds its window takes, and what is picked is
    opened there."""
    mark = rig.mark()
    d = picker.folder(rig)
    page = os.path.join(d, "page.md")
    with open(page, "w") as f:
        f.write("# A page\n")
    note = os.path.join(d, "note.txt")
    try:
        rig.ipc("reader", "open")
        browse(rig, "readerBrowse")
        assert rig.probe("FilePicker.requests[0].filters[0].kinds") == ["*.md", "*.markdown", "*.txt"]
        pick(rig, page)
        rig.wait_probe("Reader.path", page, 5)
        rig.ipc("reader", "close")

        rig.ipc("diff", "open", "", "")
        browse(rig, "browse CHANNEL A")
        pick(rig, page)
        browse(rig, "browse CHANNEL B")
        pick(rig, note)
        rig.wait_probe("[ChannelCheck.left, ChannelCheck.right]", [page, note], 5)
        rig.ipc("diff", "close")

        rig.ipc("instruments", "hashfile", page)
        browse(rig, "hashBrowse")
        assert rig.probe(picker.PANE + ".path") == d
        pick(rig, note)
        rig.wait_probe("Instruments.hashPath", note, 5)
        rig.ipc("instruments", "hash")

        rig.ipc("instruments", "trim")
        browse(rig, "mediaBrowse")
        assert "*.mp4" in rig.probe("FilePicker.requests[0].filters[0].kinds")
        # the window shut under it: the picker goes too
        rig.ipc("instruments", "trim")
        picker.gone(rig)
    finally:
        rig.ipc("reader", "close")
        rig.ipc("diff", "close")
    # (the tools' Panel has said so since before there was a picker)
    errors = rig.log_errors(since=mark, allow=[r'QML Panel at .*Binding loop detected for property "implicitWidth"'])
    assert not errors, errors


def check_picker_for_the_assistant(rig):
    """Attach files: the FILE PICKER row asks for several, and they go to
    the conversation it was asked from, though the plate is shut or another
    tab on show by then."""
    mark = rig.mark()
    d = picker.folder(rig)
    note = os.path.join(d, "note.txt")
    page = os.path.join(d, "page.md")
    with open(page, "w") as f:
        f.write("# A page\n")
    try:
        rig.ipc("assistant", "chat")
        rig.wait_probe("%s !== null" % CHAT, True, 10)
        rig.settle(0.8)
        rig.probe("%s.sheet = 'files'" % CHAT)
        rows = "(function() { const find = i => { if (!i) return null; if (i.items !== undefined && i.visible && String(i.title ?? '').startsWith('ATTACH')) return i; for (const k of (i.children || [])) { const f = find(k); if (f) return f; } return null; }; return find(%s); })()" % CHAT
        rig.wait_probe("%s.items[0].label" % rows, "FILE PICKER…", 5)
        rig.probe("%s.picked(0)" % rows)
        picker.up(rig)
        assert rig.probe("%s.sheet" % CHAT) == ""
        rig.ipc("assistant", "close")
        pick(rig, note, page)
        rig.wait_probe("Assistant.chat.attachments.map(a => a.path)", [note, page], 8)
    finally:
        rig.probe("(c => { while (c.attachments.length > 0) c.detach(0); })(Assistant.chat)")
        rig.ipc("assistant", "close")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
