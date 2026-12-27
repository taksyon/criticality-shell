# tools/rig/checks/check_settings_window.py
"""The settings window's own parts: the table of every setting keeps its
tick, its filter and its title apart at any width; a tip stays up for as
long as the pointer rests; the Your sounds page, every sound with the
file it plays, where either is changed only after it is said what that does;
and the Panel sounds page, whose table has every sound too and whose muted
list offers them."""

import json
import os
import shutil
import time

from rig import REPO

TITLE = "Shell settings"
RIG = {"group": "settings-window", "timeout": 180,
       "sway_config": ['for_window [title="^%s$"] floating enable, border none' % TITLE, "floating_maximum_size -1 x -1"]}

TOP = "(Object.values(Zoom.open).find(w => w.title === '%s')?.zoomStage ?? null)" % TITLE
REST = (5, 5)


def _open(rig, section, size, scale=1):
    """The window on a section, floating at a size, and its rect."""
    rig.write_config({"appearance": {"fontScale": scale}})
    rig.wait_probe("Config.appearance.fontScale", scale, 15)
    rig.probe("(k => { k.openW = %d; k.openH = %d; return true; })(Windows.keeper('settings'))" % size)
    rig.ipc("settings", "section", section)
    rig.wait_probe(TOP + " !== null", True, 15)
    rig.settle(0.8)
    return _rect(rig)


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
        return found[0] if found else None
    return rig.wait_for(read, 10, what="the settings window")


def _shut(rig):
    rig.move(*REST)
    rig.ipc("settings", "close")
    rig.wait_probe(TOP + " === null", True, 10)


def _item(name, top=TOP):
    return "root.find(%s, 'objectName', %s)" % (top, json.dumps(name))


def _box(rig, name, top=TOP):
    """[x, y, w, h] of an item in the window, or None when it is not up."""
    return rig.probe("(i => { if (!i || !i.visible) return null; const p = i.mapToItem(null, 0, 0); return [p.x, p.y, i.width, i.height]; })(%s)" % _item(name, top))


def _press(rig, name, top=TOP):
    at = rig.wait_for(lambda: rig.spot("objectName", name, top=top), 10, what=name)
    rig.settle(0.2)
    at = rig.spot("objectName", name, top=top)
    x, y = _rect(rig)[:2]
    rig.click(round(x + at[0]), round(y + at[1]))
    rig.settle(0.2)


def _keep(rig, name):
    if os.environ.get("RIG_KEEP_SHOTS") == "1":
        rig.shot(name)


def _apart(a, b):
    return a[0] + a[2] <= b[0] + 0.5 or b[0] + b[2] <= a[0] + 0.5 or a[1] + a[3] <= b[1] + 0.5 or b[1] + b[3] <= a[1] + 0.5


def check_a_change_is_kept_though_the_window_shuts_at_once(rig):
    """A setting changed and the window shut in the same breath: the change
    is in shell.json and in force all the same (what it is written by, a
    moment later, goes with the window)."""
    mark = rig.mark()
    try:
        _open(rig, "bar", (1300, 800))
        assert rig.probe("Config.bar.clickToOpen") is False
        row = ("(top => { const at = i => { if (i.fd !== undefined && i.store !== undefined) return i;"
               " for (const c of i.children) { const f = at(c); if (f) return f; } return null; }; return at(top); })(%s)" % TOP)
        rig.wait_probe(row + " !== null", True, 5)
        rig.probe("(row => { row.store.set('bar.clickToOpen', true); ShellState.settingsOpen = false; return true; })(%s)" % row)
        rig.wait_probe(TOP + " === null", True, 10)
        rig.wait_probe("Config.bar.clickToOpen", True, 5)
        assert rig.read_config()["bar"]["clickToOpen"] is True
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("settings", "close")
        rig.write_config({"bar": {"clickToOpen": False}})


