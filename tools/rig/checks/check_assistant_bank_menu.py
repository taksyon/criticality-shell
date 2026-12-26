# tools/rig/checks/check_assistant_bank_menu.py
"""A low assistant window's keys behind one (LowMenu): no row of keys over
the box, a chevron by it that points right, and up while its menu is; the
menu over the conversation, which keeps its height, with the keys as words
left to right and what model, effort and mode are at; a key with options
turns the menu into them, with BACK at the top left, which the first page
has not; all of it by the pointer and by the keyboard; and AUTO still said
in red with the menu shut. A window made taller has its keys again."""

import json

from check_assistant_header import WINDOW, box, click, overlap, seen
from check_assistant_low import flow, sized

RIG = {
    "size": (1800, 1125),
    "config": {"appearance": {"fontScale": 1.1}, "assistant": {"directory": "~"}},
    "sway_config": ['for_window [title="^Assistant$"] floating enable, border none', "floating_maximum_size -1 x -1",
                    "floating_minimum_size 100 x 100"],
    "group": "assistant-bank-menu",
    "timeout": 240,
}

BANK = ["attachKey", "commandKey", "agentKey", "modelKey", "effortKey", "modeKey", "dictateKey"]
WORDS = ["attach", "commands", "agents", "model · default", "effort · default", "mode · manual", "dictate"]


def _icon(rig):
    return rig.probe("root.find(%s, 'objectName', 'bankMenuKey')?.icon ?? ''" % WINDOW)


def _spots(rig):
    """The menu's keys on show: [[words, x, y, w, h] ...] in the pane."""
    return rig.probe("""(function(p) { const out = [];
        (function walk(i) { if (!i || !i.visible) return;
            if (i.objectName === 'lowMenuKey') { const a = i.mapToItem(p, 0, 0); out.push([i.text, a.x, a.y, i.width, i.height]); }
            for (const k of (i.children || [])) walk(k); })(p);
        return out; })(%s)""" % WINDOW)


def _press(rig, words):
    """A press on the menu's key of those words."""
    x, y = rig.wait_for(lambda: rig.probe("""(function(p) { let at = null;
        (function walk(i) { if (!i || !i.visible || at) return;
            if (i.objectName === 'lowMenuKey' && i.text === %s) { const a = i.mapToItem(null, i.width / 2, i.height / 2); at = [a.x, a.y]; }
            for (const k of (i.children || [])) walk(k); })(p);
        return at; })(%s)""" % (json.dumps(words), WINDOW)), 5, what="the menu's key %s" % words)
    ox, oy = [w for w in rig.windows() if w["title"] == "Assistant"][0]["rect"][:2]
    rig.click(round(ox + x), round(oy + y))
    rig.settle(0.4)


def _click(rig, name):
    ox, oy = [w for w in rig.windows() if w["title"] == "Assistant"][0]["rect"][:2]
    at = rig.wait_for(lambda: rig.spot("objectName", name, top=WINDOW), 5, what="%s on show" % name)
    rig.click(round(ox + at[0]), round(oy + at[1]))
    rig.settle(0.4)


def _open(rig, w=875, h=510):
    rig.ipc("assistant-window", "code")
    rig.wait_for(lambda: rig.probe(WINDOW + "?.shown ?? false") or None, 15, what="the window's pane")
    return sized(rig, w, h)


def _tidy(rig):
    rig.probe("(function(c) { if (c.lingering || c.busy) c.stop(); c.clear(); c.mode = 'manual'; c.pickModel = ''; c.effort = ''; })(Assistant.code)")
    rig.ipc("assistant-window", "close")
    rig.wait_probe("Assistant.windowOpen", False, 10)


