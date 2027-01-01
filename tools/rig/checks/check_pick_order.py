# tools/rig/checks/check_pick_order.py
"""The pick mode's ORDER and where the shift log is scrolled to after it
(services/PickMode.qml, modules/shiftlog/ShiftLogPane.qml): the window it
opens, tiled beside another so that it stands up and the new order hangs
far down its page, is scrolled to the new order's card, which is open to be
written on, whole in view and with the keys on its title; so it is when
the window takes its tiled size only a step after it came up, and when it
was up already, on another tab or at the top of its page. And a page
scrolled by hand meanwhile (a wheel, the fingers) is left where the hand
put it."""

import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_pick as pick  # noqa: E402
import check_shiftlog as log  # noqa: E402

RIG = {"group": "pick-order", "timeout": 150}

PAGE = "root.find(%s, 'objectName', 'shiftPage')" % log.PANE
# more urgent and high orders than a window's height of cards: a routine
# one hung now goes under all of them
RACK = [{"title": "Urgent job %d" % i, "priority": "urgent",
         "description": "Something long enough to be a card of some height, with words to wrap in a narrow window."} for i in range(7)] + \
       [{"title": "High job %d" % i, "priority": "high", "description": "Another card over the new one."} for i in range(7)]

# where the card being written on is in the page's view: [its top, its
# bottom, the view's height, whether its title has the keys]; null with no
# such card made
CARD_JS = r"""(function(pane, page, id) {
    const card = root.find(pane, 'objectName', 'card-' + id);
    if (!card || !card.visible)
        return null;
    const top = card.mapToItem(page, 0, 0).y;
    const title = root.find(card, 'objectName', 'cardTitle');
    return [Math.round(top), Math.round(top + card.height), Math.round(page.height), !!title && title.activeFocus === true];
})(%s, %s, %r)"""


def _hold_the_clock(rig):
    """The pick mode on, and the bar's clock held in it."""
    clock = rig.spot("popoutName", "clock")
    assert clock, "no clock on the bar"
    pick._on(rig)
    pick._over(rig, clock, "(modules/bar/Bar.qml:")
    rig.click(round(clock[0]), round(clock[1]))
    rig.wait_probe("PickMode.held !== null", True)


def _order(rig):
    """ORDER: the order it hung."""
    before = rig.probe("ShiftLog.orders.length")
    said = rig.probe("PickMode.order()")
    assert said.startswith("work order hung: "), said
    rig.wait_probe("ShiftLog.orders.length", before + 1)
    made = rig.probe("ShiftLog.orders[0]")
    rig.wait_probe("PickMode.on", False)
    rig.wait_probe(log.PANE + " !== null", True)
    rig.wait_probe("ShiftLog.pane.changing", made["id"])
    return made


def _card_in_view(rig, made, what, keys=True):
    """The new order's card, once it holds still: whole in the view (or,
    higher than the view, from its top), its title with the keys (`keys`
    False: not asked, where sway has left the keyboard with the window
    beside it)."""
    got = log._still(rig, lambda: rig.probe(CARD_JS % (log.PANE, PAGE, made["id"])), "the new order's card " + what, hold=0.6)
    top, bottom, shown, typing = got
    scrolled = rig.probe("%s.contentY - %s.originY" % (PAGE, PAGE))
    assert scrolled > 100, "%s: the new order is not far down the page (scrolled %s): the check proves nothing" % (what, scrolled)
    assert top >= 0 and (bottom <= shown + 1 or top <= 40), "%s: the card being written on is not in view: %s to %s in a view %s high (scrolled %s)" % (
        what, top, bottom, shown, scrolled)
    assert typing or not keys, "%s: the keys are not on the new order's title" % what
    assert rig.probe("ShiftLog.pane.changing") == made["id"]
    return got


