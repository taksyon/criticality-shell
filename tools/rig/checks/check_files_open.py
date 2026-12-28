# tools/rig/checks/check_files_open.py
"""Opening from fuel handling with the pointer: the second press of a
double click opens the row, before the button is let go, and one with a
drag, another row or too long a wait between does not; a file goes
straight to the desktop's application for its kind, and to xdg-open where
that has none or one that does not end in the file."""

import json
import os
import time

RIG = {"group": "files-open", "env": {"XDG_DATA_DIRS": "/nonexistent"}, "size": (1800, 1000)}

PANE = "Files.pane"
HERE = PANE + ".here"


def _rect(rig):
    return rig.wait_for(lambda: [w["rect"] for w in rig.windows() if w["title"] == "Fuel handling"][0], 5, what="the file manager's window")


def _open(rig):
    d = os.path.join(rig.home, "opening")
    os.makedirs(os.path.join(d, "deep", "er"), exist_ok=True)
    for name in ("a.pdf", "b.png"):
        with open(os.path.join(d, name), "w") as f:
            f.write("%PDF-1.4\n")
    rig.ipc("files", "open", d)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    rig.settle(1.0)
    rig.wait_probe(HERE + ".path", d, 5)
    return d


def _row(rig, path):
    rect = _rect(rig)
    at = rig.wait_for(lambda: rig.probe(
        "(p => { const it = p.view.itemAtIndex(p.model.indexOfPath(%s)); return it ? root.spot(it) : null; })(%s)" % (json.dumps(path), HERE)), 5, what="the row of " + path)
    return round(rect[0] + at[0]), round(rect[1] + at[1])


def _double(rig, path):
    """A double click on the row of path; when its second press was."""
    rig.pointer.click(*_row(rig, path), hold=0.04)
    at = time.time()
    rig.pointer.click(hold=0.08)
    return at


def check_second_press_opens(rig):
    mark = rig.mark()
    d = _open(rig)
    deep = os.path.join(d, "deep")
    p = rig.pointer
    try:
        x, y = _row(rig, deep)
        p.click(x, y, hold=0.04)
        p.press()
        try:
            # (the button is still down)
            rig.wait_probe(HERE + ".path", deep, 3)
            rig.wait_probe(HERE + ".model.status", "ready", 3)
        finally:
            p.release()
        rig.settle(0.3)
        assert rig.probe(HERE + ".path") == deep and rig.probe(HERE + ".nChosen") == 0, "the release did something"
        # back, and two clicks too far apart, or on two rows
        rig.probe(HERE + ".goBack()")
        rig.wait_probe(HERE + ".path", d, 5)
        rig.probe(HERE + ".setCurrent(1)")
        rig.settle(0.6)
        p.click(*_row(rig, deep), hold=0.04)
        time.sleep(0.6)
        p.click(hold=0.04)
        rig.settle(0.6)
        assert rig.probe(HERE + ".path") == d, "two slow clicks opened it"
        p.click(*_row(rig, os.path.join(d, "a.pdf")), hold=0.04)
        x, y = _row(rig, deep)
        p.click(x, y, hold=0.04)
        rig.settle(0.6)
        assert rig.probe(HERE + ".path") == d, "clicks on two rows opened one"
        # a pull with the first press, and a click after it
        p.press()
        p.glide(x + 30, y, steps=4)
        p.release()
        p.click(x, y, hold=0.04)
        rig.settle(0.6)
        assert rig.probe(HERE + ".path") == d, "a drag and a click opened it"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("files", "close")


def _app(rig, name, exec_line, kind):
    """A desktop entry that is the default for a kind of file."""
    apps = os.path.join(rig.dir, "data", "applications")
    os.makedirs(apps, exist_ok=True)
    out = os.path.join(rig.home, "got-" + name)
    script = os.path.join(rig.home, "bin-" + name)
    with open(script, "w") as f:
        f.write('#!/bin/sh\nprintf "%%s\\n" "$@" >> "%s"\n' % out)
    os.chmod(script, 0o755)
    with open(os.path.join(apps, name + ".desktop"), "w") as f:
        f.write("[Desktop Entry]\nType=Application\nName=%s\nExec=%s %s\nMimeType=%s;\n" % (name, script, exec_line, kind))
    with open(os.path.join(rig.dir, "config", "mimeapps.list"), "w") as f:
        f.write("[Default Applications]\n%s=%s.desktop;\n" % (kind, name))
    rig.wait_probe("DesktopEntries.byId(%s) !== null" % json.dumps(name), True, 15)
    return out


def check_file_goes_straight_to_its_application(rig):
    mark = rig.mark()
    d = _open(rig)
    pdf = os.path.join(d, "a.pdf")

    def got(path):
        try:
            with open(path) as f:
                return f.read().split("\n")[:-1]
        except OSError:
            return []

    try:
        out = _app(rig, "rigpdf", "%f", "application/pdf")
        rig.wait_probe(HERE + ".model.count", 3, 5)
        pressed = _double(rig, pdf)
        rig.wait_for(lambda: got(out) == [pdf], 5, what="the application given the file: %r" % got(out))
        took = os.stat(out).st_mtime - pressed
        assert rig.stub_calls("xdg-open") == [], rig.stub_calls("xdg-open")
        # one whose command goes on after the file, and a kind nobody opens
        rig.settle(0.6)
        out = _app(rig, "rigodd", "%f --more", "application/pdf")
        _double(rig, pdf)
        rig.wait_for(lambda: [c["args"] for c in rig.stub_calls("xdg-open")] == [[pdf]], 5, what="xdg-open given the file")
        rig.settle(0.6)
        png = os.path.join(d, "b.png")
        _double(rig, png)
        rig.wait_for(lambda: [c["args"] for c in rig.stub_calls("xdg-open")] == [[pdf], [png]], 5, what="xdg-open given the other")
        assert got(out) == []
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("files", "close")
    return "the application had the file %.0f ms after the second press" % (took * 1000)
