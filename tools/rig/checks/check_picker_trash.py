# tools/rig/checks/check_picker_trash.py
"""The trash from the file picker (modules/picker/PickerTrash.qml): a right
click sends what is picked there and UNDO fetches it back, as in the file
manager; and what is on its way there, or gone, is never the answer."""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_diff as diff  # noqa: E402
import check_picker as picker  # noqa: E402

RIG = {"group": "picker-trash", "timeout": 180}

PANE = picker.PANE
MENU = PANE + ".win.menu"
SAID = picker.item("pickerSaid") + ".text"
SUMMARY = picker.item("pickerSummary") + ".text"


def _take(rig, path, text):
    """A right click on the row of `path`, and the menu's row `text`."""
    rig.click(*picker.row(rig, path), button="right")
    rig.wait_probe(MENU + ".visible", True, 3)
    rig.settle(0.2)
    at = rig.wait_for(lambda: rig.spot("text", text, top=MENU + ".contentItem"), 5, what=text)
    x, y = picker.rects(rig)[0][:2]
    rig.click(round(x + at[0]), round(y + at[1]))
    rig.wait_probe(MENU + ".visible", False, 3)


def _there(rig, path, there):
    rig.wait_for(lambda: os.path.exists(path) == there, 5, what="%s to be %s" % (path, "there" if there else "gone"))


def _file(d, name):
    return os.path.join(d, name)


