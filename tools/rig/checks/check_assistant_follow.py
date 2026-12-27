# tools/rig/checks/check_assistant_follow.py
"""The assistant's conversation follows what comes in while it is at its
end, and only then: a message sent, tools folding into their stretch, a
reply growing as it streams, a leave asked, a message queued, an agent's
report. So it does with the plate shut and opened meanwhile, another tab
looked at, focus mode turned, the text made larger and the window made
another size. Scrolled up by hand (the wheel, fingers on the pad, Page Up)
it stays on the very words it was scrolled to, whatever comes in under
them; back at the end by the wheel, Page Down or the key to the end it
follows again. In a conversation of 300 rows, at a scale of 1.6."""

import json

from check_assistant_links import PANE
from check_assistant_scroll import FILL

RIG = {
    "size": (1800, 1125),
    "scale": 1.6,
    "config": {"assistant": {"width": 540, "margin": 24, "measure": 760, "messageFont": "Noto Sans", "messageFontSize": 14,
                             "commandFontSize": 12, "focus": True}, "appearance": {"fontScale": 1.35}},
    "group": "assistant-follow",
    "timeout": 300,
}

WINDOW = '(Assistant.panes.find(p => p.place === "window") ?? null)'
# whether it keeps to the end, how far short of it it is, and the row at
# the top of the view with how far into it that is
AT = """(function(v) {
    const i = v.indexAt(1, v.contentY + 0.5), it = i >= 0 ? v.itemAtIndex(i) : null;
    const end = v.footerItem;
    return {stick: v.stick, off: end ? end.y + end.height - v.contentY - v.height : 1e9, row: i, into: it ? v.contentY - it.y : -1,
            rows: v.count, busy: v.pane.talk.busy};
})(%s.view)"""


def _at(rig, pane=PANE):
    return rig.probe(AT % pane)


def _follows(rig, what, pane=PANE):
    """At the end, held there, or there again within a moment (rows are
    laid out in steps)."""
    try:
        rig.wait_for(lambda: (lambda a: a["stick"] and abs(a["off"]) < 1.5)(_at(rig, pane)) or None, 1.5, interval=0.05)
    except Exception as e:
        raise AssertionError("%s: the view is not at the end: %s" % (what, _at(rig, pane))) from e


def _turn(rig, words, each, pane=PANE, channel="code", tail=0):
    """A turn sent, and `each(n)` called all the while it runs (and until
    `tail` more rows of a turn of its own have come)."""
    rows = rig.probe("Assistant.%s.log.count" % channel)
    assert rig.probe("%s.talk.send(%s)" % (pane, json.dumps(words))) is True, words
    n = 0
    seen = False
    for _ in range(400):
        each(n)
        n += 1
        busy, now = rig.probe("[Assistant.%s.busy, Assistant.%s.log.count]" % (channel, channel))
        seen = seen or busy
        if seen and not busy and now >= rows + 2 + tail:
            break
        rig.settle(0.03)
    else:
        raise AssertionError("%r never ended" % words)
    rig.settle(0.3)
    each(n)


def _over(rig, pane, off=(0, 0)):
    x, y = rig.probe("(function(v) { const a = v.mapToItem(null, v.width / 2, v.height / 2); return [a.x, a.y]; })(%s.view)" % pane)
    rig.move(round(off[0] + x), round(off[1] + y))


def _wheel(rig, notches):
    _over(rig, PANE)
    for _ in range(abs(notches)):
        rig.wheel(1 if notches > 0 else -1)
        rig.settle(0.05)
    rig.settle(0.6)


def _pad(rig, dy, steps, lift=True):
    """Fingers on the pad: so many moves of dy px each (up: less than 0),
    as Coast hears them."""
    say = "%s.view.coast.handle({phase: Qt.%s, x: 40, y: 40, angleDelta: {x: 0, y: %r}, pixelDelta: {x: 0, y: 0}, accepted: true, modifiers: 0}, Date.now())"
    rig.probe(say % (PANE, "ScrollBegin", 0))
    gain = rig.probe(PANE + ".view.coast.gain")
    for _ in range(steps):
        rig.probe(say % (PANE, "ScrollUpdate", -dy * 12 / gain))
        rig.settle(0.03)
    if lift:
        rig.settle(0.15)
        rig.probe(say % (PANE, "ScrollEnd", 0))


def _open(rig, tab="code"):
    rig.ipc("assistant", tab)
    rig.wait_plate("assistant", True)
    rig.wait_probe(PANE + "?.tab ?? ''", tab, 10)
    rig.settle(0.5)


def _tidy(rig):
    rig.move(5, 5)
    rig.ipc("assistant-window", "close")
    rig.wait_probe("Assistant.windowOpen", False)
    rig.ipc("assistant", "close")
    rig.wait_probe("Assistant.panes.length", 0, 10)
    rig.probe("Config.assistant.focus = true")
    rig.probe("Config.appearance.fontScale = 1.35")
    rig.probe("Assistant.readings = {}")
    rig.probe("Assistant.chat.clear()")
    rig.probe("Assistant.code.clear()")


