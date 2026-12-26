# tools/rig/checks/check_folder_open.py
"""Where a folder opens (files.folders, Files.openFolder). Automatic: the
desktop's default application for folders when its desktop entry says it is
a file manager; an editor that is the default is passed over for a file
manager that is installed; with none, the shell's own (Fuel handling), and
showing a file in its folder puts the cursor on it there. "system" is
xdg-open whatever the default is, "shell" the shell's own whatever is
installed, and a shell.json from before with files.inShell on still means
the shell's own. The desktop entries are the check's own (the rig sees
none of the machine's), each a script that writes down what it was
given."""

import json
import os
import time

from rig import on_rig

RIG = {"group": "folder-open", "env": {"XDG_DATA_DIRS": "/nonexistent"}}

APPS = {"rigeditor": ("Rig editor", "Development;TextEditor;"), "rigfiles": ("Rig files", "System;FileManager;"),
        "rigother": ("Rig other files", "Utility;FileManager;")}


def _opened(rig, name):
    try:
        with open(os.path.join(rig.home, "opened-" + name)) as f:
            return f.read().split("\n")[:-1]
    except OSError:
        return []


def _apps(rig, names, default):
    """Only `names` of APPS open folders, `default` before the rest."""
    apps = os.path.join(rig.dir, "data", "applications")
    os.makedirs(apps, exist_ok=True)
    for name, (title, cats) in APPS.items():
        path = os.path.join(rig.home, "bin-" + name)
        with open(path, "w") as f:
            f.write('#!/bin/sh\nprintf "%%s\\n" "$1" >> "%s"\n' % os.path.join(rig.home, "opened-" + name))
        os.chmod(path, 0o755)
        entry = os.path.join(apps, name + ".desktop")
        if not os.path.exists(entry):
            with open(entry, "w") as f:
                f.write("[Desktop Entry]\nType=Application\nName=%s\nExec=%s %%F\nCategories=%s\nMimeType=inode/directory;\n"
                        % (title, path, cats))
        if os.path.exists(os.path.join(rig.home, "opened-" + name)):
            os.remove(os.path.join(rig.home, "opened-" + name))
    with open(os.path.join(rig.dir, "config", "mimeapps.list"), "w") as f:
        if names:
            f.write("[Default Applications]\ninode/directory=%s.desktop;\n[Added Associations]\ninode/directory=%s\n"
                    % (default, "".join(n + ".desktop;" for n in names)))
    for name in APPS:
        rig.wait_probe("DesktopEntries.byId(%s) !== null" % json.dumps(name), True, 15)


def _folder(rig):
    top = os.path.join(rig.home, "papers")
    os.makedirs(top, exist_ok=True)
    for n in ("a.txt", "b.txt", "c.txt"):
        with open(os.path.join(top, n), "w") as f:
            f.write(n)
    return top


def _shells(rig, top):
    """The shell's own came up on `top`."""
    rig.wait_probe("ShellApps.find('files').isOpen", True, 10)
    rig.wait_probe("(Files.pane?.here?.path ?? '').replace(/\\/$/, '')", top, 10)


def _close(rig):
    rig.ipc("files", "close")
    rig.wait_probe("ShellApps.find('files').isOpen", False, 10)


def _in_app(rig, name, top):
    rig.wait_for(lambda: _opened(rig, name) == [top], 10, what="%s given the folder" % name)
    time.sleep(0.5)
    others = {n: _opened(rig, n) for n in APPS if n != name}
    assert not any(others.values()), others
    assert rig.probe("ShellApps.find('files').isOpen") is False, "the shell's own came up as well"
    assert rig.stub_calls("xdg-open") == [], rig.stub_calls("xdg-open")


def check_folder_opens_in_the_default_file_manager(rig):
    top = _folder(rig)
    _apps(rig, ["rigother", "rigfiles"], "rigfiles")
    assert rig.probe("Config.files.folders") == "auto", rig.probe("Config.files.folders")
    rig.probe("Files.openFolder(%s)" % json.dumps(top))
    _in_app(rig, "rigfiles", top)


