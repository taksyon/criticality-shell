# tools/rig/checks/check_assistant_end.py
"""The end of the assistant's conversation, and its keys at the user's
text size: a lit rule under the last message with an END tag (LIVE while
a reply is coming), and, scrolled up away from it, a key that goes back
down, over no copy key; the panel's keys (header, tabs, bank, send) a
size that is easy to hit, legends in the text colour and plain against
their faces (dimmed ones too), still fitting a 540 px plate at a font
scale of 1.1 and 1.35 and the narrowest plate there is, the mode key's
legend whole, the narrow glyph keys' tips right. Nothing of it moves
while the conversation is idle. The pictures it takes (in the results
dir's shots/) are the plate at each size."""

import subprocess

from rig import RigError, Skip, tool

RIG = {
    "size": (1800, 1125),
    "config": {"assistant": {"width": 540}, "appearance": {"fontScale": 1.35}},
    "group": "assistant-end",
    "timeout": 240,
}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
FIND = "root.find(" + PANE + ", 'objectName', %r)"
VIEW = "root.find(null, 'objectName', 'talkView')"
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
# ui 1 (Tokens.s of it). (The header menu's, FOCUS MODE and the other
# place's, are check_assistant_header's: they are on show only with it down.)
KEYS = {
    "headMoreKey": 26, "lockKey": 26,
    "chatKey": 38, "codeKey": 38, "historyKey": 38, "newKey": 38,
    "attachKey": 34, "commandKey": 34, "agentKey": 34, "modelKey": 34, "effortKey": 34, "modeKey": 34, "dictateKey": 34,
    "sendKey": 44,
}
# (the effort key is a part of the model menu on a narrow plate)
OPTIONAL = {"effortKey"}
BANK = ["attachKey", "commandKey", "agentKey", "modelKey", "effortKey", "modeKey", "dictateKey"]
# the keys the chat tab has but can't press (it has no tools)
GREY = ["commandKey", "agentKey", "modeKey"]
# How a key looks: its legend's (or glyph's) colour, its face's and its
# rim's, how opaque it is all told, and Colours' text and edgeStrong and
# the base a plate is drawn on, each as [r, g, b, a].
LOOK = """(function(p, name) {
    const k = root.find(p, 'objectName', name);
    if (!k) return null;
    const c = x => [x.r, x.g, x.b, x.a];
    function kid(i, n) {
        if (!i) return null;
        if (i.objectName === n) return i;
        for (const ch of i.children) { const f = kid(ch, n); if (f) return f; }
        return null;
    }
    const legend = kid(k, 'keyLegend'), glyph = kid(k, 'keyGlyph'), face = kid(k, 'keyFace');
    const ink = legend && legend.visible ? legend : glyph;
    let o = 1;
    for (let q = k; q && q !== p; q = q.parent) o *= q.opacity;
    return {ink: c(ink.color), face: c(face.color), rim: c(face.borderColor), opacity: o,
            lit: k.lit, hovered: k.hovered, enabled: k.enabled,
            text: c(Colours.text), edgeStrong: c(Colours.edgeStrong), base: c(Colours.base)};
})(%s, %%r)""" % PANE
# the mode key's legend: what it says and whether it is cut short
LEGEND = """(function(k) {
    function kid(i, n) {
        if (!i) return null;
        if (i.objectName === n) return i;
        for (const ch of i.children) { const f = kid(ch, n); if (f) return f; }
        return null;
    }
    const l = kid(k, 'keyLegend');
    return l ? {text: l.text, shown: l.visible, cut: l.truncated, w: l.width, need: l.implicitWidth} : null;
})(%s)""" % (FIND % "modeKey")
# the code copy key of a reply (`back`: the how manyth from the end)
CODE_COPY = """(function(p, back) {
    const col = root.find(p, 'objectName', 'talkColumn');
    const rs = Array.from(col.children).filter(d => d.visible && d.role !== undefined).sort((a, b) => a.index - b.index).filter(r => r.role === 'claude');
    function kid(i, n) {
        if (!i) return null;
        if (i.objectName === n) return i;
        for (const ch of i.children) { const f = kid(ch, n); if (f) return f; }
        return null;
    }
    return kid(rs[rs.length - back], 'codeCopy');
})(%s, %%d)""" % PANE
# The key to the end against every key of a message (its code's copy key,
# its own copy and pass-on keys, on show or not: they show on a hover),
# each by where a click takes it, in the conversation's box; and the
# view's window in that box.
ACTIONS = """(function(p) {
    const key = root.find(p, 'objectName', 'endKey');
    const box = key.parent;
    const col = root.find(p, 'objectName', 'talkColumn');
    const v = col.parent;
    const va = v.mapToItem(box, 0, 0);
    const out = [];
    function hit(i) { return Array.from(i.children).find(c => c.hoverEnabled !== undefined) ?? i; }
    function walk(i) {
        if (['codeCopy', 'copyKey', 'passKey'].includes(i.objectName)) {
            const h = hit(i), a = h.mapToItem(box, 0, 0);
            out.push({name: i.objectName, x: a.x, y: a.y, w: h.width, h: h.height});
        }
        for (const ch of i.children) walk(ch);
    }
    // (the rows the view holds for later are not on show)
    for (const d of Array.from(col.children).filter(d => d.visible))
        walk(d);
    const ka = key.mapToItem(box, 0, 0);
    return {key: {x: ka.x, y: ka.y, w: key.width, h: key.height, shown: key.visible},
            view: {x: va.x, y: va.y, w: v.width, h: v.height}, actions: out};
})(%s)""" % PANE
# a compact key's tip (a popup: among the key's data, not its children),
# by the key's name and its own
TIP = "Array.from(" + PANE + " ? root.find(" + PANE + ", 'objectName', %r).data : []).find(o => o.objectName === %r)"