def _clear(rig):
    pick._off(rig)
    rig.probe("ShiftLog.pane?.endOrder(false)")
    rig.probe("ShiftLog.sought = ''")
    rig.ipc("shiftlog", "close")
    rig.wait_probe(log.PANE + " === null", True)
    rig.ipc("units", "close")
    rig.wait_for(lambda: len(rig.windows()) == 0, 10, what="the windows to go")
    for o in rig.probe("ShiftLog.orders.map(o => o.id)"):
        rig.probe("ShiftLog.removeOrder(%r)" % o)
    rig.move(*pick.REST)


def check_order_opens_a_tiled_window_on_the_new_card(rig):
    """No shift log window up, and another window on the workspace: ORDER
    opens it tiled beside that one, half the screen wide and standing up,
    and once it is laid out its page is scrolled down to the new order's
    card, open to be written on."""
    mark = rig.mark()
    log._fresh(rig, RACK)
    try:
        rig.ipc("units", "open")
        rig.wait_for(lambda: len(rig.windows()) == 1, 10, what="the units window")
        rig.settle(0.5)
        _hold_the_clock(rig)
        made = _order(rig)
        rect = log._rect(rig)
        assert rect[2] < rect[3], "the shift log is not tiled standing up: %s" % (rect,)
        assert rig.probe(log.PANE + ".grouped") is False
        order = rig.probe(log.PANE + ".shown().map(o => o.id)")
        assert order.index(made["id"]) == len(RACK), order
        _card_in_view(rig, made, "in the window ORDER opened")
        # the window takes another size a step after it is up, as one
        # made floating and then tiled does: the cards are laid out again
        # at the new width, and the card is still in view
        wide = rect[2]
        rig.swaymsg('[title="^Shift Log$"] resize set width %d px' % (wide - 260))
        rig.wait_for(lambda: log._rect(rig)[2] < wide - 100, 10, what="the window to be narrower")
        _card_in_view(rig, made, "after the window took another size")
        # (and it stays: nothing later takes the page back to its top)
        rig.settle(1.5)
        _card_in_view(rig, made, "a while after")
    finally:
        _clear(rig)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_order_window_tiled_a_step_after_it_is_up(rig):
    """The window ORDER opens comes up the screen's width, lying down with
    its cards in groups, and is tiled narrower at once (another window
    comes beside it), as a window Hyprland first makes at one size and
    then tiles: the cards are cut into rows again standing up, the new
    card far down them, and the page ends scrolled to it."""
    mark = rig.mark()
    log._fresh(rig, RACK)
    try:
        _hold_the_clock(rig)
        before = rig.probe("ShiftLog.orders.length")
        assert rig.probe("PickMode.order()").startswith("work order hung: ")
        rig.ipc("units", "open")
        rig.wait_probe("ShiftLog.orders.length", before + 1)
        made = rig.probe("ShiftLog.orders[0]")
        rig.wait_probe(log.PANE + " !== null", True)
        rig.wait_for(lambda: len(rig.windows()) == 2, 10, what="the two windows")
        rect = log._rect(rig)
        assert rect[2] < rect[3], "the shift log is not tiled standing up: %s" % (rect,)
        rig.wait_probe(log.PANE + ".grouped", False)
        rig.wait_probe("ShiftLog.pane.changing", made["id"])
        # (the units window came last and has the keyboard)
        _card_in_view(rig, made, "tiled a step after it came up", keys=False)
        rig.settle(1.5)
        _card_in_view(rig, made, "a while after", keys=False)
    finally:
        _clear(rig)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_order_scrolls_a_window_that_is_up(rig):
    """The window up already, tiled the same, on the LOG tab: ORDER brings
    WORK ORDERS up scrolled to the new card. And on WORK ORDERS at the top
    of its page: scrolled down to it."""
    mark = rig.mark()
    log._fresh(rig, RACK)
    try:
        rig.ipc("units", "open")
        rig.wait_for(lambda: len(rig.windows()) == 1, 10, what="the units window")
        log._open(rig, "today")
        rig.wait_probe("ShiftLog.leaf", "log")
        _hold_the_clock(rig)
        made = _order(rig)
        rig.wait_probe("ShiftLog.leaf", "orders")
        # (sway gives the keyboard back to the window it was in before the
        # picker took it, the one beside this: the title's keys are asked
        # in the check above)
        _card_in_view(rig, made, "from the LOG tab", keys=False)
        # CANCEL takes it back; the page to its top, and once more
        rig.probe("ShiftLog.pane.endOrder(false)")
        rig.wait_probe("ShiftLog.orders.length", len(RACK))
        rig.probe("ShiftLog.sought = ''")
        rig.probe("%s.contentY = %s.originY" % (PAGE, PAGE))
        rig.settle(0.3)
        _hold_the_clock(rig)
        made = _order(rig)
        _card_in_view(rig, made, "from the top of WORK ORDERS", keys=False)
    finally:
        _clear(rig)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


