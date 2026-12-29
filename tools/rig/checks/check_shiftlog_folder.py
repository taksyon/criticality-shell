# tools/rig/checks/check_shiftlog_folder.py
"""The shift log's sync through a shared folder (services/ShiftFolder.qml,
services/shiftlog-folder.sh, shiftlog.syncFolder): each machine's orders in
a file of its own there, merged by themselves both ways, a scrap and a newer
edit carried, nothing written when nothing changed, a missing folder said
and picked up once it is there and not asked after meanwhile, a garbled file
left out, the git checkout of shiftlog.sync left alone beside it, an edit of
the log's own file kept, a card being changed keeping what came in, the
pictures of an order scrapped elsewhere held, and no half-sent file put in
place."""

import json
import os
import shutil
import subprocess
import time

from check_shiftlog_sync import PANE, SEEN, _ids, _load, _order, _saved, _sync

RIG = {"group": "shiftlog-sync", "timeout": 300}

HOST = os.uname().nodename
MINE = "shiftlog-%s.json" % HOST
SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "services", "shiftlog-folder.sh")
AT = 1797900000000


def _folder(rig, tag, state=None):
    """A scratch folder in the setting, the shell's log as given: once its
    own file is there."""
    d = os.path.join(rig.home, "folder-" + tag)
    os.makedirs(d)
    rig.write_config({"shiftlog": {"sync": "", "syncFolder": ""}})
    rig.wait_probe("ShiftLog.syncFolder", "")
    _load(rig, state or {})
    rig.write_config({"shiftlog": {"syncFolder": d}})
    rig.wait_probe("ShiftLog.syncFolder", d)
    _settled(rig, d)
    return d


def _off(rig):
    rig.write_config({"shiftlog": {"sync": "", "syncFolder": ""}})
    rig.wait_probe("ShiftLog.syncWith", "")


def _mine(d):
    try:
        with open(os.path.join(d, MINE)) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def _settled(rig, d):
    """Until this machine's file says what the shell's log does."""
    def ok():
        there = _mine(d)
        return there is not None and [sorted(o["id"] + "|" + o["title"] for o in there["orders"]),
                                      sorted(g["id"] for g in there["scrapped"])] == rig.probe(SEEN)

    rig.wait_for(ok, 15, what="this machine's file to hold its orders")
    return _mine(d)


def _theirs(d, state, name="shiftlog-other.json"):
    """Another machine's file, put in place as Syncthing does: a hidden
    temporary file, renamed."""
    text = state if isinstance(state, str) else json.dumps(dict({"orders": [], "scrapped": []}, **state), indent=1) + "\n"
    temp = os.path.join(d, ".syncthing.%s.tmp" % name)
    with open(temp, "w") as f:
        f.write(text)
    os.rename(temp, os.path.join(d, name))


def check_folder_carries_orders_by_itself(rig):
    mark = rig.mark()
    d = _folder(rig, "both", {"orders": [_order("a1", "replace the fan", AT)]})
    assert _ids(_mine(d)) == ["a1"], _mine(d)

    # another machine's file comes in: nobody presses anything
    _theirs(d, {"orders": [_order("b1", "oil the hinge", AT + 1000)]})
    rig.wait_probe("ShiftLog.orders.map(o => o.id).sort()", ["a1", "b1"], 15)
    assert _ids(_settled(rig, d)) == ["a1", "b1"]
    assert _ids(_saved(rig)) == ["a1", "b1"]
    said = rig.ipc("shiftlog", "synced")
    assert said.startswith("SYNCED: other as of "), said

    # an order changed here goes out, and the other's file is only read
    with open(os.path.join(d, "shiftlog-other.json")) as f:
        was = f.read()
    rig.ipc("shiftlog", "retitle", "b1", "oil both hinges")
    rig.wait_for(lambda: "oil both hinges" in json.dumps(_mine(d)), 15, what="the edit in this machine's file")
    with open(os.path.join(d, "shiftlog-other.json")) as f:
        assert f.read() == was
    # (their older version does not come back over it)
    assert rig.probe("ShiftLog.orders.find(o => o.id === 'b1').title") == "oil both hinges"

    # and a newer edit of theirs wins
    newer = json.loads(json.dumps(_mine(d)))
    for o in newer["orders"]:
        if o["id"] == "b1":
            o.update(title="oil all the hinges", changed=o["changed"] + 5000)
    _theirs(d, newer)
    rig.wait_probe("ShiftLog.orders.find(o => o.id === 'b1').title", "oil all the hinges", 15)
    _settled(rig, d)
    assert sorted(os.listdir(d)) == sorted([MINE, "shiftlog-other.json", "shots"]), os.listdir(d)
    assert not rig.log_errors(since=mark)
    _off(rig)