def shown(rig, name):
    """Whether an item of the pane is on show (the probe finds nothing
    hidden)."""
    b = rig.probe(BOX % name)
    return bool(b and b["shown"])


def view(rig):
    return rig.probe("(function(v) { return {y: v.contentY, end: v.originY + Math.max(0, v.contentHeight - v.height), stick: v.stick}; })(%s)" % VIEW)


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


def to_end(rig):
    """The view back at the end before the pane goes: a pane put away
    scrolled up opens again where it was read, not at the end."""
    rig.probe("(function(v) { if (v) v.positionViewAtEnd(); })(root.find(null, 'objectName', 'talkView'))")


def let_go(rig):
    """The view let go of the end, as a scroll by hand does: moved by
    anything else it goes back to it."""
    rig.probe("(function(v) { v.letGo(); v.stick = false; })(%s)" % VIEW)


def close(rig):
    to_end(rig)
    rig.ipc("assistant", "close")
    rig.wait_plate("assistant", False)


def shut(rig):
    to_end(rig)
    rig.ipc("assistant", "close")
    rig.wait_plate("assistant", False)
    rig.probe("Assistant.chat.clear()")
    rig.probe("Assistant.code.clear()")


def keys_now(rig):
    """The panel's keys as they are now, the pane's width, the least each
    key may be tall (and the model key wide) at this scale, and how each
    on show looks (the pointer off them)."""
    rig.move(5, 5)
    rig.settle(0.5)
    boxes = {n: rig.probe(BOX % n) for n in KEYS}
    least = {n: rig.probe("Tokens.s(%d)" % h) for n, h in KEYS.items()}
    least["model"] = rig.probe("Tokens.s(64)")
    looks = {n: rig.probe(LOOK % n) for n in KEYS if boxes[n] and boxes[n]["shown"]}
    return boxes, rig.probe(PANE + ".width"), least, looks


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


def lum(c):
    def lin(v):
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * lin(c[0]) + 0.7152 * lin(c[1]) + 0.0722 * lin(c[2])


def over(top, under, a=None):
    a = top[3] if a is None else a
    return [top[i] * a + under[i] * (1 - a) for i in range(3)] + [1]


