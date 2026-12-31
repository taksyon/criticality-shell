# tools/rig/checks/check_shiftlog_try.py
"""What is left to try by hand for a work order goes onto the checklist
(`shiftlog toTry`): an item under the order's title as its heading, one
for each line of a text of several; for an open order and for one `done`
has cleared; no order of that name, or no text, puts nothing there."""

import re

import check_shiftlog as log

RIG = {"group": "shiftlog-try", "timeout": 120}

ITEMS = "Checklist.items.map(i => [i.text, i.group, i.done])"


def check_what_is_left_to_try_goes_on_the_checklist(rig):
    """`shiftlog done` clears an order, and `shiftlog toTry` after it puts
    an item on the checklist under the order's title; a text of several
    lines is an item a line, list marks left out and empty lines passed
    over; the ids printed are the items'. It works on an open order too,
    by the start of its id or words of its title. The order is not
    changed by it."""
    log._fresh(rig, [{"title": "Bar: the menu opens under it"}, {"title": "Oil the door"}])
    rig.ipc("checklist", "clearAll")
    mark = rig.mark()
    try:
        assert rig.ipc("shiftlog", "done", "o0", "the menu's place worked out again") == "tag cleared: Bar: the menu opens under it"
        rig.wait_probe("ShiftLog.orders.find(o => o.id === 'o0').open", False)
        was = rig.probe("ShiftLog.orders.find(o => o.id === 'o0')")
        said = rig.ipc("shiftlog", "toTry", "o0", "the menu opens beside the bar")
        assert re.fullmatch(r"[a-z0-9]{4}  on the checklist under: Bar: the menu opens under it", said), said
        assert rig.probe(ITEMS) == [["the menu opens beside the bar", "Bar: the menu opens under it", False]]
        assert rig.probe("Checklist.items[0].id") == said[:4]
        said = rig.ipc("shiftlog", "toTry", "the menu opens", "- with the bar on the right too\n\n  * and on a second screen\n[ ] its last row is whole\n")
        ids = said.split("  on the checklist")[0].split(" ")
        assert len(ids) == 3 and ids == rig.probe("Checklist.items.slice(1).map(i => i.id)"), said
        assert [i[:2] for i in rig.probe(ITEMS)] == [[t, "Bar: the menu opens under it"] for t in
                                                    ("the menu opens beside the bar", "with the bar on the right too", "and on a second screen", "its last row is whole")]
        assert rig.probe("ShiftLog.orders.find(o => o.id === 'o0')") == was, "the order changed"
        # an open one, by words of its title: a group of its own
        assert rig.ipc("shiftlog", "toTry", "oil", "the door is quiet").endswith("on the checklist under: Oil the door")
        assert rig.ipc("checklist", "list").splitlines()[-1].endswith("[ ]  Oil the door: the door is quiet")
        assert rig.probe("ShiftLog.orders.find(o => o.id === 'o1').open") is True
        rig.wait_for(lambda: len((rig.read_state("checklist.json") or {}).get("items", [])) == 5, 5, what="the items in checklist.json")
        # nothing for no order, and for no text
        assert rig.ipc("shiftlog", "toTry", "no such order", "x") == "no work order matches"
        assert rig.ipc("shiftlog", "toTry", "o1", "  \n ") == "nothing to try: give it a text"
        assert rig.probe("Checklist.total") == 5
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("checklist", "clearAll")
        log._fresh(rig)
