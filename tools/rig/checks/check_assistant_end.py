# tools/rig/checks/check_assistant_end.py
"""The end of the assistant's conversation, and its keys at the user's
text size: a lit rule under the last message with an END tag (LIVE while
a reply is coming), and, scrolled up away from it, a key that goes back
down; the panel's keys (header, tabs, bank, send) a size that is easy to
hit and with legends in the text colour, still fitting a 540 px plate at a
font scale of 1.1 and 1.35 and the narrowest plate there is. Nothing of
it moves while the conversation is idle. The pictures it takes (in the
results dir's shots/) are the plate at each size."""

RIG = {
    "size": (1800, 1125),
    "config": {"assistant": {"width": 540}, "appearance": {"fontScale": 1.35}},
    "group": "assistant-end",
    "timeout": 240,
}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
FIND = "root.find(" + PANE + ", 'objectName', %r)"
VIEW = "root.find(null, 'objectName', 'talkColumn').parent.parent"
# where the pane is on the screen: [x, y, w, h]
RECT = "(function(p) { const a = p.mapToItem(null, 0, 0); return [a.x, a.y, p.width, p.height]; })(" + PANE + ")"
# an item of the pane: on show, and its box in the pane's space
BOX = """(function(p, name) {
    const it = root.find(p, 'objectName', name);
    if (!it) return null;
    const a = it.mapToItem(p, 0, 0);
    let shown = it.visible;
    for (let q = it; q && shown; q = q.parent) shown = q.visible;
    return {shown: shown, x: a.x, y: a.y, w: it.width, h: it.height, strong: it.strong === true};
})(%s, %%r)""" % PANE
# the end mark against the view: its top and bottom, and the view's
# window onto the conversation, in the view's content
END = """(function(v, e) {
    if (!e) return null;
    const a = e.mapToItem(v.contentItem, 0, 0);
    return {top: a.y, bottom: a.y + e.height, from: v.contentY, to: v.contentY + v.height, shown: e.visible};
})(%s, root.find(%s, 'objectName', 'talkEnd'))""" % (VIEW, PANE)
FILL = """(function(c) {
    c.clear();
    for (let i = 0; i < 14; i++) {
        c.add('you', 'Question ' + i + ': what does the reactor do at this step?');
        c.add('claude', 'Answer ' + i + '. The coolant loop carries the heat away, and the rods are lowered a notch at a time.\\n\\n```\\nstep ' + i + '\\n```');
    }
})(Assistant.%s)"""
# the keys of the panel, by objectName, and the least each is tall at
# ui 1 (Tokens.s of it)
KEYS = {
    "historyKey": 26, "newKey": 26, "popKey": 26, "lockKey": 26, "focusKey": 26,
    "chatKey": 38, "codeKey": 38,
    "attachKey": 34, "commandKey": 34, "agentKey": 34, "modelKey": 34, "effortKey": 34, "modeKey": 34, "dictateKey": 34,
    "sendKey": 44,
}
# (the effort key is a part of the model menu on a narrow plate)
OPTIONAL = {"effortKey"}
BANK = ["attachKey", "commandKey", "agentKey", "modelKey", "effortKey", "modeKey", "dictateKey"]


def shown(rig, name):
    """Whether an item of the pane is on show (the probe finds nothing
    hidden)."""
    b = rig.probe(BOX % name)
    return bool(b and b["shown"])


def view(rig):
    return rig.probe("(function(v) { return {y: v.contentY, end: Math.max(0, v.contentHeight - v.height), stick: v.stick}; })(%s)" % VIEW)


def opened(rig, tab):
    rig.probe(FILL % tab)
    rig.ipc("assistant", tab)
    rig.wait_plate("assistant", True)
    rig.wait_probe(PANE + "?.tab ?? ''", tab, 10)
    rig.wait_for(lambda: (rig.probe(VIEW + ".contentHeight") or 0) > 2 * (rig.probe(VIEW + ".height") or 1e9) or None, 10,
                 what="the conversation laid out")
    rig.wait_for(lambda: view(rig)["stick"] and abs(view(rig)["y"] - view(rig)["end"]) < 1 or None, 10, what="the view at the end")
    rig.settle(0.8)


def pane_still(rig):
    """The plate stands still: nothing on it redraws while it is idle."""
    x, y, w, h = rig.probe(RECT)
    rig.move(5, 5)
    rig.wait_still((int(x), int(y), int(w), int(h)), timeout=6, interval=0.6)


def shut(rig):
    rig.ipc("assistant", "close")
    rig.wait_plate("assistant", False)
    rig.probe("Assistant.chat.clear()")
    rig.probe("Assistant.code.clear()")


def keys_now(rig):
    """The panel's keys as they are now, the pane's width and the least
    each key may be tall (and the model key wide) at this scale."""
    boxes = {n: rig.probe(BOX % n) for n in KEYS}
    least = {n: rig.probe("Tokens.s(%d)" % h) for n, h in KEYS.items()}
    least["model"] = rig.probe("Tokens.s(64)")
    return boxes, rig.probe(PANE + ".width"), least