def check_table_tools_reflow(rig):
    """"Only what is off its default" and the filter beside it stand clear
    of the title and of each other, and inside the window, from a wide
    window to the narrowest, at text scale 1 and 1.2: beside the title
    where there is room, else under it."""
    mark = rig.mark()
    rows = set()
    try:
        for scale in (1, 1.2):
            for size in ((1500, 900), (980, 760), (820, 700), (620, 620)):
                rect = _open(rig, "all", size, scale)
                what = "%s (given %s) at text scale %s" % (size, rect[2:], scale)
                rig.wait_for(lambda: _box(rig, "tableChangedOnly"), 5, what="the table's tick")
                rig.settle(0.3)
                got = {n: _box(rig, n) for n in ("tableCount", "tableChangedOnly", "tableFilter")}
                assert all(got.values()), (what, got)
                # (the words as they are, not the room the tick was given)
                need = rig.probe(_item("tableChangedOnly") + ".implicitWidth")
                assert got["tableChangedOnly"][2] >= need - 0.5, "%s: the tick's words are cut: %s of %s" % (what, got["tableChangedOnly"], need)
                assert got["tableFilter"][2] >= 100, (what, got)
                names = list(got)
                for i, a in enumerate(names):
                    for b in names[i + 1:]:
                        assert _apart(got[a], got[b]), "%s: %s lies over %s: %s" % (what, a, b, got)
                for n, b in got.items():
                    assert b[0] >= 0 and b[0] + b[2] <= rect[2] + 0.5, "%s: %s runs out of the window: %s" % (what, n, b)
                rows.add(got["tableChangedOnly"][1] > got["tableCount"][1] + got["tableCount"][3] - 1)
                _keep(rig, "settings-all-%dx%d-%s" % (size[0], size[1], scale))
                _shut(rig)
        assert rows == {True, False}, "never both beside the title and under it: %s" % rows
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig) if rig.probe(TOP + " !== null") else None
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)


def check_tip_stays_while_the_pointer_rests(rig):
    """A tip over a setting's name is still up long after it came (it used
    to go after 12 s), and goes as the pointer leaves."""
    # (a popup is no child of the item it is over: looked for in `data`,
    # which some items will not hand out)
    tip = """(top => { let hit = ''; const walk = i => { let l = []; try { l = Array.from(i.data ?? []); } catch (e) {}
        for (const d of l) { if (!d) continue; if (String(d).startsWith('SetTip')) { if (d.opened) hit = d.text; } else walk(d); } };
        walk(top); return hit; })(%s)""" % TOP
    try:
        x, y = _open(rig, "sounds", (1300, 800))[:2]
        at = rig.wait_for(lambda: rig.spot("text", "Horn", top=TOP), 10, what="the Horn setting")
        rig.click(x + 500, y + 60)
        rig.move(round(x + at[0]) - 1, round(y + at[1]))
        rig.move(round(x + at[0]), round(y + at[1]))
        rig.wait_for(lambda: "sounds.horn" in rig.probe(tip), 5, what="the tip")
        time.sleep(14)
        assert "sounds.horn" in rig.probe(tip), "the tip went with the pointer still there"
        _keep(rig, "settings-tip")
        rig.move(*REST)
        rig.wait_probe(tip, "", 5)
    finally:
        _shut(rig)


# ---- Your sounds -------------------------------------------------------------

ROWS = _item("soundRows")
PAGE = ROWS + ".parent.parent"


def _row(name):
    return _item("sound-" + name, ROWS)


def _sounds(rig, size, scale=1):
    _open(rig, "sounds", size, scale)
    at = rig.wait_for(lambda: rig.spot("text", "Your sounds", top=TOP), 10, what="the page's tab")
    x, y = _rect(rig)[:2]
    rig.click(round(x + at[0]), round(y + at[1]))
    rig.wait_for(lambda: rig.probe(ROWS + ".count") > 80, 10, what="the sounds")


def _find(rig, name):
    """The row brought to the top by the page's search."""
    rig.probe("(f => { f.text = %s; return true; })(%s)" % (json.dumps(name), _item("soundFind")))
    rig.wait_for(lambda: _box(rig, "soundFile", _row(name)), 5, what="the row of " + name)
    rig.settle(0.3)


def _type(rig, text):
    """The box typed over, and Enter: in one run of keys, since the window
    has no keyboard between two, which is the box left."""
    rig.settle(0.3)
    rig._wtype(["-s", "100", "-M", "ctrl", "-s", "25", "-k", "a", "-s", "25", "-m", "ctrl", "-s", "50", "-d", "15", text, "-s", "80", "-k", "Return"])


def _says(rig, name):
    return rig.probe("(i => i ? i.text : '')(%s)" % _item("soundSays", _row(name)))


