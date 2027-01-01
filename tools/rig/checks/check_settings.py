# tools/rig/checks/check_settings.py
"""Settings and config: shell.json written, read, edited, locked and broken;
the settings schema against Config; where state goes; and the docs against
the source."""

import copy
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

from rig import REPO, SAFETY, RigError, Skip, static

# A rig of its own (`group`): these checks rewrite shell.json whole, make
# it read-only and break it, and no other suite should meet that on a
# shell it shares. The checks of the docs at the end need no rig (@static).
RIG = {"group": "settings"}

# services/ShellJson.qml putAll: cfg.reload() followed by cfg.text() gives
# the text of an earlier read, so a write starts from an older shell.json
BUG_STALE = "services/ShellJson.qml putAll works from a text of shell.json it read earlier, not from the file as it is"

# top-level keys these checks add to shell.json and take out again
JUNK = ("zzRig", "zzOutside")

# The settings window, tiled by sway: its own Store is worked by the
# pointer, as you would, on the controls where they stand.
WINDOW_TITLE = "Shell settings"
WINDOW = "Zoom.open['settings']"
# the bar section's first page: the switch of "Click to open panels"
CLICK_TO_OPEN_SWITCH = "root.find(%s.shows.rows['bar.clickToOpen'], 'objectName', 'fieldControl')" % WINDOW

# IPC targets of the QML that docs/crit-shell.txt does not list: the rig's
# own probe (modules/rig/RigProbe.qml), not in a normal session, and the
# app's end of an app process's line to the core; and the one function that
# is the core's end of it. The page's list is made by tools/check-ipc.py,
# which keeps the same out (OFF_PAGE, OFF_PAGE_CALLS).
IPC_PERMANENT = ("rig", "app")
IPC_PERMANENT_CALLS = (("app-host", "say"),)

# Files whose first line (after a shebang) is not the comment with their
# path. None on HEAD.
PATH_COMMENT_KNOWN = ()

# How the first-line comment is written, by the file's name or ending.
COMMENT_BY_NAME = {"CMakeLists.txt": "# %s", "Makefile": "# %s", "PKGBUILD": "# %s", ".gitignore": "# %s"}
COMMENT_BY_END = {
    ".qml": "// %s", ".js": "// %s", ".cpp": "// %s", ".h": "// %s", ".hpp": "// %s", ".c": "// %s",
    ".py": "# %s", ".sh": "# %s", ".nix": "# %s", ".install": "# %s", ".cmake": "# %s", ".lua": "-- %s",
    ".portal": "# %s", ".in": "# %s", ".mk": "# %s", ".frag": "// %s", ".vert": "// %s",
    ".css": "/* %s */", ".md": "<!-- %s -->", ".xml": "<!-- %s -->", ".desktop": "# %s",
}
# Files that cannot carry a comment: pictures, sounds, compiled shaders,
# JSON, and data
# read a line at a time by the shell or by other programs (the scheme
# and word lists, the emoji tables, the man page, the licences, makepkg's
# .SRCINFO). Regular expressions on the repo-relative path.
NO_COMMENT = (
    r"\.(png|wav|json|lock|tsv|qsb)$",
    r"(^|/)\.SRCINFO$",
    r"^LICENSE$",
    r"^assets/scheme/[\w-]+\.txt$",
    r"^assets/words/[\w-]+\.txt$",
    r"^assets/docs/[\w.-]+\.txt$",
    r"^docs/crit-shell\.txt$",
)

# ---- helpers ---------------------------------------------------------------

# walks a dotted key down Config: [found, is an object of its own, value]
WALK = ("(k => { let o = Config; for (const p of k.split('.')) {"
        " if (o === undefined || o === null || typeof o !== 'object' || !(p in o)) return [false, false, null];"
        " o = o[p]; }"
        " const q = o instanceof QtObject; return [true, q, q ? null : o]; })")

# the settings window's Schema.qml, made for a moment: every field with
# what its key is in Config
SCHEMA_EXPR = ("(() => { const walk = " + WALK + ";"
               " const s = Qt.createComponent('qs.modules.settings', 'Schema').createObject(null);"
               " const out = s.fields.map(f => [f.k, f.kind, f.d].concat(walk(f.k)));"
               " s.destroy(); return out; })()")


def stale_write(now, changes, earlier):
    """The signature of BUG_STALE: the file `now` is one of the `earlier`
    states of shell.json with `changes` laid on it, so a write started
    from an old text and what was written since is lost."""
    return any(now == with_changes(old, changes) for old in earlier)


def schema(rig):
    """Every field of modules/settings/Schema.qml as the running shell has
    it: [{k, kind, d, found, object, value}], value being Config's."""
    rows = rig.probe(SCHEMA_EXPR)
    return [dict(zip(("k", "kind", "d", "found", "object", "value"), row)) for row in rows]


def at(doc, key, default=None):
    """The value at a dotted key of a parsed shell.json, or default."""
    node = doc
    for part in key.split("."):
        if not isinstance(node, dict) or part not in node:
            return default
        node = node[part]
    return node


def has(doc, key):
    missing = object()
    return at(doc, key, missing) is not missing


def nest(changes):
    """{"a.b": 1} as {"a": {"b": 1}}."""
    out = {}
    for key, value in changes.items():
        node = out
        parts = key.split(".")
        for part in parts[:-1]:
            node = node.setdefault(part, {})
        node[parts[-1]] = value
    return out


def with_changes(doc, changes):
    """A copy of doc with the dotted keys set, as ShellJson.putAll does it."""
    out = copy.deepcopy(doc)
    for key, value in changes.items():
        node = out
        parts = key.split(".")
        for part in parts[:-1]:
            if not isinstance(node.get(part), dict):
                node[part] = {}
            node = node[part]
        node[parts[-1]] = value
    return out


def file_text(rig):
    with open(rig.config_path) as f:
        return f.read()


def write_text(rig, text, in_place=False):
    """shell.json with exactly this text: put in its place whole (as an
    editor that saves through a rename), or written over the old file."""
    if in_place:
        with open(rig.config_path, "w") as f:
            f.write(text)
        return
    tmp = rig.config_path + ".rig"
    with open(tmp, "w") as f:
        f.write(text)
    os.replace(tmp, rig.config_path)


def write_doc(rig, doc, in_place=False):
    """A whole settings file of our own making. It must hold the rig's
    safety keys as they are: nothing here may turn idle, polkit, the
    battery's action or the backlight on."""
    for section, keys in SAFETY.items():
        for key, value in keys.items():
            assert doc.get(section, {}).get(key) == value, "refusing to write %s.%s = %r" % (section, key, doc.get(section, {}).get(key))
            # nor may a machine's own entry of hosts set them
            for name, entry in (doc.get("hosts") or {}).items():
                assert not has(entry, section + "." + key), "refusing to write hosts.%s.%s.%s" % (name, section, key)
    write_text(rig, json.dumps(doc, indent=4, ensure_ascii=False) + "\n", in_place)


def differences(rig):
    """The schema's keys whose value in the running shell is not the one in
    shell.json: [(key, the file's, the shell's)]. A key the file does not
    hold is passed over."""
    doc = rig.read_config()
    return [(f["k"], at(doc, f["k"]), f["value"]) for f in schema(rig) if has(doc, f["k"]) and at(doc, f["k"]) != f["value"]]


def wait_live(rig, timeout=20):
    """Until the shell has every value of shell.json."""
    def same():
        diff = differences(rig)
        assert not diff, "the shell has not followed shell.json: %s" % diff[:5]
        return True
    rig.wait_for(same, timeout, interval=0.3, what="the shell to follow shell.json")


def put(rig, key, value):
    """ShellJson.put through the probe; what it answered ("" is done)."""
    return rig.probe("ShellJson.put(%s, %s)" % (json.dumps(key), json.dumps(value)))


def put_all(rig, changes):
    return rig.probe("ShellJson.putAll(%s)" % json.dumps(changes))


def put_back(rig, text, used_put=False):
    """Leave shell.json as it was found, writable, with the shell following
    it and no toast of ours up.

    used_put: ShellJson was written through. It works from the text it
    read at its last call, not from the file as it is now (see
    check_put_keeps_outside_edits), so it is given the old values too, or
    its next put anywhere would bring this check's values back."""
    folder = os.path.dirname(rig.config_path)
    os.chmod(folder, 0o755)
    if os.path.exists(rig.config_path):
        os.chmod(rig.config_path, 0o644)
    write_text(rig, text)
    if used_put:
        doc = json.loads(text)
        expr = "ShellJson.putAll(Object.assign(%s, {%s}))" % (json.dumps(doc), ", ".join("%s: undefined" % name for name in JUNK))
        for _ in range(5):
            why = rig.probe(expr)
            if why == "" and rig.read_config() == doc:
                break
            write_text(rig, text)
            rig.settle(0.3)
        else:
            raise RigError("ShellJson could not be given the old settings back: %r" % why)
        if file_text(rig) != text:
            write_text(rig, text)
    # A save that comes right after another can be missed by the shell
    # (check_quick_saves_are_followed), so the file is saved again until
    # the shell has it.
    for attempt in range(4):
        try:
            wait_live(rig, 6)
            break
        except RigError:
            if attempt == 3:
                raise
            write_text(rig, text, in_place=True)
    rig.probe("Toasts.dismissTitled('Setting not saved')")


