# tools/rig/checks/check_picker.py
"""The file picker (services/FilePicker.qml, modules/picker): asked for
one file, several, a folder or a place to save, it answers once with what
was picked, and once with a cancel when it is cancelled, its window is
closed, the same asker asks again or the asker goes away; it lists only the
kinds wanted, remembers the last folder by caller, keeps the ending of a
name, asks before a file is replaced and makes a folder."""

import json
import os
import re
import shutil

from rig import on_rig

RIG = {"group": "picker", "timeout": 240}

TITLE = "File picker"
WIN = "Zoom.open['%s']" % TITLE
TOP = "(%s?.zoomStage ?? null)" % WIN
PANE = "root.find(%s, 'objectName', 'pickerPane')" % TOP


def item(name):
    return "root.find(%s, 'objectName', %s)" % (TOP, json.dumps(name))


class Asker:
    """Something in the shell that asks: an object with the answers it got."""

    def __init__(self, rig):
        self.rig = rig
        rig.probe("root.make('import QtQuick; import qs.services; QtObject { property var got: []; property int ticket: 0;"
                  " function ask(w) { w.owner = this; ticket = FilePicker.ask(w, a => got = got.concat([a])); return ticket; } }') && 0")
        self.at = rig.probe("root.made.length - 1")
        self.me = "root.made[%d]" % self.at

    def ask(self, **what):
        n = self.rig.probe("%s.got.length" % self.me)
        ticket = self.rig.probe("%s.ask(%s)" % (self.me, json.dumps(what)))
        assert self.rig.probe("%s.got.length" % self.me) == n, "answered before ask() returned"
        up(self.rig)
        return ticket

    def got(self):
        return self.rig.probe(self.me + ".got")

    def answer(self, n):
        """The nth answer (from 1), and no more than that."""
        self.rig.wait_probe("%s.got.length" % self.me, n, 8)
        gone(self.rig)
        return self.got()[-1]


def rects(rig):
    # (one asked for while another is out has a number after its title)
    return [w["rect"] for w in rig.windows() if re.fullmatch(TITLE + r"( \d+)?", w["title"])]


def up(rig):
    rig.wait_for(lambda: len(rects(rig)) == 1, 10, what="the picker's window")
    rig.wait_probe("%s?.model.status ?? ''" % PANE, "ready", 10)
    rig.settle(0.4)


def gone(rig):
    rig.wait_for(lambda: not rects(rig), 10, what="the picker's window to go")
    assert rig.probe("FilePicker.requests.length") == 0


def press(rig, name):
    """A click on one of the window's keys, by its objectName."""
    at = rig.wait_for(lambda: rig.probe("root.spot(%s)" % item(name)), 5, what=name)
    x, y = rects(rig)[0][:2]
    rig.click(round(x + at[0]), round(y + at[1]))


def row(rig, path, modifiers=""):
    """Where the row of `path` is on the screen."""
    at = rig.wait_for(lambda: rig.probe(
        "(p => { const it = p.view.itemAtIndex(p.model.indexOfPath(%s)); return it ? root.spot(it) : null; })(%s)" % (json.dumps(path), PANE)), 5, what="the row of " + path)
    x, y = rects(rig)[0][:2]
    return round(x + at[0]), round(y + at[1])


def chord_type(rig, mods, key, text):
    """A chord that opens a field of the file pane, its text and Return, all
    in one wtype run: between two runs the window has no keyboard, and those
    fields go when they lose it."""
    args = []
    for m in mods:
        args += ["-M", m, "-s", "25"]
    args += ["-k", key]
    for m in reversed(mods):
        args += ["-s", "25", "-m", m]
    rig._wtype(args + ["-s", "250", "-d", "15", text, "-s", "80", "-k", "Return"])


def names(rig):
    return [os.path.basename(p) for p in rig.probe(PANE + ".model.paths()")]


def folder(rig):
    """~/Pictures/pick, made anew: two pictures, a script with no ending, a
    note and two folders."""
    d = os.path.join(rig.probe("Files.home"), "Pictures", "pick")
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(os.path.join(d, "sub"))
    os.makedirs(os.path.join(d, "other"))
    for name, text in (("a.png", "a"), ("B.PNG", "b"), ("note.txt", "words\n"), ("run", "#!/bin/sh\necho hi\n")):
        with open(os.path.join(d, name), "w") as f:
            f.write(text)
    return d


