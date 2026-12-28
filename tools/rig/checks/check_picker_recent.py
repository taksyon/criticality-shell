# tools/rig/checks/check_picker_recent.py
"""The files last opened for whoever asks the picker, among its places
(services/FilePicker.qml, modules/picker/PickerRecents.qml): each caller
has a list of its own, applications that don't say who they are share one,
what an app opens in other ways is on its list too, only files of the kinds
listed that are there are shown, a click goes to one, a double click takes
it, and one or all can be taken off."""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_picker as picker  # noqa: E402

RIG = {"group": "picker", "timeout": 240}

PLACES = "(%s.width, root.find(%s, 'objectName', 'pickerPlaces'))" % (picker.TOP, picker.TOP)


def listed(rig):
    """The picker's recent files, as its places show them."""
    return rig.probe("%s.places.filter(p => p.from === 'opened').map(p => p.name)" % PLACES)


def lists(rig, want):
    rig.wait_for(lambda: listed(rig) == want, 5, what="%s listed, not %s" % (want, listed(rig)))


def place(rig, name):
    """Where the row of a recent file is on the screen."""
    at = rig.wait_for(lambda: rig.probe(
        "(v => { const it = v.itemAtIndex(v.places.findIndex(p => p.from === 'opened' && p.name === %s)); return it ? root.spot(it) : null; })(%s)" % (json.dumps(name), PLACES)),
        5, what="the place " + name)
    x, y = picker.rects(rig)[0][:2]
    return round(x + at[0]), round(y + at[1])


def cancel(rig):
    picker.press(rig, "pickerCancel")
    picker.gone(rig)