def contrast(look):
    """The legend's contrast with the face it is on, as drawn: the face over
    the plate's base, the legend over the face, and the key as opaque as
    it is all told (a key that can't be pressed is dimmed) over the base."""
    base = look["base"][:3] + [1]
    face = over(look["face"], base)
    ink = over(look["ink"], face)
    face, ink = over(face, base, look["opacity"]), over(ink, base, look["opacity"])
    a, b = sorted((lum(face), lum(ink)), reverse=True)
    return (a + 0.05) / (b + 0.05)


def same(a, b):
    return all(abs(x - y) < 0.01 for x, y in zip(a, b))


# the least contrast of a legend with its face (WCAG's for text, and for
# a key that can't be pressed, its for a part of a control)
LEAST = 4.5
LEAST_GREY = 3.0


def looks_right(what, looks, grey=()):
    """Every key read at a glance: an unlit one's legend (or glyph) in the
    text colour and its rim the strong edge, every legend at least LEAST
    against its face as drawn, and a key that can't be pressed (`grey`)
    still LEAST_GREY. Gives the least contrast seen."""
    least = 99
    for name, look in looks.items():
        if look is None:
            continue
        assert not look["hovered"], "%s: %s is hovered: %r" % (what, name, look)
        if name in grey:
            assert not look["enabled"], "%s: %s can be pressed on this tab" % (what, name)
        if not look["lit"]:
            assert same(look["ink"], look["text"]), "%s: %s's legend is %r, not the text colour %r" % (what, name, look["ink"], look["text"])
            assert same(look["rim"], look["edgeStrong"]), "%s: %s's rim is %r, not the strong edge %r" % (what, name, look["rim"], look["edgeStrong"])
        c = contrast(look)
        want = LEAST if look["enabled"] else LEAST_GREY
        assert c >= want, "%s: %s's legend is %.2f against its face, under %s: %r" % (what, name, c, want, look)
        least = min(least, c)
    return least


def check_end_of_the_conversation_is_marked(rig):
    try:
        opened(rig, "code")
        rig.shot("end-at-the-end-1.35")
        let_go(rig)
        rig.probe(VIEW + ".contentY = %s.originY + %s.contentHeight / 3" % (VIEW, VIEW))
        rig.wait_for(lambda: not view(rig)["stick"] or None, 5, what="the view let go of the end")
        rig.settle(0.5)
        rig.shot("end-scrolled-up-1.35")
        rig.probe(VIEW + ".positionViewAtEnd()")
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
        let_go(rig)
        rig.probe(VIEW + ".positionViewAtBeginning()")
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


def check_end_key_lane_goes_at_the_end(rig):
    """The view gives up a lane to the key to the end while the key shows;
    back at the end of the conversation's box (where a row folded back
    leaves it), the key goes and the view has its lane back: whether it is
    at the end is judged against the whole box, not the shortened view."""
    box = VIEW + ".parent.height"
    try:
        opened(rig, "code")
        whole = rig.probe(VIEW + ".height")
        assert abs(whole - rig.probe(box)) < 0.5, "the view is not the whole box at the end: %r, box %r" % (whole, rig.probe(box))
        let_go(rig)
        rig.probe(VIEW + ".contentY = %s.originY + %s.contentHeight / 2" % (VIEW, VIEW))
        rig.wait_for(lambda: shown(rig, "endKey") or None, 5, what="the key to the end")
        short = rig.probe(VIEW + ".height")
        assert short < whole - 10, "the view gave up no lane to the key: %r, from %r" % (short, whole)
        # the end of the box: short of the shortened view's own end by the lane
        # (again until it holds: the view's height for rows it has not
        # made is a guess, made good as they come into sight)
        rig.probe("(function(v) { for (let i = 0; i < 5; i++) { v.contentY = v.originY + v.contentHeight - v.parent.height; v.forceLayout(); } })(%s)" % VIEW)
        rig.wait_for(lambda: not shown(rig, "endKey") or None, 5,
                     what="the key to the end to go at the end of the box (%r)" % view(rig))
        rig.wait_for(lambda: abs(rig.probe(VIEW + ".height") - whole) < 0.5 or None, 5,
                     what="the view's lane back (%r, was %r)" % (rig.probe(VIEW + ".height"), whole))
        v = view(rig)
        assert v["stick"] and abs(v["y"] - v["end"]) < 1, "the view not at the end with its lane back: %r" % v
    finally:
        shut(rig)