def check_picker_trash_and_undo(rig):
    """One file, then all that are picked, go to the trash from the menu;
    the window stays and nobody is answered. The UNDO key and Ctrl+Z bring
    them back, and with a name taken since the picker asks. A file made
    again by an undo can be picked."""
    mark = rig.mark()
    d = picker.folder(rig)
    asker = picker.Asker(rig)
    asker.ask(caller="rig-trash", folder=d, mode="many")
    a, note = _file(d, "a.png"), _file(d, "note.txt")
    assert rig.probe(picker.item("pickerUndo") + "?.visible ?? false") is False, "an UNDO before anything was done"
    rig.click(*picker.row(rig, note))
    rig.wait_probe(PANE + ".nChosen", 1, 5)
    _take(rig, a, "Move to trash")
    _there(rig, a, False)
    rig.wait_probe(PANE + ".model.indexOfPath(%s)" % json.dumps(a), -1, 5)
    assert rig.probe("Files.ops.undoWords") == "Undo trash of a.png", "it went, but not to the trash"
    assert asker.got() == [], "the asker was answered"
    picker.press(rig, "pickerUndo")
    _there(rig, a, True)
    rig.wait_probe(picker.item("pickerUndo") + "?.visible ?? false", False, 5)

    # all that are picked, and Ctrl+Z
    rig.click(*picker.row(rig, a))
    rig.key("ctrl+a")
    rig.wait_probe(PANE + ".nChosen", 6, 5)
    _take(rig, a, "Move 6 to trash")
    rig.wait_for(lambda: os.listdir(d) == [], 5, what="the folder to be empty")
    rig.shot("picker-trashed")
    rig.key("ctrl+z")
    rig.wait_for(lambda: len(os.listdir(d)) == 6, 5, what="the six to be back")
    rig.wait_for(lambda: len(picker.names(rig)) == 6, 5, what="their rows")

    # a name taken since: asked here, over the directory
    _take(rig, a, "Move to trash")
    _there(rig, a, False)
    with open(a, "w") as f:
        f.write("another")
    picker.press(rig, "pickerUndo")
    rig.wait_probe("Files.ops.question.name ?? ''", "a.png", 5)
    rig.settle(0.4)
    rig.shot("picker-undo-asks")
    rig.key("b")
    _there(rig, _file(d, "a (2).png"), True)
    rig.wait_probe(PANE + ".model.indexOfPath(%s) >= 0" % json.dumps(a), True, 5)
    rig.click(*picker.row(rig, a))
    rig.wait_probe(SUMMARY, "~/Pictures/pick/a.png", 5)
    rig.key("Return")
    assert asker.answer(1)["path"] == a
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_picker_never_answers_with_what_is_going(rig):
    """A file whose trashing still waits its turn is out of what is picked,
    and neither Enter nor a double click gives it; the others marked are
    given without it. A file that went by other hands is said to be gone,
    not given. Saving, the name of a file trashed can be saved to anew."""
    mark = rig.mark()
    d = picker.folder(rig)
    asker = picker.Asker(rig)
    a, b, note = _file(d, "a.png"), _file(d, "B.PNG"), _file(d, "note.txt")
    # a job that waits for an answer holds up the ones after it
    other = os.path.join(rig.home, "held")
    os.makedirs(other, exist_ok=True)
    with open(_file(other, "note.txt"), "w") as f:
        f.write("taken")
    rig.probe("Files.ops.copy([%s], %s)" % (json.dumps(note), json.dumps(other)))
    rig.wait_probe("Files.ops.question.name ?? ''", "note.txt", 5)

    asker.ask(caller="rig-going", folder=d, mode="many")
    _take(rig, a, "Move to trash")
    rig.wait_probe("Files.isLeaving(%s)" % json.dumps(a), True, 3)
    assert os.path.exists(a), "the job did not wait: this check proves nothing"
    rig.wait_probe(SUMMARY, "No files picked", 5)
    rig.key("Return")
    rig.wait_probe(SAID, "a.png is on its way out: not taken", 5)
    rig.shot("picker-going")
    picker.press(rig, "pickerAccept")
    rig.settle(0.4)
    assert asker.got() == [], asker.got()
    # with another marked, that one alone
    rig.click(*picker.row(rig, b))
    rig.key("ctrl+a")
    rig.wait_probe(PANE + ".nChosen", 6, 5)
    rig.wait_probe(SUMMARY, "3 files", 5)
    picker.press(rig, "pickerAccept")
    got = asker.answer(1)
    assert sorted(got["paths"]) == sorted([b, note, _file(d, "run")]), got

    # the job let go: the file goes, and what is gone is not given
    rig.probe("Files.ops.cancel(Files.ops.question.id)")
    _there(rig, a, False)
    rig.wait_probe("Object.keys(Files.leaving).length", 0, 5)
    asker.ask(caller="rig-going", folder=d)
    rig.probe(PANE + ".picker.take(%s)" % json.dumps(_file(d, "never.png")))
    rig.wait_probe(SAID, "never.png is no longer there", 5)
    assert len(asker.got()) == 1, asker.got()
    picker.press(rig, "pickerCancel")
    assert asker.answer(2)["ok"] is False

    # saving
    asker.ask(caller="rig-going", mode="save", folder=d, name="new.png")
    rig.click(*picker.row(rig, b))
    rig.wait_probe(SAID, "Saves as ~/Pictures/pick/B.PNG", 5)
    _take(rig, b, "Move to trash")
    _there(rig, b, False)
    picker.press(rig, "pickerAccept")
    got = asker.answer(3)
    assert got["path"].lower() == b.lower() and got["replace"] is False, got
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_picker_hands_over_thousands(rig):
    """Thousands of files are looked at before they are given without the
    shell being held, and so they are while thousands more wait for the
    trash: those are left out. Of thousands where some have gone, nobody is
    answered and the foot counts them."""
    mark = rig.mark()
    n = 3000
    d = os.path.join(rig.home, "thousands")
    other = os.path.join(rig.home, "held-too")
    for where in (d, other):
        os.makedirs(where, exist_ok=True)
        with open(_file(where, "zz.txt"), "w") as f:
            f.write("taken")
    names = ["f%05d.txt" % i for i in range(2 * n)]
    for name in names:
        with open(_file(d, name), "w"):
            pass
    asker = picker.Asker(rig)
    going, kept = [[_file(d, name) for name in part] for part in (names[:n], names[n:])]
    held = []

    def give(want):
        """Every one marked and taken: how long the shell was held."""
        def once():
            before = rig.probe(asker.me + ".got.length")
            asker.ask(caller="rig-many", folder=d, mode="many")
            rig.probe("(p => { p.setChosen(p.model.paths().reduce((all, f) => { all[f] = true; return all; }, {})); return 0; })(%s)" % PANE)
            rig.wait_probe(PANE + ".picker.picks.length", len(want), 10)
            rig.settle(0.3)
            took = diff._stalls(rig, lambda: rig.probe(PANE + ".picker.accept() ?? 0"),
                                lambda: rig.probe(asker.me + ".got.length") > before)
            got = "%s.got[%d].paths" % (asker.me, before)
            assert rig.probe(got + ".length") == len(want)
            assert rig.probe("[%s[0], %s[%d]]" % (got, got, len(want) - 1)) == [want[0], want[-1]]
            picker.gone(rig)
            return took
        held.append(diff._held(rig, once, 0.3))

    give(going + kept + [_file(d, "zz.txt")])
    # half of them on their way to the trash, behind a job that waits
    rig.probe("Files.ops.copy([%s], %s)" % (json.dumps(_file(d, "zz.txt")), json.dumps(other)))
    rig.wait_probe("Files.ops.question.name ?? ''", "zz.txt", 5)
    rig.probe("(Files.trash(Array.from({ length: %d }, (_, i) => %s + String(i).padStart(5, '0') + '.txt')), 0)" % (n, json.dumps(_file(d, "f"))))
    assert rig.probe("Object.keys(Files.leaving).length") == n
    give(kept + [_file(d, "zz.txt")])
    # neither goes: the trashing first, or it would start as the other ends
    rig.probe("(Files.ops.cancel(Files.ops.question.id + 1), Files.ops.cancel(Files.ops.question.id), 0)")
    rig.wait_probe("Object.keys(Files.leaving).length", 0, 10)
    assert os.path.exists(going[0]), "the files were trashed after all"

    # some gone since they were marked, by other hands
    before = rig.probe(asker.me + ".got.length")
    asker.ask(caller="rig-many", folder=d, mode="many")
    rig.probe("(root.find(%s, 'objectName', 'pickerTrash').hand([%s].concat(%s.model.paths())), 0)" % (
        picker.TOP, json.dumps(_file(d, "never.txt")), PANE))
    rig.wait_probe(SAID, "never.txt is no longer there", 10)
    # (a link that leads nowhere counts as gone, one that leads somewhere not)
    os.symlink(kept[0], _file(d, "link"))
    os.symlink(_file(d, "nowhere"), _file(d, "two"))
    rig.probe("(root.find(%s, 'objectName', 'pickerTrash').hand(%s), 0)" % (
        picker.TOP, json.dumps([kept[0], _file(d, "link"), _file(d, "one"), _file(d, "two")])))
    rig.wait_probe(SAID, "one and 1 more are no longer there", 10)
    assert rig.probe(asker.me + ".got.length") == before
    picker.press(rig, "pickerCancel")
    picker.gone(rig)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    report = "held %s with none leaving, %s with %d leaving" % (diff._ms(held[0]), diff._ms(held[1]), n)
    assert max(h[-1][0] for h in held) < 0.3, report
    return report