def check_each_caller_has_its_own(rig):
    """What one caller took is on its list the next time it asks, newest
    first, and on no other's; a folder or a place to save lists none; one of
    another kind, or gone, is not shown, and is again once it can be."""
    mark = rig.mark()
    d = picker.folder(rig)
    asker = picker.Asker(rig)

    def take(caller, name, n):
        asker.ask(caller=caller, folder=d)
        rig.click(*picker.row(rig, os.path.join(d, name)))
        rig.key("Return")
        assert asker.answer(n)["path"] == os.path.join(d, name)

    asker.ask(caller="rig-mine", folder=d)
    assert listed(rig) == []
    cancel(rig)
    take("rig-mine", "a.png", 2)
    take("rig-mine", "note.txt", 3)
    take("portal:org.rig.Other", "run", 4)
    take("portal:", "B.PNG", 5)
    asker.ask(caller="rig-mine", folder=d)
    lists(rig, ["note.txt", "a.png"])
    cancel(rig)
    asker.ask(caller="portal:org.rig.Other", folder=d)
    lists(rig, ["run"])
    cancel(rig)
    # (no name sent: one list for them all)
    asker.ask(caller="portal:", folder=d)
    lists(rig, ["B.PNG"])
    cancel(rig)
    for mode in ("folder", "save"):
        asker.ask(caller="rig-mine", folder=d, mode=mode)
        rig.settle(0.5)
        assert listed(rig) == [], mode
        cancel(rig)
    asker.ask(caller="rig-mine", folder=d, kinds=["png"])
    lists(rig, ["a.png"])
    rig.probe("FilePicker.requests[0].filter = 1")
    lists(rig, ["note.txt", "a.png"])
    cancel(rig)
    os.rename(os.path.join(d, "note.txt"), os.path.join(d, "away.txt"))
    asker.ask(caller="rig-mine", folder=d)
    lists(rig, ["a.png"])
    cancel(rig)
    os.rename(os.path.join(d, "away.txt"), os.path.join(d, "note.txt"))
    asker.ask(caller="rig-mine", folder=d)
    lists(rig, ["note.txt", "a.png"])
    cancel(rig)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_a_click_goes_and_a_double_click_takes(rig):
    """A click on a recent file goes to its folder with the cursor on it, a
    hidden one too; a double click takes it. Its menu takes it off the
    list, the key beside the heading takes them all, and the file kept says
    the same; the files themselves stay."""
    d = picker.folder(rig)
    with open(os.path.join(d, "sub", ".env"), "w") as f:
        f.write("A=1\n")
    asker = picker.Asker(rig)
    paths = [os.path.join(d, n) for n in ("a.png", "note.txt", "sub/.env")]
    for p in paths:
        rig.probe("FilePicker.opened('rig-click', %s)" % json.dumps(p))
    asker.ask(caller="rig-click", folder=os.path.join(d, "other"))
    lists(rig, [".env", "note.txt", "a.png"])
    summary = picker.item("pickerSummary") + ".text"
    rig.click(*place(rig, "a.png"))
    rig.wait_probe(picker.PANE + ".path", d, 5)
    rig.wait_probe(summary, "~/Pictures/pick/a.png", 5)
    rig.settle(0.6)
    rig.click(*place(rig, ".env"))
    rig.wait_probe(summary, "~/Pictures/pick/sub/.env", 5)
    rig.settle(0.6)
    x, y = place(rig, "note.txt")
    rig.click(x, y)
    rig.click(x, y)
    a = asker.answer(1)
    assert a["ok"] and a["paths"] == [paths[1]], a

    asker.ask(caller="rig-click", folder=d)
    lists(rig, ["note.txt", ".env", "a.png"])
    win = "root.find(%s, 'objectName', 'pickerPane').win" % picker.TOP
    menu = "%s.menu" % win
    rig.click(*place(rig, ".env"), button="right")
    rig.wait_probe(menu + ".visible", True, 5)
    texts = rig.probe("(m => { const t = []; for (let i = 0; i < m.count; i++) if (m.itemAt(i).text) t.push(m.itemAt(i).text); return t; })(%s)" % menu)
    assert texts == ["Copy path", "Take off the list", "Clear the list"], texts
    rig.key("Escape")
    rig.wait_probe(menu + ".visible", False, 5)
    rig.probe("%s.actions.all.find(a => a.id === 'forgetFile').run({ place: { path: %s } })" % (win, json.dumps(paths[2])))
    lists(rig, ["note.txt", "a.png"])
    picker.press(rig, "recentFilesClear")
    lists(rig, [])

    def kept():
        with open(rig.state_path("recent-files.json")) as f:
            return [r["caller"] for r in json.load(f)["recents"]]

    rig.wait_for(lambda: os.path.exists(rig.state_path("recent-files.json")) and "rig-click" not in kept(), 5, what="the list gone from its file")
    assert all(os.path.exists(p) for p in paths)
    cancel(rig)


def check_what_an_app_opens_is_on_its_list(rig):
    """A page opened in Document control and a file opened in Procedures,
    neither through the picker, are on their own lists, and not on each
    other's; the setting for recent folders at 0 keeps and shows none."""
    d = picker.folder(rig)
    page, note = os.path.join(d, "page.md"), os.path.join(d, "note.txt")
    with open(page, "w") as f:
        f.write("# A page\n")
    recents = "FilePicker.recentFiles('%s')"
    try:
        rig.ipc("reader", "file", page)
        rig.wait_probe(recents % "reader" + "[0] ?? ''", page, 5)
        rig.ipc("reader", "file", os.path.join(d, "not-there.md"))
        rig.wait_probe("Reader.missing", True, 5)
        rig.ipc("editor", "open", note)
        rig.wait_probe(recents % "editor" + "[0] ?? ''", note, 15)
        assert rig.probe(recents % "reader") == [page]
        assert page not in rig.probe(recents % "editor")
        rig.probe("Config.files.recent = 0")
        assert rig.probe(recents % "reader") == []
        rig.probe("FilePicker.opened('reader', %s)" % json.dumps(page))
        rig.probe("Config.files.recent = 8")
        assert rig.probe(recents % "reader") == []
    finally:
        rig.probe("Config.files.recent = 8")
        rig.ipc("reader", "close")
        rig.ipc("editor", "close")
