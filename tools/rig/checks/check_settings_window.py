# tools/rig/checks/check_settings_window.py
"""The settings window's own parts: the table of every setting keeps its
tick, its filter and its title apart at any width; a tip stays up for as
long as the pointer rests; and the Your sounds page, every sound with the
file it plays, where either is changed only after it is said what that does."""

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