def check_your_sounds_changes_either(rig):
    """Every sound is listed with the file it plays; the file typed, a file
    given to another sound by changing the key, and DEFAULT, each asked
    about first with what it will do (what it replaces, what else plays
    the file), nothing written until CHANGE IT, one undo each; one of the
    shell's own files stands for another sound by its name alone."""
    mark = rig.mark()
    src = os.path.join(rig.home, "horn.wav")
    shutil.copy(os.path.join(REPO, "assets", "sounds", "bell.wav"), src)
    own = "Config.sounds.own"
    try:
        _sounds(rig, (1300, 800))
        want = sorted(rig.probe("Sounds.played"))
        listed = rig.probe(PAGE + ".names.map(n => [n, %s.playing(n)])" % PAGE)
        assert {n: f for n, f in listed if f} == {n: n + ".wav" for n in want}, listed
        assert sorted(n for n, f in listed if not f) == sorted(rig.probe("Sounds.optional"))
        _keep(rig, "sounds-list")

        # the file, typed: asked, and nothing changed yet
        _find(rig, "ack")
        _press(rig, "soundFile", _row("ack"))
        rig.wait_probe(PAGE + ".editing?.what ?? ''", "file")
        _type(rig, "~/horn.wav")
        rig.wait_probe(PAGE + ".asking?.to ?? ''", "~/horn.wav")
        rig.settle(0.3)
        assert _says(rig, "ack") == "ack will play ~/horn.wav, in place of ack.wav."
        assert rig.probe(own) == {}, "changed before it was agreed to"
        _keep(rig, "sounds-sure")
        _press(rig, "soundLeave", _row("ack"))
        rig.wait_probe(PAGE + ".asking", None)
        assert rig.probe(own) == {} and rig.probe(PAGE + ".playing('ack')") == "ack.wav"
        rig.probe("(%s.ask('ack', 'file', '~/horn.wav'), true)" % PAGE)
        _press(rig, "soundDo", _row("ack"))
        rig.wait_probe(own, {"ack": "~/horn.wav"}, 10)
        rig.wait_probe("Sounds.standing('ack')", "own", 20)

        # one of the shell's own, by its name, which other sounds play
        _find(rig, "bell")
        rig.probe("(%s.ask('bell', 'file', 'alarm'), true)" % PAGE)
        rig.settle(0.3)
        assert _says(rig, "bell") == "bell will play alarm.wav, in place of bell.wav. alarm plays alarm.wav too: they will sound the same.", _says(rig, "bell")
        _press(rig, "soundDo", _row("bell"))
        rig.wait_probe(own, {"ack": "~/horn.wav", "bell": "alarm.wav"}, 10)
        rig.wait_probe("Sounds.standing('bell')", "own", 20)
        made = os.path.join(rig.state_dir, "sounds-own", "bell.wav.from")
        with open(made) as f:
            assert f.read().endswith("/assets/sounds/alarm.wav")

        # the key: ack's file goes to toast-warn, ack back to its own
        _find(rig, "ack")
        _press(rig, "soundKey", _row("ack"))
        rig.wait_probe(PAGE + ".editing?.what ?? ''", "key")
        _type(rig, "toast-warn")
        rig.wait_probe(PAGE + ".asking?.to ?? ''", "toast-warn")
        rig.settle(0.3)
        assert _says(rig, "ack") == "toast-warn will play ~/horn.wav, in place of toast-warn.wav. ack goes back to ack.wav.", _says(rig, "ack")
        _press(rig, "soundDo", _row("ack"))
        rig.wait_probe(own, {"toast-warn": "~/horn.wav", "bell": "alarm.wav"}, 10)
        # one step for undo
        rig.probe("(%s.store.undo(), true)" % PAGE)
        rig.wait_probe(own, {"ack": "~/horn.wav", "bell": "alarm.wav"}, 10)
        # the shell's own file given on: both play it, and it says so
        assert rig.probe("%s.consequence({name: 'scram', what: 'key', to: 'timer'})" % PAGE) == "timer will play scram.wav, in place of timer.wav. scram goes on playing it too."

        # what can't be is said, with no key to do it
        for name, what, to in (("ack", "file", "klaxon.ogg"), ("ack", "key", "nonesuch")):
            rig.probe("(%s.ask(%s, %s, %s), true)" % (PAGE, json.dumps(name), json.dumps(what), json.dumps(to)))
            rig.settle(0.2)
            assert "no sound" in _says(rig, "ack") and to in _says(rig, "ack"), _says(rig, "ack")
            assert _box(rig, "soundDo", _row("ack")) is None

        # DEFAULT: asked as well
        _press(rig, "soundDefault", _row("ack"))
        rig.wait_probe(PAGE + ".asking?.to ?? 'none'", "")
        rig.settle(0.2)
        assert _says(rig, "ack") == "ack will play ack.wav, in place of ~/horn.wav."
        _press(rig, "soundDo", _row("ack"))
        rig.wait_probe(own, {"bell": "alarm.wav"}, 10)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)
        conf = rig.read_config()
        conf.setdefault("sounds", {})["own"] = {}
        with open(rig.config_path + ".tmp", "w") as f:
            json.dump(conf, f, indent=4)
        os.replace(rig.config_path + ".tmp", rig.config_path)
        rig.wait_probe(own, {}, 10)