# (a card scrolled far out of view is not made at all: as good as under it)
GONE = [10 ** 6, 10 ** 6, 0, False]


def _by_hand(rig, made, scroll, how, width):
    """The new card kept in view again (as ORDER has it), the page scrolled
    up with `scroll` at once, and the window then given another `width`:
    the hold ended with the scroll, and laying the cards out again leaves
    the page with the hand, the card's foot under the view."""
    kept = "ShiftLog.pane.settling"
    began = time.monotonic()
    rig.probe("ShiftLog.pane.beginFresh(ShiftLog.orders.find(o => o.id === %r))" % made["id"])
    assert rig.probe(kept) is True, "the card is not being kept in view: the check proves nothing"
    scroll()
    rig.wait_probe(kept, False, timeout=1)
    # (by itself the hold ends after 1.5 s)
    took = time.monotonic() - began
    assert took < 1.2, "%s: too slow (%.1f s) to tell the scroll from the hold running out" % (how, took)
    was = log._rect(rig)[2]
    rig.swaymsg('[title="^Shift Log$"] resize set width %d px' % width)
    rig.wait_for(lambda: abs(log._rect(rig)[2] - was) > 50, 10, what="the window to take another width")
    top, bottom, shown, _ = log._still(rig, lambda: rig.probe(CARD_JS % (log.PANE, PAGE, made["id"])) or GONE,
                                       "the page after " + how, hold=0.6)
    assert bottom > shown + 20, "%s: the page was taken back to the new card: it is at %s to %s in a view %s high" % (how, top, bottom, shown)
    rig.settle(1.0)
    top, bottom, shown, _ = rig.probe(CARD_JS % (log.PANE, PAGE, made["id"])) or GONE
    assert bottom > shown + 20, "%s: the page was taken back to the new card a while after: %s to %s in a view %s high" % (how, top, bottom, shown)


def check_order_leaves_a_page_scrolled_by_hand(rig):
    """While the new card is kept in view, a wheel turned up on the page,
    or the fingers, ends that: the window resized right after (the cards
    laid out again, which would bring the card back) leaves the page
    where the hand put it."""
    mark = rig.mark()
    log._fresh(rig, RACK)
    try:
        rig.ipc("units", "open")
        rig.wait_for(lambda: len(rig.windows()) == 1, 10, what="the units window")
        rig.settle(0.5)
        _hold_the_clock(rig)
        made = _order(rig)
        _card_in_view(rig, made, "in the window ORDER opened")
        rect = log._rect(rig)
        wide = rect[2]
        # over the cards above the new one
        rig.move(round(rect[0] + rect[2] / 2), round(rect[1] + 140))
        rig.settle(0.3)
        _by_hand(rig, made, lambda: rig.wheel(-3), "a wheel", wide - 260)
        _by_hand(rig, made, lambda: rig.pointer.scroll(-400), "the fingers", wide - 120)
    finally:
        _clear(rig)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