def not_saved(rig):
    """The "Setting not saved" toasts that are up: [[title, message, level]].
    (Other toasts may be up: the annunciator reads the machine's journal.)"""
    return [t for t in rig.probe("Toasts.toasts.map(t => [t.title, t.message, t.level])") if t[0] == "Setting not saved"]


def shell_alive(rig, pid):
    """The same shell process still answers."""
    return rig.probe("Quickshell.processId") == pid and os.path.isdir("/proc/%d" % pid)


def settings_window(rig):
    """The settings window's rect, once sway has it."""
    win = rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == WINDOW_TITLE], 15, what="the settings window")[0]
    return win["rect"]


def wait_drawn(rig, timeout=20):
    """Until the settings window has drawn the row of the switch and it
    stands still (the first opening on a new shell takes a while); the
    window's rect then, and where the switch is on the screen. Only that
    row is looked at: a toast over the window's foot keeps moving."""
    last = [None]

    def still():
        rect = settings_window(rig)
        at = rig.probe("(i => { if (!i) return null; const p = i.mapToItem(null, 12, i.height / 2); return [p.x, p.y]; })(%s)" % CLICK_TO_OPEN_SWITCH)
        assert at, "no row for the switch yet"
        x, y = round(rect[0] + at[0]), round(rect[1] + at[1])
        img = rig.image((x - 160, y - 20, 300, 40))
        was, last[0] = last[0], img
        assert len(img.colours(40)) >= 8, "the row is blank"
        assert was is not None and img.diff(was) == 0, "the row is still changing"
        return rect, x, y
    return rig.wait_for(still, timeout, interval=0.5, what="the settings window to be drawn")


def close_settings(rig):
    rig.ipc("settings", "close")
    rig.wait_probe("ShellState.settingsOpen", False)
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == WINDOW_TITLE], 15, what="the settings window to go")


# ---- the schema and Config -------------------------------------------------


def check_schema_keys_are_config_properties(rig):
    """Every key of the settings window's Schema.qml is a value of Config."""
    fields = schema(rig)
    keys = [f["k"] for f in fields]
    assert len(keys) > 300, "the schema has only %d fields" % len(keys)
    twice = sorted(set(k for k in keys if keys.count(k) > 1))
    assert not twice, "keys with two fields: %s" % twice
    unresolved = [f["k"] for f in fields if not f["found"]]
    assert not unresolved, "schema keys that are no property of Config: %s" % unresolved
    whole = [f["k"] for f in fields if f["object"]]
    assert not whole, "schema keys that name a group of settings, not one: %s" % whole
    # the walk does tell a key that is not there
    for bad in ("bar.noSuchSetting", "noSuchSection.enabled", "bar.side.deeper"):
        assert rig.probe(WALK + "(%s)" % json.dumps(bad))[0] is False, bad + " resolved"
    assert rig.probe(WALK + "('bar.side')") == [True, False, rig.read_config()["bar"]["side"]]
    assert rig.probe(WALK + "('bar.clock')")[:2] == [True, True]
    # and the same keys as the defaults file, no more and no fewer
    with open(os.path.join(REPO, "assets", "shell.default.json")) as f:
        default = json.load(f)
    known = set(keys)
    not_in_defaults = [k for k in keys if not has(default, k)]
    assert not not_in_defaults, "schema keys that assets/shell.default.json lacks: %s" % not_in_defaults

    def leaves(node, path):
        for name, value in node.items():
            key = ".".join(path + [name])
            if isinstance(value, dict) and key not in known:
                yield from leaves(value, path + [name])
            else:
                yield key
    no_field = [k for k in leaves(default, []) if k not in known]
    assert not no_field, "keys of assets/shell.default.json with no field in the schema: %s" % no_field


def check_shell_has_the_files_values(rig):
    """What the shell runs with is what the scratch shell.json says, key by
    key, and the schema's default where the file has no key."""
    doc = rig.read_config()
    fields = schema(rig)
    in_file = [f for f in fields if has(doc, f["k"])]
    assert len(in_file) > 300, "only %d of the schema's keys are in the scratch shell.json" % len(in_file)
    wrong = [(f["k"], at(doc, f["k"]), f["value"]) for f in in_file if at(doc, f["k"]) != f["value"]]
    assert not wrong, "%d keys differ (key, file, shell): %s" % (len(wrong), wrong[:10])
    absent = [(f["k"], f["d"], f["value"]) for f in fields if not has(doc, f["k"]) and f["d"] != f["value"]]
    assert not absent, "keys not in the file that are off their default (key, default, shell): %s" % absent[:10]
    # the rig's own settings, read from the same file
    assert rig.probe("Config.path") == rig.config_path
    assert doc["assistant"]["directory"] == rig.work_dir
    assert rig.probe("Config.assistant.directory") == rig.work_dir


# ---- shell.json edited from outside ----------------------------------------

# one of each kind of value, and one three levels down
OUTSIDE_FIRST = {
    "toasts.timeout": 4321,
    "bar.clock.showSeconds": False,
    "closeEffect.caption": "RIG ONE",
    "closeEffect.intensity": 1.5,
    "bar.tray.hidden": ["rig-nothing", "rig-nothing-else"],
}
OUTSIDE_SECOND = {
    "toasts.timeout": 4322,
    "bar.clock.showSeconds": True,
    "closeEffect.caption": "RIG TWO",
    "closeEffect.intensity": 0.5,
    "bar.tray.hidden": [],
}


def check_outside_edit_is_live(rig):
    """shell.json edited by something else is followed at once: saved
    through a rename, and written over in place."""
    text = file_text(rig)
    before = rig.read_config()
    mark = rig.mark()
    pid = rig.probe("Quickshell.processId")
    try:
        for key, value in OUTSIDE_FIRST.items():
            assert has(before, key), key + " is not in the scratch shell.json"
            assert at(before, key) != value, key + " is already " + repr(value)
        # a rename over the file (write_config does that)
        rig.write_config(nest(OUTSIDE_FIRST))
        for key, value in OUTSIDE_FIRST.items():
            rig.wait_probe("Config." + key, value, 10)
        # written over in place, as `echo > file` and some editors do
        doc = with_changes(rig.read_config(), OUTSIDE_SECOND)
        write_doc(rig, doc, in_place=True)
        for key, value in OUTSIDE_SECOND.items():
            rig.wait_probe("Config." + key, value, 10)
        # nothing else moved
        diff = differences(rig)
        assert not diff, "after the edits the shell and the file differ: %s" % diff[:5]
        assert shell_alive(rig, pid), "the shell is another process, or gone"
        errors = rig.log_errors(since=mark)
        assert not errors, errors
    finally:
        put_back(rig, text)


def check_quick_saves_are_followed(rig):
    """Two saves of shell.json with no pause between them, the second
    through a rename: the shell ends up with the second."""
    text = file_text(rig)
    try:
        doc = rig.read_config()
        missed = []
        for i in range(10):
            write_doc(rig, with_changes(doc, {"toasts.timeout": 4400 + 2 * i}), in_place=True)
            write_doc(rig, with_changes(doc, {"toasts.timeout": 4401 + 2 * i}))
            try:
                rig.wait_probe("Config.toasts.timeout", 4401 + 2 * i, 4)
            except RigError:
                missed.append((i + 1, rig.probe("Config.toasts.timeout")))
            rig.settle(0.2)
        said = ("of 10 pairs of saves with no pause (written in place, then replaced through a rename) the shell did not follow"
                " the second save in %d, and stood on older settings 4 s later (round, toasts.timeout it kept): %s" % (len(missed), missed))
        # the known fault is a miss now and then (1 to 3 in 10 were seen);
        # more than half is something else
        assert len(missed) <= 5, said
        if missed:
            raise AssertionError(said)
    finally:
        put_back(rig, text)