# ---- Panel sounds ------------------------------------------------------------

EDITOR = "root.find(%s, 'keyLabel', 'Sound')" % TOP
TABLE = _item("mapTable", EDITOR)
# the table's rows on show, top to bottom: [[sound, file], ...]
SHOWN = """(t => { const by = {}; for (const c of t.contentItem.children) if (c.given !== undefined && c.visible) (by[c.row] = by[c.row] ?? ['', ''])[c.column] = c.children[1].text;
    return Object.keys(by).map(Number).sort((a, b) => a - b).map(r => by[r]); })(%s)""" % TABLE


def check_panel_sounds_lists_every_sound(rig):
    """The table of sounds with files of your own has every sound the shell
    plays, one with none chosen showing the file it plays all the same; a
    name typed finds its row; SET gives it a file and the bin its usual one
    back, the table staying where it is; a name that is no sound is not
    taken, nor its usual file as a choice."""
    mark = rig.mark()
    own = "Config.sounds.own"
    try:
        _open(rig, "sounds", (1300, 900))
        rig.wait_probe(EDITOR + " !== null", True, 10)
        names = rig.probe("Sounds.names")
        assert rig.probe(EDITOR + ".keys") == names and rig.probe(TABLE + ".rows") == len(names) > 90, names
        seen = rig.wait_for(lambda: rig.probe(SHOWN), 5, what="the table's rows")
        assert len(seen) >= 8 and [s[0] for s in seen] == names[:len(seen)], seen
        optional = rig.probe("Sounds.optional")
        assert all(f == ("none: a shared sound plays" if n in optional else n + ".wav") for n, f in seen), seen
        _keep(rig, "sounds-panel")

        _press(rig, "mapKey", EDITOR)
        rig._wtype(["-s", "300", "-d", "15", "toast-w", "-s", "300"])
        rig.wait_for(lambda: "toast-warn" in [s[0] for s in rig.probe(SHOWN)], 5, what="the row of toast-warn")
        assert rig.probe(_item("mapSet", EDITOR) + ".enabled") is False, "a name that is no sound can be set"
        rig._wtype(["-d", "15", "arn", "-s", "300"])
        rig.wait_probe(_item("mapValue", EDITOR) + ".text", "toast-warn.wav", 5)
        assert rig.probe(_item("mapDrop", EDITOR) + ".enabled") is False
        at = rig.probe(TABLE + ".contentY")
        assert at > 0

        # its usual file is no choice; another is
        rig.probe("(%s.put('toast-warn', 'toast-warn.wav'), %s.put('nonesuch', 'bell.wav'), true)" % (EDITOR, EDITOR))
        rig.settle(0.8)
        assert rig.probe(own) == {}, rig.probe(own)
        rig.probe("(f => { f.text = 'bell.wav'; return true; })(%s)" % _item("mapValue", EDITOR))
        _press(rig, "mapSet", EDITOR)
        rig.wait_probe(own, {"toast-warn": "bell.wav"}, 10)
        rig.wait_for(lambda: ["toast-warn", "bell.wav"] in rig.probe(SHOWN), 5, what="the file in its row")
        assert rig.probe(TABLE + ".contentY") == at, "the table went from %s to %s" % (at, rig.probe(TABLE + ".contentY"))
        rig.wait_probe("Sounds.standing('toast-warn')", "own", 20)
        _keep(rig, "sounds-panel-set")
        _press(rig, "mapDrop", EDITOR)
        rig.wait_probe(own, {}, 10)
        rig.wait_for(lambda: ["toast-warn", "toast-warn.wav"] in rig.probe(SHOWN), 5, what="its usual file back")
        assert rig.probe(TABLE + ".contentY") == at, "the table went from %s to %s" % (at, rig.probe(TABLE + ".contentY"))
        # stepped to with the arrows, a row comes into view
        for row in (40, 7, len(names) - 1):
            rig.probe("(e => { e.pick(%d); return true; })(%s)" % (row, EDITOR))
            rig.wait_for(lambda: names[row] in [s[0] for s in rig.probe(SHOWN)], 5, what="row %d in view" % row)

        # a map with no list of names to go by has only the rows it has
        rig.probe("((e, t) => { t.contentY = 0; e.names = []; e.map = {a: '1', b: '2'}; return true; })(%s, %s)" % (EDITOR, TABLE))
        rig.wait_probe(SHOWN, [["a", "1"], ["b", "2"]], 5)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_muted_sounds_are_picked_from_a_list(rig):
    """The muted list offers every sound and the starts several share
    (toast-…); typed, the box finds one, Enter adds it and clears the box,
    and a start of no more than that is taken as it is."""
    muted = "Config.sounds.muted"
    box = _item("listOffered")
    try:
        _open(rig, "sounds", (1300, 900))
        rig.wait_probe(box + " !== null", True, 10)
        rows = rig.probe(box + ".rows.map(r => r.v)")
        names = rig.probe("Sounds.names")
        assert set(names) < set(rows) and {"toast-", "geiger-"} < set(rows) - set(names), rows
        assert "osk-" not in rows, "a start only one sound has is offered"
        _press(rig, "listOffered")
        rig._wtype(["-s", "300", "-d", "30", "toast", "-s", "200", "-k", "Return", "-s", "300"])
        rig.wait_probe(muted, ["toast-"], 10)
        assert rig.probe(box + ".editText") == "" and "toast-" not in rig.probe(box + ".rows.map(r => r.v)")
        assert rig.probe("['toast-error', 'toast-ok', 'tick'].map(n => Sounds.allowed(n))") == [False, False, True]
        rig._wtype(["-d", "30", "tick", "-s", "200", "-k", "Return", "-s", "300"])
        rig.wait_probe(muted, ["toast-", "tick"], 10)
        _keep(rig, "sounds-muted")
        # picked with the pointer, then ADD
        rig.probe("(b => { b.activated(b.rows.findIndex(r => r.v === 'bell')); return true; })(%s)" % box)
        _press(rig, "listAdd")
        rig.wait_probe(muted, ["toast-", "tick", "bell"], 10)
    finally:
        _shut(rig)
        rig.write_config({"sounds": {"muted": []}})
        rig.wait_probe(muted, [], 10)