def check_folder_passes_over_an_editor(rig):
    top = _folder(rig)
    _apps(rig, ["rigeditor", "rigother"], "rigeditor")
    rig.probe("Files.openFolder(%s)" % json.dumps(top))
    _in_app(rig, "rigother", top)


def check_folders_asked_together_all_open(rig):
    """Two at once, then one as the first are being answered."""
    top = _folder(rig)
    _apps(rig, ["rigfiles"], "rigfiles")
    rig.probe("[%s, %s].forEach(p => Files.openFolder(p))" % (json.dumps(top), json.dumps(rig.home)))
    rig.probe("Files.openFolder(%s)" % json.dumps(top))
    rig.wait_for(lambda: sorted(_opened(rig, "rigfiles")) == sorted([top, rig.home, top]), 10, what="all three opened")


def check_folder_falls_back_to_the_shells(rig):
    """No file manager: with an editor alone, and with nothing at all."""
    top = _folder(rig)
    for names, default in ((["rigeditor"], "rigeditor"), ([], "")):
        _apps(rig, names, default)
        rig.probe("Files.openFolder(%s)" % json.dumps(top))
        try:
            _shells(rig, top)
            assert _opened(rig, "rigeditor") == [], "the editor was given the folder"
            assert rig.stub_calls("xdg-open") == [], rig.stub_calls("xdg-open")
        finally:
            _close(rig)


def check_a_file_is_shown_in_its_folder(rig):
    """Files.reveal: the folder the file is in, the cursor on the file, with
    the window closed and with it open elsewhere."""
    top = _folder(rig)
    _apps(rig, ["rigeditor"], "rigeditor")
    try:
        for name in ("b.txt", "c.txt"):
            rig.probe("Files.reveal(%s)" % json.dumps(os.path.join(top, name)))
            _shells(rig, top)
            rig.wait_probe("Files.pane?.here?.currentPath ?? ''", os.path.join(top, name), 10)
            rig.ipc("files", "open", rig.home)
            rig.wait_probe("(Files.pane?.here?.path ?? '').replace(/\\/$/, '')", rig.home, 10)
    finally:
        _close(rig)


def check_folders_opened_where_told(rig):
    """"system" and "shell", whatever is installed."""
    top = _folder(rig)
    _apps(rig, ["rigfiles"], "rigfiles")
    try:
        rig.probe("Config.files.folders = 'shell'")
        rig.probe("Files.openFolder(%s)" % json.dumps(top))
        _shells(rig, top)
        _close(rig)
        assert rig.stub_calls("xdg-open") == [], rig.stub_calls("xdg-open")
        rig.probe("Config.files.folders = 'system'")
        rig.probe("Files.openFolder(%s)" % json.dumps(top))
        rig.wait_for(lambda: [c["args"] for c in rig.stub_calls("xdg-open")] == [[top]], 10, what="xdg-open given the folder")
        time.sleep(0.5)
        assert rig.probe("ShellApps.find('files').isOpen") is False, "the shell's own came up as well"
        assert _opened(rig, "rigfiles") == [], _opened(rig, "rigfiles")
    finally:
        rig.probe("Config.files.folders = 'auto'")


@on_rig(group="folder-open-before", config={"files": {"inShell": True}})
def check_the_setting_from_before_still_holds(rig):
    top = _folder(rig)
    _apps(rig, ["rigfiles"], "rigfiles")
    # (a rig's shell.json has every default in it; one from before has not
    # heard of files.folders)
    path = os.path.join(rig.dir, "config", "criticality", "shell.json")
    with open(path) as f:
        doc = json.load(f)
    assert doc["files"].pop("folders") == "auto" and doc["files"]["inShell"] is True, doc["files"]
    with open(path + ".new", "w") as f:
        json.dump(doc, f, indent=4)
    os.rename(path + ".new", path)
    rig.wait_probe("Config.files.folders", "shell", 10)
    rig.probe("Files.openFolder(%s)" % json.dumps(top))
    try:
        _shells(rig, top)
        assert _opened(rig, "rigfiles") == [], _opened(rig, "rigfiles")
    finally:
        _close(rig)