def check_removed_key_goes_back_to_default(rig):
    """A key taken out of shell.json goes back to its default, live
    (docs/config.md: what is left out keeps the default; edits apply live)."""
    text = file_text(rig)
    default = [f["d"] for f in schema(rig) if f["k"] == "toasts.timeout"][0]
    try:
        rig.write_config({"toasts": {"timeout": 4321}})
        rig.wait_probe("Config.toasts.timeout", 4321, 10)
        doc = rig.read_config()
        del doc["toasts"]["timeout"]
        # a second change in the same save says when the file was read again
        doc["toasts"]["charger"] = not doc["toasts"]["charger"]
        write_doc(rig, doc)
        rig.wait_probe("Config.toasts.charger", doc["toasts"]["charger"], 10)
        rig.settle(0.5)
        now = rig.probe("Config.toasts.timeout")
        if now == 4321:
            raise AssertionError("toasts.timeout was 4321 in shell.json, the key was taken out of the file, and the running shell kept 4321"
                           " and did not go back to the default %r (the file was read again: toasts.charger changed with the same save)" % (default,))
        assert now == default, "with the key taken out of the file toasts.timeout became %r: neither the default %r nor the old 4321" % (now, default)
    finally:
        put_back(rig, text)


# ---- ShellJson: the shell's own writes -------------------------------------


def check_put_writes_and_reads_back(rig):
    """ShellJson.put and putAll write the value to the scratch shell.json,
    the shell follows it, and the rest of the file stays as it was."""
    text = file_text(rig)
    mark = rig.mark()
    bugs = []
    try:
        first = rig.read_config()
        assert first["toasts"]["timeout"] != 4100
        assert put(rig, "toasts.timeout", 4100) == "", "put did not answer \"\""
        # written before put() returns (blockWrites)
        assert rig.read_config()["toasts"]["timeout"] == 4100, "the file does not hold the value put"
        rig.wait_probe("Config.toasts.timeout", 4100, 10)
        written = file_text(rig)
        assert written.startswith('{\n    "') and written.endswith("}\n"), "not written as four-space JSON: %r ... %r" % (written[:20], written[-10:])

        # several at once, one of them under a key the shell does not know
        before = rig.read_config()
        changes = {"bar.clock.showSeconds": not before["bar"]["clock"]["showSeconds"], "toasts.charger": not before["toasts"]["charger"],
                   "zzRig.deep.er": [1, {"a": None}, "three"]}
        assert put_all(rig, changes) == "", "putAll did not answer \"\""
        after = rig.read_config()
        for key, value in changes.items():
            assert at(after, key) == value, "%s is %r in the file, not %r" % (key, at(after, key), value)
        rig.wait_probe("Config.bar.clock.showSeconds", changes["bar.clock.showSeconds"], 10)
        rig.wait_probe("Config.toasts.charger", changes["toasts.charger"], 10)
        expected = with_changes(before, changes)
        # (compared as text, so the order of the keys counts too)
        if json.dumps(after) != json.dumps(expected):
            # the known fault and no other: the write started from the
            # file of before the put
            assert stale_write(after, changes, [first]), "putAll wrote something else than its keys over the file: %s" % (
                [k for k in set(after) | set(expected) if after.get(k) != expected.get(k)],)
            bugs.append("putAll right after a put wrote from the file of before that put: toasts.timeout is %r in the file (4100 was put)"
                        % at(after, "toasts.timeout"))

        # a later write keeps the key the shell does not know
        assert put(rig, "toasts.timeout", 4200) == ""
        last = rig.read_config()
        assert last["toasts"]["timeout"] == 4200
        wanted = with_changes(expected, {"toasts.timeout": 4200})
        if json.dumps(last) != json.dumps(wanted):
            assert stale_write(last, {"toasts.timeout": 4200}, [first, before, after]), "put wrote something else than its key over the file: %s" % (
                [k for k in set(last) | set(wanted) if last.get(k) != wanted.get(k)],)
            bugs.append("a put right after a putAll wrote from an older file and dropped what that wrote: zzRig is %r in the file" % (last.get("zzRig"),))
        rig.wait_probe("Config.toasts.timeout", 4200, 10)
        assert not_saved(rig) == [], not_saved(rig)
        errors = rig.log_errors(since=mark)
        assert not errors, errors
        if bugs:
            raise AssertionError("; ".join(bugs))
    finally:
        put_back(rig, text, used_put=True)


def check_put_keeps_outside_edits(rig):
    """ShellJson.put changes its one key in the file as the file is now: a
    value another writer changed (the settings window, an editor) and keys
    the shell does not know stay."""
    text = file_text(rig)
    try:
        before = rig.read_config()
        outside = {"toasts.timeout": 4321, "bar.zzExtra": "keep", "zzOutside": {"a": [1, None]}}
        rig.write_config(nest(outside))
        rig.wait_probe("Config.toasts.timeout", 4321, 10)
        # long after the file changed, so no race with the file's watcher
        rig.settle(1.0)
        charger = not before["toasts"]["charger"]
        assert put(rig, "toasts.charger", charger) == ""
        after = rig.read_config()
        assert after["toasts"]["charger"] is charger, "the file does not hold the value put"
        lost = ["%s is %r, not %r" % (key, at(after, key), value) for key, value in outside.items() if at(after, key) != value]
        if lost:
            # the known fault and no other: the file is the one of before
            # the outside edit, with the key that was put
            assert stale_write(after, {"toasts.charger": charger}, [before]), "put lost the outside edit (%s) and the file is no earlier one either" % "; ".join(lost)
            raise AssertionError("ShellJson.put(\"toasts.charger\") a second after shell.json was edited from outside wrote the file without that edit"
                           " (%s): it writes from the text it read at an earlier call, not from the file as it is" % "; ".join(lost))
        assert after == with_changes(with_changes(before, outside), {"toasts.charger": charger}), "more than toasts.charger changed"
    finally:
        put_back(rig, text, used_put=True)


def check_put_leaves_an_empty_or_unreadable_file(rig):
    """ShellJson.put says why and writes nothing when shell.json is empty
    (one being written in place) or cannot be read; with no file at all it
    makes one."""
    text = file_text(rig)
    try:
        write_text(rig, "")
        rig.settle(0.5)
        why = put(rig, "toasts.timeout", 4110)
        assert why == "shell.json is empty" and file_text(rig) == "", "on an empty shell.json put answered %r and left %r" % (why, file_text(rig)[:200])
        write_text(rig, text)
        os.chmod(rig.config_path, 0o200)
        try:
            why = put(rig, "toasts.timeout", 4111)
        finally:
            os.chmod(rig.config_path, 0o644)
        assert why.startswith("shell.json can't be read") and file_text(rig) == text, "on an unreadable shell.json put answered %r and left %r" % (why, file_text(rig)[:200])
        os.remove(rig.config_path)
        why = put(rig, "toasts.timeout", 4112)
        assert why == "" and json.loads(file_text(rig)) == {"toasts": {"timeout": 4112}}, "with no shell.json put answered %r" % why
    finally:
        put_back(rig, text, used_put=True)


def check_lost_sections_go_back_to_default(rig):
    """A section that becomes something else than a section, and a file
    taken away, put the keys they held back to their defaults, live."""
    text = file_text(rig)
    default = [f["d"] for f in schema(rig) if f["k"] == "toasts.timeout"][0]
    try:
        rig.write_config({"toasts": {"timeout": 4321}})
        rig.wait_probe("Config.toasts.timeout", 4321, 10)
        doc = rig.read_config()
        doc["toasts"] = 5
        write_doc(rig, doc)
        rig.wait_probe("Config.toasts.timeout", default, 10)
        doc["toasts"] = {"timeout": 4322}
        write_doc(rig, doc)
        rig.wait_probe("Config.toasts.timeout", 4322, 10)
        os.remove(rig.config_path)
        rig.wait_probe("Config.toasts.timeout", default, 10)
    finally:
        put_back(rig, text)