def check_your_sounds_fits_a_narrow_window(rig):
    """At a small window and at text scale 1.2 a row's boxes and keys stay
    in the list, clear of each other (the file under the key where they do
    not fit side by side), and so does the question."""
    try:
        for size, scale in (((1500, 900), 1), ((720, 640), 1), ((720, 640), 1.2)):
            _sounds(rig, size, scale)
            what = "%s at text scale %s" % (size, scale)
            _find(rig, "toast-error")
            rig.probe("(%s.ask('toast-error', 'file', '~/Music/a folder with a long name/another one/a sound file with a long name.ogg'), true)" % PAGE)
            rig.settle(0.4)
            row = _row("toast-error")
            names = ["soundPlay", "soundKey", "soundFile", "soundBrowse", "soundDefault", "soundSure"]
            got = {n: _box(rig, n, row) for n in names}
            assert all(got.values()), (what, got)
            whole = _box(rig, "sound-toast-error")
            for i, a in enumerate(names):
                b = got[a]
                assert b[0] >= whole[0] and b[0] + b[2] <= whole[0] + whole[2] and b[1] + b[3] <= whole[1] + whole[3], "%s: %s runs out of its row: %s" % (what, a, got)
                for c in names[i + 1:]:
                    assert _apart(b, got[c]), "%s: %s lies over %s: %s" % (what, a, c, got)
            assert got["soundFile"][2] >= 150 * scale and got["soundKey"][2] >= 120 * scale, (what, got)
            _keep(rig, "sounds-%dx%d-%s" % (size[0], size[1], scale))
            # asked about a row at the foot of the list: its question comes
            # into view
            rig.probe("(%s.asking = null, true)" % PAGE)
            rig.probe("(f => { f.text = ''; return true; })(%s)" % _item("soundFind"))
            rig.wait_for(lambda: rig.probe(ROWS + ".count") > 80, 5, what="every sound again")
            rig.settle(0.3)
            down = "((l, d) => l.itemAtIndex(l.indexAt(5, l.contentY + l.height - d)).name)(%s, 12)" % ROWS
            last = rig.probe(down)
            rig.probe("(%s.ask(%s, 'file', '~/horn.wav'), true)" % (PAGE, json.dumps(last)))
            rig.settle(0.4)
            sure, seen = _box(rig, "soundSure", _row(last)), _box(rig, "soundRows")
            assert sure[1] + sure[3] <= seen[1] + seen[3] + 1, "%s: the question of %s is out of view: %s in %s" % (what, last, sure, seen)
            _shut(rig)
    finally:
        _shut(rig) if rig.probe(TOP + " !== null") else None
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)
