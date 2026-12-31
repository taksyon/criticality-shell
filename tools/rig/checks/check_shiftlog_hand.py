# tools/rig/checks/check_shiftlog_hand.py
"""A work order handed to the assistant (the card's key, `shiftlog hand`,
ShiftLog.hand, Assistant.takeWork): the assistant's window comes up on a
new Claude Code tab called after the order, with the order's id, title,
priority, estimate and description on its line and its picture attached;
nothing is sent, and no claude started, until Enter there, which sends the
order with the picture; with every tab open, or the assistant off, nothing
is handed over and it says why."""

import os

import check_assistant as asst
import check_assistant_shots as shots
import check_assistant_tabs as tabs
import check_shiftlog as log

RIG = {"config": asst.CONFIG, "sway_config": asst.SWAY, "group": "shiftlog-hand", "timeout": 240}

CARD = "root.find(%s, 'objectName', 'card-%%s')" % log.PANE
ORDER = {"title": "Bar: the menu opens under it", "priority": "urgent", "estimate": "2 h",
         "description": "The EDIT BAR menu comes out **under** the bar.\n\n- seen on the right bar\n- and on a second screen"}
SAID = ("Work order o0 (from the shift log): Bar: the menu opens under it\nPriority: urgent; to complete: 2 h\n\n"
        "The EDIT BAR menu comes out **under** the bar.\n\n- seen on the right bar\n- and on a second screen\n\nIts picture is attached.\n\n")


def _rows(rig, key):
    """The conversation of a tab, any of the pool: [[role, body], ...]."""
    return rig.probe("(c => { const rows = []; for (let i = 0; i < c.log.count; i++) rows.push([c.log.get(i).role, c.log.get(i).body]); return rows; })(Assistant.channel('%s'))" % key)


def _clean(rig):
    asst.tidy(rig)
    rig.wait_probe("Assistant.channels.every(c => c.idle)", True, 30)
    rig.probe(tabs.CLEAR)
    rig.wait_probe("Assistant.openTabs", ["chat", "code"], 5)


def check_a_cards_key_hands_its_order_to_the_assistant(rig):
    """The HAND TO ASSISTANT key of a hanging card: the assistant's window
    on a new tab named after the order, the order written out on its line,
    its picture attached, and nothing sent (no row in the conversation,
    nothing written to a claude). Enter there sends it, picture and all.
    The order itself is as it was."""
    _clean(rig)
    log._fresh(rig, [ORDER, {"title": "Oil the door"}])
    picture = os.path.join(rig.dir, "menu under the bar.png")
    shots.png(picture, 96, 64)
    assert rig.ipc("shiftlog", "attach", "o0", picture).startswith("attaching to")
    rig.wait_probe("(o => o.shots.length === 1 && ShiftLog.pictures.find(o.shots[0]) !== '')(ShiftLog.orders.find(o => o.id === 'o0'))", True, 15)
    was = rig.probe("ShiftLog.orders.find(o => o.id === 'o0')")
    sent = len(asst.stdin_lines(rig))
    mark = rig.mark()
    win = log._open(rig, "open")
    try:
        key = "root.find(%s, 'objectName', 'cardAssistant')" % (CARD % "o0")
        assert rig.probe("[%s.visible, %s.tip.startsWith('HAND TO ASSISTANT')]" % (key, key)) == [True, True]
        rig.click(*log._at(rig, win, "cardAssistant", top=CARD % "o0"))
        rig.wait_probe("Assistant.windowOpen", True, 10)
        rig.wait_for(lambda: asst.sway_window(rig), 15, what="the assistant's window")
        there = asst.wait_pane(rig, "window", tab="codeb", draft=SAID)
        assert there["draft"] == SAID, there
        rig.wait_probe("(c => [c.opened, c.label, c.attachments.length, c.reading.length])(Assistant.channel('codeb'))", [True, "WO Bar: the menu ope", 1, 0], 10)
        assert rig.probe("Assistant.channel('codeb').attachments[0].path") == rig.probe("ShiftLog.pictures.find(ShiftLog.orders.find(o => o.id === 'o0').shots[0])")
        # not sent: nothing said on the tab, no claude written to, none up
        rig.settle(1.0)
        assert _rows(rig, "codeb") == [] and len(asst.stdin_lines(rig)) == sent, (_rows(rig, "codeb"), asst.stdin_lines(rig)[sent:])
        assert rig.probe("(c => [c.busy, c.proc.running, c.queue.length])(Assistant.channel('codeb'))") == [False, False, 0]
        assert rig.probe("[Assistant.handover, Assistant.notTaken]") == [None, ""]
        assert rig.probe("ShiftLog.orders.find(o => o.id === 'o0')") == was, "the order changed"
        rig.shot("shiftlog-hand-assistant")
        # Enter there sends it, with the picture
        asst.keyboard_to(rig, "window")
        rig.key("Return")
        rig.wait_for(lambda: [r for r in _rows(rig, "codeb") if r[0] == "you"], 15, what="the order sent by Enter")
        said = [r for r in _rows(rig, "codeb") if r[0] == "you"][0][1]
        assert said.startswith("Work order o0 (from the shift log): Bar: the menu opens under it"), said
        rig.wait_for(lambda: len(asst.stdin_lines(rig)) > sent, 15, what="the message written to claude")
        assert "Work order o0" in str(asst.stdin_lines(rig)[sent:]), asst.stdin_lines(rig)[sent:]
        assert rig.probe("Assistant.channel('codeb').attachments.length") == 0
        rig.wait_probe("Assistant.channel('codeb').idle", True, 30)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        log._shut(rig)
        _clean(rig)
        log._fresh(rig)