def check_picker_open_one_and_several(rig):
    """Only the kinds wanted are listed (by ending whatever the case, or by
    MIME type, a file with no ending by what is in it); Enter takes the file
    under the cursor; with several wanted Space or a box marks and Enter takes
    them all; "Any file" lists the rest; the path of a file can be typed."""
    mark = rig.mark()
    d = folder(rig)
    asker = Asker(rig)
    asker.ask(caller="rig-open", folder=d, kinds=["png"])
    assert sorted(names(rig)) == ["B.PNG", "a.png", "other", "sub"], names(rig)
    rig.click(*row(rig, os.path.join(d, "a.png")))
    rig.wait_probe(item("pickerSummary") + ".text", "~/Pictures/pick/a.png", 5)
    rig.key("Return")
    a = asker.answer(1)
    assert a["ok"] is True and a["path"] == os.path.join(d, "a.png") and a["paths"] == [a["path"]], a

    # several: marked with Space, one after another
    asker.ask(caller="rig-open", folder=d, mode="many", kinds=["png"])
    assert rig.probe(PANE + ".nChosen") == 0
    rig.click(*row(rig, os.path.join(d, "a.png")))
    rig.wait_probe(PANE + ".nChosen", 1, 5)
    # or by a box, drawn from the margin beside one to the other
    one, other = row(rig, os.path.join(d, "a.png")), row(rig, os.path.join(d, "B.PNG"))
    margin = rig.probe("(p => Math.round(p.view.itemAtIndex(0).width / 2 + p.gapL / 2))(%s)" % PANE)
    rig.drag((one[0] - margin, one[1]), other)
    rig.wait_probe("Object.keys(%s.chosen).sort()" % PANE, [os.path.join(d, "B.PNG"), os.path.join(d, "a.png")], 5)
    rig.click(*one)
    rig.wait_probe(PANE + ".nChosen", 1, 5)
    rig.key("ctrl+a")
    rig.wait_probe(item("pickerSummary") + ".text", "2 files", 5)
    rig.key("Return")
    a = asker.answer(2)
    assert sorted(a["paths"]) == [os.path.join(d, "B.PNG"), os.path.join(d, "a.png")], a

    # by type: the script with no ending is text by its first bytes
    asker.ask(caller="rig-open", folder=d, kinds=["text/*"])
    assert sorted(names(rig)) == ["note.txt", "other", "run", "sub"], names(rig)
    rig.probe("FilePicker.requests[0].filter = 1")
    rig.wait_for(lambda: len(names(rig)) == 6, 5, what="every file, under Any file")
    # a whole path typed: the cursor on it, and Enter takes it
    rig.click(*row(rig, os.path.join(d, "run")))
    chord_type(rig, ["ctrl"], "l", os.path.join(d, "note.txt"))
    rig.wait_probe(PANE + ".currentPath", os.path.join(d, "note.txt"), 5)
    rig.key("Return")
    a = asker.answer(3)
    assert a["path"] == os.path.join(d, "note.txt"), a
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_picker_folder(rig):
    """A folder: no files listed; Enter goes in, Ctrl+Enter takes the one
    on show, and a click on a folder marks it to be taken."""
    mark = rig.mark()
    d = folder(rig)
    asker = Asker(rig)
    asker.ask(caller="rig-folder", folder=d, mode="folder")
    assert sorted(names(rig)) == ["other", "sub"], names(rig)
    rig.click(*row(rig, os.path.join(d, "sub")))
    rig.wait_probe(item("pickerSummary") + ".text", "~/Pictures/pick/sub", 5)
    press(rig, "pickerAccept")
    assert asker.answer(1)["path"] == os.path.join(d, "sub")
    # (remembered for this caller: it opens on the folder picked)
    asker.ask(caller="rig-folder", mode="folder", start="/")
    assert rig.probe(PANE + ".path") == os.path.join(d, "sub")
    rig.probe(PANE + ".up()")
    rig.wait_probe(PANE + ".model.status + ' ' + %s.path" % PANE, "ready " + d, 5)
    rig.click(*row(rig, os.path.join(d, "other")))
    rig.key("Return")
    rig.wait_probe(PANE + ".path", os.path.join(d, "other"), 5)
    rig.key("ctrl+Return")
    assert asker.answer(2)["path"] == os.path.join(d, "other")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_picker_save(rig):
    """Save: the name comes up with its stem picked, so typing leaves the
    ending; a name with no ending gets it back; a folder made with
    Ctrl+Shift+N; a file of that name is asked about, BACK takes nothing and
    REPLACE says so; a whole path typed is taken; a folder that is not there
    is said."""
    mark = rig.mark()
    d = folder(rig)
    asker = Asker(rig)

    asker.ask(caller="rig-save", mode="save", start=d, name="shot.png")
    press(rig, "pickerName")
    rig.key("ctrl+a")
    rig.type("mine")
    rig.wait_probe(item("pickerSaid") + ".text", "Saves as ~/Pictures/pick/mine.png", 5)
    # a folder made from the name field, and gone into
    chord_type(rig, ["ctrl", "shift"], "n", "fresh")
    rig.wait_for(lambda: os.path.isdir(os.path.join(d, "fresh")), 5, what="the folder made")
    rig.wait_probe(PANE + ".currentPath", os.path.join(d, "fresh"), 5)
    rig.key("Return")
    rig.wait_probe(PANE + ".path", os.path.join(d, "fresh"), 5)
    press(rig, "pickerAccept")
    a = asker.answer(1)
    assert a["path"] == os.path.join(d, "fresh", "mine.png") and a["replace"] is False, a

    # the same caller again: where it saved last
    with open(a["path"], "w") as f:
        f.write("there")
    asker.ask(caller="rig-save", mode="save", start=d, name="mine.png")
    assert rig.probe(PANE + ".path") == os.path.join(d, "fresh")
    press(rig, "pickerName")
    rig.key("Return")
    rig.wait_probe(item("pickerReplace") + " !== null", True, 5)
    assert "is there already" in rig.probe(item("pickerSaid") + ".text")
    # Enter on the question is BACK: nothing is replaced by a key held
    rig.key("Return")
    rig.wait_probe(item("pickerReplace"), None, 5)
    assert len(asker.got()) == 1 and rects(rig)
    rig.key("Return")
    press(rig, "pickerReplace")
    a = asker.answer(2)
    assert a["path"] == os.path.join(d, "fresh", "mine.png") and a["replace"] is True, a

    # a whole path; a folder that is not there; Escape closes nothing
    asker.ask(caller="rig-save", mode="save", start=d, name="mine.png")
    press(rig, "pickerName")
    rig.key("ctrl+a")
    rig.type("~/nowhere/x")
    rig.key("Return")
    rig.wait_probe(item("pickerSaid") + ".text", "No such folder: ~/nowhere", 5)
    rig.key("Escape")
    rig.key("Escape")
    rig.settle(0.4)
    assert rects(rig) and len(asker.got()) == 2, "Escape closed the picker"
    press(rig, "pickerName")
    rig.key("ctrl+a")
    rig.type("~/Pictures/pick/../pick/sub/y")
    rig.key("Return")
    assert asker.answer(3)["path"] == os.path.join(d, "sub", "y.png")
    # `forced`: the writer writes a PNG whatever is typed
    asker.ask(caller="rig-save", mode="save", folder=d, name="z.png", forced=True)
    press(rig, "pickerName")
    rig.key("ctrl+a")
    rig.type("z.jpg")
    rig.key("Return")
    assert asker.answer(4)["path"] == os.path.join(d, "z.jpg.png")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_picker_save_over_as_named(rig):
    """Save: a file picked in the list is saved over under the very name it
    has, though that has no ending, another one or a space at its end: by a
    double click, and by a click and the key. The name typed in after a
    click is a name typed."""
    mark = rig.mark()
    d = folder(rig)
    spaced = os.path.join(d, "spaced.png ")
    with open(spaced, "w") as f:
        f.write("s")
    asker = Asker(rig)
    n = 0
    for path, forced in ((os.path.join(d, "run"), False), (spaced, False), (os.path.join(d, "note.txt"), True)):
        for double in (True, False):
            asker.ask(caller="rig-named", mode="save", folder=d, name="shot.png", forced=forced)
            at = row(rig, path)
            rig.click(*at)
            if double:
                rig.click(*at)
            else:
                rig.wait_probe(item("pickerName") + ".text", os.path.basename(path), 5)
                assert rig.probe(item("pickerSaid") + ".text") == "Saves as ~/Pictures/pick/" + os.path.basename(path)
                press(rig, "pickerAccept")
            rig.wait_probe(item("pickerReplace") + " !== null", True, 5)
            press(rig, "pickerReplace")
            n += 1
            a = asker.answer(n)
            assert a["path"] == path and a["replace"] is True, (path, double, a)
    asker.ask(caller="rig-named", mode="save", folder=d, name="shot.png")
    rig.click(*row(rig, os.path.join(d, "run")))
    press(rig, "pickerName")
    rig.key("ctrl+a")
    rig.type("runs")
    rig.key("Return")
    assert asker.answer(n + 1)["path"] == os.path.join(d, "runs.png")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_picker_save_keeps_a_typed_name(rig):
    """Save: a name typed stays through a click on a folder, and through one
    on the file clicked before it was typed (the list's empty part or a
    folder clicked between, or by touch); a click on another file takes that
    one's name, and with the field emptied so does one on the same file. Its
    own name typed back in, a click makes it that very file again."""
    mark = rig.mark()
    d = folder(rig)
    a, note = os.path.join(d, "a.png"), os.path.join(d, "note.txt")
    asker = Asker(rig)
    asker.ask(caller="rig-typed", mode="save", folder=d, name="shot.png")
    text = item("pickerName") + ".text"

    def typed(name):
        press(rig, "pickerName")
        rig.key("ctrl+a")
        rig.type(name) if name else rig.key("Delete")
        rig.wait_probe(text, name, 5)

    def beside():
        # under the last row
        x, y = row(rig, os.path.join(d, names(rig)[-1]))
        rig.click(x, y + 120)
        rig.wait_probe(PANE + ".nChosen", 0, 5)

    typed("mine")
    rig.click(*row(rig, os.path.join(d, "sub")))
    rig.wait_probe(PANE + ".currentPath", os.path.join(d, "sub"), 5)
    assert rig.probe(text) == "mine", "a folder clicked took the name's place"
    rig.click(*row(rig, a))
    rig.wait_probe(text, "a.png", 5)

    typed("mine")
    rig.click(*row(rig, a))
    rig.settle(0.3)
    assert rig.probe(text) == "mine", "a click on the marked file took the name's place"
    beside()
    rig.click(*row(rig, a))
    rig.wait_probe(PANE + ".nChosen", 1, 5)
    assert rig.probe(text) == "mine", "a second click on the file took the name's place"
    rig.click(*row(rig, os.path.join(d, "sub")))
    rig.wait_probe(PANE + ".currentPath", os.path.join(d, "sub"), 5)
    rig.click(*row(rig, a))
    rig.wait_probe(PANE + ".currentPath", a, 5)
    assert rig.probe(text) == "mine", "the same file clicked after a folder took the name's place"
    # (what a tap on the marked row does)
    rig.probe("%s.clickMark(%s)" % (PANE, json.dumps(a)))
    assert rig.probe(text) == "mine", "a tap on the marked file took the name's place"
    assert rig.probe(item("pickerSaid") + ".text") == "Saves as ~/Pictures/pick/mine.png"

    rig.click(*row(rig, note))
    rig.wait_probe(text, "note.txt", 5)
    typed("")
    beside()
    rig.click(*row(rig, note))
    rig.wait_probe(text, "note.txt", 5)

    # (a file with no ending: its name typed would get one)
    run, said = os.path.join(d, "run"), item("pickerSaid") + ".text"
    rig.click(*row(rig, run))
    rig.wait_probe(said, "Saves as ~/Pictures/pick/run", 5)
    typed("run")
    rig.wait_probe(said, "Saves as ~/Pictures/pick/run.png", 5)
    beside()
    rig.click(*row(rig, run))
    rig.wait_probe(said, "Saves as ~/Pictures/pick/run", 5)
    press(rig, "pickerCancel")
    asker.answer(1)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_picker_answers_once(rig):
    """CANCEL, Ctrl+W, cancel(ticket), the window closed by the compositor
    and a second ask from the same asker each answer once, with a cancel;
    an asker destroyed takes its request and its window with it, uncalled;
    another asker's request stands meanwhile."""
    mark = rig.mark()
    d = folder(rig)
    asker = Asker(rig)

    def cancelled(n):
        a = asker.answer(n)
        rig.settle(0.3)
        assert len(asker.got()) == n and a["ok"] is False and a["paths"] == [], asker.got()

    asker.ask(caller="rig-once", folder=d)
    press(rig, "pickerCancel")
    cancelled(1)
    asker.ask(caller="rig-once", folder=d)
    rig.click(*row(rig, os.path.join(d, "a.png")))
    rig.key("ctrl+w")
    cancelled(2)
    ticket = asker.ask(caller="rig-once", folder=d)
    rig.probe("FilePicker.cancel(%d)" % ticket)
    rig.probe("FilePicker.cancel(%d)" % ticket)
    cancelled(3)
    asker.ask(caller="rig-once", folder=d)
    rig.swaymsg('[title="^%s$"]' % TITLE, "kill")
    cancelled(4)
    # asked again while it is out: the first is a cancel, the second stands
    asker.ask(caller="rig-once", folder=d)
    rig.probe("%s.ask({ caller: 'rig-once', folder: %s })" % (asker.me, json.dumps(d)))
    rig.wait_probe("%s.got.length" % asker.me, 5, 5)
    up(rig)
    # another asker beside it, whose object then goes: its window goes, and
    # the one before is still up
    other = Asker(rig)
    rig.probe("%s.ask({ caller: 'rig-other', folder: %s })" % (other.me, json.dumps(d)))
    rig.wait_for(lambda: len(rects(rig)) == 2, 10, what="two pickers side by side")
    rig.probe("%s.destroy()" % other.me)
    rig.wait_for(lambda: len(rects(rig)) == 1, 10, what="the window of the asker that went")
    assert rig.probe("FilePicker.requests.map(r => r.caller)") == ["rig-once"]
    assert len(asker.got()) == 5
    # (the probe knows one window by a title: the other's went with it)
    rig.probe("FilePicker.cancel(%s.ticket)" % asker.me)
    cancelled(6)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