def check_keys_are_big_enough_to_hit(rig):
    try:
        # (every picture first, then what is judged of each)
        seen = []
        for tab in ("code", "chat"):
            opened(rig, tab)
            let_go(rig)
            rig.probe(VIEW + ".positionViewAtBeginning()")
            rig.settle(0.5)
            for scale in (1.35, 1.1):
                rig.probe("Config.assistant.width = 540")
                rig.probe("Config.appearance.fontScale = %r" % scale)
                rig.wait_probe("Tokens.font.scale", scale, 5)
                rig.settle(0.8)
                rig.shot("keys-%s-%s" % (tab, scale))
                seen.append(("%s tab, font scale %s" % (tab, scale), tab, keys_now(rig)))
            # the narrowest plate there is
            rig.probe("Config.assistant.width = 320")
            rig.settle(0.8)
            rig.shot("keys-%s-narrow-1.1" % tab)
            seen.append(("%s tab, a 320 px plate at 1.1" % tab, tab, keys_now(rig)))
            close(rig)
            rig.probe("Config.appearance.fontScale = 1.35")
            rig.probe("Config.assistant.width = 540")
        worst = 99
        for what, tab, (boxes, pw, least, looks) in seen:
            for name, want in KEYS.items():
                b = boxes[name]
                assert b is not None or name in OPTIONAL, "%s: no key %s on show" % (what, name)
                if b and b["shown"]:
                    assert b["h"] >= least[name] - 0.5, "%s: %s is %r tall, under %r" % (what, name, b["h"], least[name])
                    assert b["w"] >= least[name] - 0.5, "%s: %s is %r wide, under %r" % (what, name, b["w"], least[name])
            bank_fits(what, boxes, pw, least["model"])
            worst = min(worst, looks_right(what, looks, GREY if tab == "chat" else ()))
        return "least contrast of a legend with its face: %.2f" % worst
    finally:
        rig.probe("Config.assistant.width = 540")
        rig.probe("Config.appearance.fontScale = 1.35")
        shut(rig)


def check_mode_key_reads_whole(rig):
    """The mode key on a 540 px plate is wide enough for whatever it says,
    at 1.1 and 1.35: each mode's name on the code tab, NO TOOLS on the
    chat tab."""
    try:
        for scale in (1.35, 1.1):
            rig.probe("Config.appearance.fontScale = %r" % scale)
            rig.wait_probe("Tokens.font.scale", scale, 5)
            for tab in ("chat", "code"):
                opened(rig, tab)
                modes = rig.probe("Object.keys(Assistant.modes)") if tab == "code" else [None]
                for mode in modes:
                    if mode:
                        rig.probe("Assistant.code.setMode(%r)" % mode)
                        rig.wait_probe(PANE + ".talk.mode", mode, 5)
                    want = mode.upper() if mode else "NO TOOLS"
                    rig.wait_for(lambda: (rig.probe(LEGEND) or {}).get("text", "").upper() == want or None, 5,
                                 what="the mode key to say %s" % want)
                    legend = rig.probe(LEGEND)
                    what = "font scale %s, %s tab, %s" % (scale, tab, want)
                    assert legend["shown"], "%s: the mode key's legend is not on show: %r" % (what, legend)
                    assert not legend["cut"] and legend["w"] >= legend["need"] - 0.5, \
                        "%s: the mode key's legend is cut short: %r" % (what, legend)
                close(rig)
    finally:
        rig.probe("Assistant.code.setMode('manual')")
        rig.probe("Config.appearance.fontScale = 1.35")
        shut(rig)