def check_folder_is_quiet_when_nothing_changed(rig):
    """The two files agree: no run writes again, or two machines would
    answer each other for ever."""
    d = _folder(rig, "quiet", {"orders": [_order("q1", "the pump", AT)]})
    _theirs(d, _mine(d))
    path = os.path.join(d, MINE)
    said = _sync(rig)
    assert said.startswith("UP TO DATE: other as of "), said
    before = os.stat(path)
    # (the same words written again by the other machine, its clock on)
    _theirs(d, _mine(d))
    assert _sync(rig).startswith("UP TO DATE")
    time.sleep(3)
    after = os.stat(path)
    assert (before.st_ino, before.st_mtime_ns) == (after.st_ino, after.st_mtime_ns), "the file was written again"
    rig.wait_probe("ShiftLog.syncing", False)
    _off(rig)


def check_folder_carries_a_scrap(rig):
    d = _folder(rig, "scrap", {"orders": [_order("s1", "hung by mistake", AT), _order("s2", "keep this one", AT),
                                          _order("s3", "scrapped there", AT)]})
    both = _mine(d)
    _theirs(d, both)
    # scrapped here: the other machine's file still has it, and it stays gone
    assert rig.ipc("shiftlog", "scrap", "s1").startswith("scrapped")
    rig.wait_for(lambda: [g["id"] for g in _mine(d)["scrapped"]] == ["s1"], 15, what="the scrap in the folder")
    assert _ids(_mine(d)) == ["s2", "s3"], _mine(d)
    # scrapped there: gone here, its words in the archive
    both["orders"] = [o for o in both["orders"] if o["id"] != "s3"]
    both["scrapped"] = [{"id": "s3", "at": AT + 9000}]
    _theirs(d, both)
    rig.wait_probe("ShiftLog.orders.map(o => o.id)", ["s2"], 15)
    kept = lambda: [o["id"] for o in (rig.read_state("shiftlog-archive.json") or {}).get("orders", [])]  # noqa: E731
    rig.wait_for(lambda: "s3" in kept(), what="the archive's file")
    there = _settled(rig, d)
    assert _ids(there) == ["s2"] and [g["id"] for g in there["scrapped"]] == ["s1", "s3"], there
    _off(rig)


def check_folder_missing_is_said_and_picked_up(rig):
    _off(rig)
    _load(rig, {"orders": [_order("m1", "waits for the folder", AT)]})
    d = os.path.join(rig.home, "folder-late")
    rig.ipc("shiftlog", "open")
    rig.wait_probe("%s !== null" % PANE, True)
    rig.write_config({"shiftlog": {"syncFolder": "~/folder-late/"}})
    rig.wait_probe("ShiftLog.syncFolder", d)
    # (tried by itself, and never made)
    rig.wait_probe("ShiftLog.syncLine()", "NOT SYNCED: no such folder: " + d, 15)
    rig.wait_probe("root.find(%s, 'objectName', 'shiftSyncWhy').visible" % PANE, True)
    rig.wait_probe("root.find(%s, 'objectName', 'shiftSync').visible" % PANE, True)
    assert not os.path.exists(d)
    # (and then let be: it does not ask again every second)
    time.sleep(2.5)
    at = rig.probe("ShiftLog.syncAt")
    time.sleep(3)
    assert rig.probe("ShiftLog.syncAt") == at, "it goes on asking for a folder that is not there"

    os.makedirs(d)
    said = _sync(rig)
    assert said == "SYNCED: no other machine's file is there yet", said
    assert _ids(_mine(d)) == ["m1"]
    # and it is watched from then on
    _theirs(d, {"orders": [_order("m2", "came later", AT)]})
    rig.wait_probe("ShiftLog.orders.map(o => o.id).sort()", ["m1", "m2"], 15)
    _settled(rig, d)
    # this machine's file taken away: written again
    os.remove(os.path.join(d, MINE))
    _settled(rig, d)
    # the folder taken away: said, by itself
    shutil.rmtree(d)
    rig.wait_probe("ShiftLog.syncLine()", "NOT SYNCED: no such folder: " + d, 15)
    rig.ipc("shiftlog", "close")

    rig.write_config({"shiftlog": {"syncFolder": "folder-late"}})
    rig.wait_probe("ShiftLog.syncFolder", "folder-late")
    said = rig.ipc("shiftlog", "sync")
    assert said == "shiftlog.syncFolder is not a full path: folder-late", said
    _off(rig)


def check_folder_leaves_a_garbled_file_out(rig):
    d = _folder(rig, "garbled", {"orders": [_order("g1", "the fan", AT)]})
    _theirs(d, '{ "orders": [\n--- half a file\n', "shiftlog-broken.json")
    _theirs(d, {"orders": [_order("g2", "from a good one", AT)]})
    rig.wait_probe("ShiftLog.orders.map(o => o.id).sort()", ["g1", "g2"], 15)
    rig.wait_probe("ShiftLog.syncLine()", "NOT SYNCED: shiftlog-broken.json is not a shift log (not JSON): left out", 15)
    assert _ids(_settled(rig, d)) == ["g1", "g2"]
    # this machine's own, garbled: written again from the log
    os.remove(os.path.join(d, "shiftlog-broken.json"))
    _theirs(d, "half", MINE)
    assert _sync(rig).startswith("SYNCED: other as of ")
    assert _ids(_mine(d)) == ["g1", "g2"]
    _off(rig)