# (the fake Hyprland has no way to take a window off its list: a rig of its
# own, or later pickers would be found there under these)
@on_rig(group="picker-two")
def check_picker_two_out(rig):
    """Two pickers out at once: each knows its own window in Hyprland's
    list, whatever order that is in, and the one that comes up is the one
    given the keyboard. The number is free again once its window went, and
    the zoom is one for them all."""
    mark = rig.mark()
    d = folder(rig)
    pid = rig.probe("Quickshell.processId")
    first, second = Asker(rig), Asker(rig)
    for a, caller in ((first, "rig-one"), (second, "rig-two")):
        rig.probe("%s.ask({ caller: '%s', folder: %s })" % (a.me, caller, json.dumps(d)))
    rig.wait_for(lambda: len(rects(rig)) == 2, 10, what="two pickers side by side")
    titles = sorted(w["title"] for w in rig.windows() if w["title"].startswith(TITLE))
    assert titles == [TITLE, TITLE + " 2"], titles
    # listed the second one first
    for title in reversed(titles):
        n = len(rig.dispatches())
        address = rig.ctl("client", 2, "org.quickshell", title, pid)
        rig.wait_for(lambda: [x for x in rig.dispatches(n) if "focus" in x], 8, what="the keyboard given to " + title)
        rig.settle(0.4)
        sent = [x for x in rig.dispatches(n) if "focus" in x]
        assert len(sent) == 1 and address in sent[0], (title, address, sent)
    assert rig.probe(WIN + ".zoomKey") == TITLE
    # the first one shut: its number is the next one's
    rig.probe("FilePicker.cancel(%s.ticket)" % first.me)
    rig.wait_for(lambda: len(rects(rig)) == 1, 10, what="the first one to go")
    rig.probe("%s.ask({ caller: 'rig-one', folder: %s })" % (first.me, json.dumps(d)))
    assert rig.probe("FilePicker.requests.map(r => r.number)") == [2, 1]
    # asked again by the same asker, it takes the place of the one before
    rig.probe("%s.ask({ caller: 'rig-one', folder: %s })" % (first.me, json.dumps(d)))
    assert rig.probe("FilePicker.requests.map(r => r.number)") == [2, 1]
    for a in (first, second):
        rig.probe("FilePicker.cancel(%s.ticket)" % a.me)
    gone(rig)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