def bank_fits(what, boxes, pw, least):
    """Every key of the bank on show is inside the pane, none on another,
    and the model key keeps room for its name."""
    shown = [(n, boxes[n]) for n in BANK if boxes[n] and boxes[n]["shown"]]
    assert len(shown) >= 6, "%s: bank keys missing: %r" % (what, boxes)
    for n, b in shown:
        assert b["x"] >= -0.5 and b["x"] + b["w"] <= pw + 0.5, "%s: %s off the pane (%r, pane %r wide)" % (what, n, b, pw)
    for (n1, a), (n2, b) in zip(shown, shown[1:]):
        assert a["x"] + a["w"] <= b["x"] + 0.5, "%s: %s runs into %s: %r %r" % (what, n1, n2, a, b)
    model = dict(shown)["modelKey"]
    assert model["w"] >= least, "%s: the model key is %r wide, under %r: %r" % (what, model["w"], least, shown)


def check_end_of_the_conversation_is_marked(rig):
    try:
        opened(rig, "code")
        rig.shot("end-at-the-end-1.35")
        rig.probe(VIEW + ".contentY = %s.contentHeight / 3" % VIEW)
        rig.wait_for(lambda: not view(rig)["stick"] or None, 5, what="the view let go of the end")
        rig.settle(0.5)
        rig.shot("end-scrolled-up-1.35")
        rig.probe(VIEW + ".contentY = Math.max(0, %s.contentHeight - %s.height)" % (VIEW, VIEW))
        rig.wait_for(lambda: view(rig)["stick"] or None, 5, what="the view back at the end")

        # at the end: the mark under the last message, in sight, saying END
        end = rig.probe(END)
        assert end is not None, "no end mark (objectName talkEnd) under the conversation"
        assert end["shown"], end
        assert end["top"] >= end["from"] - 0.5 and end["bottom"] <= end["to"] + 0.5, "the end mark is not in sight at the end: %r" % end
        assert rig.probe(FIND % "talkEndTag" + ".text") == "END"
        assert not shown(rig, "endKey"), "the key to the end shows at the end"
        pane_still(rig)

        # scrolled up: the mark out of sight, the key to the end on show;
        # the key takes the view to the end and goes
        rig.probe(VIEW + ".contentY = 0")
        rig.wait_for(lambda: not view(rig)["stick"] or None, 5, what="the view let go of the end")
        end = rig.probe(END)
        assert end["top"] > end["to"], "the end mark in sight at the top: %r" % end
        key = rig.wait_for(lambda: rig.spot("objectName", "endKey", top=PANE), 5, what="the key to the end")
        pane_still(rig)
        rig.click(round(key[0]), round(key[1]))
        rig.wait_for(lambda: view(rig)["stick"] and abs(view(rig)["y"] - view(rig)["end"]) < 1 or None, 5, what="the key to take the view to the end")
        rig.wait_for(lambda: not shown(rig, "endKey") or None, 5, what="the key to the end to go")

        # a reply coming: LIVE, and END again once it is in
        rig.probe(PANE + ".talk.send('slow tell me more')")
        rig.wait_probe("Assistant.code.busy", True, 10)
        rig.wait_probe(FIND % "talkEndTag" + ".text", "LIVE", 5)
        rig.wait_probe("Assistant.code.busy", False, 20)
        rig.wait_probe(FIND % "talkEndTag" + ".text", "END", 5)
        assert view(rig)["stick"], "the view left the end as the reply came in"
    finally:
        shut(rig)


def check_keys_are_big_enough_to_hit(rig):
    try:
        opened(rig, "code")
        rig.probe(VIEW + ".contentY = 0")
        rig.settle(0.5)
        # (every picture first, then what is judged of each)
        seen = []
        for scale in (1.35, 1.1):
            rig.probe("Config.appearance.fontScale = %r" % scale)
            rig.wait_probe("Tokens.font.scale", scale, 5)
            rig.settle(0.8)
            rig.shot("keys-%s" % scale)
            seen.append(("font scale %s" % scale, keys_now(rig)))
        # the narrowest plate there is
        rig.probe("Config.assistant.width = 320")
        rig.settle(0.8)
        rig.shot("keys-narrow-1.1")
        seen.append(("a 320 px plate at 1.1", keys_now(rig)))
        for what, (boxes, pw, least) in seen:
            for name, want in KEYS.items():
                b = boxes[name]
                assert b is not None or name in OPTIONAL, "%s: no key %s on show" % (what, name)
                if b and b["shown"]:
                    assert b["h"] >= least[name] - 0.5, "%s: %s is %r tall, under %r" % (what, name, b["h"], least[name])
                    assert b["strong"], "%s: %s is not a strong key (legend in the text colour)" % (what, name)
            bank_fits(what, boxes, pw, least["model"])
    finally:
        rig.probe("Config.assistant.width = 540")
        rig.probe("Config.appearance.fontScale = 1.35")
        shut(rig)