def check_folder_goes_before_the_git_file(rig):
    d = _folder(rig, "first", {"orders": [_order("f1", "the fan", AT)]})
    notes = os.path.join(rig.home, "folder-first-git")
    os.makedirs(notes)
    rig.write_config({"shiftlog": {"sync": os.path.join(notes, "shiftlog.json"), "syncFolder": d}})
    rig.wait_probe("ShiftLog.syncFile", os.path.join(notes, "shiftlog.json"))
    said = rig.ipc("shiftlog", "sync")
    assert said == "syncing with " + d, said
    rig.wait_probe("ShiftLog.syncing", False, 30)
    assert rig.ipc("shiftlog", "synced").startswith("UP TO DATE")
    assert os.listdir(notes) == []
    _off(rig)


def check_folder_keeps_an_edit_of_the_logs_file(rig):
    """An order cleared or retitled in shiftlog.json by a script that leaves
    its time alone: the copies in the folder, as new, do not undo it."""
    d = _folder(rig, "script", {"orders": [_order("e1", "zed", AT), _order("e2", "the pump", AT)]})
    _theirs(d, _mine(d))
    _sync(rig)
    state = _saved(rig)
    for o in state["orders"]:
        if o["id"] == "e1":
            o["title"] = "alpha"
        else:
            o["open"] = False
    rig.write_state("shiftlog.json", state)
    says = lambda s: {o["id"]: (o["title"], o["open"]) for o in s["orders"]}  # noqa: E731
    want = {"e1": ("alpha", True), "e2": ("the pump", False)}
    rig.wait_for(lambda: says(_mine(d)) == want, 15, what="the edit in the folder")
    time.sleep(1.5)
    assert says(rig.read_state("shiftlog.json")) == want, rig.read_state("shiftlog.json")
    _off(rig)


def check_folder_does_not_lose_words_to_an_open_card(rig):
    """A card being changed here while another machine's words for the same
    order come in: only what was changed here is saved over them."""
    d = _folder(rig, "card", {"orders": [_order("c1", "the fan", AT, description="old words")]})
    rig.ipc("shiftlog", "open")
    rig.wait_probe("%s !== null" % PANE, True)
    rig.probe(PANE + ".beginOrder(ShiftLog.orders[0])")
    _theirs(d, {"orders": [_order("c1", "the fan", AT, description="new words", changed=AT + 5000)]})
    rig.wait_probe("ShiftLog.orders[0].description", "new words", 15)
    rig.probe(PANE + ".draftTitle = 'both fans'")
    rig.probe(PANE + ".endOrder(true)")
    rig.wait_probe("[ShiftLog.orders[0].title, ShiftLog.orders[0].description]", ["both fans", "new words"])
    rig.ipc("shiftlog", "close")
    _off(rig)


def check_folder_holds_the_pictures_of_a_scrap(rig):
    """An order scrapped on another machine, its picture put on here: it
    stays, with the order's words in the archive and for Ctrl+Z over there,
    which brings the order back."""
    name = "shot-20261229-010203-77.png"
    d = _folder(rig, "shots", {"orders": [_order("p1", "the fan", AT, shots=[name])]})
    shot = rig.state_path("shiftlog-shots/" + name)
    os.makedirs(os.path.dirname(shot), exist_ok=True)
    with open(shot, "wb") as f:
        f.write(b"a picture")
    was = _mine(d)["orders"][0]
    # (not a picture at all: carried as it is)
    rig.probe("(p => { p.run(); return 1; })(ShiftLog.pictures)")
    there = os.path.join(d, "shots", name)
    rig.wait_for(lambda: os.path.exists(there) and not os.path.exists(shot), 15, what="the picture in the folder")
    _theirs(d, {"scrapped": [{"id": "p1", "at": AT + 5000}]})
    rig.wait_probe("ShiftLog.orders.length", 0, 15)
    rig.wait_for(lambda: _mine(d).get("pictures") == [name], 15, what="the archive's picture in this machine's file")
    assert os.path.exists(there)
    _theirs(d, {"orders": [dict(was, changed=AT + 6000)]})
    rig.wait_probe("ShiftLog.orders.map(o => o.shots)", [[name]], 15)
    assert os.path.exists(there)
    _off(rig)


def check_folder_script_puts_no_half_in_place(rig):
    d = os.path.join(rig.home, "folder-half")
    os.makedirs(d)

    def write(text):
        return subprocess.run(["sh", SCRIPT, "write", d, "shiftlog-x.json"], input=text, text=True,
                              capture_output=True, timeout=10).stdout.strip()

    whole = json.dumps({"orders": [_order("h1", "}", AT)], "scrapped": []}, indent=1) + "\n"
    assert write(whole) == "S written"
    for cut in (0, 1, len(whole) // 2, len(whole) - 3):
        said = write(whole[:cut])
        assert said == "E the text was cut short: not written", (cut, said)
    with open(os.path.join(d, "shiftlog-x.json")) as f:
        assert f.read() == whole
    assert os.listdir(d) == ["shiftlog-x.json"], os.listdir(d)
