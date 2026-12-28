# tools/rig/checks/check_files_places.py
"""The home folders (Desktop, Downloads and the rest) among the places of
the file picker and of the file manager: those user-dirs.dirs names, or by
their usual names without it, that are there, each once, bookmarked or not;
and a bookmark put in keeps those another program made."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_picker as picker  # noqa: E402

DIRS = "".join('XDG_%s_DIR="$HOME/%s"\n' % p for p in (
    ("DESKTOP", "Desktop"), ("DOWNLOAD", "Downloads"), ("MUSIC", "Tunes"), ("DOCUMENTS", ""), ("PICTURES", "gone"), ("VIDEOS", "Downloads")))
RIG = {"group": "files-places", "timeout": 180, "files": {
    "config/user-dirs.dirs": DIRS, "config/gtk-3.0/bookmarks": "file:///srv Srv\n",
    "home/Desktop/a": "", "home/Downloads/a": "", "home/Tunes/a": "", "home/Documents/a": "", "home/Templates/a": ""}}

PLACES = "(%s.width, root.find(%s, 'objectName', 'pickerPlaces'))" % (picker.TOP, picker.TOP)


def _names(rig, places):
    """The places' names under each heading."""
    out, at = {}, None
    for head, name in rig.probe(places + ".places.map(p => [p.head ?? '', p.name ?? ''])"):
        if head:
            at = out.setdefault(head, [])
        else:
            at.append(name)
    return out


def check_home_folders_are_among_the_places(rig):
    mark = rig.mark()
    marks = os.path.join(rig.dir, "config/gtk-3.0/bookmarks")
    asker = picker.Asker(rig)
    asker.ask(caller="rig-places")
    # (Documents is the home itself there, Pictures not there, Videos the
    # folder of the downloads)
    want = ["Home", "Root", "Desktop", "Downloads", "Tunes", "Templates"]
    rig.wait_for(lambda: _names(rig, PLACES)["Station"] == want, 5, what="the home folders in the picker")
    assert _names(rig, PLACES)["Marked"] == ["Srv"], _names(rig, PLACES)
    # one of them goes there
    at = rig.probe("(v => root.spot(v.itemAtIndex(v.places.findIndex(p => p.name === 'Tunes'))))(%s)" % PLACES)
    x, y = picker.rects(rig)[0][:2]
    rig.click(round(x + at[0]), round(y + at[1]))
    rig.wait_probe(picker.PANE + ".path", os.path.join(rig.home, "Tunes"), 5)
    picker.press(rig, "pickerCancel")
    picker.gone(rig)

    # bookmarked by another program meanwhile, and one here: all are kept,
    # and one that is a home folder is not there twice
    with open(marks, "a") as f:
        f.write("file://%s/Desktop\nfile:///usr Usr\n" % rig.home)
    rig.probe("Files.mark('/etc') && 0")
    rig.wait_for(lambda: open(marks).read().split() == ["file:///srv", "Srv", "file://%s/Desktop" % rig.home, "file:///usr", "Usr", "file:///etc"],
                 5, what="every bookmark in the file")
    # with no user-dirs.dirs, by their usual names; the file manager's too
    os.remove(os.path.join(rig.dir, "config/user-dirs.dirs"))
    rig.ipc("files", "open", rig.home)
    try:
        rig.wait_probe("Files.pane !== null", True, 8)
        want = ["Home", "Root", "Spent fuel", "Desktop", "Documents", "Downloads", "Templates"]
        rig.wait_for(lambda: _names(rig, "Files.pane.placesView")["Station"] == want, 5, what="the home folders by their usual names")
        assert _names(rig, "Files.pane.placesView")["Marked"] == ["Srv", "Usr", "etc"]
        # (the one that is a place already can be let go there)
        assert rig.probe("Files.pane.actions.menuFor(Files.pane.actions.placeContext(Files.pane.here, Files.station[3])).some(e => e.id === 'unmark')")
    finally:
        rig.ipc("files", "close")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