def check_nothing_is_handed_over_when_it_cannot_be(rig):
    """`shiftlog hand` names an order as `summary` does and says what it
    did; with the five Claude Code tabs open it hands nothing over and
    says so, and no window comes up; with the assistant off the card has
    no such key."""
    _clean(rig)
    log._fresh(rig, [{"title": "Oil the door", "description": "it squeals"}])
    try:
        assert rig.ipc("shiftlog", "hand", "no such order") == "no work order matches"
        assert rig.ipc("shiftlog", "hand", "oil") == "handed to the assistant, not sent: Oil the door"
        rig.wait_probe("Assistant.windowOpen", True, 10)
        there = asst.wait_pane(rig, "window", tab="codeb")
        assert there["draft"] == "Work order o0 (from the shift log): Oil the door\nPriority: routine\n\nit squeals\n\n", there
        assert rig.probe("Assistant.channel('codeb').label") == "WO Oil the door"
        asst.tidy(rig)
        for _ in range(3):
            assert rig.ipc("assistant", "newTab") != ""
        rig.wait_probe("Assistant.openTabs.length", 6, 5)
        assert rig.ipc("shiftlog", "hand", "o0") == "not handed over: all its Claude Code tabs are open: close one first"
        rig.settle(0.5)
        assert rig.probe("[Assistant.windowOpen, Assistant.handover]") == [False, None]
        # the assistant off: no key on the card
        rig.probe(tabs.CLEAR)
        win = log._open(rig, "open")
        key = "root.find(%s, 'objectName', 'cardAssistant')" % (CARD % "o0")
        rig.wait_probe(key + " !== null", True, 5)
        rig.write_config({"assistant": {"enabled": False}})
        rig.wait_probe("Config.assistant.enabled", False, 10)
        rig.wait_probe(key + " === null", True, 5)
        assert rig.ipc("shiftlog", "hand", "o0") == "not handed over: the assistant is off (assistant.enabled)"
        del win
    finally:
        rig.write_config({"assistant": {"enabled": True}})
        rig.wait_probe("Config.assistant.enabled", True, 10)
        log._shut(rig)
        _clean(rig)
        log._fresh(rig)