def check_end_key_covers_no_copy_key(rig):
    """Scrolled up with a reply's code at the foot of the view, the key to
    the end is over no key of a message (the code's copy key, the reply's
    copy and pass-on keys), and a click on the code's copy key there
    copies the code."""
    try:
        paste = tool("wl-paste")
    except RigError as e:
        raise Skip(str(e))
    try:
        opened(rig, "code")
        let_go(rig)
        rig.probe(VIEW + ".positionViewAtBeginning()")
        rig.wait_for(lambda: shown(rig, "endKey") or None, 5, what="the key to the end")
        # the second reply from the end's code copy key just over the
        # foot of the view, where the key to the end once sat (from the
        # end: the view makes only the rows in sight)
        # (and a little short of it, so that the view has given up the
        # key's lane before the key is placed)
        rig.probe(VIEW + ".positionViewAtEnd()")
        let_go(rig)
        rig.probe(VIEW + ".contentY -= 200")
        rig.wait_for(lambda: shown(rig, "endKey") or None, 5, what="the key to the end")
        back = 2
        icon = CODE_COPY % back
        y = rig.probe("(function(v, i) { return i.mapToItem(v.contentItem, 0, 0).y + i.height; })(%s, %s)" % (VIEW, icon))
        rig.probe(VIEW + ".contentY = %r - %s.height + Tokens.s(4)" % (y, VIEW))
        rig.settle(0.5)
        assert shown(rig, "endKey") and not view(rig)["stick"], "the view went to the end: %r" % view(rig)
        rig.shot("end-key-over-code")
        got = rig.probe(ACTIONS)
        k, v = got["key"], got["view"]
        assert k["shown"], got
        near = 0
        for a in got["actions"]:
            # what of it is in sight (the view clips the rest)
            x0, y0 = max(a["x"], v["x"]), max(a["y"], v["y"])
            x1, y1 = min(a["x"] + a["w"], v["x"] + v["w"]), min(a["y"] + a["h"], v["y"] + v["h"])
            if x1 <= x0 or y1 <= y0:
                continue
            if a["name"] == "codeCopy" and y1 >= v["y"] + v["h"] - 40:
                near += 1
            assert x1 <= k["x"] or x0 >= k["x"] + k["w"] or y1 <= k["y"] or y0 >= k["y"] + k["h"], \
                "the key to the end %r is over %s at %r" % (k, a["name"], a)
        assert near > 0, "no code copy key at the foot of the view: %r" % got
        # the code's copy key copies, and the view stays where it is
        x, yy = rig.probe("root.spot(%s)" % icon)
        rig.move(round(x), round(yy))
        rig.settle(0.3)
        rig.click(round(x), round(yy))
        code = "step %d" % (14 - back)

        def pasted():
            r = subprocess.run([paste, "--no-newline"], env=rig.env(), stdin=subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=5)
            return r.stdout if r.returncode == 0 and r.stdout.strip() == code else None

        rig.wait_for(pasted, 4, what="%r on the clipboard" % code)
        assert not view(rig)["stick"], "the click took the view to the end"
    finally:
        rig.move(5, 5)
        shut(rig)


def check_narrow_keys_tips_say_what_they_are(rig):
    """On the narrowest plate the agents and mode keys keep only a glyph,
    and a tip names them, also where they can't be pressed: on the chat
    tab the mode key's says there are no tools, not a mode."""
    try:
        rig.probe("Config.assistant.width = 320")
        rig.probe("Config.appearance.fontScale = 1.1")
        rig.wait_probe("Tokens.font.scale", 1.1, 5)
        for tab, want in (("chat", "no tools"), ("code", "permission mode: manual")):
            opened(rig, tab)
            rig.wait_probe(FIND % "modeKey" + ".icon", "block" if tab == "chat" else "back_hand", 5)
            tip = TIP % ("modeKey", "modeTip")
            said = rig.probe(tip + ".text")
            assert want in said.lower(), "%s tab: the mode key's tip says %r" % (tab, said)
            if tab == "chat":
                assert "manual" not in said.lower(), "chat tab: the mode key's tip says %r" % said
            rig.move(5, 5)
            rig.settle(0.3)
            x, y = rig.spot("objectName", "modeKey", top=PANE)
            rig.move(round(x), round(y))
            rig.wait_probe(tip + ".opened", True, 3)
            rig.shot("mode-tip-%s" % tab)
            rig.move(5, 5)
            rig.wait_probe(tip + ".opened", False, 3)
            close(rig)
    finally:
        rig.move(5, 5)
        rig.probe("Config.assistant.width = 540")
        rig.probe("Config.appearance.fontScale = 1.35")
        shut(rig)