def check_put_refuses_a_broken_file(rig):
    """ShellJson.put says why and writes nothing when shell.json is not a
    JSON object (services/ShellJson.qml putAll)."""
    text = file_text(rig)
    good = json.loads(text)
    bugs = []
    try:
        # (another value each time: a put of the value ShellJson already
        # holds writes nothing)
        for value, broken, answer in ((4100, text[: len(text) // 2], "shell.json isn't JSON"), (4101, "[1, 2]\n", "shell.json isn't a JSON object")):
            write_text(rig, broken)
            rig.settle(1.0)
            why = put(rig, "toasts.timeout", value)
            now = file_text(rig)
            if why.startswith(answer) and now == broken:
                continue
            # the known fault and no other: it answered "" and wrote the
            # good settings it held, with the key that was put, over the
            # broken file. Any other answer or file fails the check.
            try:
                held = json.loads(now)
            except ValueError:
                held = None
            assert why == "" and isinstance(held, dict) and stale_write(held, {"toasts.timeout": value}, [good]), (
                "ShellJson.put on a shell.json holding %r answered %r (wanted %r...) and left the file as %r" % (broken[-30:], why, answer, now[:200]))
            bugs.append("on a shell.json holding %r it answered %r (wanted %r...) and wrote a whole settings file over it" % (broken[-30:], why, answer))
        if bugs:
            raise AssertionError("ShellJson.put: " + "; ".join(bugs))
    finally:
        put_back(rig, text, used_put=True)


def check_read_only_file_raises_a_toast(rig):
    """A shell.json that cannot be written: the "Setting not saved" toast,
    a line in the log, the file as it was, and the shell still up."""
    if os.geteuid() == 0:
        raise Skip("root writes read-only files")
    text = file_text(rig)
    pid = rig.probe("Quickshell.processId")
    mark = rig.mark()
    try:
        assert rig.probe("Config.toasts.enabled") is True
        assert not_saved(rig) == [], not_saved(rig)
        os.chmod(rig.config_path, 0o444)
        os.chmod(os.path.dirname(rig.config_path), 0o555)
        put(rig, "toasts.timeout", 4100)
        up = rig.wait_for(lambda: not_saved(rig), 10, what="the Setting not saved toast")
        assert up[0][1].startswith("shell.json can't be written: "), up
        assert up[0][2] == "error", up
        assert file_text(rig) == text, "the read-only file changed"
        assert rig.probe("Config.toasts.timeout") == json.loads(text)["toasts"]["timeout"]
        rig.wait_for(lambda: "couldn't write " + rig.config_path in rig.log(mark), 10, what="the warning in the log")
        assert shell_alive(rig, pid), "the shell is another process, or gone"
        errors = rig.log_errors(since=mark)
        assert not errors, errors
        # writable again, a put goes through
        os.chmod(os.path.dirname(rig.config_path), 0o755)
        os.chmod(rig.config_path, 0o644)
        rig.probe("Toasts.dismissTitled('Setting not saved')")
        assert put(rig, "toasts.timeout", 4200) == ""
        assert rig.read_config()["toasts"]["timeout"] == 4200
        rig.wait_probe("Config.toasts.timeout", 4200, 10)
        rig.settle(0.5)
        assert not_saved(rig) == [], not_saved(rig)
    finally:
        put_back(rig, text, used_put=True)


# ---- the settings window's own path ----------------------------------------


def check_window_change_is_written(rig):
    """A switch clicked in the settings window is written to shell.json with
    nothing else changed (keys the shell does not know stay), the shell
    follows, and Undo puts it back."""
    text = file_text(rig)
    mark = rig.mark()
    try:
        # keys the shell does not know, written while it runs
        rig.write_config({"bar": {"zzExtra": "keep"}, "zzOutside": {"a": [1, None], "b": {"c": "d"}}})
        before = rig.read_config()
        assert before["bar"]["clickToOpen"] is False and rig.probe("Config.bar.clickToOpen") is False
        rig.ipc("settings", "section", "bar")
        rig.wait_probe("ShellState.settingsOpen", True)
        rect, x, y = wait_drawn(rig)
        rig.click(x, y)
        rig.wait_for(lambda: rig.read_config()["bar"]["clickToOpen"] is True, 10, what="bar.clickToOpen true in shell.json after the click on its switch")
        rig.wait_probe("Config.bar.clickToOpen", True, 10)
        after = rig.read_config()
        expected = with_changes(before, {"bar.clickToOpen": True})
        assert after == expected, "more than bar.clickToOpen changed: %s" % [k for k in set(after) | set(expected) if after.get(k) != expected.get(k)]
        assert after["zzOutside"] == before["zzOutside"] and after["bar"]["zzExtra"] == "keep"
        assert json.dumps(after) == json.dumps(expected), "the keys were put in another order"
        written = file_text(rig)
        assert written.startswith('{\n    "') and written.endswith("}\n"), "not written as four-space JSON"
        # Undo, the first of the tools beside the menus, out of their key
        for name in ("settingsMenuKey", "settingsUndo"):
            at = rig.wait_for(lambda: rig.spot("objectName", name, top=WINDOW + ".zoomStage"), 5, what=name)
            rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))
            rig.settle(0.6)
        rig.wait_for(lambda: rig.read_config()["bar"]["clickToOpen"] is False, 10, what="bar.clickToOpen false again after Undo")
        rig.wait_probe("Config.bar.clickToOpen", False, 10)
        assert json.dumps(rig.read_config()) == json.dumps(before), "Undo did not leave the file as it was"
        errors = rig.log_errors(since=mark)
        assert not errors, errors
    finally:
        if rig.probe("ShellState.settingsOpen"):
            close_settings(rig)
        put_back(rig, text)


# ---- a broken file -----------------------------------------------------------


def check_broken_file_is_survived(rig):
    """A half-written, an empty and a not-an-object shell.json: the shell
    stays up with the settings it had, and follows the file when mended."""
    text = file_text(rig)
    pid = rig.probe("Quickshell.processId")
    mark = rig.mark()
    held = "[Config.toasts.timeout, Config.bar.side, Config.idle.enabled, Config.polkit.enabled, Config.battery.criticalAction, Config.osd.brightness]"
    try:
        # off its default first, so "kept" is not "went back to the default"
        rig.write_config({"toasts": {"timeout": 4321}})
        rig.wait_probe("Config.toasts.timeout", 4321, 10)
        good = rig.read_config()
        want = [4321, good["bar"]["side"], False, False, "", False]
        assert rig.probe(held) == want
        half = json.dumps(with_changes(good, {"toasts.timeout": 1234}), indent=4)
        for name, broken, in_place in (("half written", half[: len(half) // 2], True), ("cut in a string", '{"bar": {"side": "to', False),
                                       ("empty", "", True), ("a list", "[1, 2]\n", False), ("a word", "null\n", False)):
            write_text(rig, broken, in_place)
            rig.settle(1.0)
            assert shell_alive(rig, pid), "the shell did not survive a shell.json that is " + name
            assert rig.probe(held) == want, "with a shell.json that is %s the settings became %s" % (name, rig.probe(held))
        errors = rig.log_errors(since=mark)
        assert not errors, errors
        # mended, with a change: followed again
        write_doc(rig, with_changes(good, {"toasts.timeout": 2222}))
        rig.wait_probe("Config.toasts.timeout", 2222, 10)
        assert shell_alive(rig, pid)
    finally:
        put_back(rig, text)


def check_pointer_speed_reaches_hyprland(rig):
    """pointer.speed goes to Hyprland as input.sensitivity over `hyprctl
    eval` once pointer.setSpeed is on, and not before: off, the config's
    own speed is left alone."""
    import time
    text = file_text(rig)
    mark = rig.mark()

    def sent():
        return [e for e in json.loads(rig.ctl("evals")) if "sensitivity" in e]

    try:
        before = len(sent())
        assert before == 0, "a pointer speed was sent with pointer.setSpeed off: %s" % sent()
        rig.write_config({"pointer": {"setSpeed": True, "speed": -0.4}})
        rig.wait_probe("Config.pointer.speed", -0.4, 10)

        def reached(want):
            got = sent()
            assert "hl.config({ input = { sensitivity = %s } })" % want in got, \
                "no `input.sensitivity = %s` eval reached the fake Hyprland: %s" % (want, got)
            return True

        rig.wait_for(lambda: reached("-0.400"), 10)
        # out of range is held to Hyprland's -1..1
        rig.write_config({"pointer": {"speed": 3}})
        rig.wait_for(lambda: reached("1.000"), 10)
        rig.write_config({"pointer": {"setSpeed": False}})
        rig.wait_probe("Config.pointer.setSpeed", False, 10)
        n = len(sent())
        rig.write_config({"pointer": {"speed": 0.2}})
        rig.wait_probe("Config.pointer.speed", 0.2, 10)
        time.sleep(1)
        assert len(sent()) == n, "a speed was sent with pointer.setSpeed off: %s" % sent()[n:]
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        put_back(rig, text)


def check_pointer_speed_is_sent_as_the_shell_starts(rig):
    """A shell that starts with pointer.setSpeed on sends the speed: a login
    starts Hyprland at its config's own. (Hyprland.usingLua is not known
    yet as services/Hypr.qml is made, which held the first one back.)"""
    text = file_text(rig)
    want = "hl.config({ input = { sensitivity = 0.250 } })"

    def sent():
        return json.loads(rig.ctl("evals")).count(want)

    try:
        rig.write_config({"pointer": {"setSpeed": True, "speed": 0.25}})
        rig.wait_for(lambda: sent() == 1, 10, what="the speed to be sent as it is set")
        rig.restart_shell()
        rig.wait_for(lambda: sent() >= 2, 15, what="the speed to be sent again as the shell starts")
    finally:
        put_back(rig, text)


# ---- state files -------------------------------------------------------------


def check_state_lands_in_the_scratch_dir(rig):
    """The shell keeps its state under the rig's XDG_STATE_HOME and nowhere
    else: where its services point, where a write lands, what it holds open."""
    assert rig.state_dir == os.path.join(rig.env()["XDG_STATE_HOME"], "criticality")
    assert rig.state_dir.startswith(rig.dir + os.sep)
    assert rig.probe("Quickshell.env('XDG_STATE_HOME')") == os.path.dirname(rig.state_dir)
    # every service that names its state directory names this one
    names = ["Apps", "Colours", "Emoji", "Wallpapers", "ShiftLog", "Assistant", "Procedures"]
    dirs = rig.probe("[%s]" % ", ".join(n + ".stateDir" for n in names))
    wrong = [(n, d) for n, d in zip(names, dirs) if d != rig.state_dir]
    assert not wrong, "state directories outside the rig's: %s" % wrong
    # a state write lands there
    try:
        assert rig.ipc("lamps", "set", "rigsettings", "vpn_lock", "ok", "state check") == "lit rigsettings"
        lamps = rig.wait_for(lambda: [l for l in rig.read_state("lamps.json") if l["key"] == "rigsettings"], 10, what="the lamp in lamps.json")
        assert lamps[0]["text"] == "state check", lamps
    finally:
        rig.ipc("lamps", "clear", "rigsettings")
    rig.wait_for(lambda: not [l for l in rig.read_state("lamps.json") if l["key"] == "rigsettings"], 10, what="the lamp out of lamps.json")
    # the files a shell that has started keeps
    there = set(os.listdir(rig.state_dir))
    for name in ("shell.log", "safety.json", "lamps.json"):
        assert name in there, "%s is not in %s: %s" % (name, rig.state_dir, sorted(there))
    # nothing went to the places it would use without XDG_STATE_HOME and
    # XDG_CONFIG_HOME: the rig's HOME holds no file at all
    strays = [os.path.join(d, f) for d, _, fs in os.walk(rig.home) for f in fs]
    assert not strays, "files in the rig's HOME: %s" % strays[:10]
    # and no file it has open for writing is outside the scratch dir
    pid = rig.probe("Quickshell.processId")
    outside, seen = [], 0
    for fd in os.listdir("/proc/%d/fd" % pid):
        try:
            target = os.readlink("/proc/%d/fd/%s" % (pid, fd))
            with open("/proc/%d/fdinfo/%s" % (pid, fd)) as f:
                flags = int(re.search(r"^flags:\s*([0-7]+)", f.read(), re.M).group(1), 8)
        except (OSError, AttributeError):
            continue
        # a path on disk (not a socket, a pipe, a memfd or a deleted file)
        if not target.startswith("/") or target.startswith(("/dev/", "/memfd:", "/dmabuf:")) or target.endswith(" (deleted)"):
            continue
        seen += 1
        if flags & os.O_ACCMODE != os.O_RDONLY and not target.startswith(rig.dir + os.sep):
            outside.append(target)
    assert seen > 0, "no open file of the shell was looked at"
    assert not outside, "files open for writing outside the scratch dir: %s" % sorted(set(outside))


@static
def check_state_paths_follow_xdg():
    """In the source, every path under ~/.local/state is only the fallback
    for an unset XDG_STATE_HOME."""
    bad, seen = [], 0
    for path in source_files((".qml", ".js", ".cpp", ".h", ".hpp", ".sh")):
        with open(os.path.join(REPO, path), errors="replace") as f:
            for n, line in enumerate(f, 1):
                if ".local/state" not in line:
                    continue
                code = line.split("//", 1)[0] if path.endswith((".qml", ".js", ".cpp", ".h", ".hpp")) else line.split("#", 1)[0]
                if ".local/state" not in code:
                    continue
                seen += 1
                if "XDG_STATE_HOME" not in code and "state.isEmpty()" not in "".join(context(path, n, 3)):
                    bad.append("%s:%d: %s" % (path, n, line.strip()[:120]))
    assert seen >= 10, "only %d uses of .local/state found: is the search right?" % seen
    assert not bad, "state paths that do not ask XDG_STATE_HOME first:\n" + "\n".join(bad)


def context(path, line, before):
    with open(os.path.join(REPO, path), errors="replace") as f:
        lines = f.readlines()
    return lines[max(0, line - 1 - before) : line]


# ---- the docs against the source (@static: no rig is started for them) ------


def tracked_files():
    """Every file git has, staged ones too, as repo-relative paths. A link
    is left out: its file is there under its own name (apps/)."""
    try:
        r = subprocess.run(["git", "-C", REPO, "ls-files", "-z"], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired) as e:
        raise Skip("git did not list the files: %s" % e)
    if r.returncode != 0:
        raise Skip("git did not list the files: " + r.stderr.strip()[:200])
    return sorted(p for p in r.stdout.split("\0") if p and os.path.isfile(os.path.join(REPO, p)) and not os.path.islink(os.path.join(REPO, p)))


def source_files(endings):
    return [p for p in tracked_files() if p.endswith(endings) and not p.startswith("tools/rig/")]


def qml_code(text):
    """QML text with its comments and the inside of its strings turned to
    spaces, newlines and offsets kept, so that a brace in a string or a
    comment is not counted. A "" or '' string ends at its line's end."""
    def spaces(m):
        return re.sub(r"[^\n]", " ", m.group(0))

    def inside(m):
        quoted = m.group(0)
        return quoted[0] + re.sub(r"[^\n]", " ", quoted[1:-1]) + quoted[-1]
    pattern = r'//[^\n]*|/\*[\s\S]*?(?:\*/|$)|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'|`(?:\\[\s\S]|[^`\\])*`'

    def blank(m):
        return spaces(m) if m.group(0).startswith("/") else inside(m)
    return re.sub(pattern, blank, text)


def ipc_functions_of(text):
    """{target: [function]} of one QML file's IpcHandlers with a plain
    target, and [the functions of a handler whose target is not]."""
    code = qml_code(text)
    found, unnamed = {}, []
    for m in re.finditer(r"\bIpcHandler\s*\{", code):
        depth, i = 1, m.end()
        while depth and i < len(code):
            depth += {"{": 1, "}": -1}.get(code[i], 0)
            i += 1
        block = text[m.end() : i]
        target = re.search(r'^\s*target:\s*"([^"]+)"', block, re.M)
        # its own functions: those at the block's own depth
        functions, depth = [], 0
        for line in code[m.end() : i].splitlines():
            fn = re.match(r"\s*function\s+(\w+)\s*\(", line)
            if fn and depth == 0:
                functions.append(fn.group(1))
            depth += line.count("{") - line.count("}")
        if target:
            found.setdefault(target.group(1), []).extend(functions)
        else:
            unnamed.append(functions)
    return found, unnamed


def ipc_handlers():
    """Every IpcHandler of the tree's QML, and those services/ShellApps.qml
    makes for its apps' `ipc`: {target: {"file", "functions"}}."""
    found = {}
    for path in source_files((".qml",)):
        with open(os.path.join(REPO, path)) as f:
            text = f.read()
        named, unnamed = ipc_functions_of(text)
        if unnamed and path == "services/ShellApps.qml":
            # (the one the app registry makes for each app's `ipc`)
            for name in re.findall(r'^\s*ipc:\s*"([^"]+)"', text, re.M):
                found.setdefault(name, {"file": path, "functions": []})["functions"] += ["toggle", "open", "close"]
            unnamed = []
        assert not unnamed, "an IpcHandler with no plain target in " + path
        for target, functions in named.items():
            entry = found.setdefault(target, {"file": path, "functions": []})
            entry["functions"] += functions
    return found


def documented_commands():
    """docs/crit-shell.txt, COMMANDS: {target: (the functions its lines
    start with, every word of its lines)}. A command is a line indented by
    four spaces, "target function|function <argument>   what it does"; the
    lines under it, indented further, go on with the same target."""
    with open(os.path.join(REPO, "docs", "crit-shell.txt")) as f:
        text = f.read()
    body = text.split("\nCOMMANDS\n", 1)[1]
    body = re.split(r"\n[A-Z][A-Z ]+\n", body, maxsplit=1)[0]
    # (after the first paragraph, which is prose)
    body = body.split("\n\n", 1)[1]
    found, target = {}, None
    for line in body.splitlines():
        m = re.match(r"^    ([a-z][\w-]*) (.*)$", line)
        if m:
            target = m.group(1)
            named, words = found.setdefault(target, (set(), set()))
            named |= set(re.match(r"[\w|]*", m.group(2)).group(0).split("|"))
            words |= set(re.findall(r"[A-Za-z]\w*", m.group(2)))
        elif line.startswith("     ") and target:
            found[target][1].update(re.findall(r"[A-Za-z]\w*", line))
        elif line.strip():
            target = None
    return found


def ipc_gaps():
    """What the QML has and the page does not: (targets, [(target,
    function)]). Read with parsers of this file's own, apart from
    tools/check-ipc.py's, so that each checks the other."""
    handlers = ipc_handlers()
    assert len(handlers) > 40, "only %d IpcHandler targets found" % len(handlers)
    assert sum(len(h["functions"]) for h in handlers.values()) > 200, "too few IPC functions found"
    docs = documented_commands()
    assert len(docs) > 40, "only %d targets read from docs/crit-shell.txt" % len(docs)
    targets = sorted(t for t in handlers if t not in docs)
    # a function counts when a command line of its target starts with it
    # ("timer pause|resume|reset"), or when its name is a word of that
    # target's lines ("instruments <name>   qrread, qrmake, ...")
    functions = sorted((t, fn) for t, h in handlers.items() if t in docs for fn in h["functions"]
                       if fn not in docs[t][0] and fn not in docs[t][1])
    return handlers, docs, targets, functions


@static
def check_ipc_is_documented():
    """Every IpcHandler target and function of the QML is in
    docs/crit-shell.txt (but those kept off it, IPC_PERMANENT and
    IPC_PERMANENT_CALLS), and the page names no target the QML lacks."""
    handlers, docs, targets, functions = ipc_gaps()
    new_targets = ["%s (%s)" % (t, handlers[t]["file"]) for t in targets if t not in IPC_PERMANENT]
    assert not new_targets, "IPC targets missing from docs/crit-shell.txt: " + ", ".join(new_targets)
    new_functions = ["%s %s (%s)" % (t, fn, handlers[t]["file"]) for t, fn in functions if (t, fn) not in IPC_PERMANENT_CALLS]
    assert not new_functions, "IPC functions missing from docs/crit-shell.txt: " + ", ".join(new_functions)
    gone = sorted(t for t in docs if t not in handlers)
    assert not gone, "docs/crit-shell.txt lists targets the QML does not have: " + ", ".join(gone)
    shown = sorted(t for t in IPC_PERMANENT if t in docs) + ["%s %s" % c for c in IPC_PERMANENT_CALLS if c not in functions]
    assert not shown, "docs/crit-shell.txt lists a target kept off it: " + ", ".join(shown)


def config_doc_rows():
    """docs/config.md: {"section.key": the Default cell} for every row of a
    "| Key | Default |" table, the section being the heading over it
    ("## bar", "### bar.clock"); and the set of those headings."""
    with open(os.path.join(REPO, "docs", "config.md")) as f:
        lines = f.read().splitlines()
    rows, sections, section, in_table = {}, set(), None, False
    for line in lines:
        m = re.match(r"^#{2,4} ([A-Za-z][\w.]*)\s*$", line)
        if m:
            section, in_table = m.group(1), False
            sections.add(section)
            continue
        if line.startswith("#"):
            section, in_table = None, False
            continue
        if not line.startswith("|"):
            in_table = False
            continue
        if re.match(r"^\|\s*Key\s*\|\s*Default\s*\|", line):
            in_table = True
            continue
        m = re.match(r"^\| `([\w.]+)` \| (.*?) \| ", line)
        if m and section and in_table:
            # (a key outside the sections, under a heading of its own: hosts)
            key = section if m.group(1) == section and "." not in section else section + "." + m.group(1)
            rows.setdefault(key, m.group(2).strip())
    return rows, sections


@static
def check_config_keys_are_documented():
    """Every key of assets/shell.default.json has a row in docs/config.md
    with the same default, and the tables name no key that is not there."""
    with open(os.path.join(REPO, "assets", "shell.default.json")) as f:
        default = json.load(f)
    rows, sections = config_doc_rows()
    assert len(rows) > 300, "only %d rows read from docs/config.md" % len(rows)

    # a key is a leaf of the defaults, or a group that has a row of its
    # own (bar.sideSizes, whose default is an object)
    def leaves(node, path):
        for name, value in node.items():
            key = ".".join(path + [name])
            if isinstance(value, dict) and value and key not in rows:
                yield from leaves(value, path + [name])
            else:
                yield key, value
    keys = dict(leaves(default, []))
    assert len(keys) > 300, "only %d keys read from assets/shell.default.json" % len(keys)
    missing = sorted(k for k in keys if k not in rows)
    assert not missing, "%d keys of assets/shell.default.json with no row in docs/config.md: %s" % (len(missing), ", ".join(missing))
    no_section = sorted(s for s in default if s not in sections)
    assert not no_section, "sections with no heading in docs/config.md: " + ", ".join(no_section)
    differ = []
    for key, value in sorted(keys.items()):
        cell = re.match(r"^`(.*)`$", rows[key])
        try:
            said = json.loads(cell.group(1)) if cell else None
        except ValueError:
            said = None
        if not cell or said != value or type(said) is not type(value) and not (isinstance(said, (int, float)) and isinstance(value, (int, float))):
            differ.append("%s: the file has %s, the page says %s" % (key, json.dumps(value), rows[key]))
    assert not differ, "%d defaults differ:\n%s" % (len(differ), "\n".join(differ))
    unknown = sorted(k for k in rows if not has(default, k))
    assert not unknown, "docs/config.md has rows for keys that are not in assets/shell.default.json: " + ", ".join(unknown)


def comment_style(path):
    """How this file's first-line comment is written ("# %s"), None for a
    file that carries none, and "?" for a kind of file with no rule yet."""
    if any(re.search(pattern, path) for pattern in NO_COMMENT):
        return None
    name = os.path.basename(path)
    if name in COMMENT_BY_NAME:
        return COMMENT_BY_NAME[name]
    if path.startswith("assets/pam.d/"):
        return "# %s"
    end = os.path.splitext(name)[1]
    if end in COMMENT_BY_END:
        return COMMENT_BY_END[end]
    with open(os.path.join(REPO, path), "rb") as f:
        if f.read(2) == b"#!":
            return "# %s"
    return "?"


def path_comment_violations():
    """[(path, why)] for every tracked file whose first line is not the
    comment with its path."""
    bad = []
    files = tracked_files()
    assert len(files) > 400, "git lists only %d files" % len(files)
    for path in files:
        style = comment_style(path)
        if style is None:
            continue
        if style == "?":
            bad.append((path, "no rule for this kind of file: give it one in COMMENT_BY_END or NO_COMMENT"))
            continue
        with open(os.path.join(REPO, path), errors="replace") as f:
            first = f.readline().rstrip("\n")
            # a line the file's format wants first: a shebang, PAM's
            # version, XML's declaration, GLSL's #version
            if first.startswith(("#!", "#%PAM", "<?xml", "#version")):
                first = f.readline().rstrip("\n")
        if first != style % path:
            bad.append((path, "starts %r, wanted %r" % (first[:80], style % path)))
    return bad


@static
def check_first_line_path_comments():
    """Every file's first line (after a shebang) is a comment with its
    repo-relative path, but for the kinds that carry no comment
    (NO_COMMENT) and the known ones (PATH_COMMENT_KNOWN)."""
    bad = path_comment_violations()
    found = set(path for path, _ in bad)
    new = ["%s: %s" % pair for pair in bad if pair[0] not in PATH_COMMENT_KNOWN]
    assert not new, "%d files without their path comment:\n%s" % (len(new), "\n".join(new))
    stale = [p for p in PATH_COMMENT_KNOWN if p not in found]
    assert not stale, "PATH_COMMENT_KNOWN is out of date, take out: " + ", ".join(stale)


# ---- settings from one source (tools/check-settings.py) ------------------------

# what tools/check-settings.py reads and writes, copied for a check to change
ONE_SOURCE = ("tools/check-settings.py", "config/Config.qml", "modules/settings/Schema.qml",
              "assets/shell.default.json", "docs/config.md")


def settings_tree(tmp):
    """A copy of ONE_SOURCE under tmp, and a way to run its check-settings
    there: run(*args) gives (exit status, output)."""
    for rel in ONE_SOURCE:
        os.makedirs(os.path.dirname(os.path.join(tmp, rel)), exist_ok=True)
        shutil.copy(os.path.join(REPO, rel), os.path.join(tmp, rel))

    def run(*args):
        r = subprocess.run([sys.executable, "-B", os.path.join(tmp, "tools", "check-settings.py")] + list(args), cwd=tmp,
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
        return r.returncode, r.stdout
    return run


def edit(tmp, rel, old, new):
    path = os.path.join(tmp, rel)
    with open(path) as f:
        text = f.read()
    assert text.count(old) == 1, "%s: %r is not there once" % (rel, old)
    with open(path, "w") as f:
        f.write(text.replace(old, new))


def read(tmp, rel):
    with open(os.path.join(tmp, rel)) as f:
        return f.read()


@static
def check_one_source_makes_the_rest():
    """A setting changed or added in config/Config.qml alone leaves
    check-settings failing until --write, which makes the defaults file
    and the docs' table from it; a field it lacks, or one of the wrong
    kind, fails until Schema.qml is put right; a table row edited by hand
    is made again; and what would let a row slip past (a key or a folded
    group's key with no comment, a table outside the marks, a | in a
    comment) fails or is escaped."""
    with tempfile.TemporaryDirectory() as tmp:
        run = settings_tree(tmp)
        status, out = run()
        assert status == 0, "check-settings fails on the tree as it is:\n" + out

        # a key's comment and default changed: both files stale
        edit(tmp, "config/Config.qml", "                property int toolsDwell: 180\n",
             "                property int toolsDwell: 240\n")
        edit(tmp, "config/Config.qml", "                // How long the pointer rests against an edge before",
             "                // A test: how long the pointer rests against an edge before")
        status, out = run()
        assert status == 1, out
        for rel in ("assets/shell.default.json", "docs/config.md"):
            assert rel + " is not made from config/Config.qml" in out, (rel, out)
        status, out = run("--write")
        assert status == 0, out
        assert json.loads(read(tmp, "assets/shell.default.json"))["border"]["toolsDwell"] == 240
        assert "| `toolsDwell` | `240` | A test: how long the pointer rests" in read(tmp, "docs/config.md")

        # a new key: no field, then a field of the wrong kind, then the right one
        edit(tmp, "config/Config.qml", "                property bool brackets: true\n",
             "                property bool brackets: true\n"
             "                // A new setting of the test's.\n"
             "                property int zzNew: 3\n")
        status, out = run("--write")
        assert status == 1 and "border.zzNew has no field in modules/settings/Schema.qml" in out, out
        edit(tmp, "modules/settings/Schema.qml", 'ck("border.brackets", ',
             'ck("border.zzNew", "New", "A test."),\n                                ck("border.brackets", ')
        status, out = run("--write")
        assert status == 1 and "a check field for border.zzNew, whose type in config/Config.qml is int" in out, out
        edit(tmp, "modules/settings/Schema.qml", 'ck("border.zzNew", "New", "A test.")',
             'sp("border.zzNew", "New", "A test.", 0, 9)')
        status, out = run("--write")
        assert status == 0, out
        assert json.loads(read(tmp, "assets/shell.default.json"))["border"]["zzNew"] == 3
        assert "| `zzNew` | `3` | A new setting of the test's. |" in read(tmp, "docs/config.md")
        status, out = run()
        assert status == 0, out

        # a row of the docs edited by hand: stale, and --write puts it back
        edit(tmp, "docs/config.md", "| `zzNew` | `3` | A new setting of the test's. |", "| `zzNew` | `3` | By hand. |")
        status, out = run()
        assert status == 1 and "docs/config.md is not made from config/Config.qml" in out, out
        status, out = run("--write")
        assert status == 0 and "| `zzNew` | `3` | A new setting of the test's. |" in read(tmp, "docs/config.md"), out

        # a | in a comment is escaped, so the row keeps its three cells
        edit(tmp, "config/Config.qml", "                // A new setting of the test's.\n",
             "                // A new setting of the test's, `a | b`.\n")
        status, out = run("--write")
        assert status == 0, out
        assert "| `zzNew` | `3` | A new setting of the test's, `a \\| b`. |" in read(tmp, "docs/config.md"), out

        # a key with no comment, then a field and a default for no key
        edit(tmp, "config/Config.qml", "                // A new setting of the test's, `a | b`.\n", "")
        status, out = run()
        assert status == 1 and "border.zzNew has no comment over it" in out, out
        edit(tmp, "config/Config.qml", "                property int zzNew: 3\n", "")
        status, out = run()
        assert status == 1 and "no such setting in config/Config.qml: border.zzNew" in out, out
        edit(tmp, "modules/settings/Schema.qml", 'sp("border.zzNew", "New", "A test.", 0, 9),\n                                ', "")
        status, out = run("--write")
        assert status == 0, out
        assert "zzNew" not in read(tmp, "docs/config.md") + read(tmp, "assets/shell.default.json")

        # a new group with a comment of its own and none on its keys is no
        # row: its keys still want theirs (only FOLDED groups are one row)
        edit(tmp, "config/Config.qml", "                property bool brackets: true\n",
             "                property bool brackets: true\n"
             "                // A group of the test's.\n"
             "                property JsonObject zzGroup: JsonObject {\n"
             "                    property bool one: true\n"
             "                }\n")
        edit(tmp, "modules/settings/Schema.qml", 'ck("border.brackets", ',
             'ck("border.zzGroup.one", "One", "A test."),\n                                ck("border.brackets", ')
        status, out = run()
        assert status == 1 and "border.zzGroup.one has no comment over it" in out, out
        edit(tmp, "config/Config.qml", "                    property bool one: true\n",
             "                    // One of the test's.\n"
             "                    property bool one: true\n")
        status, out = run("--write")
        assert status == 0, out
        assert "| `zzGroup.one` | `true` | One of the test's. |" in read(tmp, "docs/config.md"), out
        # and a folded group's keys take none
        edit(tmp, "config/Config.qml", "                    property int left: 0\n",
             "                    // A test.\n"
             "                    property int left: 0\n")
        status, out = run()
        assert status == 1 and "bar.sideSizes is one row (FOLDED), so its keys take no comment" in out, out
        edit(tmp, "config/Config.qml", "                    // A test.\n                    property int left: 0\n",
             "                    property int left: 0\n")

        # a mark taken away leaves its table outside the marks: that fails
        edit(tmp, "docs/config.md", "<!-- keys bar.tray -->\n", "")
        status, out = run("--write")
        assert status == 1, out
        assert "a table of keys outside the <!-- keys ... --> marks" in out, out
        assert "<!-- /keys --> with no <!-- keys ... --> mark before it" in out, out


# ---- the IPC page from one source (tools/check-ipc.py) -----------------------

# what tools/check-ipc.py reads and writes, copied for a check to change
# (and every .qml file under IPC_SOURCES)
IPC_ONE_SOURCE = ("tools/check-ipc.py", "docs/crit-shell.txt", "assets/ipc.json")
IPC_SOURCES = ("shell.qml", "services", "modules", "components", "config")


def ipc_tree(tmp):
    """A copy of IPC_ONE_SOURCE and the QML under tmp, and a way to run its
    check-ipc there: run(*args) gives (exit status, output)."""
    for rel in IPC_ONE_SOURCE:
        os.makedirs(os.path.dirname(os.path.join(tmp, rel)), exist_ok=True)
        shutil.copy(os.path.join(REPO, rel), os.path.join(tmp, rel))
    for top in IPC_SOURCES:
        src = os.path.join(REPO, top)
        if os.path.isfile(src):
            shutil.copy(src, os.path.join(tmp, top))
            continue
        for d, _, fs in os.walk(src):
            for f in fs:
                if f.endswith(".qml"):
                    rel = os.path.relpath(os.path.join(d, f), REPO)
                    os.makedirs(os.path.dirname(os.path.join(tmp, rel)), exist_ok=True)
                    shutil.copy(os.path.join(d, f), os.path.join(tmp, rel))

    def run(*args):
        r = subprocess.run([sys.executable, "-B", os.path.join(tmp, "tools", "check-ipc.py")] + list(args), cwd=tmp,
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
        return r.returncode, r.stdout
    return run


@static
def check_ipc_one_source_makes_the_page():
    """docs/crit-shell.txt's COMMANDS list is made from the IpcHandlers'
    comments: a comment changed leaves the page stale until --write puts
    it on its line; a function or a handler with nothing to go on the
    page, a target in no group, a function named like one of Quickshell's
    own words, a line too long and a call in the docs that does not exist
    fail; a line edited by hand is made again, while the prose round the
    list stays as written; the assistant's hand-kept lines stay, must name
    every function, and may name none it lacks; the rig's target is never
    on the page. A brace in a string or a comment, a signature over two
    lines or a dotted return type lose no function; a signature it cannot
    read, a /* */ comment over a function, leading placeholders that do not
    match the parameters, a line wider than WIDTH (made or by hand) and a
    call in a QML comment that does not exist fail. Both parsers (its and
    this file's) find as many functions."""
    page = "docs/crit-shell.txt"
    mimic = "services/Mimic.qml"
    close = "        function close(): void {\n            root.open = false;\n        }\n    }\n"
    with tempfile.TemporaryDirectory() as tmp:
        run = ipc_tree(tmp)
        status, out = run()
        assert status == 0, "check-ipc fails on the tree as it is:\n" + out
        # (the two parsers agree)
        counted = re.search(r"(\d+) functions", out)
        handlers = ipc_handlers()
        ours = sum(len(h["functions"]) for h in handlers.values())
        assert counted and int(counted.group(1)) == ours, \
            "check-ipc finds %s IPC functions, ipc_handlers() %d (an untracked .qml?):\n%s" % (counted and counted.group(1), ours, out)
        made = read(tmp, page)
        assert "\n    rig " not in made and "rig probe" not in made, "the rig's target is on the page"
        assistant = [line for line in made.split("\n") if line.startswith("    assistant")]
        assert len(assistant) >= 8, assistant

        # a function's comment changed: stale, and --write puts it on its line
        edit(tmp, mimic, "        // the mimic panel: every workspace at once\n",
             "        // A test: the\n        // mimic panel\n")
        status, out = run()
        assert status == 1 and page + " is not made from the QML's IpcHandlers" in out, out
        status, out = run("--write")
        assert status == 0, out
        assert "    mimic toggle|open|close     A test: the mimic panel\n" in read(tmp, page), out

        # a function with no comment and other arguments than the one above
        edit(tmp, mimic, close, close[:-6] + "        function zzOther(x: string): void {\n        }\n    }\n")
        status, out = run("--write")
        assert status == 1 and "mimic zzOther has no comment, so it shares the line of close" in out, out
        edit(tmp, mimic, "        function zzOther(x: string): void {\n        }\n", "")

        # a new handler whose first function has no comment, in no group
        edit(tmp, mimic, close, close + "\n    IpcHandler {\n        target: \"zzNew\"\n\n"
             "        function first(): void {\n        }\n    }\n")
        status, out = run("--write")
        assert status == 1, out
        assert "zzNew first is its handler's first function and has no comment over it" in out, out
        assert "the IPC target zzNew is in no group" in out, out
        edit(tmp, mimic, "        function first(): void {\n", "        // a test\n        function first(): void {\n")
        status, out = run("--write")
        assert status == 1 and "the IPC target zzNew is in no group" in out, out
        edit(tmp, mimic, close + "\n    IpcHandler {\n        target: \"zzNew\"\n\n"
             "        // a test\n        function first(): void {\n        }\n    }\n", close)

        # a function named like one of Quickshell's own words
        edit(tmp, mimic, close, close[:-6] + "        // a test\n        function show(x: string): void {\n        }\n    }\n")
        status, out = run("--write")
        assert status == 1 and "mimic show: Quickshell's command line takes \"show\" for its own" in out, out
        edit(tmp, mimic, "        // a test\n        function show(", "        // a test: ipc call -- mimic show <x>\n        function show(")
        status, out = run("--write")
        assert status == 0 and "    mimic show <x>              a test: ipc call -- mimic show <x>\n" in read(tmp, page), out
        # and a call written in the docs: with --, or not at all
        edit(tmp, page, "EXAMPLES\n", "EXAMPLES\n    crit-shell ipc call mimic show x\n")
        status, out = run()
        assert status == 1 and "write ipc call -- mimic show" in out, out
        edit(tmp, page, "    crit-shell ipc call mimic show x\n", "    crit-shell ipc call mimic zzGone\n")
        status, out = run()
        assert status == 1 and "mimic has no function zzGone" in out, out
        edit(tmp, page, "    crit-shell ipc call mimic zzGone\n", "")

        # a call too long for a line
        edit(tmp, mimic, "        // a test: ipc call -- mimic show <x>\n        function show(x: string)",
             "        // a test\n        function zzLong(aaaaaaaaaaaaaaaaaaaa: string, bbbbbbbbbbbbbbbbbbbbbbbbb: string, ccccccccccc: string)")
        status, out = run("--write")
        assert status == 1 and "is longer than a line" in out, out
        edit(tmp, mimic, "        // a test\n        function zzLong(aaaaaaaaaaaaaaaaaaaa: string, bbbbbbbbbbbbbbbbbbbbbbbbb: string, "
             "ccccccccccc: string): void {\n        }\n", "")
        status, out = run("--write")
        assert status == 0, out

        # a line of the list edited by hand is made again, and the prose
        # round the list (COMMANDS's first paragraph, KEYS) stays as written
        edit(tmp, page, "    mimic toggle|open|close     A test: the mimic panel\n", "    mimic toggle|open|close     By hand: the mimic panel\n")
        edit(tmp, page, "    Each is \"crit-shell ipc call\"", "    Each one is \"crit-shell ipc call\"")
        edit(tmp, page, "    On Hyprland the shell also answers", "    On Hyprland, the shell also answers")
        status, out = run()
        assert status == 1 and page + " is not made from the QML's IpcHandlers" in out, out
        status, out = run("--write")
        assert status == 0, out
        text = read(tmp, page)
        assert "A test: the mimic panel\n" in text and "By hand" not in text, out
        assert "    Each one is \"crit-shell ipc call\"" in text and "    On Hyprland, the shell also answers" in text, out

        # the assistant's lines are kept by hand (HAND_KEPT): through
        # --write as they are, and a function they do not name fails
        assert [line for line in text.split("\n") if line.startswith("    assistant")] == assistant
        edit(tmp, "services/ShellState.qml", "        function stopJob(which: string): string {\n            return Assistant.stopJob(which);\n        }\n",
             "        function stopJob(which: string): string {\n            return Assistant.stopJob(which);\n        }\n"
             "        // a test\n        function zzAsk(): void {\n        }\n")
        status, out = run()
        assert status == 1 and "assistant zzAsk is not on its hand-kept lines" in out, out
        edit(tmp, "services/ShellState.qml", "        // a test\n        function zzAsk(): void {\n        }\n", "")
        status, out = run()
        assert status == 0, out
        # and a call they show, or a camelCase word on them, that it lacks
        edit(tmp, "services/ShellState.qml", "        function askCode(text: string)", "        function zzAskCode(text: string)")
        status, out = run()
        assert status == 1 and "the hand-kept lines of assistant name askCode, which its IpcHandler does not have" in out, out
        edit(tmp, "services/ShellState.qml", "        function zzAskCode(text: string)", "        function askCode(text: string)")
        edit(tmp, "services/ShellState.qml", "        function dictate(): void {", "        function zzDictate(): void {")
        status, out = run()
        assert status == 1 and "the hand-kept lines of assistant name dictate, which its IpcHandler does not have" in out, out
        edit(tmp, "services/ShellState.qml", "        function zzDictate(): void {", "        function dictate(): void {")

        # a brace in a string and in comments inside a handler: the
        # functions after it are still read
        edit(tmp, mimic, "            root.toggle();\n", "            console.log(\"open {\"); // {\n            root.toggle();\n")
        edit(tmp, mimic, close, close[:-6] + "        /* { */\n        // a test after\n        function zzAfter(x: string): void {\n        }\n    }\n")
        status, out = run("--write")
        assert status == 0, out
        text = read(tmp, page)
        assert "    mimic toggle|open|close     A test: the mimic panel\n" in text, out
        assert "    mimic zzAfter <x>           a test after\n" in text, out
        # a signature over two lines, a dotted return type
        edit(tmp, mimic, "        function zzAfter(x: string): void {\n", "        function zzAfter(x: string,\n                         y: string): Quickshell.Foo {\n")
        status, out = run("--write")
        assert status == 0 and "    mimic zzAfter <x> <y>       a test after\n" in read(tmp, page), out
        # one it cannot read
        edit(tmp, mimic, "        function zzAfter(x: string,\n", "        function zzAfter(x: string = f(1),\n")
        status, out = run()
        assert status == 1 and "an IpcHandler function whose signature this cannot read" in out, out
        edit(tmp, mimic, "        function zzAfter(x: string = f(1),\n", "        function zzAfter(x: string,\n")
        # a /* */ comment over a function
        edit(tmp, mimic, "        // a test after\n", "        /* a test after */\n")
        status, out = run()
        assert status == 1 and "zzAfter has a /* */ comment over it" in out, out
        # placeholders from the comment, one a list of words; a call of 27
        # keeps its text on its line, one space after
        edit(tmp, mimic, "        /* a test after */\n", "        // <aa|bb> <thing> a test after\n")
        status, out = run("--write")
        assert status == 0 and "    mimic zzAfter aa|bb <thing> a test after\n" in read(tmp, page), out
        edit(tmp, mimic, "        // <aa|bb> <thing> a test after\n", "        // <aa|bb> a test after\n")
        status, out = run()
        assert status == 1 and "its comment starts with 1 placeholders for 2 parameters" in out, out
        # a word too long to wrap, and a hand-written line too wide
        edit(tmp, mimic, "        // <aa|bb> a test after\n", "        // a test after ~/" + "x" * 45 + "\n")
        status, out = run()
        assert status == 1 and "a line of mimic zzAfter is 79 wide, over 72" in out, out
        edit(tmp, mimic, "        // a test after ~/" + "x" * 45 + "\n", "        // a test after\n")
        edit(tmp, page, "    crit-shell passes anything else to Quickshell.", "    crit-shell passes anything else to Quickshell, every argument of it.")
        status, out = run()
        assert status == 1 and "over 72 (the man page adds 5): wrap it" in out, out
        edit(tmp, page, "    crit-shell passes anything else to Quickshell, every argument of it.", "    crit-shell passes anything else to Quickshell.")
        # a call in a QML comment that does not exist
        edit(tmp, mimic, "            root.toggle();\n", "            root.toggle(); // as `crit-shell ipc call mimic zzGone`\n")
        status, out = run("--write")
        assert status == 1 and "services/Mimic.qml:" in out and "ipc call mimic zzGone: mimic has no function zzGone" in out, out