def check_the_end_is_followed_through_every_turn(rig):
    """On the plate, with focus mode on and off, a turn of every kind."""
    mark = rig.mark()
    try:
        for focus in (True, False):
            rig.probe("Config.assistant.focus = %s" % json.dumps(focus))
            rig.probe(FILL)
            _open(rig)
            _follows(rig, "opened")
            for words, tail in (("steps 5 go", 0), ("stream 4 go", 0), ("agents 1 go", 1), ("meanwhile go", 0), ("explain go", 0), ("flood 40 go", 0)):
                _turn(rig, words, lambda n: _follows(rig, "%r, focus mode %s" % (words, focus)), tail=tail)
            # leave asked, the card up and down again, a message queued
            rig.probe(PANE + ".talk.send('ask slow go')")
            rig.wait_probe("Assistant.code.ask !== null", True, 10)
            _follows(rig, "leave asked")
            rig.probe(PANE + ".talk.send('and this after it')")
            _follows(rig, "a message queued")
            rig.probe("Assistant.code.answer(Assistant.code.ask, true)")
            _follows(rig, "leave given")
            rig.wait_for(lambda: rig.probe("!Assistant.code.busy && Assistant.code.queue.length === 0") or None, 20, what="both turns over")
            rig.settle(0.3)
            _follows(rig, "the queued one answered")
            if focus:
                rig.shot("follow-at-the-end")
            _tidy(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_the_end_is_followed_as_the_pane_changes(rig):
    """While a reply streams: the plate shut and opened, another tab and
    back, focus mode turned, the text larger and back; and the window made
    another size."""
    mark = rig.mark()
    try:
        rig.probe(FILL)
        _open(rig)

        def meddle(n):
            if n == 3:
                rig.ipc("assistant", "close")
                rig.wait_plate("assistant", False)
                rig.settle(0.4)
                _open(rig)
            elif n == 6:
                rig.ipc("assistant", "chat")
                rig.settle(0.4)
                _open(rig)
            elif n in (9, 12):
                rig.probe("Config.assistant.focus = %s" % json.dumps(n == 12))
            elif n in (15, 18):
                rig.probe("Config.appearance.fontScale = %s" % (1.35 if n == 18 else 1.6))
                rig.settle(0.3)
            _follows(rig, "step %d of the reply" % n)
        _turn(rig, "stream 9 go", meddle)
        rig.ipc("assistant", "close")
        rig.wait_plate("assistant", False)
        rig.ipc("assistant-window", "code")
        rig.wait_for(lambda: rig.probe(WINDOW + "?.shown ?? false") or None, 15, what="the window's pane")
        rig.swaymsg('[title="^Assistant$"] floating enable, resize set 900 900, move position 20 60')
        rig.settle(0.8)

        def resize(n):
            if n % 4 == 1:
                rig.swaymsg('[title="^Assistant$"] resize set %d %d' % ((700, 700), (560, 900), (1000, 620))[n // 4 % 3])
                rig.settle(0.5)
            _follows(rig, "the window resized, step %d" % n, WINDOW)
        _turn(rig, "steps 8 go", resize, WINDOW)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_scrolled_up_it_stays(rig):
    """By the wheel, the pad and Page Up; and down again by the wheel, Page
    Down and the key to the end."""
    mark = rig.mark()

    def stays(what):
        rig.settle(0.8)
        was = _at(rig)
        assert not was["stick"], "%s: still held on to the end: %s" % (what, was)
        for words, tail in (("steps 4 go", 0), ("stream 2 go", 0), ("agents 1 go", 1)):
            def same(n):
                now = _at(rig)
                assert not now["stick"] and now["row"] == was["row"] and abs(now["into"] - was["into"]) < 0.6, \
                    "%s, then %r: the view moved from %s to %s" % (what, words, was, now)
            _turn(rig, words, same, tail=tail)

    def again(what):
        _follows(rig, what)
        _turn(rig, "steps 3 go", lambda n: _follows(rig, what + ", then a turn"))

    def key(name):
        x, y = rig.probe("(function(e) { const a = e.mapToItem(null, e.width / 2, 8); return [a.x, a.y]; })(%s.entry)" % PANE)
        rig.click(round(x), round(y))
        rig.key(name)
        rig.settle(0.3)
    try:
        rig.probe(FILL)
        _open(rig)
        _wheel(rig, -3)
        stays("three notches up")
        _over(rig, PANE)
        for _ in range(200):
            rig.wheel(1)
            if _at(rig)["stick"]:
                break
        rig.settle(0.6)
        again("the wheel turned back down")
        key("Page_Up")
        stays("Page Up")
        for _ in range(30):
            if _at(rig)["stick"]:
                break
            key("Page_Down")
        again("Page Down")
        _over(rig, PANE)
        rig.pointer.scroll(-360, steps=12)
        rig.settle(1.5)
        stays("fingers up the pad")
        rig.shot("follow-scrolled-up")
        x, y = rig.wait_for(lambda: rig.spot("objectName", "endKey", top=PANE), 5, what="the key to the end")
        rig.click(round(x), round(y))
        again("the key to the end")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_a_slow_scroll_leaves_the_end_of_a_reply(rig):
    """Two pixels at a time, while the reply grows: it is not taken back at
    each step. And fingers down the pad at the end, or resting on it, do
    not let go of it."""
    mark = rig.mark()
    try:
        rig.probe(FILL)
        _open(rig)
        rig.probe(PANE + ".talk.send('stream 9 go')")
        rig.wait_probe("Assistant.code.live >= 0", True, 10)
        rig.settle(0.5)
        _pad(rig, 2, 6, lift=False)
        for _ in range(8):
            _follows(rig, "fingers resting at the end")
        _pad(rig, -2, 12)
        rig.settle(0.3)
        was = _at(rig)
        assert was["busy"] and not was["stick"], "a slow scroll up was taken back: %s" % was
        rig.settle(1)
        now = _at(rig)
        assert not now["stick"] and now["row"] == was["row"] and abs(now["into"] - was["into"]) < 0.6, (was, now)
        rig.wait_probe("Assistant.code.busy", False, 20)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)
