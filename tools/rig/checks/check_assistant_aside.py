# tools/rig/checks/check_assistant_aside.py
"""A question asked beside the assistant's conversation (/btw): sent to
the claude that is up in the middle of its turn, or to one of its own that
resumes the conversation and keeps nothing; asked again if the turn ends
with it unanswered; answered on a card at the foot of the conversation,
which never has a word of it. Another asks on, Escape puts the card away
and nothing else, /btw alone brings it back, and it stays inside the
conversation's place on the plate, in a low window and on a desk."""

RIG = {
    "size": (1800, 1125),
    "config": {"assistant": {"width": 540}, "appearance": {"fontScale": 1.2}},
    "sway_config": ['for_window [title="^Assistant$"] floating enable, border none', "floating_maximum_size -1 x -1",
                    "floating_minimum_size 100 x 100"],
    "group": "assistant-aside",
    "timeout": 240,
}

PANE = '(Assistant.panes.find(p => p.place === "%s") ?? null)'
PLATE = PANE % "plate"
SIDE = "Assistant.%s.aside"
STATE = "(function(a) { return {asked: a.asked, waiting: a.waiting, shown: a.shown, early: a.early}; })(" + SIDE + ")"
ROWS = "(function(l) { const o = []; for (let i = 0; i < l.count; i++) o.push(l.get(i).body); return o; })(Assistant.%s.log)"
CARD = """(function(p) {
    const c = root.find(p, 'objectName', 'asideCard'), v = root.find(p, 'objectName', 'asideView');
    if (!c) return null;
    const b = c.box, a = c.mapToItem(p, 0, 0), t = b.mapToItem(p, 0, 0);
    return {card: [a.x, a.y, c.width, c.height], box: [t.x, t.y, b.width, b.height], pane: [p.width, p.height],
            view: v.height, most: v.contentHeight, low: p.low, desk: p.desk};
})(%s)"""


def side(rig, tab="code"):
    return rig.probe(STATE % tab)


def asides(rig):
    return [c for c in rig.claude_calls() if "aside" in c]


def opened(rig, tab="code"):
    """The plate up on the tab, with nothing said there."""
    rig.probe("Assistant.%s.clear()" % tab)
    rig.ipc("assistant", tab)
    rig.wait_probe(PLATE + "?.tab ?? ''", tab, 10)
    rig.settle(0.8)
    # (a click hands it the keys under sway)
    at = rig.wait_for(lambda: rig.spot("objectName", "messageBox", top=PLATE), 5, what="the box to type in")
    rig.click(round(at[0]), round(at[1]))
    rig.settle(0.2)
    rig.probe(PLATE + ".entry.clear()")


def say(rig, words):
    rig.type(words)
    rig.wait_probe(PLATE + ".draft()", words, 5)
    rig.key("Return")


def answered(rig, n, tab="code", timeout=15):
    def done():
        s = side(rig, tab)
        return s if len(s["asked"]) == n and not s["waiting"] else None
    return rig.wait_for(done, timeout, what="%d answered on the side" % n)


def inside(rig, place, what):
    g = rig.wait_for(lambda: rig.probe(CARD % (PANE % place)), 5, what="the card (%s)" % what)
    cx, cy, cw, ch = g["card"]
    bx, by, bw, bh = g["box"]
    assert cx >= bx - 0.5 and cx + cw <= bx + bw + 0.5 and cy >= by - 0.5 and abs(cy + ch - by - bh) < 1, "%s: %r" % (what, g)
    assert g["view"] > 10, "%s: no room for the answer: %r" % (what, g)
    return g


def check_asked_in_the_middle_of_a_turn(rig):
    opened(rig)
    before = len(asides(rig))
    say(rig, "slow one")
    rig.wait_probe("Assistant.code.busy", True, 5)
    rig.settle(1)
    say(rig, "/btw what is it")
    s = answered(rig, 1)
    assert s["asked"][0] == {"question": "what is it", "response": "Aside: **what is it**", "error": ""}, s
    assert rig.probe("Assistant.code.busy"), "the turn did not go on under it"
    assert rig.probe(PLATE + ".draft()") == "", "the question is still in the box"
    call = asides(rig)[before]
    assert "--no-session-persistence" not in call["args"], "it did not go to the claude at work: %r" % call
    inside(rig, "plate", "the plate")
    rig.shot("aside-plate")
    # asked on, with what went before it
    say(rig, "/btw and then")
    s = answered(rig, 2)
    assert s["asked"][1]["response"] == "Aside: **and then** (after 1)", s
    assert asides(rig)[-1]["history"] == [{"question": "what is it", "response": "Aside: **what is it**"}], asides(rig)[-1]
    rig.wait_probe("Assistant.code.busy", False, 15)
    rows = rig.probe(ROWS % "code")
    assert rows == ["slow one", "Slow reply to: slow one"], "the conversation has something of it: %r" % rows


