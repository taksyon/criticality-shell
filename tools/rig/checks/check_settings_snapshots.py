# tools/rig/checks/check_settings_snapshots.py
"""Copies of shell.json to go back to (services/SettingsSnapshots.qml): the
file as it stood is kept, whole, in the state directory before the shell
writes it and when it is changed by hand, one a minute at the most, the
last few; and the settings window's Go back page lists them, says what
going back will change before it does, and keeps the present first."""

import json
import os

TITLE = "Shell settings"
WIN = "Zoom.open['settings']"
TOP = "(Object.values(Zoom.open).find(w => w.title === '%s')?.zoomStage ?? null)" % TITLE
RIG = {"group": "settings-snapshots", "timeout": 180,
       "sway_config": ['for_window [title="^%s$"] floating enable, border none' % TITLE, "floating_maximum_size -1 x -1"]}

S = "SettingsSnapshots"


def _dir(rig):
    return os.path.join(rig.state_dir, "shell-snapshots")


def _copies(rig):
    """The copies on the disk, oldest first: [(name, text)]."""
    try:
        names = sorted(os.listdir(_dir(rig)))
    except OSError:
        return []
    out = []
    for name in names:
        with open(os.path.join(_dir(rig), name)) as f:
            out.append((name, f.read()))
    return out


def _text(rig):
    with open(rig.config_path) as f:
        return f.read()


def _by_hand(rig, text):
    """shell.json written as an editor saves it: a rename over it."""
    with open(rig.config_path + ".hand", "w") as f:
        f.write(text)
    os.replace(rig.config_path + ".hand", rig.config_path)


def _seen(rig):
    """Wait until the shell has read the file as it stands."""
    text = _text(rig)
    rig.wait_probe("%s.seen === %s" % (S, json.dumps(text)), True, 10)
    return text


def _due(rig):
    """As if a minute had passed since the last copy."""
    rig.probe("(%s.keptAt = 0, true)" % S)


def check_a_copy_is_kept_before_the_file_is_changed(rig):
    """The shell about to write shell.json keeps the file as it stood, byte
    for byte, in the state directory first, and nothing beside shell.json.
    Ten more writes in the same minute (a value dragged) make no more
    copies. A minute on, a change made by hand is seen and what the file
    held before it is kept; a file saved that is not JSON has the last that
    was kept at once, and is never kept itself. No more than
    settings.snapshots are kept: the oldest go."""
    mark = rig.mark()
    start = _seen(rig)
    beside = sorted(os.listdir(os.path.dirname(rig.config_path)))
    try:
        assert rig.probe("%s.dir" % S) == _dir(rig)
        assert rig.probe("Config.settings.snapshots") == 12
        had = len(_copies(rig))
        _due(rig)
        # the shell's own write: the copy is there before put() returns
        assert rig.probe("ShellJson.put('toasts.timeout', 4711)") == ""
        copies = _copies(rig)
        assert len(copies) == had + 1, "a write of the shell's kept %d copies, not one" % (len(copies) - had)
        assert copies[-1][1] == start, "the copy is not the file as it stood before the write"
        assert rig.probe("%s.list[0].name" % S) == copies[-1][0]
        rig.wait_probe("Config.toasts.timeout", 4711, 10)
        # a value dragged: ten writes, no more copies
        for n in range(10):
            assert rig.probe("ShellJson.put('toasts.timeout', %d)" % (4720 + n)) == ""
        rig.wait_probe("Config.toasts.timeout", 4729, 10)
        dragged = _seen(rig)
        assert len(_copies(rig)) == had + 1, "a copy for every write of a dragged value: %s" % [c[0] for c in _copies(rig)]
        # a minute on, by hand
        _due(rig)
        doc = json.loads(dragged)
        doc["toasts"]["timeout"] = 4740
        _by_hand(rig, json.dumps(doc, indent=2) + "\n")
        rig.wait_probe("Config.toasts.timeout", 4740, 10)
        rig.wait_for(lambda: len(_copies(rig)) == had + 2, 10, what="a copy of the file from before the change by hand")
        assert _copies(rig)[-1][1] == dragged, "the copy is not the file as it stood before the change by hand"
        by_hand = _seen(rig)
        # not JSON: the last that was is kept at once (no minute has passed)
        _by_hand(rig, by_hand[:-20])
        rig.wait_for(lambda: len(_copies(rig)) == had + 3, 10, what="a copy of the last file that was JSON")
        assert _copies(rig)[-1][1] == by_hand
        _by_hand(rig, by_hand[:-10])
        rig.settle(0.5)
        assert len(_copies(rig)) == had + 3, "a file that is not JSON was kept, or the same one twice"
        _by_hand(rig, by_hand)
        rig.settle(0.3)
        # no more than are asked for
        rig.write_config({"settings": {"snapshots": 3}})
        rig.wait_probe("%s.keep" % S, 3, 10)
        for n in range(4):
            _seen(rig)
            _due(rig)
            assert rig.probe("ShellJson.put('toasts.timeout', %d)" % (4750 + n)) == ""
            rig.wait_probe("Config.toasts.timeout", 4750 + n, 10)
        rig.wait_for(lambda: len(_copies(rig)) == 3, 10, what="three copies left")
        assert rig.probe("%s.list.map(c => c.name)" % S) == [c[0] for c in reversed(_copies(rig))]
        assert json.loads(_copies(rig)[-1][1])["toasts"]["timeout"] == 4752, "the newest copy is not the file before the last write"
        # whole files only, and none beside shell.json
        assert all(n.startswith("shell-") and n.endswith(".json") for n, _ in _copies(rig)), os.listdir(_dir(rig))
        assert sorted(os.listdir(os.path.dirname(rig.config_path))) == beside, os.listdir(os.path.dirname(rig.config_path))
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(%s.keptAt = Date.now(), true)" % S)
        _by_hand(rig, start)
        rig.wait_probe("%s.seen === %s" % (S, json.dumps(start)), True, 10)