def check_the_keys_are_behind_a_chevron(rig):
    mark = rig.mark()
    try:
        low = _open(rig)
        rig.probe("Assistant.code.add('claude', 'It ends when the queue is empty.')")
        assert low["low"], low
        there = [n for n in BANK if box(rig, n, WINDOW)]
        assert not there, "still over the box in a low window: %r" % there
        key, entry, send = (box(rig, n, WINDOW) for n in ("bankMenuKey", "messageBox", "sendKey"))
        assert key and send and key["x"] < send["x"] and abs(key["y"] + key["h"] - send["y"] - send["h"]) < 2, (key, send)
        assert _icon(rig) == "chevron_right", _icon(rig)
        talk = box(rig, "talkView", WINDOW)
        assert not box(rig, "lowMenu", WINDOW)

        _click(rig, "bankMenuKey")
        assert _icon(rig) == "keyboard_arrow_up", _icon(rig)
        menu = box(rig, "lowMenu", WINDOW)
        assert menu and menu["y"] + menu["h"] <= key["y"], (menu, key)
        assert box(rig, "talkView", WINDOW) == talk, "the conversation moved: %r, %r" % (talk, box(rig, "talkView", WINDOW))
        spots = _spots(rig)
        assert [s[0] for s in spots] == WORDS, spots
        assert all(b[1] >= a[1] + a[3] for a, b in zip(spots, spots[1:]) if abs(a[2] - b[2]) < 6), "not left to right: %r" % spots
        assert len({round(s[2] / 10) for s in spots}) < len(spots) / 2, "one under another: %r" % spots
        assert all(menu["x"] <= s[1] and s[1] + s[3] <= menu["x"] + menu["w"] and s[2] + s[4] <= menu["y"] + menu["h"] + 0.5 for s in spots), (menu, spots)
        assert not box(rig, "lowMenuBack", WINDOW), "BACK on the first page"
        rig.shot("bank-menu")

        # an entry with options: the menu is those, with a way back
        _press(rig, "effort · default")
        words = [s[0] for s in _spots(rig)]
        assert "high" in words and "attach" not in words, words
        back, menu = box(rig, "lowMenuBack", WINDOW), box(rig, "lowMenu", WINDOW)
        assert back and back["x"] - menu["x"] < 20 and back["y"] - menu["y"] < 20, (back, menu)
        assert _icon(rig) == "keyboard_arrow_up", _icon(rig)
        rig.shot("bank-menu-effort")
        _click(rig, "lowMenuBack")
        assert [s[0] for s in _spots(rig)] == WORDS, _spots(rig)
        assert not box(rig, "lowMenuBack", WINDOW)
        _press(rig, "effort · default")
        _press(rig, "high")
        assert rig.probe("Assistant.code.effort") == "high"
        assert "effort · high" in [s[0] for s in _spots(rig)], _spots(rig)
        # the lists too: files and agents, each a page of it
        for entry in ("attach", "agents"):
            _press(rig, entry)
            assert box(rig, "lowMenuBack", WINDOW) and not _spots(rig), (entry, _spots(rig))
            rig.shot("bank-menu-" + entry)
            _click(rig, "lowMenuBack")

        # the chevron puts it down, and a press on the conversation
        _click(rig, "bankMenuKey")
        assert not box(rig, "lowMenu", WINDOW) and _icon(rig) == "chevron_right", _icon(rig)
        _click(rig, "bankMenuKey")
        assert box(rig, "lowMenu", WINDOW)
        _click(rig, "talkView")
        assert not box(rig, "lowMenu", WINDOW) and _icon(rig) == "chevron_right", _icon(rig)

        # taller, the keys are over the box as they were
        tall = sized(rig, 640, 900)
        assert not tall["low"] and not box(rig, "bankMenuKey", WINDOW), tall
        assert all(box(rig, n, WINDOW) for n in BANK if n != "effortKey"), seen(rig, "modelKey", WINDOW)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_the_menu_by_the_keyboard(rig):
    """Ctrl+M brings it up and takes it down, the arrows go along it, Enter
    presses, Escape goes back a page and then shuts it, and what was being
    typed is still in the box."""
    mark = rig.mark()
    try:
        _open(rig, 440, 510)
        _click(rig, "messageBox")
        rig.type("a word")
        rig.key("ctrl+m")
        rig.wait_for(lambda: box(rig, "lowMenu", WINDOW), 5, what="the menu by Ctrl+M")
        assert "mode · manual" in [s[0] for s in _spots(rig)], _spots(rig)
        rig.shot("bank-menu-narrow")
        for _ in range(5):
            rig.key("Right")
        rig.key("Return")
        rig.wait_for(lambda: box(rig, "lowMenuBack", WINDOW), 5, what="the modes")
        words = [s[0] for s in _spots(rig)]
        assert words[:2] == ["manual", "auto"], words
        rig.key("Escape")
        rig.wait_for(lambda: not box(rig, "lowMenuBack", WINDOW) or None, 5, what="the first page")
        assert box(rig, "lowMenu", WINDOW), "Escape shut it from a page"
        rig.key("Return")
        rig.wait_for(lambda: box(rig, "lowMenuBack", WINDOW), 5, what="the modes again: the key come back from")
        rig.key("Right")
        rig.key("Return")
        rig.wait_probe("Assistant.code.mode", "auto", 5)
        rig.key("Escape")
        rig.wait_for(lambda: not box(rig, "lowMenu", WINDOW) or None, 5, what="the menu down")
        assert rig.probe(WINDOW + ".shown"), "Escape put the window away"

        # shut, a red AUTO is still said, inside the pane and over nothing
        tag, pane = box(rig, "modeTag", WINDOW), rig.probe("[%s.width, %s.height]" % (WINDOW, WINDOW))
        assert tag and 0 <= tag["x"] and tag["x"] + tag["w"] <= pane[0] + 0.5, (tag, pane)
        others = {n: box(rig, n, WINDOW) for n in ("bankMenuKey", "messageBox", "sendKey", "talkView")}
        assert not [n for n, b in others.items() if b and overlap(tag, b)], (tag, others)
        rig.shot("bank-menu-auto")
        rig.type("s more")
        rig.wait_for(lambda: "a words more" in rig.probe("Assistant.panes.find(p => p.place === 'window').entry.text") or None, 5, what="what was typed")
        rig.key("ctrl+m")
        rig.wait_for(lambda: box(rig, "lowMenu", WINDOW), 5, what="the menu again")
        rig.key("ctrl+m")
        rig.wait_for(lambda: not box(rig, "lowMenu", WINDOW) or None, 5, what="Ctrl+M to put it down")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_agents_at_work_are_counted_on_it(rig):
    try:
        _open(rig)
        flow(rig, "survey")
        _click(rig, "bankMenuKey")
        assert "agents 1" in [s[0] for s in _spots(rig)], _spots(rig)
    finally:
        _tidy(rig)