def check_asked_with_no_turn_under_way(rig):
    opened(rig)
    say(rig, "sess aside hello")
    rig.wait_for(lambda: rig.probe("Assistant.code.log.count") == 2 and not rig.probe("Assistant.code.busy || Assistant.code.proc.running"), 20, what="the turn over")
    rows = rig.probe(ROWS % "code")
    say(rig, "/btw are you there")
    s = answered(rig, 1)
    assert s["asked"][0]["response"] == "Aside: **are you there**", s
    args = asides(rig)[-1]["args"]
    assert "--no-session-persistence" in args and args[args.index("--resume") + 1] == "s-aside", args
    # (at once, with the one before still leaving)
    say(rig, "/btw broken")
    s = answered(rig, 2)
    assert s["asked"][1]["error"] == "the side is broken" and s["asked"][1]["response"] == "", s
    assert rig.probe(ROWS % "code") == rows and not rig.probe("Assistant.code.busy"), "the conversation heard of it"
    rig.shot("aside-error")


def check_a_turn_ending_first_is_no_loss(rig):
    opened(rig)
    before = len(asides(rig))
    say(rig, "slow two")
    rig.wait_probe("Assistant.code.busy", True, 5)
    rig.settle(2.2)
    say(rig, "/btw slowly now")
    rig.wait_probe((SIDE % "code") + ".shared", True, 5)
    # one at a time: another waits in the box
    say(rig, "/btw too soon")
    s = side(rig)
    assert s["early"] and len(s["asked"]) == 1 and rig.probe(PLATE + ".draft()") == "/btw too soon", s
    rig.probe(PLATE + ".entry.clear()")
    s = answered(rig, 1, timeout=25)
    assert s["asked"][0]["response"] == "Aside: **slowly now**" and not s["early"], s
    calls = asides(rig)[before:]
    assert [("--no-session-persistence" in c["args"]) for c in calls] == [False, True], calls


def check_escape_puts_the_card_away_and_btw_brings_it_back(rig):
    opened(rig, "chat")
    say(rig, "/btw first")
    answered(rig, 1, "chat")
    rig.type("half a word")
    rig.key("Escape")
    rig.wait_probe((SIDE % "chat") + ".shown", False, 5)
    assert rig.probe(PLATE + ".draft()") == "half a word" and rig.probe(PLATE + ".shown"), "Escape did more than that"
    rig.probe(PLATE + ".entry.clear()")
    say(rig, "/btw")
    rig.wait_probe((SIDE % "chat") + ".shown", True, 5)
    assert len(side(rig, "chat")["asked"]) == 1, side(rig, "chat")
    # put away with its cross, and a new one starts afresh
    at = rig.wait_for(lambda: rig.spot("objectName", "asideClose", top=PLATE), 5, what="the card's cross")
    rig.click(round(at[0]), round(at[1]))
    rig.wait_probe((SIDE % "chat") + ".shown", False, 5)
    say(rig, "/btw second")
    s = answered(rig, 1, "chat")
    assert s["asked"][0]["response"] == "Aside: **second**", s
    # a word that only begins so is a message
    say(rig, "/btwice")
    rig.wait_for(lambda: rig.probe("Assistant.chat.log.count") > 0, 10, what="/btwice sent as a message")
    # and it goes with its conversation
    rig.probe("Assistant.chat.clear()")
    s = side(rig, "chat")
    assert not s["shown"] and s["asked"] == [], s


def check_the_card_in_every_size_of_window(rig):
    rig.probe("Assistant.code.clear()")
    rig.ipc("assistant-window", "code")
    rig.wait_probe((PANE % "window") + "?.shown ?? false", True, 15)
    try:
        # a long answer: it scrolls inside the card
        rig.probe("(function(a) { a.shown = true; a.asked = [{question: 'size', response: 'A line of it.\\n\\n'.repeat(60), error: ''}]; })(%s)" % (SIDE % "code"))
        for w, h, kind in ((700, 420, "low"), (640, 900, ""), (1500, 900, "desk")):
            rig.swaymsg('[title="^Assistant$"] resize set %d %d' % (w, h))
            rig.wait_for(lambda: abs(rig.probe((PANE % "window") + ".height") - h) < 60 or None, 5, what="the pane %d high" % h)
            rig.settle(0.8)
            g = inside(rig, "window", "%dx%d" % (w, h))
            assert kind == "" or g[kind], "%dx%d is not %s: %r" % (w, h, kind, g)
            assert g["most"] > g["view"] and g["card"][3] < g["box"][3], "it does not scroll: %r" % g
            rig.shot("aside-%dx%d" % (w, h))
    finally:
        rig.probe("Assistant.code.clear()")
        rig.ipc("assistant-window", "close")