def _open(rig, size, scale):
    rig.write_config({"appearance": {"fontScale": scale}})
    rig.wait_probe("Config.appearance.fontScale", scale, 15)
    rig.probe("(k => { k.openW = %d; k.openH = %d; return true; })(Windows.keeper('settings'))" % size)
    rig.ipc("settings", "section", "panels")
    rig.wait_probe(TOP + " !== null", True, 15)
    rig.probe("(%s.shows.goTo('snapshots'), true)" % WIN)
    rig.wait_probe("%s.shows.custom" % WIN, "snapshots", 5)
    rig.settle(0.6)
    return rig.wait_for(lambda: [w["rect"] for w in rig.windows() if w["title"] == TITLE][0], 10, what="the settings window")


def _box(rig, item):
    return rig.probe("(i => { if (!i || !i.visible) return null; const p = i.mapToItem(null, 0, 0); return [p.x, p.y, i.width, i.height]; })(%s)" % item)


def _click(rig, rect, item):
    box = rig.wait_for(lambda: _box(rig, item), 10, what=item)
    rig.click(round(rect[0] + box[0] + box[2] / 2), round(rect[1] + box[1] + box[3] / 2))


def check_going_back_says_what_changes_and_keeps_the_present(rig):
    """The Go back page lists every copy, newest first, with how many
    settings differ from now. Its key asks first: a sheet with each key
    that will change, as it is and as it was. Cancelled, nothing changes.
    Gone through with, the file holds what the copy held, the shell follows
    it, and how it stood is the newest copy, so going back can be gone back
    on; Ctrl+Z undoes it too. The rows and the sheet fit the window at the
    user's text size as well."""
    mark = rig.mark()
    start = _seen(rig)
    try:
        for size, scale in (((1300, 900), 1), ((900, 760), 1.35)):
            what = "at %s, text scale %s" % (size, scale)
            rig.write_config({"toasts": {"timeout": 4801, "charger": False}, "settings": {"snapshots": 12}, "appearance": {"fontScale": scale}})
            rig.wait_probe("Config.toasts.timeout", 4801, 10)
            then = _seen(rig)
            _due(rig)
            assert rig.probe("ShellJson.putAll({'toasts.timeout': 4802, 'toasts.charger': true})") == ""
            rig.wait_probe("Config.toasts.timeout", 4802, 10)
            now = _seen(rig)
            copies = _copies(rig)
            assert copies[-1][1] == then
            rect = _open(rig, size, scale)
            page = "root.find(%s, 'objectName', 'snapshotList')" % TOP
            rig.wait_probe("%s.count" % page, len(copies), 10)
            first = "%s.itemAtIndex(0)" % page
            assert rig.probe("%s.modelData.name" % first) == copies[-1][0], "the newest copy is not the first row"
            assert rig.probe("root.find(%s, 'objectName', 'snapshotDiffers').text" % first) == "2 settings differ", rig.probe("root.find(%s, 'objectName', 'snapshotDiffers').text" % first)
            row, key = _box(rig, first), _box(rig, "root.find(%s, 'objectName', 'snapshotBack')" % first)
            assert key[0] >= row[0] and key[0] + key[2] <= row[0] + row[2] and row[0] + row[2] <= rect[2], "%s: the row's key runs out of it: %s in %s" % (what, key, row)
            assert not rig.probe("root.find(%s, 'objectName', 'snapshotDiffers').truncated" % first), what
            # asked first: what will change
            _click(rig, rect, "root.find(%s, 'objectName', 'snapshotBack')" % first)
            # (a sheet is the desk's own, not an item among its children)
            pop = "(d => { for (let i = 0; i < d.data.length; i++) if (d.data[i].objectName === 'settingsGoBack') return d.data[i]; return null; })(%s.shows)" % WIN
            rig.wait_probe("%s.opened" % pop, True, 5)
            differs = rig.probe("%s.differs" % pop)
            assert sorted(d["key"] for d in differs) == ["toasts.charger", "toasts.timeout"], differs
            assert {d["key"]: (d["now"], d["then"]) for d in differs}["toasts.timeout"] == (4802, 4801), differs
            assert "2 settings change" in rig.probe("root.find(%s.contentItem, 'objectName', 'goBackSays').text" % pop)
            assert rig.probe("root.find(%s.contentItem, 'objectName', 'goBackChanges').count" % pop) == 2
            box = rig.probe("[%s.x, %s.y, %s.width, %s.height]" % (pop, pop, pop, pop))
            assert box[0] >= 0 and box[1] >= 0 and box[0] + box[2] <= rect[2] and box[1] + box[3] <= rect[3], "%s: the sheet runs out of the window: %s in %s" % (what, box, rect)
            # cancelled: nothing changes
            rig.key("Escape")
            rig.wait_probe("%s.opened" % pop, False, 5)
            assert _text(rig) == now and len(_copies(rig)) == len(copies)
            assert rig.probe(TOP + " !== null"), "Escape shut the window"
            # gone through with
            _click(rig, rect, "root.find(%s, 'objectName', 'snapshotBack')" % first)
            rig.wait_probe("%s.opened" % pop, True, 5)
            _click(rig, rect, "root.find(%s.contentItem, 'objectName', 'goBackDo')" % pop)
            rig.wait_probe("%s.opened" % pop, False, 5)
            rig.wait_probe("[Config.toasts.timeout, Config.toasts.charger]", [4801, False], 10)
            rig.wait_for(lambda: json.loads(_text(rig)) == json.loads(then), 10, what="shell.json as the copy had it")
            after = _copies(rig)
            assert len(after) == len(copies) + 1 and after[-1][1] == now, "how it stood was not kept before going back"
            rig.wait_probe("%s.count" % page, len(after), 10)
            assert rig.probe("root.find(%s, 'objectName', 'snapshotDiffers').text" % first) == "2 settings differ"
            assert rig.probe("root.find(%s.itemAtIndex(1), 'objectName', 'snapshotDiffers').text" % page) == "as it is now"
            # and undone
            book = "root.find(%s, 'objectName', 'snapshotList').parent.store" % TOP
            assert rig.probe("%s.canUndo" % book) is True
            rig.probe("(%s.undo(), true)" % book)
            rig.wait_probe("[Config.toasts.timeout, Config.toasts.charger]", [4802, True], 10)
            rig.wait_for(lambda: json.loads(_text(rig)) == json.loads(now), 10, what="shell.json as it was before going back")
            if os.environ.get("RIG_KEEP_SHOTS") == "1":
                rig.shot("settings-go-back-%s" % scale)
            rig.move(5, 5)
            rig.ipc("settings", "close")
            rig.wait_probe(TOP + " === null", True, 10)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        if rig.probe(TOP + " !== null"):
            rig.ipc("settings", "close")
            rig.wait_probe(TOP + " === null", True, 10)
        rig.probe("(%s.keptAt = Date.now(), true)" % S)
        _by_hand(rig, start)
        rig.wait_probe("Config.appearance.fontScale", json.loads(start)["appearance"]["fontScale"], 15)
