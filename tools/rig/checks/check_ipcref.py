# tools/rig/checks/check_ipcref.py
"""The cheatsheet's second page, the shell's IPC calls (`ipcref`,
modules/cheatsheet/Cheatsheet.qml): `ipcref open` brings the card up on it
with every call of assets/ipc.json, a section for each target; the filter
finds a call by its target; Tab turns to the keys and back; `ipcref toggle`
turns a card that is up on the keys to the calls and puts one on the calls
away; `ipcref close` leaves a card on the keys alone; and the card opened
as the cheatsheet is on the keys again."""

import json
import os

from rig import REPO

RIG = {"group": "ipcref", "timeout": 120}

W = "ShellState.cheatsheetWindow"
UP = "ShellState.cheatsheetOpen && %s !== null" % W
PAGE = "ShellState.cheatsheetPage"
TITLES = "%s.filtered.map(s => s.title)" % W


def _listed():
    with open(os.path.join(REPO, "assets", "ipc.json"), encoding="utf-8") as f:
        return json.load(f)["sections"]


def _away(rig):
    rig.ipc("cheatsheet", "close")
    rig.wait_probe("ShellState.cheatsheetOpen || %s !== null" % W, False)


def check_the_card_opens_on_every_call(rig):
    mark = rig.mark()
    listed = _listed()
    assert len(listed) > 50 and all(s["items"] and all(i["call"].startswith(s["title"] + " ") and i["desc"] for i in s["items"]) for s in listed), \
        "assets/ipc.json is not a section of calls for each target"
    rig.ipc("ipcref", "open")
    try:
        rig.wait_probe(UP, True)
        assert rig.probe(PAGE) == "ipc"
        rig.wait_probe("%s.shown" % W, sum(len(s["items"]) for s in listed))
        assert rig.probe(TITLES) == [s["title"] for s in listed]
        # the card has the keys after a click on it
        rig.click(900, 200)
        rig.type("ipcref")
        rig.wait_probe(TITLES, ["ipcref"])
        assert rig.probe("%s.filtered[0].items.map(i => i.call)" % W) == ["ipcref toggle|open|close"]
        rig.key("Tab")
        rig.wait_probe(PAGE, "keys")
        assert "ipcref" not in rig.probe(TITLES)
        rig.key("Tab")
        rig.wait_probe(PAGE, "ipc")
        rig.wait_probe(TITLES, ["ipcref"])
    finally:
        _away(rig)
    assert rig.probe(PAGE) == "keys", "a card put away is not back on its keys"
    assert not rig.log_errors(since=mark)


def check_toggle_turns_the_page_then_puts_it_away(rig):
    mark = rig.mark()
    rig.ipc("cheatsheet", "open")
    try:
        rig.wait_probe(UP, True)
        assert rig.probe(PAGE) == "keys", "the cheatsheet did not open on its keys"
        rig.ipc("ipcref", "close")
        assert rig.probe(UP), "ipcref close put away a card that was on the keys"
        rig.ipc("ipcref", "toggle")
        rig.wait_probe(PAGE, "ipc")
        assert rig.probe(UP)
        rig.ipc("ipcref", "toggle")
        rig.wait_probe("ShellState.cheatsheetOpen", False)
        rig.ipc("ipcref", "toggle")
        rig.wait_probe(UP, True)
        assert rig.probe(PAGE) == "ipc"
        rig.ipc("ipcref", "close")
        rig.wait_probe("ShellState.cheatsheetOpen", False)
    finally:
        _away(rig)
    assert not rig.log_errors(since=mark)
